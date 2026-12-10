module Test.Go.TimeSpec where

import Prelude

import Data.Date.Component (Month(..), Weekday(..))
import Data.DateTime.Instant (instant)
import Data.DateTime.Instant as Instant
import Data.Either (Either(..), hush, isLeft)
import Data.JSDate as JSDate
import Data.Maybe (Maybe(..), maybe)
import Data.String (Pattern(..), contains)
import Data.Time.Duration (Milliseconds(..))
import Data.Tuple.Nested ((/\))
import Effect.Aff (Aff, forkAff, killFiber)
import Effect.Class (liftEffect)
import Effect.Exception (error, try)
import Go.IO (toAff)
import Go.IO.Chan (receive)
import Go.IO.Context (background, withTimeout)
import Go.IO.MVar (newEmptyMVar, putMVar, takeMVar, tryTakeMVar)
import Go.IO.Select (onDone, onReceive, select2)
import Go.Time (Duration(..), Layout(..), Location, LocationName(..), Time, dateOnly, rfc3339, timeOnly)
import Go.Time as Time
import Test.Go.Ticker (ticksWhile)
import Test.Spec (Spec, describe, it)
import Test.Spec.Assertions (fail, shouldEqual, shouldNotEqual, shouldSatisfy)

spec :: Spec Unit
spec = describe "Go.Time" do
  layoutSpec
  comparisonSpec
  durationSpec
  unixSpec
  componentSpec
  leapYearSpec
  daylightSavingTimeSpec
  monotonicSpec
  conversionSpec
  timerSpec

layoutSpec :: Spec Unit
layoutSpec = describe "layouts" do
  it "formats a time in its location" do
    Time.format rfc3339 november14 `shouldEqual` "2023-11-14T22:13:20Z"
    Time.format dateOnly november14 `shouldEqual` "2023-11-14"
    Time.format timeOnly november14 `shouldEqual` "22:13:20"
    Time.format (Layout "Jan 2, 2006 at 3:04pm") november14 `shouldEqual` "Nov 14, 2023 at 10:13pm"
    Time.format Time.rfc3339 (Time.inLocation (Time.fixedZone "Plus One" (Time.hours 1)) november14) `shouldEqual` "2023-11-14T23:13:20+01:00"

  it "has Go's standard layouts" do
    let moment = Time.add (Time.nanoseconds 123_456_000) november14
    Time.format Time.rfc3339Nano moment `shouldEqual` "2023-11-14T22:13:20.123456Z"
    Time.format Time.kitchen moment `shouldEqual` "10:13PM"
    Time.format Time.dateTime moment `shouldEqual` "2023-11-14 22:13:20"
    Time.format Time.ansic moment `shouldEqual` "Tue Nov 14 22:13:20 2023"
    Time.format Time.unixDate moment `shouldEqual` "Tue Nov 14 22:13:20 UTC 2023"
    Time.format Time.rfc1123 moment `shouldEqual` "Tue, 14 Nov 2023 22:13:20 UTC"
    Time.format Time.rfc1123z moment `shouldEqual` "Tue, 14 Nov 2023 22:13:20 +0000"
    Time.format Time.rfc822 moment `shouldEqual` "14 Nov 23 22:13 UTC"
    Time.format Time.rfc850 moment `shouldEqual` "Tuesday, 14-Nov-23 22:13:20 UTC"
    Time.format Time.stampMilli moment `shouldEqual` "Nov 14 22:13:20.123"
    Time.format Time.stampNano moment `shouldEqual` "Nov 14 22:13:20.123456000"
    Time.format Time.layout moment `shouldEqual` "11/14 10:13:20PM '23 +0000"

  it "parses what it formats" do
    hush (Time.parse rfc3339 "2023-11-14T22:13:20Z") `shouldEqual` Just november14
    hush (Time.parse rfc3339 "2023-11-14T23:13:20+01:00") `shouldEqual` Just november14
    (hush (Time.format rfc3339 <$> Time.parse rfc3339 "2023-11-14T23:13:20+01:00")) `shouldEqual` Just "2023-11-14T23:13:20+01:00"
    Time.parse dateOnly "14.11.2023" `shouldSatisfy` isLeft

  it "parses a wall clock in a location" do
    berlin <- zoneNamed "Europe/Berlin"
    (hush (Time.format rfc3339 <$> Time.parseInLocation Time.dateTime berlin "2023-07-01 12:00:00")) `shouldEqual` Just "2023-07-01T12:00:00+02:00"
    (hush (Time.toUTC <$> Time.parseInLocation Time.dateTime berlin "2023-12-01 12:00:00")) `shouldEqual` Just (Time.date (wallClock 2023 December 1 11 0 0) Time.utc)

