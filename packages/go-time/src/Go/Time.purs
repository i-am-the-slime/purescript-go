-- | Go's `time`: a `Time` is Go's `time.Time`, to the nanosecond, in a `Location`, and a
-- | `Duration` is Go's `time.Duration`, nanoseconds in an `Int`. `now` carries a reading of the
-- | monotonic clock, so `since` measures elapsed time even when the wall clock jumps.
-- |
-- | `Instant`, `DateTime` and `JSDate` convert to and from `Time`, for libraries that speak those.
module Go.Time
  ( Time
  , Location
  , LocationName(..)
  , Duration(..)
  , Layout(..)
  , Timer
  , Ticker
  , Date
  , ISOWeek
  , Zone
  -- Now and elapsed time
  , now
  , since
  , until
  , withoutMonotonic
  -- Building times
  , date
  , startOfDay
  , zero
  , isZero
  -- Unix time
  , unix
  , unixMilli
  , unixMicro
  , unixNano
  , fromUnix
  , fromUnixMilli
  , fromUnixMicro
  , fromUnixNano
  -- Arithmetic
  , add
  , sub
  , addDate
  , truncate
  , round
  -- Components
  , year
  , month
  , day
  , hour
  , minute
  , second
  , nanosecond
  , weekday
  , yearDay
  , isoWeek
  -- Locations
  , utc
  , local
  , loadLocation
  , fixedZone
  , locationName
  , location
  , inLocation
  , toUTC
  , toLocal
  , zone
  -- Durations
  , nanoseconds
  , microseconds
  , milliseconds
  , seconds
  , minutes
  , hours
  , inNanoseconds
  , inMicroseconds
  , inMilliseconds
  , inSeconds
  , inMinutes
  , inHours
  , truncateDuration
  , roundDuration
  , absDuration
  , parseDuration
  , showDuration
  , toMilliseconds
  , fromMilliseconds
  -- Layouts
  , format
  , parse
  , parseInLocation
  , layout
  , ansic
  , unixDate
  , rubyDate
  , rfc822
  , rfc822z
  , rfc850
  , rfc1123
  , rfc1123z
  , rfc3339
  , rfc3339Nano
  , kitchen
  , stamp
  , stampMilli
  , stampMicro
  , stampNano
  , dateTime
  , dateOnly
  , timeOnly
  -- Timers
  , sleep
  , sleepAff
  , after
  , afterFunc
  , stopTimer
  , resetTimer
  , newTicker
  , ticks
  , nextTick
  , nextTickAff
  , stopTicker
  , resetTicker
  -- Conversions
  , fromInstant
  , toInstant
  , fromDateTime
  , toDateTime
  , fromJSDate
  , toJSDate
  ) where

import Prelude hiding (add, sub)

import Data.Date.Component (Month, Weekday(..))
import Data.DateTime (DateTime)
import Data.DateTime.Instant (Instant, instant, unInstant)
import Data.DateTime.Instant as Instant
import Data.Either (Either(..))
import Data.Enum (fromEnum, toEnum)
import Data.Int (quot)
import Data.JSDate (JSDate)
import Data.JSDate as JSDate
import Data.Maybe (Maybe(..), fromMaybe)
import Data.Newtype (class Newtype, un)
import Data.Time.Duration (Milliseconds(..))
import Effect (Effect)
import Effect.Aff (Aff, delay, effectCanceler, makeAff)
import Effect.Exception (error, throwException)
import Go.Error (GoError)
import Go.IO.Chan (ReceiveChan)
import Go.IO.Internal (IO(..))

-- | Go's `time.Time`: an instant to the nanosecond, the `Location` it's shown in, and, when it
-- | came from `now`, a reading of the monotonic clock.
foreign import data Time :: Type

-- | Equal instants are equal, whatever their `Location`, as Go's `Equal` says.
instance Eq Time where
  eq = equalImpl

foreign import equalImpl :: Time -> Time -> Boolean

-- | Earlier is less, as Go's `Compare` says. Two times from `now` compare by the monotonic clock.
instance Ord Time where
  compare earlier later = compare (compareImpl earlier later) 0

