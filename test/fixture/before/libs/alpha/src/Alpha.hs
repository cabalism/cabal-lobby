module Alpha (greet, count, spare) where

import Alpha.Private

greet :: String -> String
greet = (++) secret

count :: Int
count = 1

spare :: Int
spare = 0