comparisonSpec :: Spec Unit
comparisonSpec = describe "comparisons" do
  it "compares instants, not how they are shown" do
    tokyo <- zoneNamed "Asia/Tokyo"
    let inTokyo = Time.inLocation tokyo november14
    inTokyo `shouldEqual` november14
    Time.format rfc3339 inTokyo `shouldNotEqual` Time.format rfc3339 november14
    compare november14 (Time.add (Time.nanoseconds 1) november14) `shouldEqual` LT
    compare (Time.add (Time.seconds 1) inTokyo) november14 `shouldEqual` GT

  it "has Go's zero time" do
    Time.isZero Time.zero `shouldEqual` true
    Time.isZero november14 `shouldEqual` false
    Time.format rfc3339 Time.zero `shouldEqual` "0001-01-01T00:00:00Z"

durationSpec :: Spec Unit
durationSpec = describe "Duration" do
  it "shows like Go" do
    map Time.showDuration
      [ Duration 0
      , Duration 1
      , Time.nanoseconds 1_500
      , Time.microseconds 1_500
      , Time.hours 1 <> Time.minutes 2 <> Time.seconds 3 <> Time.milliseconds 500
      , Time.minutes 90
      , negate (Time.seconds 90)
      , Duration bottom
      ]
      `shouldEqual` [ "0s", "1ns", "1.5µs", "1.5ms", "1h2m3.5s", "1h30m0s", "-1m30s", "-2562047h47m16.854775808s" ]

  it "parses like Go" do
    hush (Time.parseDuration "1h2m3.5s") `shouldEqual` Just (Time.hours 1 + Time.minutes 2 + Time.milliseconds 3_500)
    hush (Time.parseDuration "-1.5h") `shouldEqual` Just (negate (Time.minutes 90))
    hush (Time.parseDuration "300ms") `shouldEqual` Just (Time.milliseconds 300)
    hush (Time.parseDuration "1us") `shouldEqual` hush (Time.parseDuration "1µs")
    hush (Time.parseDuration "0") `shouldEqual` Just mempty
    Time.parseDuration "" `shouldSatisfy` isLeft
    Time.parseDuration "1" `shouldSatisfy` isLeft
    Time.parseDuration "1d" `shouldSatisfy` isLeft

  it "rounds, truncates and measures" do
    let duration = Time.milliseconds 1_750
    Time.roundDuration (Time.seconds 1) duration `shouldEqual` Time.seconds 2
    Time.truncateDuration (Time.seconds 1) duration `shouldEqual` Time.seconds 1
    Time.roundDuration (Time.seconds 1) (negate (Time.milliseconds 1_500)) `shouldEqual` negate (Time.seconds 2)
    Time.absDuration (negate duration) `shouldEqual` duration
    Time.absDuration (Duration bottom) `shouldEqual` Duration top
    Time.inSeconds duration `shouldEqual` 1.75
    Time.inMinutes (Time.seconds 90) `shouldEqual` 1.5
    Time.inHours (Time.minutes 90) `shouldEqual` 1.5
    Time.inMilliseconds duration `shouldEqual` 1_750
    Time.inMilliseconds (negate (Time.microseconds 1_999)) `shouldEqual` -1
    Time.inMicroseconds duration `shouldEqual` 1_750_000
    Time.toMilliseconds (Time.microseconds 1_500) `shouldEqual` Milliseconds 1.5
    Time.fromMilliseconds (Milliseconds 1.5) `shouldEqual` Time.microseconds 1_500

unixSpec :: Spec Unit
unixSpec = describe "Unix time" do
  it "reads and makes Unix times" do
    Time.unix november14 `shouldEqual` 1_700_000_000
    Time.unixMilli november14 `shouldEqual` (1_700_000_000 * 1_000)
    Time.unixNano november14 `shouldEqual` (1_700_000_000 * 1_000_000_000)
    Time.fromUnixMilli (1_700_000_000 * 1_000 + 123) `shouldEqual` Time.add (Time.milliseconds 123) november14
    Time.fromUnixMicro (1_700_000_000 * 1_000_000) `shouldEqual` november14
    Time.fromUnixNano (1_700_000_000 * 1_000_000_000 + 7) `shouldEqual` Time.add (Duration 7) november14
    Time.nanosecond (Time.fromUnix 1_700_000_000 7) `shouldEqual` 7
    Time.unixMilli (Time.fromUnix (-1) 999_999_999) `shouldEqual` -1

