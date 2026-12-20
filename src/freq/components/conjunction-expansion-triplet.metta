;; Standalone conjunction expansion for triplet patterns.
;;
;; Standalone inputs:
;;   (INPUT MIN-SUPPORT n)
;;   (INPUT MAX-SIZE n)
;;   (pattern 0 ($predicate $left $right))
;;
;; Integrated request:
;;   (conjunction-expansion $run-id)
;;
;; Integrated candidate input (produced before the request is run):
;;   (iterative-candidate-pattern
;;     $run-id $root-pattern $indexed-candidate $support)
;;
;; Database triplets are active facts in the same atomspace.
;;
;; Public output:
;;   (expanded-conjunct $size $indexed-candidate $support), only at MAX-SIZE
;;
;; Optional threshold mode, for runs that only need to know which conjunctions
;; are frequent:
;;   (INPUT CONJUNCTION-SUPPORT threshold)
;; Every support query then stops at MIN-SUPPORT (MM2-Helper `count-min` sink),
;; and the output is (frequent-conjunct $size $indexed-candidate), without a
;; support value. MIN-SUPPORT must be a whole number of at least 1.
;;
;; Standalone flow:
;;   normalize seeds -> count support -> filter -> build connected variants
;;   -> canonicalize -> queue the next size
;;
;; Integrated flow:
;;   register all iterative-miner candidates as bases -> reuse their support
;;   -> filter -> build connected variants -> count support for new conjunctions
;;   -> canonicalize -> queue the next size
;;
;; All `ce-*` facts are private pipeline state. This file has no dependency on
;; candidate-patterns.metta; it uses the `freq` module with `fNNN` as the middle
;; priority field, as required by docs/data-model.md.

;; Read every candidate produced by one completed iterative-miner run. Matching
;; candidates are registered at priority 010 before any support/expansion cycle
;; starts at priority 106. The root pattern is lineage owned by the iterative
;; miner; expansion uses the indexed candidate and its computed support.
(DEF ce-intake-iterative-candidate-fn
  (, (ce-intake-run $run-id)
     (iterative-candidate-pattern
       $run-id $root-pattern $candidate $support))
  (O
    (+ (ce-base $candidate))
    (+ (ce-support 1 ($candidate) $support))
    (+ (ce-support-cycle 1 ($candidate)))))

(DEF ce-finish-intake-fn
  (, (ce-intake-run $run-id))
  (O (- (ce-intake-run $run-id))))

(DEF ce-cleanup-bases-fn
  (, (ce-base $base))
  (O (- (ce-base $base))))

;; Public callable for integrated intake. Direct callers must run it only after
;; the iterative miner has stored its candidates. `frequent-pattern-miner-fn`
;; provides that ordering through its priority-999 handoff.
(DEF conjunction-expansion-fn
  (, (conjunction-expansion $run-id)
     (DEF ce-intake-iterative-candidate-fn $intake-p $intake-t)
     (DEF ce-finish-intake-fn $finish-p $finish-t)
     (DEF ce-schedule-cycle-fn $cycle-p $cycle-t)
     (DEF ce-cleanup-bases-fn $cleanup-p $cleanup-t))
  (O
    (- (conjunction-expansion $run-id))
    (+ (ce-intake-run $run-id))
    (+ (exec (freq f010 intake-iterative-candidates) $intake-p $intake-t))
    (+ (exec (freq f011 finish-iterative-intake) $finish-p $finish-t))
    (+ (exec (freq f106 schedule-iterative-cycles) $cycle-p $cycle-t))
    (+ (exec (freq f900 cleanup-bases) $cleanup-p $cleanup-t))))

;; Count a queued candidate through common-utils, then install the later stages
;; needed by the same cycle. Splitting request/count scheduling from the
;; remaining stages keeps substituted DEF bodies below MORK's 64-variable limit.
(DEF ce-support-fn
  (, (ce-pending $size $candidate)
     (DEF ce-request-count-fn $request-p $request-t)
     (DEF ce-schedule-check-fn $check-p $check-t)
     (DEF ce-schedule-cycle-fn $cycle-p $cycle-t))
  (O
    (- (ce-pending $size $candidate))
    (+ (ce-count-work $size $candidate))
    (+ (ce-support-cycle $size $candidate))
    (+ (exec (freq f105 request-count) $request-p $request-t))
    (+ (exec (freq f106 schedule-cycle) $cycle-p $cycle-t))
    (+ (exec (freq f107 schedule-check) $check-p $check-t))))

