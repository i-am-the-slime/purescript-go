-- | Reading a token without verifying it, for logs and debugging. Nothing read here is to be
-- | trusted: anyone can make a token that says anything.
-- |
-- | DRAFT API: the names and types here are still being designed.
module Go.JWT.Unsafe
  ( decodeUnverified
  ) where

import Prelude

import Data.Either (Either(..))
import Data.String.Common (split)
import Data.String.Pattern (Pattern(..))
import Go.Encoding.Base64 (Encoding(..), decodeString)
import Go.JWT (JWTError(..), Token(..))
import Yoga.JSON (class ReadForeign, readJSON)

-- | The token's claims, unverified.
decodeUnverified :: forall @claims. ReadForeign claims => Token -> Either JWTError claims
decodeUnverified (Token token) = case split (Pattern ".") token of
  [ _, payload, _ ] -> case decodeString RawURLEncoding payload of
    Right json -> case readJSON json of
      Right claims -> Right claims
      Left errors -> Left (ClaimsDoNotDecode errors)
    Left _ -> Left (Malformed "not base64url")
  _ -> Left (Malformed "a JWS has three parts")
