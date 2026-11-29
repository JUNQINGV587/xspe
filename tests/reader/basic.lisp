;; reader coverage
(a b c)
(1 -2 +3 4.)
(#xFF #b1010 #o17 #36rZZ #xFFFFFFFFFFFFFFFF -#x8000000000000000)
#x7FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF
(1.0 1.5e3 2.5d0 -0.125 1e10 1.0d-5 0.001)
"str\"ing"
(#\a #\Space #\Newline #\()
'quoted
#'fn
`(a ,b ,@c)
(a . b)
(a b . c)
#(1 2 3)
|MiXed Case|
foo\ bar
:keyword
cl:car
#+ctil yes-ctil
#-ctil no-ctil
#+(and ctil (not ecl)) both
#| block #| nested |# comment |# after
(nil t ())
