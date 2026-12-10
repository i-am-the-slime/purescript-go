-- | What reading configuration can go wrong with, for `Go.Config.YAML`, `Go.Config.TOML` and
-- | `Go.Config.DotEnv`.
module Go.Config
  ( ConfigError(..)
  , Line(..)
  , Column(..)
  , syntaxError
  , decodeWith
  ) where

import Prelude

import Data.Either (Either(..))
import Data.Maybe (Maybe(..))
import Data.Newtype (class Newtype)
import Foreign (Foreign, MultipleErrors)
import Go.Error (ErrorMessage(..))
import Go.OS (FSError)
import Yoga.JSON (class ReadForeign)
import Yoga.JSON as JSON

data ConfigError
  = SyntaxError { line :: Maybe Line, column :: Maybe Column, message :: ErrorMessage }
  | DecodeError MultipleErrors
  | FileError FSError

-- | A line of the text, the first one being 1.
newtype Line = Line Int

derive instance Newtype Line _
derive newtype instance Eq Line
derive newtype instance Ord Line
derive newtype instance Show Line

-- | A column of a line, the first one being 1.
newtype Column = Column Int

derive instance Newtype Column _
derive newtype instance Eq Column
derive newtype instance Ord Column
derive newtype instance Show Column

instance Show ConfigError where
  show = case _ of
    SyntaxError { line, column, message } ->
      "(SyntaxError { line: " <> show line <> ", column: " <> show column <> ", message: " <> show message <> " })"
    DecodeError errors -> "(DecodeError " <> show errors <> ")"
    FileError error -> "(FileError " <> show error <> ")"

-- | A syntax error from a parser that numbers lines from 1 and says 0 when it doesn't know.
syntaxError :: Int -> Int -> String -> ConfigError
syntaxError line column message = SyntaxError
  { line: Line <$> known line
  , column: Column <$> known column
  , message: ErrorMessage message
  }
  where
  known number = if number > 0 then Just number else Nothing

-- | Reads what a parser made with yoga-json.
decodeWith :: forall @a. ReadForeign a => Either ConfigError Foreign -> Either ConfigError a
decodeWith = case _ of
  Left error -> Left error
  Right value -> case JSON.read value of
    Left errors -> Left (DecodeError errors)
    Right decoded -> Right decoded
