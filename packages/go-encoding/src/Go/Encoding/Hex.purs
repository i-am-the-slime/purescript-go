-- | Go's `encoding/hex`.
module Go.Encoding.Hex
  ( HexError(..)
  , encode
  , encodeString
  , decode
  , decodeString
  , dump
  ) where

import Prelude

import Data.Either (Either(..))
import Data.Generic.Rep (class Generic)
import Data.Show.Generic (genericShow)
import Go.Bytes (Bytes)
import Go.Bytes as Bytes

-- | Why text isn't hex: a character that's no hex digit, or an odd number of digits.
data HexError = InvalidCharacter Char | OddLength

derive instance Eq HexError
derive instance Generic HexError _

instance Show HexError where
  show = genericShow

-- | Lowercase hex, two digits a byte.
encode :: Bytes -> String
encode = encodeImpl

-- | Encodes the string's UTF-8 encoding.
encodeString :: String -> String
encodeString text = encode (Bytes.fromString text)

-- | The bytes the hex digits spell, in upper or lower case.
decode :: String -> Either HexError Bytes
decode text = decodeImpl (Left <<< InvalidCharacter) (Left OddLength) Right text

-- | Decodes to UTF-8 text. Each byte that is not part of valid UTF-8 becomes U+FFFD.
decodeString :: String -> Either HexError String
decodeString text = Bytes.toString <$> decode text

-- | The bytes as `hexdump -C` shows them: offsets, hex, and the printable characters.
dump :: Bytes -> String
dump = dumpImpl

foreign import encodeImpl :: Bytes -> String
foreign import decodeImpl :: forall r. (Char -> r) -> r -> (Bytes -> r) -> String -> r
foreign import dumpImpl :: Bytes -> String