foreign import compareImpl :: Time -> Time -> Int

-- | Go's `String`, such as `2023-11-14 22:13:20 +0000 UTC`, with `m=+0.000012` for a reading of
-- | the monotonic clock.
instance Show Time where
  show = showTimeImpl

foreign import showTimeImpl :: Time -> String

-- | Go's `*time.Location`: a time zone, with its daylight saving time rules.
foreign import data Location :: Type

instance Show Location where
  show place = "(Location " <> show (un LocationName (locationName place)) <> ")"

-- | An IANA time zone, such as `Europe/Berlin`, or `UTC` or `Local`.
newtype LocationName = LocationName String

derive instance Newtype LocationName _
derive newtype instance Eq LocationName
derive newtype instance Ord LocationName
derive newtype instance Show LocationName

-- | Go's `time.Duration`: nanoseconds, from about -292 to 292 years.
newtype Duration = Duration Int

derive instance Newtype Duration _
derive newtype instance Eq Duration
derive newtype instance Ord Duration
derive newtype instance Semiring Duration
derive newtype instance Ring Duration

instance Semigroup Duration where
  append (Duration one) (Duration other) = Duration (one + other)

instance Monoid Duration where
  mempty = Duration 0

-- | Go's way: `1h2m3.5s`, `150ms`, `0s`.
instance Show Duration where
  show = showDuration

-- | A layout in Go's reference-time notation: how `Mon Jan 2 15:04:05 MST 2006` would look.
newtype Layout = Layout String

derive instance Newtype Layout _
derive newtype instance Eq Layout
derive newtype instance Show Layout

-- | What `afterFunc` returns, to stop or reset it.
foreign import data Timer :: Type

-- | Go's `*time.Ticker`: a channel that gets the time at every tick.
foreign import data Ticker :: Type

-- | A wall clock date and time, for `date`.
type Date =
  { year :: Int
  , month :: Month
  , day :: Int
  , hour :: Int
  , minute :: Int
  , second :: Int
  , nanosecond :: Int
  }

-- | What `isoWeek` returns: the ISO 8601 year and week the time falls in.
type ISOWeek = { year :: Int, week :: Int }

-- | What `zone` returns: the zone's abbreviation, such as `CET`, and its offset east of UTC.
type Zone = { name :: String, offset :: Duration }

-- | The current time, in `local`, with a reading of the monotonic clock.
foreign import now :: Effect Time

-- | How long ago the time was. For a time from `now`, by the monotonic clock.
since :: Time -> Effect Duration
since moment = Duration <$> sinceImpl moment

foreign import sinceImpl :: Time -> Effect Int

-- | How long until the time. For a time from `now`, by the monotonic clock.
until :: Time -> Effect Duration
until moment = Duration <$> untilImpl moment

foreign import untilImpl :: Time -> Effect Int

-- | The time without its reading of the monotonic clock, as Go's `Round(0)`: it compares by the
-- | wall clock from then on.
foreign import withoutMonotonic :: Time -> Time

-- | Go's `time.Date`. Values out of range carry over, so October 32 is November 1. A wall clock
-- | that a daylight saving time change skips or repeats is one of the two times it could be, as Go
-- | picks it.
date :: Date -> Location -> Time
date wallClock place = dateImpl wallClock.year (fromEnum wallClock.month) wallClock.day wallClock.hour wallClock.minute wallClock.second wallClock.nanosecond place

foreign import dateImpl :: Int -> Int -> Int -> Int -> Int -> Int -> Int -> Location -> Time

-- | Midnight at the start of the time's day, in its location. Where a daylight saving time change
-- | skips midnight, the first moment of the day.
startOfDay :: Time -> Time
startOfDay moment = date { year: year moment, month: month moment, day: day moment, hour: 0, minute: 0, second: 0, nanosecond: 0 } (location moment)

-- | Go's zero `Time`: January 1, year 1, 00:00:00 UTC.
foreign import zero :: Time

foreign import isZero :: Time -> Boolean

-- | Seconds since January 1, 1970 UTC.
foreign import unix :: Time -> Int

