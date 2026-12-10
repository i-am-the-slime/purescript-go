-- | Go's `encoding/base32`.
module Go.Encoding.Base32
  ( Encoding(..)
  , encode
  , encodeString
  , decode
  , decodeString
  ) where

import Prelude

import Data.Either (Either(..))
import Go.Bytes (Bytes)
import Go.Bytes as Bytes
import Go.Encoding.Base64 (CorruptInput(..))

-- | RFC 4648's two alphabets, `A`–`Z` and `2`–`7`, or the "extended hex" `0`–`9` and `A`–`V`,
-- | each padded with `=` or raw, without padding.
data Encoding = StdEncoding | RawStdEncoding | HexEncoding | RawHexEncoding

derive instance Eq Encoding

instance Show Encoding where
  show = case _ of
    StdEncoding -> "StdEncoding"
    RawStdEncoding -> "RawStdEncoding"
    HexEncoding -> "HexEncoding"
    RawHexEncoding -> "RawHexEncoding"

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

-- | Go's `*base32.Encoding`.
foreign import data GoEncoding :: Type

goEncoding :: Encoding -> GoEncoding
goEncoding = case _ of
  StdEncoding -> stdEncodingImpl
  RawStdEncoding -> rawStdEncodingImpl
  HexEncoding -> hexEncodingImpl
  RawHexEncoding -> rawHexEncodingImpl

foreign import stdEncodingImpl :: GoEncoding
foreign import rawStdEncodingImpl :: GoEncoding
foreign import hexEncodingImpl :: GoEncoding
foreign import rawHexEncodingImpl :: GoEncoding
foreign import encodeImpl :: GoEncoding -> Bytes -> String
foreign import decodeImpl :: forall r. (Int -> r) -> (Bytes -> r) -> GoEncoding -> String -> r
