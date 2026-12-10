-- | TOML, with github.com/BurntSushi/toml, as the `Foreign` that `JSON.parse` would make of the
-- | same data, for yoga-json to read.
-- |
-- | Tables are objects with their keys in the order the text has them, integers `Int`s (TOML's
-- | are 64 bits, as an `Int` is here), floats `Number`s, and dates and times their RFC 3339 text:
-- | an offset date-time with its offset, a local one without, a local date just the date and a
-- | local time just the time.
module Go.Config.TOML
  ( parse
  , decode
  , readFile
  ) where

import Prelude

import Data.Either (Either(..))
import Effect (Effect)
import Foreign (Foreign)
import Go.Config (ConfigError(..), decodeWith, syntaxError)
import Go.FilePath (FilePath)
import Go.OS as OS
import Yoga.JSON (class ReadForeign)

parse :: String -> Either ConfigError Foreign
parse text = parseImpl failed Right text
  where
  failed line column message = Left (syntaxError line column message)

foreign import parseImpl :: forall r. (Int -> Int -> String -> r) -> (Foreign -> r) -> String -> r

-- | The document, read with yoga-json.
decode :: forall @a. ReadForeign a => String -> Either ConfigError a
decode text = decodeWith @a (parse text)

-- | Reads the file and its document with yoga-json.
readFile :: forall @a. ReadForeign a => FilePath -> Effect (Either ConfigError a)
readFile path = OS.readFile path <#> case _ of
  Left error -> Left (FileError error)
  Right text -> decode @a text
