; =============================================================================
; Common Variable Renamer
;
; Input Format:
;   (RENAME-COMMON <id> <pattern1> <pattern2>)

;   - <id>: Unique identifier (e.g. p1, t1)
;   - <pattern1>: First pattern ($vars or (var N), e.g. (Inheritance $a $b))
;   - <pattern2>: Second pattern ($vars or (var N), e.g. (Inheritance $b $c))

;   Example:
;     (RENAME-COMMON p1 (Inheritance $a $b) (Inheritance $b $c))
;
; Output Format:
;   (RENAMED-COMMON <id> <indexed-p1> <renamed-p2>)

;   - <id>: The matching identifier from the input
;   - <indexed-p1>: First pattern in indexed (var N) format
;   - <renamed-p2>: Second pattern in (var N) format with common vars renamed

;   Example:
;     (RENAMED-COMMON p1 (Inheritance (var 0) (var 1)) (Inheritance (var 3) (var 2)))
; =============================================================================

(exec (f000)
    (, (DEF run-rename $run-rename-p $rr-t))
    (O  
        (+ (exec (f005) $run-rename-p $rr-t))
    )
)


(DEF run-rename
    (, (RENAME-COMMON $id $ptrn1 $ptrn2)
        (DEF prepare-ptrns $prepare-ptrns-p $pp-t)
    )
    (O
        ; change both patterns to indices  
        (pure (indexed-ptrns $id $idx-pair) $idx-pair
            (vars_to_indices (' ($ptrn1 $ptrn2)))
        )

        (+ (exec (f010) $prepare-ptrns-p $pp-t))
    )
)

(DEF prepare-ptrns
    (, (indexed-ptrns $id ($ptrn1 $ptrn2))
        (DEF init-walk $init-walk-p $iw-t)
    )
    (O  
        ; extract vars from ptrn1
        (pure (p1-vars $id $out) $out (indexed_vars_in_expr (' $ptrn1)))

        ; extract vars from ptrn2
        (pure (p2-vars $id $out) $out (indexed_vars_in_expr (' $ptrn2)))

        ; extract vars from both ptrns
        (pure (both-vars $id $out) $out (indexed_vars_in_expr (' ($ptrn1 $ptrn2))))


        (+ (exec (f015) $init-walk-p $iw-t))
    )
)


(DEF init-walk
    (, (p1-vars $id $p1-v)
        (p2-vars $id $p2-v)
        (both-vars $id $both-v)
        (indexed-ptrns $id ($p1 $p2))
        (DEF no-common $no-common-p $nc-t)
        (DEF has-common $has-common-p $hc-t)
    )
    (O  
        ; find common vars in ptrn 2
        (pure (common-vars $id $p1 $p2 $both-v $common) $common (intersection-atom (' ($p1-v $p2-v))))

        ; count tot vars length
        (pure (tot-vars-len $id $tot) $tot (length (' $both-v)))

        (- (indexed-ptrns $id ($p1 $p2)))
        (- (p1-vars $id $p1-v))
        (- (p2-vars $id $p2-v))
        (- (both-vars $id $both-v))

        (+ (exec (f020) $no-common-p $nc-t))
        (+ (exec (f022) $has-common-p $hc-t))
    )
)

; no common vars - return
(DEF no-common
    (, (common-vars $id $p1 $p2 $both-v ())
        (tot-vars-len $id $tot)
    )
    (O
        (- (common-vars $id $p1 $p2 $both-v ()))
        (- (tot-vars-len $id $tot))

        (+ (RENAMED-COMMON $id $p1 $p2))
    )
)


(DEF has-common
    (, (common-vars $id $p1 $p2 $both-v $common)
        (tot-vars-len $id $tot)
        (DEF end-ptrn $end-ptrn-p $ep-t)
        (DEF take-first $take-first-p $tf-t)
    )
    (O
        (+ (WALK $id $p2 () ()))
        (+ (state $id $p1 $common $common $both-v $tot))

        (- (common-vars $id $p1 $p2 $both-v $common))
        (- (tot-vars-len $id $tot))

        (+ (exec (f024) $end-ptrn-p $ep-t))
        (+ (exec (f028) $take-first-p $tf-t))
    )
)


; ptrn end
(DEF end-ptrn
    (, (WALK $id () $coll $stack)
        (DEF end-stack $end-stack-p $es-t)
        (DEF pop-stack $pop-stack-p $ps-t)
    )
    (O
        (+ (exec (f025) $end-stack-p $es-t))
        (+ (exec (f026) $pop-stack-p $ps-t))
    )
)

; both stack and ptrn end.
(DEF end-stack
    (, (WALK $id () $coll ())
        (state $id $p1 $common $rem $both-v $tot)
        (DEF cleanup-var-maps $cleanup-var-maps-t $cvm-t)
    )
    (O
        (pure (RENAMED-COMMON $id $p1 $out) $out
            (reverse (' $coll))
        )

        (- (WALK $id () $coll ()))
        (- (state $id $p1 $common $rem $both-v $tot))

        (+ (exec (f090) $cleanup-var-maps-t $cvm-t))
    )
)

(DEF pop-stack
    (, (WALK $id () $coll ($prev-state $prev-stack))
    )
    (O  
        ; extract previous tail from stack
        (pure (prev-tail $id $out) $out (car-atom (' $prev-state)))
        
        ; extract previous tail from stack
        (pure (prev-coll $id $out) $out (car-atom (cdr-atom (' $prev-state))))

        ; reverse the current collector to be added to previous collector
        (pure (cur-coll-rev $id $out) $out (reverse (' $coll)))

        (+ (exec (f027) 
            (, (cur-coll-rev $id $cur-coll)
                (prev-tail $id $prev-tail)
                (prev-coll $id $prev-coll)
                (DEF end-ptrn $end-ptrn-p $ep-t)
                (DEF take-first $take-first-p $tf-t)
            )
            (O  
                ; add current collector reversed to previous collector
                (pure (WALK $id $prev-tail $new-parent-coll $prev-stack) $new-parent-coll
                    (cons (' ($cur-coll $prev-coll)))
                )

                (- (prev-tail $id $prev-tail))
                (- (prev-coll $id $prev-coll))
                (- (cur-coll-rev $id $cur-coll))

                (+ (exec (f024) $end-ptrn-p $ep-t))
                (+ (exec (f028) $take-first-p $tf-t))
            )
        ))

        (- (WALK $id () $coll ($prev-state $prev-stack)))
    )
)


(DEF take-first
    (, (WALK $id $ptrn $coll $stack)
        (DEF check-common $check-common-p $cc-t)
        (DEF handle-nested $handle-nested-p $hn-t)
    )
    (O
        (pure (p-head $id $ph) $ph (car-atom (' $ptrn)))
        (pure (p-tail $id $pt) $pt (cdr-atom (' $ptrn)))
        (pure (is-p-nested $id $is-it) $is-it (i8_to_string (is_exp (car-atom (' $ptrn)))))

        (+ (p-state $id $coll $stack))
        (- (WALK $id $ptrn $coll $stack))

        (+ (exec (f030) $check-common-p $cc-t))
        (+ (exec (f031) $handle-nested-p $hn-t))
    )
)


(DEF handle-nested
    (, (p-head $id $ph)
        (p-tail $id $pt)
        (is-p-nested $id 1)
        (p-state $id $coll $stack)
        (DEF end-ptrn $end-ptrn-p $ep-t)
        (DEF take-first $take-first-p $tf-t)
    )
    (O
        (+ (WALK $id $ph () (($pt $coll) $stack)))

        (- (p-head $id $ph))
        (- (p-tail $id $pt))
        (- (is-p-nested $id 1))
        (- (p-state $id $coll $stack))

        (+ (exec (f024) $end-ptrn-p $ep-t))
        (+ (exec (f028) $take-first-p $tf-t))
    )
)


(DEF check-common
    (, (p-head $id $ph)
        (p-tail $id $pt)
        (is-p-nested $id 0)
        (state $id $p1 $common $rem $both-v $tot)
        (DEF subs-no-common $subs-no-common-p $snc-t)
        (DEF subs-duplicate-var $subs-duplicate-var-p $sdv-t)
        (DEF sub-new-common-var $sub-new-common-var-p $sncv-t)
    )
    (O  
        ; find if the ptrn2 head is in common vars
        (pure (in-common $id $is-in) $is-in
            (size-atom (intersection-atom (' (($ph) $common))))
        )

        ; checks if ptrn2 head in remaining var list
        (pure (in-rem $id $is-in) $is-in
           (size-atom (intersection-atom (' (($ph) $rem))))
        )

        (+ (exec (f032) $subs-no-common-p $snc-t))
        (+ (exec (f033) $subs-duplicate-var-p $sdv-t))
        (+ (exec (f034) $sub-new-common-var-p $sncv-t))
    )
)


(DEF sub-new-common-var
    (,
        (p-head $id $ph)
        (is-p-nested $id 0)
        (in-common $id 1)
        (in-rem $id 1)
        (state $id $p1 $common $rem $both-v $tot)
        (DEF create-fresh-var $create-fresh-var-p $cfv-t)
    )
    (O
        ; remove the current common variable from the remaining list 
        (pure (state $id $p1 $common $new-rem $both-v $tot) $new-rem
            (subtraction-atom (' ($rem ($ph))))
        )

        (+ (check-idx $id $tot $both-v))

        (- (is-p-nested $id 0))
        (- (in-common $id 1))
        (- (in-rem $id 1))
        (- (state $id $p1 $common $rem $both-v $tot))

        (+ (exec (f039) $create-fresh-var-p $cfv-t))
    )
)


(DEF subs-duplicate-var
    (, 
        (p-head $id $ph)
        (p-tail $id $pt)
        (is-p-nested $id 0)
        (in-common $id 1)
        (in-rem $id 0)
        (p-state $id $coll $stack)
        (var-map $id $ph $var)
        (DEF end-ptrn $end-ptrn-p $ep-t)
        (DEF take-first $take-first-p $tf-t)
    )
    (O  
        ; add duplicated var with defined var-map var to the collector
        (pure (WALK $id $pt $new-coll $stack) $new-coll
            (cons (' ($var $coll)))
        )
        

        (- (p-head $id $ph))
        (- (p-tail $id $pt))
        (- (is-p-nested $id 0))
        (- (in-common $id 1))
        (- (in-rem $id 0))
        (- (p-state $id $coll $stack))

        (+ (exec (f024) $end-ptrn-p $ep-t))
        (+ (exec (f028) $take-first-p $tf-t))
    )
)


(DEF subs-no-common
    (, (p-head $id $ph)
        (p-tail $id $pt)
        (is-p-nested $id 0)
        (in-common $id 0)
        (in-rem $id 0)
        (p-state $id $coll $stack)
        (DEF end-ptrn $end-ptrn-p $ep-t)
        (DEF take-first $take-first-p $tf-t)
    )
    (O  
        ; no common, add to the collector
        (pure (WALK $id $pt $new-coll $stack) $new-coll
            (cons (' ($ph $coll)))
        )

        (- (p-head $id $ph))
        (- (p-tail $id $pt))
        (- (is-p-nested $id 0))
        (- (in-common $id 0))
        (- (in-rem $id 0))
        (- (p-state $id $coll $stack))

        (+ (exec (f024) $end-ptrn-p $ep-t))
        (+ (exec (f028) $take-first-p $tf-t))
    )
)



(DEF create-fresh-var
    (, (check-idx $id $idx $both-v)
        (DEF fresh-var $fresh-var-p $fv-t)
        (DEF not-fresh-var $not-fresh-var-p $nfv-t)
    )
    (O  
        ; check if current idx is not used in common vars
        (pure (check-cur $id $is-fresh) $is-fresh
            (size-atom (intersection-atom (' (((var $idx)) $both-v))))
        )
        
        ; increment idx var by one
        (pure (idx-next $id $out) $out
            (i32_to_string (sum_i32 (i32_from_string $idx) (i32_one)))
        )

        (+ (exec (f040) $fresh-var-p $fv-t))
        (+ (exec (f041) $not-fresh-var-p $nfv-t))
    )
)

(DEF fresh-var
    (,  
        (p-head $id $ph)
        (p-tail $id $pt)
        (check-cur $id 0)
        (idx-next $id $next-idx)
        (check-idx $id $idx $both-v)
        (p-state $id $coll $stack)
        (state $id $p1 $common $rem $both-v $tot)
        (DEF end-ptrn $end-ptrn-p $ep-t)
        (DEF take-first $take-first-p $tf-t)
    )
    (O  
        ; subs fresh idx
        (pure (WALK $id $pt $new-coll $stack) $new-coll
            (cons (' ((var $idx) $coll)))
        )

        (+ (state $id $p1 $common $rem $both-v $next-idx))

        (+ (var-map $id $ph (var $idx)))


       (- (check-cur $id 0))
       (- (idx-next $id $next-idx))
       (- (check-idx $id $idx $both-v))

       (- (p-head $id $ph))
       (- (p-tail $id $pt))
       (- (p-state $id $coll $stack))
       (- (state $id $p1 $common $rem $both-v $tot))

        (+ (exec (f024) $end-ptrn-p $ep-t))
        (+ (exec (f028) $take-first-p $tf-t))
    )
)

(DEF not-fresh-var
    (,      
        (check-cur $id 1)
        (idx-next $id $next-idx)
        (check-idx $id $idx $both-v)
        (DEF create-fresh-var $create-fresh-var-p $cfv-t)
    )
    (O  
        (+ (check-idx $id $next-idx $both-v))

        (- (check-cur $id 1))
        (- (check-idx $id $idx $both-v))
        (- (idx-next $id $next-idx))

        (+ (exec (f039) $create-fresh-var-p $cfv-t))
    )
)

; cleanup variables map
(DEF cleanup-var-maps
    (, (var-map $id $v1 $v2))
    (O
        (- (var-map $id $v1 $v2))
    )
)

; cleanup all DEFs
(exec (f100)
    (, (DEF run-rename $run-rename-p $rr-t)
        (DEF prepare-ptrns $prepare-ptrns-p $pp-t)
        (DEF init-walk $init-walk-p $iw-t)
        (DEF no-common $no-common-p $nc-t)
        (DEF has-common $has-common-p $hc-t)
        (DEF end-ptrn $end-ptrn-p $ep-t)
        (DEF end-stack $end-stack-p $es-t)
        (DEF pop-stack $pop-stack-p $ps-t)
        (DEF take-first $take-first-p $tf-t)
        (DEF handle-nested $handle-nested-p $hn-t)
        (DEF check-common $check-common-p $cc-t)
        (DEF sub-new-common-var $sub-new-common-var-p $sncv-t)
        (DEF subs-duplicate-var $subs-duplicate-var-p $sdv-t)
        (DEF subs-no-common $subs-no-common-p $snc-t)
        (DEF create-fresh-var $create-fresh-var-p $cfv-t)
        (DEF fresh-var $fresh-var-p $fv-t)
        (DEF not-fresh-var $not-fresh-var-p $nfv-t)
        (DEF cleanup-var-maps $cleanup-var-maps-t $cvm-t)
    )
    (O
        (- (DEF run-rename $run-rename-p $rr-t))
        (- (DEF prepare-ptrns $prepare-ptrns-p $pp-t))
        (- (DEF no-common $no-common-p $nc-t))
        (- (DEF has-common $has-common-p $hc-t))
        (- (DEF init-walk $init-walk-p $iw-t))
        (- (DEF end-ptrn $end-ptrn-p $ep-t))
        (- (DEF end-stack $end-stack-p $es-t))
        (- (DEF pop-stack $pop-stack-p $ps-t))
        (- (DEF take-first $take-first-p $tf-t))
        (- (DEF handle-nested $handle-nested-p $hn-t))
        (- (DEF check-common $check-common-p $cc-t))
        (- (DEF sub-new-common-var $sub-new-common-var-p $sncv-t))
        (- (DEF subs-duplicate-var $subs-duplicate-var-p $sdv-t))
        (- (DEF subs-no-common $subs-no-common-p $snc-t))
        (- (DEF create-fresh-var $create-fresh-var-p $cfv-t))
        (- (DEF fresh-var $fresh-var-p $fv-t))
        (- (DEF not-fresh-var $not-fresh-var-p $nfv-t))
        (- (DEF cleanup-var-maps $cleanup-var-maps-t $cvm-t))
    )
)