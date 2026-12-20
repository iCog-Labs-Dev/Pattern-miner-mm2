;; TEST-AUX data/ugly-sodaDrinker.metta
;; TEST-AUX src/common-utils/utils.metta
;; TEST-AUX src/freq/components/conjunction-expansion-triplet.metta

(INPUT DB db)
(INPUT MIN-SUPPORT 2)
(INPUT MAX-SIZE 3)
(INPUT SUPPORT-MODE cached)
(INPUT CONJUNCTION-SUPPORT threshold)

(pattern 0 (Inheritance $x $y))
(pattern 0 (Inheritance $x human))
(pattern 0 (Inheritance $x ugly))
(pattern 0 (Inheritance $x sodaDrinker))

;; Not part of the default test run until MM2-Helper has `count-min`
;; (iCog-Labs-Dev/MM2-Helper#10). Run it with:
;;   scripts/run-tests.sh src/freq/tests/components/conjunction-expansion-threshold.metta
;;
;; Threshold mode publishes which MAX-SIZE conjunctions are frequent, without a
;; support value. Needs the MM2-Helper `count-min` sink.
(EXPECTED-RESULT constant-size-3 (frequent-conjunct 3 ((Inheritance (var 0) ugly) (Inheritance (var 0) human) (Inheritance (var 0) sodaDrinker))))
(EXPECTED-RESULT canonical-fan (frequent-conjunct 3 ((Inheritance (var 0) (var 1)) (Inheritance (var 0) (var 2)) (Inheritance (var 0) ugly))))
(EXPECTED-RESULT canonical-generic-fan (frequent-conjunct 3 ((Inheritance (var 0) (var 1)) (Inheritance (var 0) (var 2)) (Inheritance (var 0) (var 3)))))
;; TEST-ABSENT (expanded-conjunct 3 ((Inheritance (var 0) (var 1)) (Inheritance (var 0) (var 2)) (Inheritance (var 0) (var 3))) 2)