foreign import unixMilli :: Time -> Int

foreign import unixMicro :: Time -> Int

-- | Nanoseconds since January 1, 1970 UTC. Past the years 1678 to 2262, Go's answer is undefined.
foreign import unixNano :: Time -> Int

-- | Go's `time.Unix`: seconds and nanoseconds since January 1, 1970 UTC, in `local`.
foreign import fromUnix :: Int -> Int -> Time

-- | In `local`.
foreign import fromUnixMilli :: Int -> Time

-- | In `local`.
foreign import fromUnixMicro :: Int -> Time

-- | In `local`.
foreign import fromUnixNano :: Int -> Time

-- | The time the duration later.
add :: Duration -> Time -> Time
add (Duration count) moment = addImpl count moment

foreign import addImpl :: Int -> Time -> Time

-- | `sub later earlier` is how much later `later` is, as Go's `later.Sub(earlier)`. Saturates at
-- | the longest `Duration`.
sub :: Time -> Time -> Duration
sub later earlier = Duration (subImpl later earlier)

foreign import subImpl :: Time -> Time -> Int

-- | Go's `AddDate`: years, months and days later, on the wall clock, carrying over as `date`
-- | does, so January 31 and a month is March 2 or 3.
foreign import addDate :: Int -> Int -> Int -> Time -> Time

-- | Rounds down to a multiple of the duration since the zero time, as Go's `Truncate`. Works on
-- | the absolute time, so `truncate (hours 24)` is midnight UTC, not midnight where the time is.
truncate :: Duration -> Time -> Time
truncate (Duration count) moment = truncateImpl count moment

foreign import truncateImpl :: Int -> Time -> Time

-- | Rounds to the nearest multiple of the duration since the zero time, halves up, as Go's `Round`.
round :: Duration -> Time -> Time
round (Duration count) moment = roundImpl count moment

foreign import roundImpl :: Int -> Time -> Time

foreign import year :: Time -> Int

month :: Time -> Month
month moment = fromMaybe bottom (toEnum (monthImpl moment))

foreign import monthImpl :: Time -> Int

-- | The day of the month, from 1.
foreign import day :: Time -> Int

foreign import hour :: Time -> Int

foreign import minute :: Time -> Int

foreign import second :: Time -> Int

foreign import nanosecond :: Time -> Int

weekday :: Time -> Weekday
weekday moment = case weekdayImpl moment of
  0 -> Sunday
  sinceSunday -> fromMaybe Sunday (toEnum sinceSunday)

foreign import weekdayImpl :: Time -> Int

-- | The day of the year, from 1 to 365, or 366 in a leap year.
foreign import yearDay :: Time -> Int

-- | The ISO 8601 week: weeks start on Monday, and week 1 is the one with the year's first
-- | Thursday, so January 1 can be in week 52 or 53 of the year before.
isoWeek :: Time -> ISOWeek
isoWeek moment = isoWeekImpl { year: _, week: _ } moment

foreign import isoWeekImpl :: (Int -> Int -> ISOWeek) -> Time -> ISOWeek

foreign import utc :: Location

-- | The system's time zone, or the one the `TZ` environment variable names.
foreign import local :: Location

-- | Go's `LoadLocation`: `UTC`, `Local`, or a zone of the IANA database, such as
-- | `America/New_York`, read from the system.
loadLocation :: LocationName -> Effect (Either GoError Location)
loadLocation (LocationName name) = loadLocationImpl Left Right name

foreign import loadLocationImpl
  :: forall r. (GoError -> r) -> (Location -> r) -> String -> Effect r

-- | A zone that is always the offset east of UTC, under the name.
fixedZone :: String -> Duration -> Location
fixedZone name offset = fixedZoneImpl name (inSeconds offset)
  where
  inSeconds (Duration count) = count / 1_000_000_000

foreign import fixedZoneImpl :: String -> Int -> Location

locationName :: Location -> LocationName
locationName place = LocationName (locationNameImpl place)

foreign import locationNameImpl :: Location -> String

