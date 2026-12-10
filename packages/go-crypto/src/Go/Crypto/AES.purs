-- | Authenticated encryption with AES-GCM (Go's `crypto/aes` and `crypto/cipher`).
-- |
-- | DRAFT API: the names and types here are still being designed.
module Go.Crypto.AES
  ( AESKey
  , KeySize(..)
  , WrongKeySize(..)
  , generateKey
  , keyFromBytes
  , Sealed(..)
  , AssociatedData(..)
  , seal
  , open
  , CannotOpen(..)
  ) where

import Prelude

import Data.Either (Either(..))
import Data.Newtype (class Newtype)
import Effect (Effect)
import Go.Bytes (Bytes)
import Go.Crypto.Random (randomBytes)

-- | A secret AES key. It shows as `<AESKey>` and has no `Eq`.
newtype AESKey = AESKey Bytes

instance Show AESKey where
  show _ = "<AESKey>"

data KeySize = AES128 | AES192 | AES256

derive instance Eq KeySize

-- | A key of the wrong length: AES takes 16, 24 or 32 bytes.
newtype WrongKeySize = WrongKeySize Int

derive instance Newtype WrongKeySize _
derive newtype instance Eq WrongKeySize
derive newtype instance Show WrongKeySize

generateKey :: KeySize -> Effect AESKey
generateKey size = AESKey <$> randomBytes case size of
  AES128 -> 16
  AES192 -> 24
  AES256 -> 32

-- | A key you stored, say from a secret manager.
keyFromBytes :: Bytes -> Either WrongKeySize AESKey
keyFromBytes bytes = keyFromBytesImpl (Left <<< WrongKeySize) (Right <<< AESKey) bytes

foreign import keyFromBytesImpl :: forall r. (Int -> r) -> (Bytes -> r) -> Bytes -> r

-- | The nonce, ciphertext and tag, in one piece. Store it or send it as it is.
newtype Sealed = Sealed Bytes

derive instance Newtype Sealed _

-- | Data that is authenticated but not encrypted, such as the id of the row the secret belongs
-- | to: a box sealed for one row doesn't open for another.
newtype AssociatedData = AssociatedData Bytes

derive instance Newtype AssociatedData _

-- | Encrypts under a fresh random nonce. Don't seal more than 2^32 messages with one key.
seal :: AESKey -> AssociatedData -> Bytes -> Effect Sealed
seal (AESKey key) (AssociatedData associated) plaintext = Sealed <$> sealImpl key associated plaintext

foreign import sealImpl :: Bytes -> Bytes -> Bytes -> Effect Bytes

-- | Why a box didn't open. It doesn't say more, on purpose: tampered, truncated and sealed with
-- | another key or other associated data all look the same.
data CannotOpen = CannotOpen

derive instance Eq CannotOpen

instance Show CannotOpen where
  show _ = "CannotOpen"

open :: AESKey -> AssociatedData -> Sealed -> Either CannotOpen Bytes
open (AESKey key) (AssociatedData associated) (Sealed sealed) = openImpl (Left CannotOpen) Right key associated sealed

foreign import openImpl :: forall r. r -> (Bytes -> r) -> Bytes -> Bytes -> Bytes -> r