(DEF ce-request-count-fn
  (, (ce-count-work $size $candidate)
     (INPUT SUPPORT-MODE $support-mode)
     ((support-gate
        $support-mode
        (ce-count-work $size $candidate)
        $size
        $candidate
        (freq f110 support-cache-hit)
        (freq f111 count-support)
        (freq f112 deliver-support)
        -> ce-support)
       $gate-p $gate-t))
  (O
    (+ (exec (freq f110 support-gate) $gate-p $gate-t))))

;; Threshold mode only. Runs before the exact support gate and takes its work.
;; One exec per candidate keeps the sink's output ground, which is what lets the
;; query stop early.
(DEF ce-schedule-check-fn
  (, (INPUT CONJUNCTION-SUPPORT threshold)
     (ce-count-work $size $candidate)
     (INPUT MIN-SUPPORT $min)
     (DEF ce-check-pass-fn $pass-p $pass-t)
     (DEF ce-check-drop-fn $drop-p $drop-t))
  (O
    (pure
      (exec (freq f108 check-threshold)
        $query
        (O (count-min $min (ce-threshold $size $candidate $min $enough) $enough $query)))
      $query
      (indices_to_vars (cons , (' $candidate))))
    (+ (exec (freq f109 pass-threshold) $pass-p $pass-t))
    (+ (exec (freq f109 drop-threshold) $drop-p $drop-t))
    (- (ce-count-work $size $candidate))))

;; A frequent candidate continues with MIN-SUPPORT as its lower-bound support,
;; which passes the filter below.
(DEF ce-check-pass-fn
  (, (ce-threshold $size $candidate $min true))
  (O
    (+ (ce-support $size $candidate $min))
    (- (ce-threshold $size $candidate $min true))))

(DEF ce-check-drop-fn
  (, (ce-threshold $size $candidate $min false))
  (O (- (ce-threshold $size $candidate $min false))))

(DEF ce-schedule-cycle-fn
  (, (ce-support-cycle $size $candidate)
     (DEF ce-schedule-filter-fn $filter-p $filter-t)
     (DEF ce-schedule-depth-fn $depth-p $depth-t)
     (DEF ce-build-fn $build-p $build-t)
     (DEF ce-schedule-candidate-fn $candidate-p $candidate-t))
  (O
    (+ (exec (freq f120 schedule-filter) $filter-p $filter-t))
    (+ (exec (freq f200 schedule-depth) $depth-p $depth-t))
    (+ (exec (freq f300 schedule-build) $build-p $build-t))
    (+ (exec (freq f500 schedule-candidate) $candidate-p $candidate-t))
    (- (ce-support-cycle $size $candidate))))

;; Support filtering.
(DEF ce-schedule-filter-fn
  (, (ce-support $size $candidate $support)
     (DEF ce-support-pass-fn $pass-p $pass-t)
     (DEF ce-save-pass-fn $save-p $save-t)
     ((drop-matched
        (ce-support-pass (ce-candidate $size $candidate) $support false)
        -> removed)
      $drop-p $drop-t))
  (O
    (+ (exec (freq f130 check-support) $pass-p $pass-t))
    (+ (exec (freq f140 save-frequent) $save-p $save-t))
    (+ (exec (freq f141 drop-infrequent) $drop-p $drop-t))))

(DEF ce-support-pass-fn
  (, (ce-support $size $candidate $support)
     (INPUT MIN-SUPPORT $threshold)
     ((support-at-least
        (ce-candidate $size $candidate) $support $threshold -> ce-support-pass)
       $pass-p $pass-t))
  (O
    (+ (support-at-least-request
      (ce-candidate $size $candidate) $support $threshold ce-support-pass))
    (+ (exec (freq f131 evaluate-support) $pass-p $pass-t))
    (- (ce-support $size $candidate $support))))

(DEF ce-save-pass-fn
  (, (ce-support-pass (ce-candidate $size $candidate) $support true))
  (O
    (+ (exec (freq f145 publish-final-conjunct)
      (, (INPUT MAX-SIZE $size))
      (, (expanded-conjunct $size $candidate $support))))
    ;; In threshold mode that support is only a lower bound, so drop it.
    (+ (exec (freq f146 publish-frequent)
      (, (INPUT CONJUNCTION-SUPPORT threshold)
         (INPUT MAX-SIZE $size)
         (expanded-conjunct $size $candidate $published))
      (O
        (- (expanded-conjunct $size $candidate $published))
        (+ (frequent-conjunct $size $candidate)))))
    (+ (ce-expand-check $size $candidate))
    (- (ce-support-pass (ce-candidate $size $candidate) $support true))))

;; Only frequent candidates below MAX-SIZE are expanded.
(DEF ce-schedule-depth-fn
  (, (ce-expand-check $size $candidate)
     (DEF ce-expand-pass-fn $pass-p $pass-t)
     ((replace-matched
        (ce-expand-pass $size $candidate true)
        (ce-expand-todo $size $candidate) -> replaced)
      $todo-p $todo-t)
     ((drop-matched (ce-expand-pass $size $candidate false) -> removed)
      $drop-p $drop-t))
  (O
    (+ (exec (freq f210 check-depth) $pass-p $pass-t))
    (+ (exec (freq f220 queue-expansion) $todo-p $todo-t))
    (+ (exec (freq f221 stop-expansion) $drop-p $drop-t))))

(DEF ce-expand-pass-fn
  (, (ce-expand-check $size $candidate)
     (INPUT MAX-SIZE $max-size))
  (O
    (pure
      (ce-expand-pass $size $candidate $pass)
      $pass
      (lt_i32 (i32_from_string $size) (i32_from_string $max-size)))
    (- (ce-expand-check $size $candidate))))

;; Candidate construction is split into small schedulers because inlining all
;; DEF bodies into one rule exceeds MORK's variable limit.
(DEF ce-build-fn
  (, (ce-expand-todo $old-size $conjunct)
     (DEF ce-schedule-scan-fn $scan-p $scan-t)
     (DEF ce-schedule-classify-fn $classify-p $classify-t)
     (DEF ce-schedule-choice-fn $choice-p $choice-t)
     (DEF ce-schedule-map-fn $map-p $map-t))
  (O
    (+ (exec (freq f310 schedule-scan) $scan-p $scan-t))
    (+ (exec (freq f350 schedule-classify) $classify-p $classify-t))
    (+ (exec (freq f370 schedule-choice) $choice-p $choice-t))
    (+ (exec (freq f400 schedule-map) $map-p $map-t))))

;; Pair each expandable conjunction with every normalized base, start its
;; shape classification, and scan the conjunction's atoms.
(DEF ce-schedule-scan-fn
  (, (ce-expand-todo $old-size $conjunct)
     ((emit-from-matches-2
        (ce-expand-todo $old-size $conjunct)
        (ce-base $base)
        (ce-expand-pair $old-size $conjunct $base) -> emitted)
      $pair-p $pair-t)
     (DEF ce-pair-details-fn $details-p $details-t)
     (DEF ce-scan-fn $scan-p $scan-t))
  (O
    (+ (exec (freq f320 pair-base) $pair-p $pair-t))
    (+ (exec (freq f330 inspect-pair) $details-p $details-t))
    (+ (exec (freq f340 scan-conjunct) $scan-p $scan-t))))

(DEF ce-pair-details-fn
  (, (ce-expand-todo $old-size $conjunct)
     (ce-expand-pair $old-size $conjunct
       ($predicate $base-left $base-right)))
  (O
    (+ (ce-scan $old-size $conjunct
      ($predicate $base-left $base-right) $conjunct))
    (pure
      (ce-base-shape-left $old-size $conjunct
        ($predicate $base-left $base-right) $is-var)
      $is-var
      (i8_to_string (is_var (' $base-left))))
    (- (ce-expand-pair $old-size $conjunct
      ($predicate $base-left $base-right)))))

(DEF ce-scan-fn
  (, (ce-expand-todo $old-size $conjunct)
     (ce-scan $old-size $conjunct $base $remaining)
     (DEF ce-scan-fn $scan-p $scan-t))
  (O
    (pure
      (ce-conjunct-atom $old-size $conjunct $base $atom)
      $atom
      (car-atom (' $remaining)))
    (pure
      (ce-scan $old-size $conjunct $base $rest)
      $rest
      (cdr-atom (' $remaining)))
    (- (ce-scan $old-size $conjunct $base $remaining))
    (+ (exec (freq f340 scan-conjunct) $scan-p $scan-t))))

;; Indexed variables in either triplet slot become existing choices. Facts are
;; removed only after both slot rules have seen them.
(DEF ce-schedule-classify-fn
  (, (ce-expand-todo $old-size $conjunct)
     ((emit-from-matches-2
        (ce-expand-todo $old-size $conjunct)
        (ce-conjunct-atom $old-size $conjunct $base
          ($predicate (var $index) $right))
        (cleanup-wrapper
          (ce-var-choice $old-size $conjunct
            $base (var $index) existing)) -> emitted)
      $left-p $left-t)
     ((emit-from-matches-2
        (ce-expand-todo $old-size $conjunct)
        (ce-conjunct-atom $old-size $conjunct $base
          ($predicate $left (var $index)))
        (cleanup-wrapper
          (ce-var-choice $old-size $conjunct
            $base (var $index) existing)) -> emitted)
      $right-p $right-t)
     (DEF ce-complete-base-shape-fn $shape-p $shape-t)
     ((drop-matched
        (ce-conjunct-atom $old-size $conjunct $base $atom) -> removed)
      $drop-p $drop-t))
  (O
    (+ (exec (freq f351 left-choice) $left-p $left-t))
    (+ (exec (freq f352 right-choice) $right-p $right-t))
    (+ (exec (freq f353 complete-base-shape) $shape-p $shape-t))
    (+ (exec (freq f354 drop-scanned-atom) $drop-p $drop-t))))

(DEF ce-complete-base-shape-fn
  (, (ce-expand-todo $old-size $conjunct)
     (ce-base-shape-left $old-size $conjunct
       ($predicate $base-left $base-right) $left-is-var))
  (O
    (pure
      (cleanup-wrapper
        (ce-base-shape $old-size $conjunct
          ($predicate $base-left $base-right) $left-is-var $right-is-var))
      $right-is-var
      (i8_to_string (is_var (' $base-right))))
    (- (ce-base-shape-left $old-size $conjunct
      ($predicate $base-left $base-right) $left-is-var))))

;; Contiguous variable indices make max+1 available by proposing every
;; existing successor and deleting proposals that are already existing.
(DEF ce-schedule-choice-fn
  (, (ce-expand-todo $old-size $conjunct)
     (DEF ce-fresh-candidate-fn $fresh-p $fresh-t)
     (DEF ce-drop-used-fresh-fn $drop-p $drop-t)
     ((replace-matched
        (ce-fresh-candidate $old-size $conjunct $base $fresh)
        (cleanup-wrapper
          (ce-var-choice $old-size $conjunct
            $base $fresh fresh)) -> replaced)
      $save-p $save-t)
     (DEF ce-source-relation-fn $relation-p $relation-t))
  (O
    (+ (exec (freq f371 propose-fresh) $fresh-p $fresh-t))
    (+ (exec (freq f372 drop-used-fresh) $drop-p $drop-t))
    (+ (exec (freq f373 save-fresh) $save-p $save-t))
    (+ (exec (freq f374 source-relation) $relation-p $relation-t))))

(DEF ce-fresh-candidate-fn
  (, (ce-expand-todo $old-size $conjunct)
     (cleanup-wrapper
       (ce-var-choice $old-size $conjunct $base (var $index) existing)))
  (O
    (pure
      (ce-fresh-candidate $old-size $conjunct $base (var $next))
      $next
      (i32_to_string (sum_i32 (i32_from_string $index) (i32_one))))))

(DEF ce-drop-used-fresh-fn
  (, (ce-expand-todo $old-size $conjunct)
     (ce-fresh-candidate $old-size $conjunct $base $candidate)
     (cleanup-wrapper
       (ce-var-choice $old-size $conjunct $base $candidate existing)))
  (O (- (ce-fresh-candidate $old-size $conjunct $base $candidate))))

;; Repeated source variables must remain equal after mapping.
(DEF ce-source-relation-fn
  (, (ce-expand-todo $old-size $conjunct)
     (cleanup-wrapper
       (ce-base-shape $old-size $conjunct
         ($predicate (var $left) (var $right)) 1 1)))
  (O
    (pure
      (cleanup-wrapper (ce-source-same $old-size $conjunct
        ($predicate (var $left) (var $right)) $same))
      $same
      (eq_i32 (i32_from_string $left) (i32_from_string $right)))))

;; Generate only connected mappings. This avoids the previous truth table,
;; connectivity facts, pass/drop rules, and disconnected intermediates.
(DEF ce-schedule-map-fn
  (, (ce-expand-todo $old-size $conjunct)
     ((emit-from-matches-3
        (ce-expand-todo $old-size $conjunct)
        (cleanup-wrapper (ce-source-same $old-size $conjunct
          ($predicate $source-left $source-right) true))
        (cleanup-wrapper (ce-var-choice $old-size $conjunct
          ($predicate $source-left $source-right) $out existing))
        (ce-connected-base $old-size $conjunct
          ($predicate $out $out)) -> emitted)
      $same-p $same-t)
     ((emit-from-matches-4
        (ce-expand-todo $old-size $conjunct)
        (cleanup-wrapper (ce-source-same $old-size $conjunct
          ($predicate $source-left $source-right) false))
        (cleanup-wrapper (ce-var-choice $old-size $conjunct
          ($predicate $source-left $source-right) $left-out existing))
        (cleanup-wrapper (ce-var-choice $old-size $conjunct
          ($predicate $source-left $source-right) $right-out $right-kind))
        (ce-connected-base $old-size $conjunct
          ($predicate $left-out $right-out)) -> emitted)
      $left-p $left-t)
     ((emit-from-matches-4
        (ce-expand-todo $old-size $conjunct)
        (cleanup-wrapper (ce-source-same $old-size $conjunct
          ($predicate $source-left $source-right) false))
        (cleanup-wrapper (ce-var-choice $old-size $conjunct
          ($predicate $source-left $source-right) $left-out fresh))
        (cleanup-wrapper (ce-var-choice $old-size $conjunct
          ($predicate $source-left $source-right) $right-out existing))
        (ce-connected-base $old-size $conjunct
          ($predicate $left-out $right-out)) -> emitted)
      $right-p $right-t)
     ((emit-from-matches-3
        (ce-expand-todo $old-size $conjunct)
        (cleanup-wrapper (ce-base-shape $old-size $conjunct
          ($predicate $source $constant) 1 0))
        (cleanup-wrapper (ce-var-choice $old-size $conjunct
          ($predicate $source $constant) $out existing))
        (ce-connected-base $old-size $conjunct
          ($predicate $out $constant)) -> emitted)
      $left-slot-p $left-slot-t)
     ((emit-from-matches-3
        (ce-expand-todo $old-size $conjunct)
        (cleanup-wrapper (ce-base-shape $old-size $conjunct
          ($predicate $constant $source) 0 1))
        (cleanup-wrapper (ce-var-choice $old-size $conjunct
          ($predicate $constant $source) $out existing))
        (ce-connected-base $old-size $conjunct
          ($predicate $constant $out)) -> emitted)
      $right-slot-p $right-slot-t)
     (DEF ce-build-candidate-fn $candidate-p $candidate-t)
     ((drop-matched (cleanup-wrapper $fact) -> removed)
      $clean-p $clean-t)
     ((drop-matched
        (ce-expand-todo $old-size $conjunct) -> removed)
      $finish-p $finish-t))
  (O
    (+ (exec (freq f410 map-same-source) $same-p $same-t))
    (+ (exec (freq f411 map-distinct-left) $left-p $left-t))
    (+ (exec (freq f412 map-distinct-right) $right-p $right-t))
    (+ (exec (freq f413 map-left-slot) $left-slot-p $left-slot-t))
    (+ (exec (freq f414 map-right-slot) $right-slot-p $right-slot-t))
    (+ (exec (freq f420 build-candidate) $candidate-p $candidate-t))
    (+ (exec (freq f430 cleanup-build) $clean-p $clean-t))
    (+ (exec (freq f431 finish-build) $finish-p $finish-t))))

;; Build the raw union. The shared canonicalization callable keeps the later
;; grounded transformations separate because quoted list results cannot safely
;; be piped through nested MM2 calls.
(DEF ce-build-candidate-fn
  (, (ce-expand-todo $old-size $conjunct)
     (ce-connected-base $old-size $conjunct $base))
  (O
    (pure
      (ce-raw-candidate $old-size $raw)
      $raw
      (union-atom (' (($base) $conjunct))))
    (- (ce-connected-base $old-size $conjunct $base))))

;; Durable build state stays inside generic cleanup wrappers. The shared
;; drop-matched callable removes those wrappers after mapping has completed.

;; Reject duplicate/non-growing or oversized candidates, then start the next
;; support cycle for every candidate that passed.
(DEF ce-schedule-candidate-fn
  (, (ce-raw-candidate $old-size $raw)
     ((canonicalize-indexed-conjunction
        (ce-raw-candidate $old-size $raw)
        $old-size $raw
        (freq f502 candidate-to-vars)
        (freq f503 alpha-normalize) -> ce-candidate)
      $canonical-p $canonical-t)
     ((conjunction-size
        (ce-candidate $old-size $candidate)
        $old-size $candidate -> ce-candidate-size)
      $size-p $size-t)
     (DEF ce-schedule-abstract-check-fn $abstract-p $abstract-t)
     (DEF ce-candidate-pass-fn $pass-p $pass-t)
     (DEF ce-queue-candidate-fn $queue-p $queue-t)
     ((drop-matched (ce-candidate-pass $candidate $size false) -> removed)
      $drop-p $drop-t))
  (O
    (+ (exec (freq f501 canonicalize-candidate) $canonical-p $canonical-t))
    (+ (exec (freq f510 candidate-size) $size-p $size-t))
    (+ (exec (freq f511 schedule-abstract-check) $abstract-p $abstract-t))
    (+ (exec (freq f520 check-candidate) $pass-p $pass-t))
    (+ (exec (freq f530 queue-candidate) $queue-p $queue-t))
    (+ (exec (freq f531 drop-candidate) $drop-p $drop-t))))

;; A variable-only clause is redundant when its left variable is covered by
;; another clause with the same predicate and left variable, and its right
;; variable is covered by a third clause with the same predicate and right
;; variable. The other slots may be variables or constants: fixing either
;; shared variable makes the candidate clause at least as abstract as its
;; witness. This is the flat-triplet case of the old miner's per-variable
;; abstract-clause check. Each of the six rules covers one ordering of the
;; three clauses in the canonical list.
;;
;; Reject the entire candidate before support counting. Removing the clause
;; and continuing would publish a smaller pattern at the requested size.
(DEF ce-drop-abstract-0-lr-fn
  (, (ce-candidate-size $old-size
       (($predicate (var $x) (var $y))
        ($predicate (var $x) $left-other)
        ($predicate $right-other (var $y))) 3))
  (O (pure
       (ce-abstract-check $old-size
         (($predicate (var $x) (var $y))
          ($predicate (var $x) $left-other)
          ($predicate $right-other (var $y))) $distinct)
       $distinct
       (ne_i32 (i32_from_string $x) (i32_from_string $y)))))

(DEF ce-drop-abstract-0-rl-fn
  (, (ce-candidate-size $old-size
       (($predicate (var $x) (var $y))
        ($predicate $right-other (var $y))
        ($predicate (var $x) $left-other)) 3))
  (O (pure
       (ce-abstract-check $old-size
         (($predicate (var $x) (var $y))
          ($predicate $right-other (var $y))
          ($predicate (var $x) $left-other)) $distinct)
       $distinct
       (ne_i32 (i32_from_string $x) (i32_from_string $y)))))

(DEF ce-drop-abstract-1-lr-fn
  (, (ce-candidate-size $old-size
       (($predicate (var $x) $left-other)
        ($predicate (var $x) (var $y))
        ($predicate $right-other (var $y))) 3))
  (O (pure
       (ce-abstract-check $old-size
         (($predicate (var $x) $left-other)
          ($predicate (var $x) (var $y))
          ($predicate $right-other (var $y))) $distinct)
       $distinct
       (ne_i32 (i32_from_string $x) (i32_from_string $y)))))

(DEF ce-drop-abstract-1-rl-fn
  (, (ce-candidate-size $old-size
       (($predicate $right-other (var $y))
        ($predicate (var $x) (var $y))
        ($predicate (var $x) $left-other)) 3))
  (O (pure
       (ce-abstract-check $old-size
         (($predicate $right-other (var $y))
          ($predicate (var $x) (var $y))
          ($predicate (var $x) $left-other)) $distinct)
       $distinct
       (ne_i32 (i32_from_string $x) (i32_from_string $y)))))

(DEF ce-drop-abstract-2-lr-fn
  (, (ce-candidate-size $old-size
       (($predicate (var $x) $left-other)
        ($predicate $right-other (var $y))
        ($predicate (var $x) (var $y))) 3))
  (O (pure
       (ce-abstract-check $old-size
         (($predicate (var $x) $left-other)
          ($predicate $right-other (var $y))
          ($predicate (var $x) (var $y))) $distinct)
       $distinct
       (ne_i32 (i32_from_string $x) (i32_from_string $y)))))

(DEF ce-drop-abstract-2-rl-fn
  (, (ce-candidate-size $old-size
       (($predicate $right-other (var $y))
        ($predicate (var $x) $left-other)
        ($predicate (var $x) (var $y))) 3))
  (O (pure
       (ce-abstract-check $old-size
         (($predicate $right-other (var $y))
          ($predicate (var $x) $left-other)
          ($predicate (var $x) (var $y))) $distinct)
       $distinct
       (ne_i32 (i32_from_string $x) (i32_from_string $y)))))

(DEF ce-drop-abstract-checked-fn
  (, (ce-abstract-check $old-size $candidate true)
     (ce-candidate-size $old-size $candidate 3))
  (O (- (ce-candidate-size $old-size $candidate 3))))

(DEF ce-schedule-abstract-check-fn
  (, (ce-candidate-size $old-size $candidate $size)
     (DEF ce-drop-abstract-0-lr-fn $a-p $a-t)
     (DEF ce-drop-abstract-0-rl-fn $b-p $b-t)
     (DEF ce-drop-abstract-1-lr-fn $c-p $c-t)
     (DEF ce-drop-abstract-1-rl-fn $d-p $d-t)
     (DEF ce-drop-abstract-2-lr-fn $e-p $e-t)
     (DEF ce-drop-abstract-2-rl-fn $f-p $f-t)
     (DEF ce-drop-abstract-checked-fn $drop-p $drop-t)
     ((drop-matched (ce-abstract-check $old-size $candidate $distinct)
       -> removed) $clean-p $clean-t))
  (O
    (+ (exec (freq f515 drop-abstract-0-lr) $a-p $a-t))
    (+ (exec (freq f515 drop-abstract-0-rl) $b-p $b-t))
    (+ (exec (freq f515 drop-abstract-1-lr) $c-p $c-t))
    (+ (exec (freq f515 drop-abstract-1-rl) $d-p $d-t))
    (+ (exec (freq f515 drop-abstract-2-lr) $e-p $e-t))
    (+ (exec (freq f515 drop-abstract-2-rl) $f-p $f-t))
    (+ (exec (freq f516 reject-abstract-candidate) $drop-p $drop-t))
    (+ (exec (freq f517 cleanup-abstract-check) $clean-p $clean-t))))

(DEF ce-candidate-pass-fn
  (, (ce-candidate-size $old-size $candidate $size)
     (INPUT MAX-SIZE $max-size))
  (O
    (pure
      (ce-candidate-pass $candidate $size $pass)
      $pass
      (and_bool
        (le_i32 (i32_from_string $size) (i32_from_string $max-size))
        (gt_i32 (i32_from_string $size) (i32_from_string $old-size))))
    (- (ce-candidate-size $old-size $candidate $size))))

(DEF ce-queue-candidate-fn
  (, (ce-candidate-pass $candidate $size true)
     (DEF ce-support-fn $support-p $support-t))
  (O
    (+ (ce-pending $size $candidate))
    (+ (exec (freq f100 support-cycle) $support-p $support-t))
    (- (ce-candidate-pass $candidate $size true))))

;; Normalize all seed patterns before starting the first support cycle.
(exec (freq f010 normalize-seeds)
  (, (pattern 0 $pattern))
  (O
    (pure
      (ce-base $base)
      $base
      (vars_to_indices (' $pattern)))
    (pure
      (ce-pending 1 ($base))
      $base
      (vars_to_indices (' $pattern)))))

(exec (freq f020 start)
  (, (DEF ce-support-fn $support-p $support-t))
  (O (+ (exec (freq f100 support-cycle) $support-p $support-t))))

;; Bases are derived input, not output. Priority 900 runs only after all
;; recursively queued mining cycles have finished.
(exec (freq f900 cleanup-bases)
  (, (DEF ce-cleanup-bases-fn $cleanup-p $cleanup-t))
  (O (+ (exec (freq f900 cleanup-bases) $cleanup-p $cleanup-t))))
