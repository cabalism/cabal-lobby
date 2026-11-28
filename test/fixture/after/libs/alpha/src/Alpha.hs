module Alpha (greet, count, extra, Token (..)) where

import Alpha.Private

greet :: String -> String
greet = (++) secret

count :: Integer
count = 1

extra :: Bool
extra = True

-- | A type for another package to use.
data Token = Token
