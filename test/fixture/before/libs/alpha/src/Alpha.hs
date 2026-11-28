module Alpha (greet, count, spare, Token (..)) where

import Alpha.Private

greet :: String -> String
greet = (++) secret

count :: Int
count = 1

spare :: Int
spare = 0

-- | A type for another package to use.
data Token = Token
