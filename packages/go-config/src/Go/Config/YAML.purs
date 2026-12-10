-- | YAML, with gopkg.in/yaml.v3, as the `Foreign` that `JSON.parse` would make of the same data,
-- | for yoga-json to read.
-- |
-- | Mappings are objects with their keys in order, integers `Int`s (an `Int` holds 64 bits here,
-- | and a larger integer becomes the nearest `Number`), floats `Number`s, `.inf` and `.nan` too,
-- | timestamps their RFC 3339 text, a date just the date, and `null`, `~` and nothing `null`. An
-- | alias is its anchor's value, and a merge key (`<<`) adds the keys of its mappings that the
-- | mapping doesn't have.
module Go.Config.YAML
  ( parse
  , parseDocuments
  , decode
  , decodeDocuments
  , readFile
  ) where

import Prelude

import Data.Array as Array
import Data.Either (Either(..))
import Data.Maybe (fromMaybe)
import Data.Traversable (traverse)
import Effect (Effect)
import Foreign (Foreign)
import Go.Config (ConfigError(..), decodeWith, syntaxError)
import Go.FilePath (FilePath)
import Go.OS as OS
import Yoga.JSON (class ReadForeign)

-- | The first document, `null` for a text without one.
parse :: String -> Either ConfigError Foreign
parse text = parseDocuments text <#> \documents -> fromMaybe nullImpl (Array.head documents)

foreign import nullImpl :: Foreign

-- | Every document of a stream, those after each `---`.
parseDocuments :: String -> Either ConfigError (Array Foreign)
parseDocuments text = parseDocumentsImpl failed Right text
  where
  failed line message = Left (syntaxError line 0 message)

foreign import parseDocumentsImpl
  :: forall r. (Int -> String -> r) -> (Array Foreign -> r) -> String -> r

-- | The first document, read with yoga-json.
decode :: forall @a. ReadForeign a => String -> Either ConfigError a
decode text = decodeWith @a (parse text)

-- | Every document, each read with yoga-json.
decodeDocuments :: forall @a. ReadForeign a => String -> Either ConfigError (Array a)
decodeDocuments text = parseDocuments text >>= traverse (Right >>> decodeWith @a)

-- | Reads the file and its first document with yoga-json.
readFile :: forall @a. ReadForeign a => FilePath -> Effect (Either ConfigError a)
readFile path = OS.readFile path <#> case _ of
  Left error -> Left (FileError error)
  Right text -> decode @a text
