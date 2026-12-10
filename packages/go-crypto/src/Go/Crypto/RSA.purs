-- | RSA signatures, RSASSA-PKCS1-v1_5 with SHA-256 (Go's `crypto/rsa`), JWS's RS256.
-- |
-- | DRAFT API: the names and types here are still being designed.
module Go.Crypto.RSA
  ( PrivateKey
  , PublicKey
  , Signature(..)
  , KeyTooSmall(..)
  , generate
  , publicKey
  , size
  , sign
  , verify
  ) where

import Prelude

import Data.Either (Either(..))
import Data.Newtype (class Newtype)
import Effect (Effect)
import Go.Bytes (Bytes)

foreign import data PrivateKey :: Type

foreign import data PublicKey :: Type

instance Show PrivateKey where
  show _ = "<RSA.PrivateKey>"

instance Show PublicKey where
  show key = "<RSA.PublicKey " <> show (size key) <> " bits>"

newtype Signature = Signature Bytes

derive instance Newtype Signature _

-- | RSA keys of fewer than 2048 bits are refused.
newtype KeyTooSmall = KeyTooSmall Int

derive instance Newtype KeyTooSmall _
derive newtype instance Eq KeyTooSmall
derive newtype instance Show KeyTooSmall

generate :: Int -> Effect (Either KeyTooSmall PrivateKey)
generate bits
  | bits < 2048 = pure (Left (KeyTooSmall bits))
  | otherwise = Right <$> generateImpl bits

foreign import generateImpl :: Int -> Effect PrivateKey

publicKey :: PrivateKey -> PublicKey
publicKey = publicKeyImpl

foreign import publicKeyImpl :: PrivateKey -> PublicKey

-- | The modulus's size in bits.
size :: PublicKey -> Int
size = sizeImpl

foreign import sizeImpl :: PublicKey -> Int

sign :: PrivateKey -> Bytes -> Signature
sign key message = Signature (signImpl key message)

foreign import signImpl :: PrivateKey -> Bytes -> Bytes

verify :: PublicKey -> Bytes -> Signature -> Boolean
verify key message (Signature signature) = verifyImpl key message signature

foreign import verifyImpl :: PublicKey -> Bytes -> Bytes -> Boolean