componentSpec :: Spec Unit
componentSpec = describe "components" do
  it "reads the wall clock where the time is shown" do
    let moment = Time.add (Time.nanoseconds 42) november14
    [ Time.year moment, Time.day moment, Time.hour moment, Time.minute moment, Time.second moment, Time.nanosecond moment, Time.yearDay moment ]
      `shouldEqual` [ 2023, 14, 22, 13, 20, 42, 318 ]
    Time.month moment `shouldEqual` November
    Time.weekday moment `shouldEqual` Tuesday
    Time.weekday (Time.date (wallClock 2023 November 12 0 0 0) Time.utc) `shouldEqual` Sunday
    Time.hour (Time.inLocation (Time.fixedZone "Plus Three" (Time.hours 3)) moment) `shouldEqual` 1

  it "counts ISO weeks" do
    Time.isoWeek (Time.date (wallClock 2021 January 1 0 0 0) Time.utc) `shouldEqual` { year: 2020, week: 53 }
    Time.isoWeek (Time.date (wallClock 2024 December 30 0 0 0) Time.utc) `shouldEqual` { year: 2025, week: 1 }
    Time.isoWeek november14 `shouldEqual` { year: 2023, week: 46 }

  it "truncates and rounds a time" do
    let moment = Time.add (Time.milliseconds 1_600) november14
    Time.truncate (Time.seconds 1) moment `shouldEqual` Time.add (Time.seconds 1) november14
    Time.round (Time.seconds 1) moment `shouldEqual` Time.add (Time.seconds 2) november14
    Time.truncate (Time.hours 24) moment `shouldEqual` Time.date (wallClock 2023 November 14 0 0 0) Time.utc

  it "carries values out of range over" do
    Time.date (wallClock 2023 October 32 0 0 0) Time.utc `shouldEqual` Time.date (wallClock 2023 November 1 0 0 0) Time.utc
    Time.addDate 0 1 0 (Time.date (wallClock 2023 January 31 0 0 0) Time.utc) `shouldEqual` Time.date (wallClock 2023 March 3 0 0 0) Time.utc

  it "knows zones and locations" do
    Time.zone november14 `shouldEqual` { name: "UTC", offset: mempty }
    Time.zone (Time.inLocation (Time.fixedZone "XYZ" (negate (Time.minutes 210))) november14) `shouldEqual` { name: "XYZ", offset: negate (Time.minutes 210) }
    Time.locationName Time.utc `shouldEqual` LocationName "UTC"
    Time.locationName Time.local `shouldEqual` LocationName "Local"
    (Time.locationName <$> zoneNamed "America/New_York") >>= shouldEqual (LocationName "America/New_York")
    unknown <- Time.loadLocation (LocationName "Nowhere/Atlantis") # liftEffect
    unknown `shouldSatisfy` isLeft
    Time.locationName (Time.location (Time.toLocal november14)) `shouldEqual` LocationName "Local"

leapYearSpec :: Spec Unit
leapYearSpec = describe "leap years" do
  it "has February 29 every four years, but not in 1900, and in 2000" do
    map (\year -> Time.month (Time.date (wallClock year February 29 0 0 0) Time.utc)) [ 2024, 2023, 1900, 2000 ]
      `shouldEqual` [ February, March, March, February ]
    Time.yearDay (Time.date (wallClock 2024 December 31 0 0 0) Time.utc) `shouldEqual` 366
    Time.yearDay (Time.date (wallClock 2023 December 31 0 0 0) Time.utc) `shouldEqual` 365

  it "adds a year to February 29 by carrying over" do
    let leapDay = Time.date (wallClock 2024 February 29 12 0 0) Time.utc
    Time.addDate 1 0 0 leapDay `shouldEqual` Time.date (wallClock 2025 March 1 12 0 0) Time.utc
    Time.addDate 4 0 0 leapDay `shouldEqual` Time.date (wallClock 2028 February 29 12 0 0) Time.utc
    Time.sub (Time.date (wallClock 2024 March 1 0 0 0) Time.utc) (Time.date (wallClock 2024 February 28 0 0 0) Time.utc) `shouldEqual` Time.hours 48

