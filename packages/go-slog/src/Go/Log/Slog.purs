-- | Go's `log/slog`: structured logs, as text or JSON, with a record for the attributes.
-- |
-- | ```purescript
-- | logger <- Slog.newLogger (Slog.defaultOptions { format = JSON })
-- | Slog.info logger "listening" { port: 8080, tls: false }
-- | ```
-- |
-- | Every logging function works in `Effect`, `Aff` and `IO`, and from any thread: Go's handlers
-- | write each record whole.
module Go.Log.Slog
  ( Logger
  , Level(..)
  , Format(..)
  , Output(..)
  , Options
  , Attr
  , class Loggable
  , attr
  , class LogRecord
  , logRecord
  , class LogFields
  , logFields
  , defaultOptions
  , newLogger
  , defaultLogger
  , setDefault
  , log
  , debug
  , info
  , warn
  , error
  , with
  , withGroup
  , enabled
  ) where

import Prelude

import Data.DateTime.Instant (Instant, unInstant)
import Data.Maybe (Maybe(..))
import Data.Newtype (un)
import Data.Symbol (class IsSymbol, reflectSymbol)
import Data.Time.Duration (Milliseconds(..))
import Effect (Effect)
import Effect.Class (class MonadEffect, liftEffect)
import Go.Error (GoError)
import Prim.Row as Row
import Prim.RowList (class RowToList, RowList)
import Prim.RowList as RowList
import Record as Record
import Type.Proxy (Proxy(..))

-- | Go's `*slog.Logger`.
foreign import data Logger :: Type

-- | Go's `slog.Attr`: a key and its value.
foreign import data Attr :: Type

-- | How important a record is. A logger writes the records of its level and above.
data Level
  = Debug
  | Info
  | Warn
  | Error

derive instance Eq Level
derive instance Ord Level

instance Show Level where
  show = case _ of
    Debug -> "Debug"
    Info -> "Info"
    Warn -> "Warn"
    Error -> "Error"

-- | `Text` is `slog.TextHandler`'s `key=value` pairs, `JSON` is `slog.JSONHandler`'s one object
-- | per line.
data Format
  = Text
  | JSON

derive instance Eq Format

data Output
  = Stdout
  | Stderr

derive instance Eq Output

-- | `timestamps: false` leaves out each record's `time`, for when something else, such as
-- | journald, already adds one.
type Options =
  { format :: Format
  , level :: Level
  , output :: Output
  , timestamps :: Boolean
  }

-- | Text from `Info` up on standard error, with timestamps, as Go's default logger writes.
defaultOptions :: Options
defaultOptions = { format: Text, level: Info, output: Stderr, timestamps: true }

newLogger :: Options -> Effect Logger
newLogger options = newLoggerImpl (options.format == JSON) (slogLevel options.level) (options.output == Stdout) options.timestamps

foreign import newLoggerImpl :: Boolean -> Int -> Boolean -> Boolean -> Effect Logger

-- | Go's `slog.Default()`.
defaultLogger :: Effect Logger
defaultLogger = defaultLoggerImpl

foreign import defaultLoggerImpl :: Effect Logger

-- | Go's `slog.SetDefault`, which the `log` package then writes through too.
setDefault :: Logger -> Effect Unit
setDefault = setDefaultImpl

foreign import setDefaultImpl :: Logger -> Effect Unit

-- | Writes a record with the fields of the attributes, if the logger's level lets it through.
log :: forall m attributes. MonadEffect m => LogRecord attributes => Logger -> Level -> String -> Record attributes -> m Unit
log logger level message attributes = logImpl logger (slogLevel level) message (logRecord attributes) # liftEffect

foreign import logImpl :: Logger -> Int -> String -> Array Attr -> Effect Unit

debug :: forall m attributes. MonadEffect m => LogRecord attributes => Logger -> String -> Record attributes -> m Unit
debug logger = log logger Debug

info :: forall m attributes. MonadEffect m => LogRecord attributes => Logger -> String -> Record attributes -> m Unit
info logger = log logger Info

