;; ================================================================================================================
;; IIsurp-old (n-ary) — mm2 port
;;
;; TO RUN ONE CASE, SUPPLY ONLY THESE FOUR FACTS:
;;
;;   (INPUT DB-SIZE 158)
;;   (INPUT NORMALIZATION TRUE)
;;   (INPUT PATTERN ((, (Inheritance $x California) (Inheritance $x coffeeDrinker) (Inheritance $x techWorker)) 2))
;;   (partition-product-range ((Inheritance (var 0) California) (Inheritance (var 0) coffeeDrinker) (Inheritance (var 0) techWorker))
;;       9.840420676830754e-16 7.93329794755757e-11)
;;
;; INPUT PATTERN's second element is the pattern's own support count (how many db entries satisfy ALL its
;; clauses) — you still have to supply that one number because computing it is a separate counting pass this
;; module doesn't own.
;;
;; `partition-product-range` is the partition/independence-based interval estimate (the non-n-ary half of the
;; original algorithm's `isurp-old_iisurp`); it is not implemented in this file and stays an external input,
;; keyed by the INDEXED form of the pattern. Section 1 below derives that indexed form from INPUT PATTERN, so
;; if you don't already know what it'll look like, the `(indexed-pattern $ctx $ctx)` fact this section emits
;; IS that indexed form — read it back before writing partition-product-range.
;;
;; Everything else (indexed-pattern, iisurp-old-pattern, iisurp-old-prob-of, every per-candidate and per-clause
;; support/coherence/probability fact) is derived internally. You no longer need to hand-supply
;; INPUT INDEXED-PATTERN, indexed-pattern, iisurp-old-pattern or iisurp-old-prob-of — Section 1 computes them.
;; ================================================================================================================


;; ================================================================================================================
;; 1. BOOTSTRAP — turn (INPUT PATTERN ($pattern $support)) into everything the rest of the pipeline expects.
;; ================================================================================================================

;; s050: index the pattern's variables ((var 0), (var 1), ...) and kick off conjunct extraction (s200 below
;; matches on (indexed-pattern $ctx $ctx)).
(exec (surp s050 bootstrap-index-pattern)
    (, (INPUT PATTERN ($pattern $support)))
    (O
        (pure
            (indexed-pattern $ctx $ctx)
            $ctx
            (vars_to_indices (cdr-atom (' $pattern))))))

;; s051: record the pattern/support pair under its indexed context, once $ctx exists. No computation needed —
;; everything is already bound from the premises.
(exec (surp s051 bootstrap-pattern-record)
    (, (INPUT PATTERN ($pattern $support)) (indexed-pattern $ctx $ctx))
    (O (+ (iisurp-old-pattern $ctx $pattern $support))))

;; s100 / s101 / s102: compute the pattern's own probability (support / total_count) the exact same way a
;; candidate's probability is computed in s255/s259/s260 below — same num-of-conjuncts predicate, same
;; `total-counts` callable, just applied to the top-level $ctx instead of a candidate's $cnd-ctx.
(exec (surp s100 pattern-conjuncts)
    (, (indexed-pattern $ctx $ctx))
    (O (pure (num-of-conjuncts $ctx $size) $size (size-atom (' $ctx)))))

(exec (surp s101 pattern-total-count)
    (, (indexed-pattern $ctx $ctx) ((total-counts db $ctx -> total-count-of) $src $sink))
    (, (exec (surp s101 pattern-total-count) $src $sink)))

(exec (surp s102 pattern-prob)
    (, (iisurp-old-pattern $ctx $pattern $support) (total-count-of $ctx $total))
    (O
        (pure
            (iisurp-old-prob-of $ctx $pattern $prob)
            $prob
            (f64_to_string (div_f64 (f64_from_string $support) (f64_from_string $total))))))


;; ================================================================================================================
;; 2. CONJUNCT EXTRACTION — walk the indexed pattern one clause at a time, and get each clause's own support.
;; ================================================================================================================

(exec (surp s200 emit-conjuncts)
    (, (indexed-pattern $ctx $ctx) (exec (surp s200 emit-conjuncts) $src (O (pure $out $vr (car $com)))))
    (O
        (pure
            (exec (surp s200 emit-conjuncts) (,)
                (, (conjuct $ctx $head) (exec (surp s200 emit-conjuncts) $src (O (pure $out $vr (car (cdr $com)))))))
            $head
            (car (' $ctx))
        )
    )
)

;; Convert each indexed block back to a real variable pattern and count its support.
(exec (surp s205 count-conjunct-support)
    (, (conjuct $ctx $cnj))
    (O
        (pure
            (exec (surp s205 count-conjunct-support)
                $query
                (O
                    (count
                        (conjunct-support $ctx $cnj $support)
                        $support
                        $query)))
            $query
            (indices_to_vars
                (tuple , (' $cnj))))))


(exec (surp s210 split-link-nodes)
    (, (conjuct $ctx $cnj))
    (O
        (pure
            (link-node $cnj $pair)
            $pair
            (decons (' $cnj))
        )
    )

)


;; ================================================================================================================
;; 3. CANDIDATE DISCOVERY — for a symbol node in a clause, find KB siblings that could replace it.
;; ================================================================================================================

;; made them pairs so it is easier to make a query
(exec (surp s220 candidate-substitutions)
    (, (link-node $cnj ($link ((var $a) $x))))
    (,
        (exec (surp s201 substitutions)
            (, ($link $y $x) ($link $y $z))
            (, (candidate-substitutions $cnj ($cnj ($link (var $a) $z)) 1))
        )
    )
)
(exec (surp s220 candidate-substitutions)
    (, (link-node $cnj ($link ($x (var $a)))))
    (,
        (exec (surp s201 substitutions)
            (, ($link $x $y) ($link $z $y))
            (O (candidate-substitutions $cnj ($cnj ($link $z (var $a))) 0))
        )
    )
)

;; candidate-pair-support is the JOINT support of (clause AND candidate) together — i.e. how many db entries
;; satisfy both the original clause and the substituted clause at once. Used below (s230) as a containment
;; check: a candidate is only accepted if this joint count equals the clause's own support, i.e. every
;; instance satisfying the original clause also satisfies the candidate.
(exec (surp s225 candidate-pair-support)
    (, (candidate-substitutions $cnj $org-can-pair $pos))
    (O
        (pure
            (exec (surp s205 count-candidate-support)
                $query
                (O
                    (count
                        (candidate-pair-support $cnj $org-can-pair $support)
                        $support
                        $query)))
            $query
            (indices_to_vars
                (cons , (' $org-can-pair)))
        )
    )
)

;; A candidate generalizes the clause iff every db entry satisfying the clause also satisfies the candidate,
;; i.e. joint-support(clause AND candidate) == support(clause) alone. Since the joint count can never exceed
;; the clause's own support, `>=` here is equivalent to requiring equality.
(exec (surp s230 compare-with-original)
    (, (candidate-pair-support $cnj ($cnj $cnd) $sup-1) (conjunct-support $ctx $cnj $sup-2))
    (O
        (pure
            (can-substitute $cnj $cnd $bool)
            $bool
            (ge_i64 (i64_from_string $sup-1) (i64_from_string $sup-2))
        )
        (- (can-substitute $cnj $cnd false))
        (- (can-substitute $cnj $cnj true))
    )
)



;; ================================================================================================================
;; 4. CANDIDATE ACCEPTANCE — splice an accepted candidate into the full conjunct, one clause at a time.
;; ================================================================================================================

;; Should be replaced by a position aware (conjuct $ctx $head) -> (conjuct $ctx $head $pos)

(exec (surp s240 replace-candidate-init)
    (, (conjuct $ctx $cnj)  (can-substitute $cnj $cnd true)
        (DEF (surp s242 replace-candidate-loop) $src-rcl $sink-rcl)
        (DEF (surp s241 replace-candidate-out) $src-rco $sink-rco))
    (O
        (pure
            (replacing $ctx $cnj $cnd () $pair)
            $pair
            (decons (' $ctx))
        )

        (+ (exec (surp s242 replace-candidate-loop) $src-rcl $sink-rcl))
        (+ (exec (surp s241 replace-candidate-out) $src-rco $sink-rco))

    )
)



(DEF (surp s241 replace-candidate-out)
    (, (replacing $ctx $cnj $cnd $left ($cnj $right)))
    (O
        (pure
            (exec (surp s241 replace-candidate-out) (,)
                (O (pure
                    (accepted-candidate $ctx $cnj $cnd $new-ctx)
                    $new-ctx
                    (append (' ($left $c-right)))
                ))
            )
            $c-right
            (append (' (($cnd) $right)))
        )
    )
)

(DEF (surp s242 replace-candidate-loop)
    (, (replacing $ctx $cnj $cnd $left ($current $right))
        (DEF (surp s242 replace-candidate-loop) $src-rcl $sink-rcl)
        (DEF (surp s241 replace-candidate-out) $src-rco $sink-rco))
    (O
        (pure
            (exec (surp s242 replace-candidate-loop) (,)
                (O
                    (+ (exec (surp s242 replace-candidate-loop) $src-rcl $sink-rcl))
                    (+ (exec (surp s241 replace-candidate-out) $src-rco $sink-rco))
                    (pure
                        (replacing $ctx $cnj $cnd $new-left $new-cr)
                        $new-cr
                        (decons (' $right))
                    )
                )
            )
            $new-left
            (append (' ($left ($current))))
        )
        (- (replacing $ctx $cnj $cnd $left ($current $right)))
    )
)


;; ================================================================================================================
;; 5. CANDIDATE SUPPORT & PROBABILITY — support of the full substituted conjunct, its own clause standalone,
;;    its total-count, and its probability.
;; ================================================================================================================

(exec (surp s245 support)
    (,  (accepted-candidate $ctx $cnj $cnd $cnd-ctx)
     ((support-gate
        cached
        (accepted-candidate $ctx $cnj $cnd $cnd-ctx)
        ($ctx $cnj $cnd)
        $cnd-ctx
        (surp s246 candidate-ptrn-cache-hit)
        (surp s247 candidate-ptrn-count-miss)
        (surp s248 candidate-ptrn-deliver)
        -> accepted-candidate-support)
      $gate-p $gate-t)
    )
    (, (exec (surp s200 run-support-gate) $gate-p $gate-t))
)

;; accepted-candidate-subpattern-support's $n is the support of the CANDIDATE CLAUSE ALONE (standalone,
;; queried as just `($cnd)` — see the support-gate's $candidate argument below), distinct from
;; candidate-pair-support above which is the JOINT support with the original clause. This standalone count is
;; what the down-weight (s265) and n-ary coherence (s295/s296) need.
(exec (surp s249 support)
    (,   (accepted-candidate-support ($ctx $cnj $cnd) $cnd-ctx $support)
     ((support-gate
        cached
        (accepted-candidate-support ($ctx $cnj $cnd) $cnd-ctx $support)
        ($ctx $cnj $cnd-ctx)
        ($cnd)
        (surp s251 candidate-ptrn-cache-hit)
        (surp s252 candidate-ptrn-count-miss)
        (surp s253 candidate-ptrn-deliver)
        -> accepted-candidate-subpattern-support)
      $gate-p $gate-t)
    )
    (, (exec (surp s200 run-support-gate) $gate-p $gate-t)
        (exec (surp s254 candidate-pattern-total-count) (,) (, (accepted-candidate-support ($ctx $cnj $cnd) $cnd-ctx $support))))
)

(exec (surp s255 candidate-pattern-conj)
    (, (accepted-candidate-support ($ctx $cnj $cnd) $cnd-ctx $support))
    (O
        (pure (num-of-conjuncts $cnd-ctx $size) $size (size-atom (' $cnd-ctx)))))

(exec (surp s259 total-counts)
    (, (accepted-candidate-support $list $cnd-ctx $support) ((total-counts db $cnd-ctx -> total-count-of) $src $sink))
    (, (exec (surp s259 total-counts) $src $sink))
)

(exec (surp s260 candidate-pattern-prob)
    (, (accepted-candidate-support ($ctx $cnj $cnd) $cnd-ctx $support) (total-count-of $cnd-ctx $total) )
    (O
        (pure
            (iisurp-prob-of $cnd-ctx $prob)
            $prob
            (f64_to_string
                (div_f64
                    (f64_from_string $support)
                    (f64_from_string $total))))))

;; down-weight = support(original clause alone) / support(candidate clause alone). NOTE: this is
;; conjunct-support / accepted-candidate-subpattern-support, NOT conjunct-support / candidate-pair-support
;; (the latter is the joint count from s225, which by construction always equals conjunct-support for an
;; accepted candidate — dividing by it would make this factor always 1.0, silently dropping the down-weight).
(exec (surp s265 candidate-pattern-drop-weight)
    (, (accepted-candidate-subpattern-support ($ctx $cnj $cnd-ctx) ($cnd) $n)
       (conjunct-support $ctx $cnj $sup-2))
    (O
        (pure
            (iisurp-drop-weight-of $ctx $cnj $cnd $weight)
            $weight
            (f64_to_string
                (div_f64
                    (f64_from_string $sup-2)
                    (f64_from_string $n)))))
)


;; ================================================================================================================
;; 6. PAIRWISE / N-ARY COHERENCE — how much do the candidate's instances have in common, pairwise and overall.
;; ================================================================================================================

;; Only support for one vared conjuncts
(exec (surp s270 pair-generation)
    (, (accepted-candidate-support ($ctx $cnj ($link (var $a) $y)) $cnd-ctx $sup))
    (,
        (exec (surp s270 pair-generation)
            (, ($link $x1 $y) ($link $x2 $y))
            (O
                (pure
                    (candidate-pairs 0 $ctx $cnj ($link (var $a) $y) $pair)
                    $pair
                    (sort-atom (' ($x1 $x2)))
                )
                (- (candidate-pairs 0 $ctx $cnj ($link (var $a) $y) ($x1 $x1))))
        ))
)
(exec (surp s270 pair-generation)
    (, (accepted-candidate-support ($ctx $cnj ($link $y (var $a))) $cnd-ctx $sup))
    (,
        (exec (surp s270 pair-generation)
            (, ($link $y $x1) ($link $y $x2))
            (O
                (pure
                    (candidate-pairs 1 $ctx $cnj ($link $y (var $a)) $pair)
                    $pair
                    (sort-atom (' ($x1 $x2)))
                )
                (- (candidate-pairs 1 $ctx $cnj ($link $y (var $a)) ($x1 $x1))))
        ))
)


(exec (surp s275 handle-symbols)
    (, (candidate-pairs 0 $ctx $cnj ($link (var $a) $y) ($x1 $x2)))
    (,
        (exec (surp s275 handle-symbols)
            (, ($link $x1 $b) ($link $x2 $b))
            (O (count
                (intersection-support 0 $ctx $cnj ($link (var $a) $y) ($x1 $x2) $count)
                $count
                $b
            ))
        )
        (exec (surp s275 handle-symbols)
            (, ($link $x1 $b))
            (O (count
                (first-of-pair-support 0 $ctx $cnj ($link (var $a) $y) ($x1 $x2) $count)
                $count
                $b
            ))
        )
        (exec (surp s275 handle-symbols)
            (, ($link $x2 $b))
            (O (count
                (second-of-pair-support 0 $ctx $cnj ($link (var $a) $y) ($x1 $x2) $count)
                $count
                $b
            ))
        )
    )
)


(exec (surp s275 handle-symbols)
    (, (candidate-pairs 1 $ctx $cnj ($link $y (var $a)) ($x1 $x2)))
    (,
        (exec (surp s275 handle-symbols)
            (, ($link $b $x1) ($link $b $x2))
            (O (count
                (intersection-support 1 $ctx $cnj ($link $y (var $a)) ($x1 $x2) $count)
                $count
                $b
            ))
        )
        (exec (surp s275 handle-symbols)
            (, ($link $b $x1))
            (O (count
                (first-of-pair-support 1 $ctx $cnj ($link $y (var $a)) ($x1 $x2) $count)
                $count
                $b
            ))
        )
        (exec (surp s275 handle-symbols)
            (, ($link $b $x2))
            (O (count
                (second-of-pair-support 1 $ctx $cnj ($link $y (var $a)) ($x1 $x2) $count)
                $count
                $b
            ))
        )
    )
)

(exec (surp s280 handle-symbols-avrg)
    (, (first-of-pair-support $pos $ctx $cnj $cnd ($x1 $x2) $c-1) (second-of-pair-support $pos $ctx $cnj $cnd ($x1 $x2) $c-2))
    (O
        (pure
            (average-support $pos $ctx $cnj $cnd ($x1 $x2) $avrg)
            $avrg
            (f64_to_string (div_f64
                (sum_f64 (f64_from_string $c-1) (f64_from_string $c-2))
                (f64_from_string 2)))
        )
    )
)


(exec (surp s290 handle-symbols-pair-coh)
    (, (average-support $pos $ctx $cnj $cnd ($x1 $x2) $avrg) (intersection-support $pos $ctx $cnj $cnd ($x1 $x2) $inter))
    (O
        (pure
            (pair-coherence ($pos $ctx $cnj $cnd ($x1 $x2)) $pch)
            $pch
            (f64_to_string (div_f64
                (f64_from_string $inter)
                (f64_from_string $avrg)))
        )
    )
)


;; Created these since fsum doesn't accept duplicate numbers... this is not fool-proof but it is a start
(exec (surp s292 unique-pair-coh)
    (, (pair-coherence $key $pch))
    (O
        (pure
            (unique-pch $key $unique-pch)
            $unique-pch
            (f64_to_string (sum_f64 (f64_from_string $pch)
                (div_f64 (f64_from_string 10e30) (i128_as_f64 (hash_expr (' $key))))))
        )
    )
)

(exec (surp s293 sum-unique-pair-coh)
    (, (unique-pch ($pos $ctx $cnj $cnd ($x1 $x2)) $pch))
    (O
        (fsum
            (total-pch ($pos $ctx $cnj $cnd) $total-pch)
            $total-pch
            $pch)
    )
)

(exec (surp s295 h-nary-coh)
    (, (total-pch ($pos $ctx $cnj $cnd) $total-pch)
        (accepted-candidate-subpattern-support ($ctx $cnj $cnd-ctx) ($cnd) $n))
    (O
        (pure
            (h-nary-coherence ($pos $ctx $cnj $cnd $cnd-ctx) $h)
            $h
            (f64_to_string (div_f64
                (product_f64 (f64_from_string $total-pch) (f64_from_string 2))
                (product_f64 (f64_from_string $n) (sub_f64 (f64_from_string $n) (f64_from_string 1)))))
        )
    )
)

;; Fallback for a candidate whose own support has 0 or 1 instances: there are no pairs to measure, so
;; coherence defaults to 0.5. Written as a direct producer (not an overwrite of s295's output, which never
;; fires in this case since fsum never produces a total-pch over zero pairs).
(exec (surp s296 random-coh-nary)
    (, (accepted-candidate-subpattern-support ($ctx $cnj $cnd-ctx) (($link (var $a) $y)) 1))
    (O (+ (h-nary-coherence (0 $ctx $cnj ($link (var $a) $y) $cnd-ctx) 0.5))))
(exec (surp s296 random-coh-nary)
    (, (accepted-candidate-subpattern-support ($ctx $cnj $cnd-ctx) (($link (var $a) $y)) 0))
    (O (+ (h-nary-coherence (0 $ctx $cnj ($link (var $a) $y) $cnd-ctx) 0.5))))
(exec (surp s296 random-coh-nary)
    (, (accepted-candidate-subpattern-support ($ctx $cnj $cnd-ctx) (($link $y (var $a))) 1))
    (O (+ (h-nary-coherence (1 $ctx $cnj ($link $y (var $a)) $cnd-ctx) 0.5))))
(exec (surp s296 random-coh-nary)
    (, (accepted-candidate-subpattern-support ($ctx $cnj $cnd-ctx) (($link $y (var $a))) 0))
    (O (+ (h-nary-coherence (1 $ctx $cnj ($link $y (var $a)) $cnd-ctx) 0.5))))


;; ================================================================================================================
;; 7. CANDIDATE PROBABILITY BOUNDS — coherence-weighted min/max factor on the candidate's probability.
;; ================================================================================================================

;; Add a max of (max 1 $value) before division :: => max_factor = prob / max(coherence, epsilon)

(exec (surp s300 candidate-min-max-probability)
    (, (iisurp-prob-of $cnd-ctx $prob) (h-nary-coherence ($pos $ctx $cnj $cnd $cnd-ctx) $h)
        (iisurp-drop-weight-of $ctx $cnj $cnd $down-weight))
    (O
        (pure
            (min-factor-nary-coherence ($pos $ctx $cnj $cnd $cnd-ctx) $min)
            $min
            (f64_to_string (product_f64
                (product_f64 (f64_from_string $prob) (f64_from_string $down-weight))
                (product_f64 (f64_from_string $h) (f64_from_string $h))))
        )
        (pure
            (max-factor-nary-coherence ($pos $ctx $cnj $cnd $cnd-ctx) $max)
            $max
            (f64_to_string (product_f64
                (product_f64 (f64_from_string $prob) (f64_from_string $down-weight))
                (div_f64 (f64_from_string 0.4) (f64_from_string $h))))
        )
    )
)


;; ================================================================================================================
;; 8. INTERVAL AGGREGATION — fold every candidate's bound into one [emin, emax] for the pattern, combined with
;;    the externally-supplied partition-based range.
;; ================================================================================================================

(exec (surp s305 get-set-prob-intervals-nary)
    (, (min-factor-nary-coherence ($pos $ctx $cnj $cnd $cnd-ctx) $min)
        (max-factor-nary-coherence ($pos $ctx $cnj $cnd $cnd-ctx) $max))
    (O
        (fmax
            (prob-intervals-nary-max $ctx $emax)
            $emax
            $max
        )
        (fmin
            (prob-intervals-nary-min $ctx $emin)
            $emin
            $min
        )
    )
)


(exec (surp s310 nary-interval)
    (, (partition-product-range $ctx $min $max) (prob-intervals-nary-min $ctx $emin) (prob-intervals-nary-max $ctx $emax))
    (O
        (pure
            (nary-interval-max $ctx $nary-emax)
            $nary-emax
            (max-atom (' ($max $emax)))
        )
        (pure
            (nary-interval-min $ctx $nary-emin)
            $nary-emin
            (min-atom (' ($min $emin)))
        )
    )
)

(exec (surp s311 nary-interval)
    (, (nary-interval-max $ctx $nary-emax) (nary-interval-min $ctx $nary-emin))
    (, (nary-interval $ctx $nary-emin $nary-emax))
)


;; ================================================================================================================
;; 9. DISTANCE FROM INTERVAL — how far the pattern's own probability sits from [emin, emax].
;; ================================================================================================================

(exec (surp s320 distance-request)
    (, (nary-interval $ctx $emin $emax)
       (iisurp-old-prob-of $ctx $pattern $emp)
       ((dst-from-interval $ctx $emin $emax $emp -> iisurp-old-dst-of) $src $sink))
    (,
        (dst-request $ctx $emin $emax $emp iisurp-old-dst-of)
        (exec (surp s321 distance-request) $src $sink)))

;; emp > emax: distance = emp - emax.
(exec (surp s330 distance-above)
    (, (dst-above? $ctx $emin $emax $emp $out true))
    (O
        (pure
            ($out $ctx $distance)
            $distance
            (f64_to_string
                (sub_f64
                    (f64_from_string $emp)
                    (f64_from_string $emax))))
        (- (dst-request $ctx $emin $emax $emp $out))
        (- (dst-above? $ctx $emin $emax $emp $out true))))

;; emp < emin: distance = emin - emp.
(exec (surp s331 distance-below)
    (, (dst-below? $ctx $emin $emax $emp $out true))
    (O
        (pure
            ($out $ctx $distance)
            $distance
            (f64_to_string
                (sub_f64
                    (f64_from_string $emin)
                    (f64_from_string $emp))))
        (- (dst-request $ctx $emin $emax $emp $out))
        (- (dst-below? $ctx $emin $emax $emp $out true))))

;; emin <= emp <= emax: distance = 0.0.
(exec (surp s332 distance-inside)
    (, (dst-inside? $ctx $emin $emax $emp $out true))
    (O
        (+ ($out $ctx 0.0))
        (- (dst-request $ctx $emin $emax $emp $out))
        (- (dst-inside? $ctx $emin $emax $emp $out true))))


;; ================================================================================================================
;; 10. NORMALIZATION & FINAL RESULT.
;; ================================================================================================================

(exec (surp s340 normalization-denom)
    (, (INPUT NORMALIZATION TRUE)
       (iisurp-old-dst-of $ctx $dst)
       (iisurp-old-prob-of $ctx $pattern $prob)
       (nary-interval $ctx $emin $emax))
    (O
        (pure
            (normalization-denom $ctx $dst $denom)
            $denom
            (max-atom (' ($emax $prob))))))

(exec (surp s350 normalization-candidate)
    (, (INPUT NORMALIZATION TRUE)
       (iisurp-old-dst-of $ctx $dst)
       (normalization-denom $ctx $dst $denom))
    (O
        (pure
            (normalization-candidate $ctx $dst $candidate)
            $candidate
            (f64_to_string
                (div_f64
                    (f64_from_string $dst)
                    (f64_from_string $denom))))))

(exec (surp s360 normalized-result)
    (, (INPUT NORMALIZATION TRUE)
       (iisurp-old-pattern $ctx $pattern $support)
       (iisurp-old-dst-of $ctx $dst)
       (normalization-denom $ctx $dst $denom)
       (normalization-candidate $ctx $dst $candidate))
    (O
        (pure
            (iisurp-old-of $pattern $value)
            $value
            (min-atom (' ($candidate 1.0))))
        (pure
            (iisurp-old-of $ctx $pattern $value)
            $value
            (min-atom (' ($candidate 1.0))))
        (- (normalization-denom $ctx $dst $denom))
        (- (normalization-candidate $ctx $dst $candidate))
        (- (iisurp-old-dst-of $ctx $dst))))



(exec (surp s370 raw-result)
    (, (INPUT NORMALIZATION FALSE)
       (iisurp-old-pattern $ctx $pattern $support)
       (iisurp-old-dst-of $ctx $dst))
    (O
        (pure
            (iisurp-old-of $pattern $value)
            $value
            (min-atom (' ($dst 1.0))))
        (pure
            (iisurp-old-of $ctx $pattern $value)
            $value
            (min-atom (' ($dst 1.0))))
        (- (iisurp-old-dst-of $ctx $dst))))
