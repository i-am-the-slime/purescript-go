-- | Randomness from the operating system's CSPRNG (Go's `crypto/rand`).
-- |
-- | DRAFT API: the names and types here are still being designed.
module Go.Crypto.Random
  ( randomBytes
  , Token
  , token
  , revealToken
  ) where

import Prelude

import Effect (Effect)
import Go.Bytes (Bytes)

-- | `count` random bytes.
randomBytes :: Int -> Effect Bytes
randomBytes count = randomBytesImpl count

foreign import randomBytesImpl :: Int -> Effect Bytes

-- | A random secret in unpadded base64url, safe in URLs, cookies and headers. It shows as
-- | `<token>` so that it never ends up in a log by accident.
newtype Token = Token String


instance Show Token where
  show _ = "<token>"

-- | A token of `count` random bytes: 32 bytes gives 256 bits and 43 characters.
token :: Int -> Effect Token
token count = Token <$> tokenImpl count

foreign import tokenImpl :: Int -> Effect String

-- | The token's text, to hand to the client it is for.
revealToken :: Token -> String
revealToken (Token text) = text
