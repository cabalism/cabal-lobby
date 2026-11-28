module Beta (beta, token) where

import Alpha (Token (..))

beta :: Int
beta = 1

-- | Uses a type of another local package.
token :: Token -> Bool
token Token = True