-- | The location the time is shown in.
location :: Time -> Location
location moment = locationImpl moment

foreign import locationImpl :: Time -> Location

-- | The same instant, shown in the location, as Go's `In`.
foreign import inLocation :: Location -> Time -> Time

-- | The same instant, in UTC.
foreign import toUTC :: Time -> Time

-- | The same instant, in `local`.
foreign import toLocal :: Time -> Time

-- | The zone in effect at the time, where it is shown: `CEST` and two hours in Berlin in summer.
zone :: Time -> Zone
zone moment = zoneImpl made moment
  where
  made name offsetSeconds = { name, offset: seconds offsetSeconds }

foreign import zoneImpl :: (String -> Int -> Zone) -> Time -> Zone

nanoseconds :: Int -> Duration
nanoseconds = Duration

microseconds :: Int -> Duration
microseconds count = Duration (count * 1_000)

milliseconds :: Int -> Duration
milliseconds count = Duration (count * 1_000_000)

seconds :: Int -> Duration
seconds count = Duration (count * 1_000_000_000)

minutes :: Int -> Duration
minutes count = seconds (count * 60)

hours :: Int -> Duration
hours count = minutes (count * 60)

inNanoseconds :: Duration -> Int
inNanoseconds (Duration count) = count

-- | Whole microseconds, towards zero.
inMicroseconds :: Duration -> Int
inMicroseconds (Duration count) = count `quot` 1_000

-- | Whole milliseconds, towards zero.
inMilliseconds :: Duration -> Int
inMilliseconds (Duration count) = count `quot` 1_000_000

foreign import inSecondsImpl :: Int -> Number
foreign import inMinutesImpl :: Int -> Number
foreign import inHoursImpl :: Int -> Number

inSeconds :: Duration -> Number
inSeconds (Duration count) = inSecondsImpl count

inMinutes :: Duration -> Number
inMinutes (Duration count) = inMinutesImpl count

inHours :: Duration -> Number
inHours (Duration count) = inHoursImpl count

-- | Towards zero, to a multiple of the first duration, as Go's `Duration.Truncate`.
truncateDuration :: Duration -> Duration -> Duration
truncateDuration (Duration multiple) (Duration count) = Duration (truncateDurationImpl multiple count)

foreign import truncateDurationImpl :: Int -> Int -> Int

-- | To the nearest multiple of the first duration, halves away from zero, as Go's
-- | `Duration.Round`.
roundDuration :: Duration -> Duration -> Duration
roundDuration (Duration multiple) (Duration count) = Duration (roundDurationImpl multiple count)

foreign import roundDurationImpl :: Int -> Int -> Int

-- | The absolute value, as Go's `Duration.Abs`: the shortest `Duration` becomes the longest.
absDuration :: Duration -> Duration
absDuration (Duration count) = Duration (absDurationImpl count)

foreign import absDurationImpl :: Int -> Int

-- | Go's `ParseDuration`: a sign and numbers with units, `ns`, `us` (or `µs`), `ms`, `s`, `m` and
-- | `h`, such as `1h2m3.5s`, `-1.5h` or `300ms`.
parseDuration :: String -> Either GoError Duration
parseDuration text = parseDurationImpl Left (Right <<< Duration) text

foreign import parseDurationImpl
  :: forall r. (GoError -> r) -> (Int -> r) -> String -> r

-- | Go's `Duration.String`: `1h2m3.5s`, `1.5µs`, `0s`.
showDuration :: Duration -> String
showDuration (Duration count) = showDurationImpl count

foreign import showDurationImpl :: Int -> String

-- | For `Aff`'s `delay` and the rest of `datetime`, with fractions of a millisecond.
toMilliseconds :: Duration -> Milliseconds
toMilliseconds (Duration count) = Milliseconds (toMillisecondsImpl count)

foreign import toMillisecondsImpl :: Int -> Number

-- | To the nanosecond.
fromMilliseconds :: Milliseconds -> Duration
fromMilliseconds (Milliseconds count) = Duration (fromMillisecondsImpl count)

foreign import fromMillisecondsImpl :: Number -> Int

