;; TEST-AUX data/state_count.metta
;; TEST-AUX src/common-utils/utils.metta
;; TEST-AUX src/surp/isurp-old.metta
;; TEST-AUX src/surp/iisurp-old.metta

;;;;;;;;;;;;;;;;
;; TEST INPUT ;;
;;;;;;;;;;;;;;;;

(INPUT DB db)
(INPUT DB-SIZE 158)
(INPUT NORMALIZATION FALSE)
(INPUT SUPPORT-MODE cached)
(INPUT PATTERN ((, (Inheritance $x California) (Inheritance $x coffeeDrinker) (Inheritance $x techWorker)) 2))

;; petta run output is 1.7036712990880136e-06 so this is an approximate result

(EXPECTED-RESULT iisurp-old (iisurp-old-of (, (Inheritance $a California) (Inheritance $a coffeeDrinker) (Inheritance $a techWorker)) 1.703671874558318e-6))

