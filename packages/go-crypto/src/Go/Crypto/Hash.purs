module Go.Crypto.Hash
  ( Algorithm(..)
  , Digest(..)
  , hashString
  , hashBytes
  , hashFile
  , digestBytes
  , HashConstructor
  , constructorOf
  ) where

import Prelude

import Data.Either (Either(..))
import Data.Newtype (class Newtype, un)
import Effect (Effect)
import Go.Bytes (Bytes)
import Go.Error (GoError)
import Go.FilePath (FilePath(..))
import Go.OS (FSError, classify)

-- | The hashes of Go's `crypto/md5`, `crypto/sha1`, `crypto/sha256`, `crypto/sha512` and `crypto/sha3`. MD5 and
-- | SHA-1 are broken for security: use them for checksums other programs expect.
data Algorithm = MD5 | SHA1 | SHA224 | SHA256 | SHA384 | SHA512 | SHA3_256 | SHA3_512

derive instance Eq Algorithm

instance Show Algorithm where
  show = case _ of
    MD5 -> "MD5"
    SHA1 -> "SHA1"
    SHA224 -> "SHA224"
    SHA256 -> "SHA256"
    SHA384 -> "SHA384"
    SHA512 -> "SHA512"
    SHA3_256 -> "SHA3_256"
    SHA3_512 -> "SHA3_512"

-- | A hash in lowercase hex, as `sha256sum` prints it.
newtype Digest = Digest String

derive instance Newtype Digest _
derive newtype instance Eq Digest
derive newtype instance Ord Digest
derive newtype instance Show Digest

-- | The hash of the string's bytes. That is its UTF-8 encoding, unless it holds a lone surrogate:
-- | hash `Bytes.fromString text` to have those count as U+FFFD.
hashString :: Algorithm -> String -> Digest
hashString algorithm text = Digest (hashStringImpl (constructorOf algorithm) text)

foreign import hashStringImpl :: HashConstructor -> String -> String

hashBytes :: Algorithm -> Bytes -> Digest
hashBytes algorithm bytes = Digest (hashBytesImpl (constructorOf algorithm) bytes)

foreign import hashBytesImpl :: HashConstructor -> Bytes -> String

-- | The hash of the file's contents, read a piece at a time, so the file can be any size.
hashFile :: Algorithm -> FilePath -> Effect (Either FSError Digest)
hashFile algorithm path = hashFileImpl (Left <<< classify) (Right <<< Digest) (constructorOf algorithm) (un FilePath path)

foreign import hashFileImpl :: forall r. (GoError -> r) -> (String -> r) -> HashConstructor -> String -> Effect r

-- | The raw hash, for signatures and key derivation that want bytes rather than hex.
digestBytes :: Algorithm -> Bytes -> Bytes
digestBytes algorithm bytes = digestBytesImpl (constructorOf algorithm) bytes

foreign import digestBytesImpl :: HashConstructor -> Bytes -> Bytes

-- | Makes a fresh Go `hash.Hash`, for the other crypto modules of this package.
foreign import data HashConstructor :: Type

constructorOf :: Algorithm -> HashConstructor
constructorOf = case _ of
  MD5 -> md5Impl
  SHA1 -> sha1Impl
  SHA224 -> sha224Impl
  SHA256 -> sha256Impl
  SHA384 -> sha384Impl
  SHA512 -> sha512Impl
  SHA3_256 -> sha3_256Impl
  SHA3_512 -> sha3_512Impl

foreign import md5Impl :: HashConstructor
foreign import sha1Impl :: HashConstructor
foreign import sha256Impl :: HashConstructor
foreign import sha512Impl :: HashConstructor
foreign import sha224Impl :: HashConstructor
foreign import sha384Impl :: HashConstructor
foreign import sha3_256Impl :: HashConstructor
foreign import sha3_512Impl :: HashConstructor

