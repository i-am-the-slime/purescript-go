-- | Go's `encoding/base64`.
module Go.Encoding.Base64
  ( Encoding(..)
  , CorruptInput(..)
  , encode
  , encodeString
  , decode
  , decodeString
  ) where

import Prelude

import Data.Either (Either(..))
import Data.Newtype (class Newtype)
import Go.Bytes (Bytes)
import Go.Bytes as Bytes

-- | Go's four encodings: the standard alphabet with `+` and `/`, or the URL and file name safe one
-- | with `-` and `_`, each padded with `=` or raw, without padding.
data Encoding = StdEncoding | RawStdEncoding | URLEncoding | RawURLEncoding

derive instance Eq Encoding

instance Show Encoding where
  show = case _ of
    StdEncoding -> "StdEncoding"
    RawStdEncoding -> "RawStdEncoding"
    URLEncoding -> "URLEncoding"
    RawURLEncoding -> "RawURLEncoding"

-- | Where the input stops being valid: the offset of the first byte that's wrong.
newtype CorruptInput = CorruptInput Int

derive instance Newtype CorruptInput _
derive newtype instance Eq CorruptInput
derive newtype instance Show CorruptInput

encode :: Encoding -> Bytes -> String
encode encoding bytes = encodeImpl (goEncoding encoding) bytes

-- | Encodes the string's UTF-8 encoding.
encodeString :: Encoding -> String -> String
encodeString encoding text = encode encoding (Bytes.fromString text)

-- | The bytes, unless the text isn't in that encoding. Line breaks are ignored, as Go ignores them.
decode :: Encoding -> String -> Either CorruptInput Bytes
decode encoding text = decodeImpl (Left <<< CorruptInput) Right (goEncoding encoding) text

-- | Decodes to UTF-8 text. Each byte that is not part of valid UTF-8 becomes U+FFFD.
decodeString :: Encoding -> String -> Either CorruptInput String
decodeString encoding text = Bytes.toString <$> decode encoding text

-- | Go's `*base64.Encoding`.
foreign import data GoEncoding :: Type

goEncoding :: Encoding -> GoEncoding
goEncoding = case _ of
  StdEncoding -> stdEncodingImpl
  RawStdEncoding -> rawStdEncodingImpl
  URLEncoding -> urlEncodingImpl
  RawURLEncoding -> rawURLEncodingImpl

foreign import stdEncodingImpl :: GoEncoding
foreign import rawStdEncodingImpl :: GoEncoding
foreign import urlEncodingImpl :: GoEncoding
foreign import rawURLEncodingImpl :: GoEncoding
foreign import encodeImpl :: GoEncoding -> Bytes -> String
foreign import decodeImpl :: forall r. (Int -> r) -> (Bytes -> r) -> GoEncoding -> String -> r
