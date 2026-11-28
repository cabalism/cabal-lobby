module Alpha (greet, count, extra) where

import Alpha.Private

greet :: String -> String
greet = (++) secret

count :: Integer
count = 1

extra :: Bool
extra = True
