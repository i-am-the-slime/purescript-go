-- | Ed25519 signatures (Go's `crypto/ed25519`), JWS's EdDSA.
-- |
-- | DRAFT API: the names and types here are still being designed.
module Go.Crypto.Ed25519
  ( PrivateKey
  , PublicKey
  , Signature(..)
  , WrongKeySize(..)
  , generate
  , fromSeed
  , seed
  , publicKey
  , publicKeyFromBytes
  , publicKeyBytes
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
  show _ = "<Ed25519.PrivateKey>"

instance Show PublicKey where
  show _ = "<Ed25519.PublicKey>"

newtype Signature = Signature Bytes

derive instance Newtype Signature _

newtype WrongKeySize = WrongKeySize Int

derive instance Newtype WrongKeySize _
derive newtype instance Eq WrongKeySize
derive newtype instance Show WrongKeySize

generate :: Effect PrivateKey
generate = generateImpl

foreign import generateImpl :: Effect PrivateKey

-- | The key of a 32-byte seed, the form RFC 8032 and JWK store.
fromSeed :: Bytes -> Either WrongKeySize PrivateKey
fromSeed bytes = fromSeedImpl (Left <<< WrongKeySize) Right bytes

foreign import fromSeedImpl :: forall r. (Int -> r) -> (PrivateKey -> r) -> Bytes -> r

seed :: PrivateKey -> Bytes
seed = seedImpl

foreign import seedImpl :: PrivateKey -> Bytes

publicKey :: PrivateKey -> PublicKey
publicKey = publicKeyImpl

foreign import publicKeyImpl :: PrivateKey -> PublicKey

publicKeyFromBytes :: Bytes -> Either WrongKeySize PublicKey
publicKeyFromBytes bytes = publicFromBytesImpl (Left <<< WrongKeySize) Right bytes

foreign import publicFromBytesImpl :: forall r. (Int -> r) -> (PublicKey -> r) -> Bytes -> r

publicKeyBytes :: PublicKey -> Bytes
publicKeyBytes = publicBytesImpl

foreign import publicBytesImpl :: PublicKey -> Bytes

sign :: PrivateKey -> Bytes -> Signature
sign key message = Signature (signImpl key message)

foreign import signImpl :: PrivateKey -> Bytes -> Bytes

verify :: PublicKey -> Bytes -> Signature -> Boolean
verify key message (Signature signature) = verifyImpl key message signature

foreign import verifyImpl :: PublicKey -> Bytes -> Bytes -> Boolean