daylightSavingTimeSpec :: Spec Unit
daylightSavingTimeSpec = describe "daylight saving time" do
  it "springs forward in Berlin" do
    berlin <- zoneNamed "Europe/Berlin"
    let lastWinterSecond = Time.date (wallClock 2024 March 31 1 59 59) berlin
    Time.zone lastWinterSecond `shouldEqual` { name: "CET", offset: Time.hours 1 }
    Time.format rfc3339 (Time.add (Time.seconds 1) lastWinterSecond) `shouldEqual` "2024-03-31T03:00:00+02:00"
    Time.zone (Time.add (Time.seconds 1) lastWinterSecond) `shouldEqual` { name: "CEST", offset: Time.hours 2 }
    Time.format rfc3339 (Time.date (wallClock 2024 March 31 2 30 0) berlin) `shouldEqual` "2024-03-31T03:30:00+02:00"
    dayLength berlin 2024 March 31 `shouldEqual` Time.hours 23

  it "falls back in Berlin" do
    berlin <- zoneNamed "Europe/Berlin"
    dayLength berlin 2024 October 27 `shouldEqual` Time.hours 25
    let noon = Time.date (wallClock 2024 October 26 12 0 0) berlin
    Time.format rfc3339 (Time.addDate 0 0 1 noon) `shouldEqual` "2024-10-27T12:00:00+01:00"
    Time.format rfc3339 (Time.add (Time.hours 24) noon) `shouldEqual` "2024-10-27T11:00:00+01:00"

  it "springs forward and falls back in New York" do
    newYork <- zoneNamed "America/New_York"
    let lastWinterSecond = Time.date (wallClock 2024 March 10 1 59 59) newYork
    Time.format rfc3339 (Time.add (Time.seconds 1) lastWinterSecond) `shouldEqual` "2024-03-10T03:00:00-04:00"
    Time.zone lastWinterSecond `shouldEqual` { name: "EST", offset: negate (Time.hours 5) }
    dayLength newYork 2024 March 10 `shouldEqual` Time.hours 23
    dayLength newYork 2024 November 3 `shouldEqual` Time.hours 25
    let firstHalfPastOne = Time.date (wallClock 2024 November 3 0 30 0) newYork # Time.add (Time.hours 1)
    let secondHalfPastOne = Time.add (Time.hours 1) firstHalfPastOne
    map (Time.format rfc3339) [ firstHalfPastOne, secondHalfPastOne ] `shouldEqual` [ "2024-11-03T01:30:00-04:00", "2024-11-03T01:30:00-05:00" ]

  it "starts the day at midnight where the time is" do
    newYork <- zoneNamed "America/New_York"
    Time.format rfc3339 (Time.startOfDay (Time.inLocation newYork november14)) `shouldEqual` "2023-11-14T00:00:00-05:00"

monotonicSpec :: Spec Unit
monotonicSpec = describe "the monotonic clock" do
  it "measures elapsed time" do
    started <- Time.now # liftEffect
    toAff (Time.sleep (Time.milliseconds 20))
    elapsed <- Time.since started # liftEffect
    elapsed `shouldSatisfy` (_ >= Time.milliseconds 20)
    left <- Time.until (Time.add (Time.seconds 10) started) # liftEffect
    left `shouldSatisfy` (_ < Time.seconds 10)

  it "is in what now returns, until it is taken out" do
    started <- Time.now # liftEffect
    show started `shouldSatisfy` contains (Pattern " m=+")
    show (Time.withoutMonotonic started) `shouldSatisfy` (not <<< contains (Pattern " m="))
    Time.withoutMonotonic started `shouldEqual` started

conversionSpec :: Spec Unit
conversionSpec = describe "conversions" do
  it "goes to and from Instant" do
    (Time.fromInstant <$> instant (Milliseconds 1_700_000_000_123.0)) `shouldEqual` Just (Time.add (Time.milliseconds 123) november14)
    (Time.fromInstant <$> instant (Milliseconds 1_700_000_000_000.5)) `shouldEqual` Just (Time.add (Time.microseconds 500) november14)
    Time.toInstant (Time.add (Time.microseconds 1_999) november14) `shouldEqual` instant (Milliseconds 1_700_000_000_001.0)
    Time.toInstant (Time.fromUnix (-1) 500_000_000) `shouldEqual` instant (Milliseconds (-500.0))
    Time.toInstant (Time.addDate 300_000 0 0 november14) `shouldEqual` Nothing

  it "goes to and from DateTime, in UTC" do
    berlin <- zoneNamed "Europe/Berlin"
    let inBerlin = Time.inLocation berlin november14
    (Time.fromDateTime <$> Time.toDateTime inBerlin) `shouldEqual` Just november14
    (Time.toDateTime inBerlin) `shouldEqual` (Instant.toDateTime <$> instant (Milliseconds 1_700_000_000_000.0))

  it "goes to and from JSDate" do
    let jsDate = Time.toJSDate november14
    JSDate.getTime jsDate `shouldEqual` 1_700_000_000_000.0
    Time.fromJSDate jsDate `shouldEqual` Just november14
    Time.fromJSDate (JSDate.fromTime (1.0 / 0.0)) `shouldEqual` Nothing
    JSDate.isValid (Time.toJSDate (Time.addDate 300_000 0 0 november14)) `shouldEqual` false

