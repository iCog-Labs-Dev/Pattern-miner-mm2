; N-ary and arbitrary-depth nested valuation extractor.
;
; Inputs:
;   (valuation $id $pattern)
;   (FACT $expr)
;
; Outputs:
;   (valuation-pattern $id $pattern)
;   (valuation-binding $id $path $var $value)
;   (valuation-binding $id $path $var $var)
;   (valuation-satisfying-set $id $pattern)  ; when a 0-var constant matches a FACT



(DEF val-prepare
    (, (valuation $id $ptrn)
        (DEF precheck-ptrn $precheck-ptrn-p $pp-t)
    )
    (O
        (pure (val-indexed $id $idx-var) $idx-var
            (vars_to_indices (' $ptrn))
        )

        (+ (valuation-pattern $id $ptrn))
        (- (valuation $id $ptrn))

        (+ (exec (f010) $precheck-ptrn-p $pp-t))
    )
)


(DEF precheck-ptrn
    (, (val-indexed $id $idx-ptrn)
        (DEF validate-ptrn $validate-ptrn-p $validate-p-t)
    )
    (O  
        ; check full ptrn is variable
        (pure (val-root-var $id $is-v) $is-v (i8_to_string (is_var (' $idx-ptrn))))

        ; check full ptrn is expression
        (pure (val-root-exp $id $is-e) $is-e (i8_to_string (is_exp (' $idx-ptrn))))

        (+ (exec (f015) $validate-ptrn-p $validate-p-t))
    )
)

; constant ptrn
(DEF validate-ptrn
    (, (val-root-exp $id 0)
        (val-root-var $id 0)
    )
    (O
      (- (val-root-exp $id 0))
      (- (val-root-var $id 0))
    )
)


; bare var ptrn
(DEF validate-ptrn
    (, (val-root-exp $id 0)
        (val-root-var $id 1)
        (val-indexed $id $var)
    )
    (O
      (+ (val-root-pos $id root $var))
      (- (val-root-exp $id 0))  
      (- (val-root-var $id 1))
      (- (val-indexed $id $var))
    )
)

; expression
(DEF validate-ptrn
    (, (val-root-exp $id 1)
        (val-root-var $id 0)
        (val-indexed $id $ptrn)
        (DEF val-walk-end $val-walk-end-p $vwe-t)
        (DEF val-walk-take-first $val-walk-take-first-p $vwtf-t)
    )
    (O
        (+ (val-walk $id root $ptrn 0))

        (- (val-root-exp $id 1))
        (- (val-root-var $id 0)) 

        (+ (exec (f018) $val-walk-end-p $vwe-t))
        (+ (exec (f020) $val-walk-take-first-p $vwtf-t)) 
    )
)

(DEF val-walk-end
    (, (val-walk $id $path () $pos))
    (O
        (- (val-walk $id $path () $pos))
    )
)

(DEF val-walk-take-first
    (, (val-walk $id $path $ptrn $pos)
        (DEF val-check-var $val-check-var-p $vcv-t)
    )
    (O
        (pure (val-head $id $path $pos $h) $h (car-atom (' $ptrn)))
        (pure (val-tail $id $path $pos $t) $t (cdr-atom (' $ptrn)))

        ; calculate the next position to use next time created walk
        (pure (val-next-pos $id $path $pos $n-pos) $n-pos
            (i32_to_string (sum_i32 (i32_from_string $pos) (i32_one)))
        )

        (- (val-walk $id $path $ptrn $pos))

        (+ (exec (f025) $val-check-var-p $vcv-t))
    )
)

(DEF val-check-var
    (, (val-head $id $path $pos $vh)
        (val-tail $id $path $pos $vt)
        (val-next-pos $id $path $pos $n-pos)
        (DEF val-walk-end $val-walk-end-p $vwe-t)
        (DEF val-walk-take-first $val-walk-take-first-p $vwtf-t)
        (DEF val-arg-const $val-arg-const-p $vac-t)
        (DEF val-arg-var $val-arg-var-p $vav-t)
        (DEF val-arg-exp $val-arg-exp-p $vae-t)
    )   
    (O  
        ; check head is variable
        (pure (val-arg-var $id $path $pos $vh $is-var) $is-var
            (i8_to_string (is_var (' $vh)))
        )

        ; check head is expression
        (pure (val-arg-exp $id $path $pos $vh $is-e) $is-e
            (i8_to_string (is_exp (' $vh)))
        )

        (+ (val-walk $id $path $vt $n-pos))

        (- (val-head $id $path $pos $vh))
        (- (val-tail $id $path $pos $vt))
        (- (val-next-pos $id $path $pos $n-pos))

        (+ (exec (f018) $val-walk-end-p $vwe-t))
        (+ (exec (f020) $val-walk-take-first-p $vwtf-t))
        (+ (exec (f028) $val-arg-const-p $vac-t))
        (+ (exec (f028) $val-arg-var-p $vav-t))
        (+ (exec (f028) $val-arg-exp-p $vae-t))
    )
)

; constant head
(DEF val-arg-const
    (, (val-arg-var $id $path $pos $vh 0)
        (val-arg-exp $id $path $pos $vh 0)
    )
    (O
        (- (val-arg-var $id $path $pos $vh 0))
        (- (val-arg-exp $id $path $pos $vh 0))
    )
)

; variable head
(DEF val-arg-var
    (, (val-arg-var $id $path $pos $vh 1)
        (val-arg-exp $id $path $pos $vh 0)
    )
    (O
        (pure (val-with-pos $id ($path $arg-pos) $vh) $arg-pos
            (collapse_symbol (' (arg/ $pos)))
        )

        (- (val-arg-var $id $path $pos $vh 1))
        (- (val-arg-exp $id $path $pos $vh 0))
    )
)

; variable expression
(DEF val-arg-exp
    (, (val-arg-var $id $path $pos $vh 0)
        (val-arg-exp $id $path $pos $vh 1)
        (DEF val-walk-end $val-walk-end-p $vwe-t)
        (DEF val-walk-take-first $val-walk-take-first-p $vwtf-t)
    )
    (O
        (pure (val-walk $id ($path $arg-pos) $vh 0) $arg-pos
            (collapse_symbol (' (arg/ $pos)))
        )

        (- (val-arg-var $id $path $pos $vh 0))
        (- (val-arg-exp $id $path $pos $vh 1))

        (+ (exec (f018) $val-walk-end-p $vwe-t))
        (+ (exec (f020) $val-walk-take-first-p $vwtf-t))
    )
)

(DEF val-to-var
    (, (val-with-pos $id $path $var)
        (val-indexed $id $idx-ptrn)
    )
    (O
        (pure (val-with-idx $id $path $var $pair) $pair
            (indices_to_vars (' ($idx-ptrn $var)))
        )

        (- (val-with-pos $id $path $var))
        (- (val-indexed $id $idx-ptrn))
    )
)

(DEF val-bind
    (, (val-with-idx $id $path $var ($full-v $target-v)))
    (O
        (+ (exec (f034)
            (, (FACT $full-v))
            (O 
               (+ (valuation-binding $id $path $var $target-v))
               (+ (valuation-binding $id $path $var $var)) 
            )
        ))

        (- (val-with-idx $id $path $var ($full-v $target-v)))
    )
)


(DEF val-bind-root
    (, (val-root-pos $id $path $var)
        (valuation-pattern $id $ptrn)
        (FACT $ptrn)
    )
    (O
        (+ (valuation-binding $id $path $var $ptrn))
        (+ (valuation-binding $id $path $var $var))
    )
)

(DEF val-const-match
    (, (val-indexed $id $ptrn)
        (FACT $ptrn)
    )
    (O
        (+ (valuation-satisfying-set $id $ptrn))
    )
)

(DEF val-cleanup-idx
    (, (val-indexed $id $idx-ptrn))
    (O
        (- (val-indexed $id $idx-ptrn))
    )
)

(DEF val-cleanup-root
    (, (val-root-pos $id $path $var))
    (O
        (- (val-root-pos $id $path $var))
    )
)

(DEF valuation-fn
    (, (valuation $id $ptrn)
       (DEF val-prepare $val-prepare-p $vp-t)
       (DEF val-to-var $val-to-var-p $vtv-t)
       (DEF val-const-match $val-const-match-p $vcm-t)
       (DEF val-cleanup-idx $val-cleanup-idx-p $vci-t)
       (DEF val-bind $val-bind-p $vb-t)
       (DEF val-bind-root $val-bind-root-p $vbr-t)
       (DEF val-cleanup-root $val-cleanup-root-p $vcr-t)
    )
    (O
        (+ (exec (f005) $val-prepare-p $vp-t))
        (+ (exec (f030) $val-to-var-p $vtv-t))
        (+ (exec (f031) $val-const-match-p $vcm-t))
        (+ (exec (f032) $val-cleanup-idx-p $vci-t))
        (+ (exec (f033) $val-bind-p $vb-t))
        (+ (exec (f033) $val-bind-root-p $vbr-t))
        (+ (exec (f035) $val-cleanup-root-p $vcr-t))
    )
)

; Comment out to call 

; (exec (f001)
;     (, (DEF valuation-fn $valuation-fn-p $vf-t))
;     (O 
;        (+ (exec (f002) $valuation-fn-p $vf-t)) 
;     )
; )



; clean all DEFs

; (exec (f100)
;     (, (DEF val-prepare $val-prepare-p $vp-t)
;         (DEF precheck-ptrn $precheck-ptrn-p $pp-t)
;         (DEF validate-ptrn $validate-ptrn-p $validate-p-t)
;         (DEF val-walk-end $val-walk-end-p $vwe-t)
;         (DEF val-walk-take-first $val-walk-take-first-p $vwtf-t)
;         (DEF val-check-var $val-check-var-p $vcv-t)
;         (DEF val-arg-const $val-arg-const-p $vac-t)
;         (DEF val-arg-var $val-arg-var-p $vav-t)
;         (DEF val-arg-exp $val-arg-exp-p $vae-t)
;         (DEF val-to-var $val-to-var-p $vtv-t)
;         (DEF val-const-match $val-const-match-p $vcm-t)
;         (DEF val-cleanup-idx $val-cleanup-idx-p $vci-t)
;         (DEF val-bind $val-bind-p $vb-t)
;         (DEF val-bind-root $val-bind-root-p $vbr-t)
;         (DEF val-cleanup-root $val-cleanup-root-p $vcr-t)
;         (DEF valuation-fn $valuation-fn-p $vf-t)
;     )
;     (O
;         (- (DEF val-prepare $val-prepare-p $vp-t))
;         (- (DEF precheck-ptrn $precheck-ptrn-p $pp-t))
;         (- (DEF validate-ptrn $validate-ptrn-p $validate-p-t))
;         (- (DEF val-walk-end $val-walk-end-p $vwe-t))
;         (- (DEF val-walk-take-first $val-walk-take-first-p $vwtf-t))
;         (- (DEF val-check-var $val-check-var-p $vcv-t))
;         (- (DEF val-arg-const $val-arg-const-p $vac-t))
;         (- (DEF val-arg-var $val-arg-var-p $vav-t))
;         (- (DEF val-arg-exp $val-arg-exp-p $vae-t))
;         (- (DEF val-to-var $val-to-var-p $vtv-t))
;         (- (DEF val-const-match $val-const-match-p $vcm-t))
;         (- (DEF val-cleanup-idx $val-cleanup-idx-p $vci-t))
;         (- (DEF val-bind $val-bind-p $vb-t))
;         (- (DEF val-bind-root $val-bind-root-p $vbr-t))
;         (- (DEF val-cleanup-root $val-cleanup-root-p $vcr-t))
;         (- (DEF valuation-fn $valuation-fn-p $vf-t))
;     )
; )