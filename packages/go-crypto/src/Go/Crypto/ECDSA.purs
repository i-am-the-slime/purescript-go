-- | ECDSA on P-256 with SHA-256 (Go's `crypto/ecdsa`), JWS's ES256. Signatures are r‖s, 64 bytes.
-- |
-- | DRAFT API: the names and types here are still being designed.
module Go.Crypto.ECDSA
  ( PrivateKey
  , PublicKey
  , Signature(..)
  , generate
  , publicKey
  , sign
  , verify
  ) where

import Prelude

import Data.Newtype (class Newtype)
import Effect (Effect)
import Go.Bytes (Bytes)

foreign import data PrivateKey :: Type

foreign import data PublicKey :: Type

instance Show PrivateKey where
  show _ = "<ECDSA.PrivateKey>"

instance Show PublicKey where
  show _ = "<ECDSA.PublicKey>"

newtype Signature = Signature Bytes

derive instance Newtype Signature _

generate :: Effect PrivateKey
generate = generateImpl

foreign import generateImpl :: Effect PrivateKey

publicKey :: PrivateKey -> PublicKey
publicKey = publicKeyImpl

foreign import publicKeyImpl :: PrivateKey -> PublicKey

-- | Signs with fresh randomness, so it's an effect.
sign :: PrivateKey -> Bytes -> Effect Signature
sign key message = Signature <$> signImpl key message

foreign import signImpl :: PrivateKey -> Bytes -> Effect Bytes

verify :: PublicKey -> Bytes -> Signature -> Boolean
verify key message (Signature signature) = verifyImpl key message signature

foreign import verifyImpl :: PublicKey -> Bytes -> Bytes -> Boolean