-- | Writes the time in its location in the layout, as Go's `Format`.
format :: Layout -> Time -> String
format (Layout pattern) moment = formatImpl pattern moment

foreign import formatImpl :: String -> Time -> String

-- | Reads a time written in the layout, as Go's `time.Parse`. Without a zone in the text, it's
-- | UTC; with an offset, it's in a fixed zone of that offset.
parse :: Layout -> String -> Either GoError Time
parse (Layout pattern) text = parseImpl Left Right pattern text

foreign import parseImpl
  :: forall r. (GoError -> r) -> (Time -> r) -> String -> String -> r

-- | `parse`, but a text without a zone is a wall clock in the location, as Go's
-- | `ParseInLocation`.
parseInLocation :: Layout -> Location -> String -> Either GoError Time
parseInLocation (Layout pattern) place text = parseInLocationImpl Left Right pattern place text

foreign import parseInLocationImpl
  :: forall r. (GoError -> r) -> (Time -> r) -> String -> Location -> String -> r

-- | `01/02 03:04:05PM '06 -0700`, Go's reference layout.
layout :: Layout
layout = Layout "01/02 03:04:05PM '06 -0700"

ansic :: Layout
ansic = Layout "Mon Jan _2 15:04:05 2006"

unixDate :: Layout
unixDate = Layout "Mon Jan _2 15:04:05 MST 2006"

rubyDate :: Layout
rubyDate = Layout "Mon Jan 02 15:04:05 -0700 2006"

rfc822 :: Layout
rfc822 = Layout "02 Jan 06 15:04 MST"

rfc822z :: Layout
rfc822z = Layout "02 Jan 06 15:04 -0700"

rfc850 :: Layout
rfc850 = Layout "Monday, 02-Jan-06 15:04:05 MST"

rfc1123 :: Layout
rfc1123 = Layout "Mon, 02 Jan 2006 15:04:05 MST"

rfc1123z :: Layout
rfc1123z = Layout "Mon, 02 Jan 2006 15:04:05 -0700"

-- | `2006-01-02T15:04:05Z07:00`
rfc3339 :: Layout
rfc3339 = Layout "2006-01-02T15:04:05Z07:00"

-- | `2006-01-02T15:04:05.999999999Z07:00`: the nanoseconds without trailing zeros.
rfc3339Nano :: Layout
rfc3339Nano = Layout "2006-01-02T15:04:05.999999999Z07:00"

-- | `3:04PM`
kitchen :: Layout
kitchen = Layout "3:04PM"

stamp :: Layout
stamp = Layout "Jan _2 15:04:05"

stampMilli :: Layout
stampMilli = Layout "Jan _2 15:04:05.000"

stampMicro :: Layout
stampMicro = Layout "Jan _2 15:04:05.000000"

stampNano :: Layout
stampNano = Layout "Jan _2 15:04:05.000000000"

-- | `2006-01-02 15:04:05`
dateTime :: Layout
dateTime = Layout "2006-01-02 15:04:05"

-- | `2006-01-02`
dateOnly :: Layout
dateOnly = Layout "2006-01-02"

-- | `15:04:05`
timeOnly :: Layout
timeOnly = Layout "15:04:05"

-- | Blocks the thread for the duration, as Go's `time.Sleep`.
sleep :: Duration -> IO Unit
sleep (Duration count) = IO (sleepImpl count)

foreign import sleepImpl :: Int -> Effect Unit

-- | Waits in the fiber for the duration, as `delay` does. Other fibers run meanwhile, and killing
-- | the fiber stops waiting.
sleepAff :: Duration -> Aff Unit
sleepAff duration = delay (toMilliseconds duration)

-- | Go's `time.After`: a channel that gets the time once the duration has passed, for
-- | `Go.IO.Select`.
after :: Duration -> IO (ReceiveChan Time)
after (Duration count) = IO (afterImpl count)

foreign import afterImpl :: Int -> Effect (ReceiveChan Time)

