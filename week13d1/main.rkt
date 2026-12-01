#lang racket
(require "parser.rkt")
(require "util.rkt")
(require "interpreter.rkt")
(require "heap.rkt")

(define prog
  (list
   'main
   '(cls rectangle
         (width height)
         (
          (func size () ((return ((this -> width) * (this -> height)))))
          )
         )
   '(new_obj = (new rectangle))
   '((new_obj -> width) = 2)
   '((new_obj -> height) = 1)
   ;for the property, the value is on the heap
   '(fire (new_obj -> width))
   ;for the method, the definition of the class method is in the environmet
   '(func size (width height) ((result = (width * height)) (return result)))
   '(fire (call size (4 3)))
   ;'(fire (call (new_object --> size) ()))
   ;1. parser parse (new_object --> size) into method exp
   ;2. based on the new_object, find out what the class it is
   ;3. update the object so that when we create the object veraible, it stores both the pointer and the type
   ;4. retrieve the method defintion from the class definition in the scope
   ;5. call the function.
 )
)
(parse prog)
(process (parse prog))
(display environment)
(display heap)