#lang racket
(require "util.rkt")
(require "heap.rkt")

;a return happened when the nearest #return slot is no longer #none
;outside of any function there is no slot, resolve_env gives void, so it never stops
(define
    has_returned
    (lambda ()
        (let ((ret (resolve_env environment '|#return|)))
            (not (or (void? ret) (eq? ret '|#none|))))
    )
)

;homework week5 day 1, 9/22
;create a function, that "process" the parser's results
;if it is a var-exp, resolve the value if can find, otherwise output void error
;no other expression are supported, so all will prompt errors
(define
    process
    (lambda (parsed-exp)
    (
        ;var-exp symbol
        cond
            ((null? parsed-exp) (displayln "ERROR: EMPTY PROGRAM."))
            ;error handler from the parser
            ((void? parsed-exp) (void))
            ;if it is a variable, we will resoleve the value, and return the resolved value
            ;programmer should be responsible for what he wrote, rather than hand it to the error handler
            ;since the parser already validate the statement of the language, interpreter can omit this stage, but it is still risky if you do not use the parser before interpreter
            ;void means "not found" in resolve, every real value is tagged
            ((equal? 'var-exp (car parsed-exp))
                (let ((value (resolve_env environment (cadr parsed-exp))))
                    (if (void? value)
                        (error (format "ERROR: undefined variable ~a" (cadr parsed-exp)))
                        value
                    )
                )
            )
            ;the parser already tagged the literal: (num-exp (num 1)) -> (num 1)
            ((equal? 'num-exp (car parsed-exp)) (car (cdr parsed-exp)))
            ;(string-exp (str "abc")) -> (str "abc")
            ((equal? 'string-exp (car parsed-exp)) (car (cdr parsed-exp)))
            ;(property-exp ((var-exp new_obj) (var-exp width)))
            ((equal? 'property-exp (car parsed-exp))
                    (get_obj_property
                        (cadr (car (cadr parsed-exp)))
                        (cadr (cadr parsed-exp))
                    )
            )
            ((equal? 'method-exp (car parsed-exp))
                (letrec
                    (
                        (class_name (get_obj_class (cadr (car (cadr parsed-exp)))))
                        (method_name (cadr (cadr parsed-exp)))
                        (class_definition (resolve_env environment class_name))
                        (method_definition (resolve (cadr (cadr class_definition)) method_name))
                    )
                    ;tag it as a function value, so call-exp can check_type 'func on it
                    (list 'func method_definition)
                )
                
            )
            ;'(assign-exp ((var-exp a) (num-exp 2)))
            ((and (equal? 'assign-exp (car parsed-exp)) (equal? 'var-exp (car (car (cadr parsed-exp)))))
                (wolf_env environment (cadr (car (cadr parsed-exp))) (process (cadr (cadr parsed-exp)))))
            ;(assign-exp ((property-exp ((var-exp new_obj) (var-exp height))) (num-exp (num 1)))))
            ((and (equal? 'assign-exp (car parsed-exp)) (equal? 'property-exp (car (car (cadr parsed-exp)))))
                (set_obj_property 
                    (cadr (car (cadr (car (cadr parsed-exp)))))
                    (cadr (cadr (car (cadr parsed-exp))))
                    (process (cadr (cadr parsed-exp)))
                )
            )
            ((eq? 'math-exp (car parsed-exp))   ;math-exp + (math-exp + ...) (num-exp 10)
                (do_math 
                    (cadr parsed-exp) 
                    (process (caddr parsed-exp))
                    (process (cadddr parsed-exp))
                )
            )
            ((eq? 'boolean-exp (car parsed-exp))
                (cond
                    ;boolean True void void
                    ;(list 'bool #t) builds the value, ('bool #t) would call 'bool as a function
                    ((void? (caddr parsed-exp)) (if (eq? 'True (cadr parsed-exp)) (list 'bool #t) (list 'bool #f)))
                    ;boolean ! (var-exp a) void
                    ;process (var-exp a) -> (bool #t)
                    ((void? (cadddr parsed-exp)) (list 'bool (not (check_type 'bool (process (caddr parsed-exp))))))
                    ;boolean > (num-exp 1) (var-exp a)
                    (else (calculate_boolean (cadr parsed-exp) (process (caddr parsed-exp)) (process (cadddr parsed-exp))))
                )
            )
            ((eq? 'func-exp (car parsed-exp))
                (let
                    (
                        ;cons the parameter list with the original environment
                        ;(((var-exp a) (num-exp 1)) ((var-exp b) (var-exp a)))
                        (new_scope
                            (map (lambda (pair) (list (cadr (car pair)) (process (cadr pair)))) (cadr parsed-exp))
                        )
                        (expression_lst
                            (caddr parsed-exp))
                    )
                    (begin
                        ;every function owns a #return slot, initialized as #none (void means "not exists" in resolve)
                        (push_scope_to_environment (cons (list '|#return| '|#none|) new_scope))
                        (process expression_lst)
                        ;read the slot before the scope is popped
                        (define ret (resolve_env environment '|#return|))
                        (pop_scope_from_environment)
                        ;no return happened, the default return value is a tagged void
                        (if (eq? ret '|#none|) (list 'void (void)) ret)
                    )
                )
            )
            (
                (eq? 'ask-exp (car parsed-exp))
                    ;un-wrap the condition: (bool #f) is a list, which scheme counts as true
                    (if (check_type 'bool (process (cadr parsed-exp)))
                        (process (caddr parsed-exp))
                        (process (cadddr parsed-exp))
                )
            )
            ;create a scope, and add all the parameters and its value into the scope
            ;append the scope on top of the environment
            ;wrap the begin with each statement of the bulk-exp
            ;remove the scope when the execution completes
            ;done
            ;(bulk-exp
            ;  (math-exp + 1 2)
            ;  (var-exp a)
            ;)
            ;(bulk-exp)
            ;we will iterate every expressions in the list, and until it leaves no expression to execute
            ((eq? (car parsed-exp) 'bulk-exp)
                (
                    if (null? (cdr parsed-exp))
                        (list 'terminator-exp (list 'bulk-ret (void))) ;(bulk-exp)
                        (let
                            (
                                (ret_lst (map process (cdr parsed-exp)))
                            )
                            (list 'terminator-exp (list 'bulk-ret (list-ref ret_lst (- (length ret_lst) 1))))
                        )
                )
            )
            ((eq? (car parsed-exp) 'list-exp)
                ;walk through each statement, and check if it is return
                ;if it is a return, update the value of the varaible scope of the "#return" to be the value
                ;and it also stop the iterations of the execution
                ;if it is not a return, we simply run this expression, and make the iteration continues
                ;a return may also happen inside a nested ask/while, so check the #return slot after each statement
                (cond
                    ((null? (cdr parsed-exp)) (void))
                    (else
                        (begin
                            (process (cadr parsed-exp))
                            (if (has_returned)
                                (void)
                                (process (cons 'list-exp (cddr parsed-exp)))
                            )
                        )
                    )
                )
                ;(map process (cdr parsed-exp))
            )
            ((eq? (car parsed-exp) 'while-exp)
                (if (check_type 'bool (process (cadr parsed-exp)))
                    (begin
                        (push_scope_to_environment '())
                        (process (caddr parsed-exp)) ;body
                        (pop_scope_from_environment)
                        ;stop the loop when the body returned
                        (if (has_returned)
                            (void)
                            (process parsed-exp)    ;next while-loop
                        )
                    )
                    (void)
                )
            )
            ((eq? (car parsed-exp) 'do-while-exp)
                (begin
                    (push_scope_to_environment '())
                    (process (cadr parsed-exp))
                    (pop_scope_from_environment)
                    (if (and (not (has_returned)) (check_type 'bool (process (caddr parsed-exp))))
                        (process parsed-exp)
                        (void)
                    )
                )
            )
            ((eq? (car parsed-exp) 'for-exp)
                (begin
                    (push_scope_to_environment '())
                    (process (cadr parsed-exp))
                    ;let's reassemble it into the manner as a while-loop
                    ;caddr -: boolean
                    ;cadddr -: step
                    ;caddddr -: body
                    (let
                        (
                            (new_exp 
                                (list
                                    'while-exp
                                    (caddr parsed-exp)
                                    (append
                                        (cadr (cdddr parsed-exp))
                                        (cdr (cadddr parsed-exp))
                                    )
                                )
                            )
                        )
                        (process new_exp)
                    )
                    (pop_scope_from_environment)
                )
            
            )
            ;store the value into the nearest #return slot, which belongs to the current function
            ((eq? (car parsed-exp) 'return-exp)
                (wolf_env environment '|#return| (process (cadr parsed-exp))))
            ;output is where the value leaves our language, so un-wrap it here
            ((eq? (car parsed-exp) 'fire-exp)
                (displayln (value_to_string (process (cadr parsed-exp)))))
            ;'new-func-exp
            ;(map parse (caddr exp))
            ;(list
                ; 'list-exp
                 ;(map parse (cadddr exp))
             ;)
            ;)
            ;a function is a value too: (func (new-func-exp params body))
            ((eq? (car parsed-exp) 'new-func-exp) (list 'func parsed-exp))
            ((eq? (car parsed-exp) 'call-exp)
                (let*
                    (
                        ;check_type un-wraps (func ...) back to (new-func-exp params body)
                        (func (check_type 'func (process (cadr parsed-exp))))
                        ;pair each parameter with its argument
                        (pairs (create_pair_list '() (cadr func) (caddr parsed-exp)))
                        (function (list 'func-exp
                            ;a method call also binds this to the object: (method-exp ((var-exp obj) (var-exp method)))
                            (if (equal? 'method-exp (car (cadr parsed-exp)))
                                (cons (list '(var-exp this) (car (cadr (cadr parsed-exp)))) pairs)
                                pairs)
                            (caddr func)
                        ))
                    )
                    (process function)
                )
            )
            ((eq? (car parsed-exp) 'new-class-exp)
                (list
                    'class
                    (cdr parsed-exp)
                )
            )
            ;(constructor-exp (var-exp rectangle))
            ((eq? (car parsed-exp) 'constructor-exp)
                ;1 based on the constructor name, resolve-env to get the class definition
                ;2 initiate the object with parameters default empty value
                ;3 use create heap item and obtain the heap id(pointer)
                ;4 insert new variable name and the value. the value is the heap id
                (let*
                    (
                        (class-definition (resolve_env environment (cadr (cadr parsed-exp))))
                        (parameters (car (cadr class-definition)))
                        (new-obj  (map (lambda (p) (list p (list 'empty "#empty"))) parameters))
                        (new-heap-id (create_heap_item (cons (list "#class" (cadr (cadr parsed-exp))) new-obj)))
                    )
                    (list 'object new-heap-id)
                )
            )
            (else (displayln "ERROR: expression has not been supported yet."))
    ))
)

(provide (all-defined-out))