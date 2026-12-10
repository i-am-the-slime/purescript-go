-- | HMAC (Go's `crypto/hmac`), for signing messages with a shared secret.
-- |
-- | DRAFT API: the names and types here are still being designed.
module Go.Crypto.HMAC
  ( HMACKey
  , hmacKey
  , revealHMACKey
  , MAC(..)
  , sign
  , verify
  ) where

import Prelude

import Data.Newtype (class Newtype)
import Go.Bytes (Bytes)
import Go.Crypto.Hash (Algorithm)
import Go.Crypto.Hash (HashConstructor, constructorOf)

-- | A shared secret. It shows as `<HMACKey>` and has no `Eq`, so that it can't leak into logs or
-- | be compared in variable time.
newtype HMACKey = HMACKey Bytes

instance Show HMACKey where
  show _ = "<HMACKey>"

-- | At least as many random bytes as the hash's output: 32 for SHA-256, 64 for SHA-512.
hmacKey :: Bytes -> HMACKey
hmacKey = HMACKey

-- | The key's bytes, for code that hands them to another implementation, such as a JWT signer.
revealHMACKey :: HMACKey -> Bytes
revealHMACKey (HMACKey key) = key

-- | An authentication tag. It is public: send it next to the message.
newtype MAC = MAC Bytes

derive instance Newtype MAC _

sign :: Algorithm -> HMACKey -> Bytes -> MAC
sign algorithm (HMACKey key) message = MAC (signImpl (constructorOf algorithm) key message)

foreign import signImpl :: HashConstructor -> Bytes -> Bytes -> Bytes

-- | Whether the tag is the message's, compared in constant time.
verify :: Algorithm -> HMACKey -> Bytes -> MAC -> Boolean
verify algorithm (HMACKey key) message (MAC tag) = verifyImpl (constructorOf algorithm) key message tag

foreign import verifyImpl :: HashConstructor -> Bytes -> Bytes -> Bytes -> Boolean