timerSpec :: Spec Unit
timerSpec = describe "timers" do
  it "lets other fibers run while a thread sleeps" do
    _ /\ ticks <- ticksWhile (toAff (Time.sleep (Time.milliseconds 500)))
    ticks `shouldSatisfy` (_ >= 5)

  it "sleeps in a fiber, until it is killed" do
    _ /\ ticks <- ticksWhile (Time.sleepAff (Time.milliseconds 300))
    ticks `shouldSatisfy` (_ >= 3)
    sleeper <- forkAff (Time.sleepAff (Time.hours 1))
    killFiber (error "woken") sleeper

  it "sends the time on the channel after the duration" do
    started <- Time.now # liftEffect
    fired <- toAff (Time.after (Time.milliseconds 20) >>= receive)
    (flip Time.sub started <$> fired) `shouldSatisfy` maybe false (_ >= Time.milliseconds 20)

  it "selects between a timer and a context" do
    winner <- toAff do
      context /\ _ <- withTimeout (Milliseconds 1_000.0) background
      firing <- Time.after (Time.milliseconds 10)
      select2 (onReceive firing \_ -> pure "timer") (onDone context (pure "context"))
    winner `shouldEqual` "timer"

  it "runs a function on its own thread after the duration" do
    done <- toAff newEmptyMVar
    _ <- Time.afterFunc (Time.milliseconds 10) (putMVar done "ran") # liftEffect
    toAff (takeMVar done) >>= shouldEqual "ran"

  it "stops and resets a timer" do
    done <- toAff newEmptyMVar
    stopped <- Time.afterFunc (Time.milliseconds 20) (putMVar done "stopped one ran") # liftEffect
    Time.stopTimer stopped # liftEffect >>= shouldEqual true
    Time.stopTimer stopped # liftEffect >>= shouldEqual false
    Time.resetTimer (Time.milliseconds 10) stopped # liftEffect >>= shouldEqual false
    toAff (takeMVar done) >>= shouldEqual "stopped one ran"
    toAff (Time.sleep (Time.milliseconds 40))
    toAff (tryTakeMVar done) >>= shouldEqual Nothing

  it "ticks until it is stopped" do
    ticker <- Time.newTicker (Time.milliseconds 10) # liftEffect
    first <- Time.nextTickAff ticker
    second <- toAff (Time.nextTick ticker)
    Time.sub second first `shouldSatisfy` (_ >= Time.milliseconds 5)
    waiting <- forkAff (Time.nextTickAff ticker)
    Time.stopTicker ticker # liftEffect
    toAff (Time.sleep (Time.milliseconds 30))
    killFiber (error "stopped") waiting
    third <- toAff (Time.after (Time.milliseconds 30) >>= \timeout -> select2 (onReceive (Time.ticks ticker) \_ -> pure "ticked") (onReceive timeout \_ -> pure "quiet"))
    third `shouldEqual` "quiet"

  it "won't tick every zero seconds" do
    zeroTicker <- try (Time.newTicker mempty) # liftEffect
    isLeft zeroTicker `shouldEqual` true
november14 :: Time
november14 = Time.date (wallClock 2023 November 14 22 13 20) Time.utc

wallClock :: Int -> Month -> Int -> Int -> Int -> Int -> Time.Date
wallClock year month day hour minute second = { year, month, day, hour, minute, second, nanosecond: 0 }

dayLength :: Location -> Int -> Month -> Int -> Duration
dayLength place year month day = Time.sub (Time.addDate 0 0 1 midnight) midnight
  where
  midnight = Time.date (wallClock year month day 0 0 0) place

zoneNamed :: String -> Aff Location
zoneNamed name = Time.loadLocation (LocationName name) # liftEffect >>= case _ of
  Right place -> pure place
  Left failure -> fail ("no zone " <> name <> ": " <> show failure) *> pure Time.utc