-- | Go's `time.AfterFunc`: runs the action on a thread of its own once the duration has passed,
-- | unless the timer is stopped first. Until then the program keeps running. An exception the
-- | action throws ends the program.
afterFunc :: Duration -> IO Unit -> Effect Timer
afterFunc (Duration count) action = afterFuncImpl count action

foreign import afterFuncImpl :: Int -> IO Unit -> Effect Timer

-- | Stops the timer. `true` if that kept its action from running, `false` if it already ran or
-- | the timer was stopped before.
foreign import stopTimer :: Timer -> Effect Boolean

-- | Runs the action once the duration has passed from now, instead of when it would have.
-- | `true` if it hadn't run yet. After it ran, or after `stopTimer`, it runs again.
resetTimer :: Duration -> Timer -> Effect Boolean
resetTimer (Duration count) timer = resetTimerImpl count timer

foreign import resetTimerImpl :: Int -> Timer -> Effect Boolean

-- | Go's `time.NewTicker`: ticks every time the duration has passed, until `stopTicker`. A slow
-- | receiver misses ticks rather than falling behind. Throws for a duration that isn't positive.
newTicker :: Duration -> Effect Ticker
newTicker (Duration count)
  | count <= 0 = throwException (error "Go.Time.newTicker: the duration must be positive")
  | otherwise = newTickerImpl count

foreign import newTickerImpl :: Int -> Effect Ticker

-- | The ticker's channel, Go's `ticker.C`, for `Go.IO.Select`.
foreign import ticks :: Ticker -> ReceiveChan Time

-- | Blocks the thread until the next tick, and returns its time.
nextTick :: Ticker -> IO Time
nextTick ticker = IO (nextTickImpl ticker)

foreign import nextTickImpl :: Ticker -> Effect Time

-- | Waits in the fiber until the next tick. Other fibers run meanwhile, and killing the fiber
-- | stops waiting.
nextTickAff :: Ticker -> Aff Time
nextTickAff ticker = makeAff \resolve -> do
  stopWaiting <- nextTickAffImpl ticker (received resolve)
  pure (effectCanceler stopWaiting)
  where
  received resolve tick = IO (resolve (Right tick))

foreign import nextTickAffImpl :: Ticker -> (Time -> IO Unit) -> Effect (Effect Unit)

foreign import stopTicker :: Ticker -> Effect Unit

-- | Ticks every time the duration has passed from now on. Throws for a duration that isn't
-- | positive.
resetTicker :: Duration -> Ticker -> Effect Unit
resetTicker (Duration count) ticker
  | count <= 0 = throwException (error "Go.Time.resetTicker: the duration must be positive")
  | otherwise = resetTickerImpl count ticker

foreign import resetTickerImpl :: Int -> Ticker -> Effect Unit

-- | The instant, to the nanosecond, in UTC.
fromInstant :: Instant -> Time
fromInstant moment = fromMillisecondsSinceEpochImpl (un Milliseconds (unInstant moment))

-- | The time, to the millisecond, rounded down. `Nothing` past the years `Instant` covers,
-- | -271820 to 275759.
toInstant :: Time -> Maybe Instant
toInstant moment = instant (Milliseconds (millisecondsSinceEpochImpl moment))

foreign import fromMillisecondsSinceEpochImpl :: Number -> Time
foreign import millisecondsSinceEpochImpl :: Time -> Number

-- | The date and time, read as UTC.
fromDateTime :: DateTime -> Time
fromDateTime wallClock = fromInstant (Instant.fromDateTime wallClock)

-- | The date and time in UTC, to the millisecond.
toDateTime :: Time -> Maybe DateTime
toDateTime moment = Instant.toDateTime <$> toInstant moment

-- | `Nothing` for an invalid date.
fromJSDate :: JSDate -> Maybe Time
fromJSDate jsDate
  | JSDate.isValid jsDate = Just (fromMillisecondsSinceEpochImpl (JSDate.getTime jsDate))
  | otherwise = Nothing

-- | To the millisecond, rounded down. An invalid date past the years a `JSDate` covers.
toJSDate :: Time -> JSDate
toJSDate moment = JSDate.fromTime (millisecondsSinceEpochImpl moment)