warn :: forall m attributes. MonadEffect m => LogRecord attributes => Logger -> String -> Record attributes -> m Unit
warn logger = log logger Warn

error :: forall m attributes. MonadEffect m => LogRecord attributes => Logger -> String -> Record attributes -> m Unit
error logger = log logger Error

-- | A logger that adds the attributes to every record, as Go's `Logger.With`.
with :: forall attributes. LogRecord attributes => Record attributes -> Logger -> Logger
with attributes logger = withImpl (logRecord attributes) logger

foreign import withImpl :: Array Attr -> Logger -> Logger

-- | A logger that puts the attributes of every record into a group of the name, as Go's
-- | `Logger.WithGroup`: `request.method=GET`, or `{"request":{"method":"GET"}}`.
withGroup :: String -> Logger -> Logger
withGroup = withGroupImpl

foreign import withGroupImpl :: String -> Logger -> Logger

-- | Whether the logger writes records of the level, for skipping work that only a log needs.
enabled :: Level -> Logger -> Boolean
enabled level logger = enabledImpl (slogLevel level) logger

foreign import enabledImpl :: Int -> Logger -> Boolean

slogLevel :: Level -> Int
slogLevel = case _ of
  Debug -> -4
  Info -> 0
  Warn -> 4
  Error -> 8

-- | A value a record field can hold. `Nothing` leaves its field out, a record becomes a group,
-- | `Milliseconds` a duration and an `Instant` a time.
class Loggable a where
  attr :: String -> a -> Attr

instance Loggable String where
  attr = stringAttrImpl

instance Loggable Int where
  attr = intAttrImpl

instance Loggable Number where
  attr = numberAttrImpl

instance Loggable Boolean where
  attr = booleanAttrImpl

instance Loggable Char where
  attr key character = stringAttrImpl key (show character)

instance Loggable Milliseconds where
  attr key duration = durationAttrImpl key (un Milliseconds duration)

instance Loggable Instant where
  attr key instant = timeAttrImpl key (un Milliseconds (unInstant instant))

instance Loggable GoError where
  attr = errorAttrImpl

instance Loggable a => Loggable (Maybe a) where
  attr key = case _ of
    Just value -> attr key value
    Nothing -> omittedAttrImpl

instance Loggable a => Loggable (Array a) where
  attr key elements = arrayAttrImpl key (map (attr "") elements)

instance LogRecord fields => Loggable (Record fields) where
  attr key fields = groupAttrImpl key (logRecord fields)

foreign import stringAttrImpl :: String -> String -> Attr
foreign import intAttrImpl :: String -> Int -> Attr
foreign import numberAttrImpl :: String -> Number -> Attr
foreign import booleanAttrImpl :: String -> Boolean -> Attr
foreign import durationAttrImpl :: String -> Number -> Attr
foreign import timeAttrImpl :: String -> Number -> Attr
foreign import errorAttrImpl :: String -> GoError -> Attr
foreign import omittedAttrImpl :: Attr
foreign import arrayAttrImpl :: String -> Array Attr -> Attr
foreign import groupAttrImpl :: String -> Array Attr -> Attr

-- | A record whose fields are all `Loggable`, as the attributes of a log record, in the order of
-- | their labels, A to Z.
class LogRecord (fields :: Row Type) where
  logRecord :: Record fields -> Array Attr

instance (RowToList fields list, LogFields list fields) => LogRecord fields where
  logRecord = logFields (Proxy :: Proxy list)

class LogFields (list :: RowList Type) (fields :: Row Type) where
  logFields :: Proxy list -> Record fields -> Array Attr

instance LogFields RowList.Nil fields where
  logFields _ _ = []

instance
  ( IsSymbol label
  , Loggable value
  , Row.Cons label value others fields
  , LogFields rest fields
  ) =>
  LogFields (RowList.Cons label value rest) fields where
  logFields _ fields = [ attr key (Record.get label fields) ] <> logFields (Proxy :: Proxy rest) fields
    where
    label = Proxy :: Proxy label
    key = reflectSymbol label
