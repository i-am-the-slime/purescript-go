package ffi

import (
	"context"
	"math"
	"sync"
	"time"

	"github.com/i-am-the-slime/iris-go/eventloop"
)

// Time is Go's time.Time.
type Time = time.Time

// LocationType is Go's *time.Location, the type of Location: the value location takes its name.
type LocationType = *time.Location

// Ticker is Go's *time.Ticker.
type Ticker = *time.Ticker

// Timer is a time.AfterFunc timer that keeps the program running while its function is due.
type Timer = *timer

func EqualImpl(one time.Time, other time.Time) bool { return one.Equal(other) }

func CompareImpl(one time.Time, other time.Time) int { return one.Compare(other) }

func ShowTimeImpl(moment time.Time) string { return moment.String() }

func Now() time.Time { return time.Now() }

func SinceImpl(moment time.Time) int { return int(time.Since(moment)) }

func UntilImpl(moment time.Time) int { return int(time.Until(moment)) }

func WithoutMonotonic(moment time.Time) time.Time { return moment.Round(0) }

func DateImpl(year, month, day, hour, minute, second, nanosecond int, location *time.Location) time.Time {
	return time.Date(year, time.Month(month), day, hour, minute, second, nanosecond, location)
}

var Zero time.Time

func IsZero(moment time.Time) bool { return moment.IsZero() }

func Unix(moment time.Time) int { return int(moment.Unix()) }

func UnixMilli(moment time.Time) int { return int(moment.UnixMilli()) }

func UnixMicro(moment time.Time) int { return int(moment.UnixMicro()) }

func UnixNano(moment time.Time) int { return int(moment.UnixNano()) }

func FromUnix(seconds int, nanoseconds int) time.Time {
	return time.Unix(int64(seconds), int64(nanoseconds))
}

func FromUnixMilli(milliseconds int) time.Time { return time.UnixMilli(int64(milliseconds)) }

func FromUnixMicro(microseconds int) time.Time { return time.UnixMicro(int64(microseconds)) }

func FromUnixNano(nanoseconds int) time.Time { return time.Unix(0, int64(nanoseconds)) }

func AddImpl(nanoseconds int, moment time.Time) time.Time {
	return moment.Add(time.Duration(nanoseconds))
}

func SubImpl(later time.Time, earlier time.Time) int { return int(later.Sub(earlier)) }

func AddDate(years int, months int, days int, moment time.Time) time.Time {
	return moment.AddDate(years, months, days)
}

func TruncateImpl(nanoseconds int, moment time.Time) time.Time {
	return moment.Truncate(time.Duration(nanoseconds))
}

func RoundImpl(nanoseconds int, moment time.Time) time.Time {
	return moment.Round(time.Duration(nanoseconds))
}

func Year(moment time.Time) int { return moment.Year() }

func MonthImpl(moment time.Time) int { return int(moment.Month()) }

func Day(moment time.Time) int { return moment.Day() }

func Hour(moment time.Time) int { return moment.Hour() }

func Minute(moment time.Time) int { return moment.Minute() }

func Second(moment time.Time) int { return moment.Second() }

func Nanosecond(moment time.Time) int { return moment.Nanosecond() }

func WeekdayImpl(moment time.Time) int { return int(moment.Weekday()) }

func YearDay(moment time.Time) int { return moment.YearDay() }

func IsoWeekImpl[R any](made func(int) func(int) R, moment time.Time) R {
	year, week := moment.ISOWeek()
	return made(year)(week)
}

var Utc *time.Location = time.UTC

var Local *time.Location = time.Local

func LoadLocationImpl[R any](failed func(error) R, loaded func(*time.Location) R, name string) R {
	location, err := time.LoadLocation(name)
	if err != nil {
		return failed(err)
	}
	return loaded(location)
}

func FixedZoneImpl(name string, offsetSeconds int) *time.Location {
	return time.FixedZone(name, offsetSeconds)
}

func LocationNameImpl(location *time.Location) string { return location.String() }

func LocationImpl(moment time.Time) *time.Location { return moment.Location() }

func InLocation(location *time.Location, moment time.Time) time.Time { return moment.In(location) }

func ToUTC(moment time.Time) time.Time { return moment.UTC() }

func ToLocal(moment time.Time) time.Time { return moment.Local() }

func ZoneImpl[R any](made func(string) func(int) R, moment time.Time) R {
	name, offset := moment.Zone()
	return made(name)(offset)
}

func InSecondsImpl(nanoseconds int) float64 { return time.Duration(nanoseconds).Seconds() }

func InMinutesImpl(nanoseconds int) float64 { return time.Duration(nanoseconds).Minutes() }

func InHoursImpl(nanoseconds int) float64 { return time.Duration(nanoseconds).Hours() }

func TruncateDurationImpl(multiple int, nanoseconds int) int {
	return int(time.Duration(nanoseconds).Truncate(time.Duration(multiple)))
}

func RoundDurationImpl(multiple int, nanoseconds int) int {
	return int(time.Duration(nanoseconds).Round(time.Duration(multiple)))
}

func AbsDurationImpl(nanoseconds int) int { return int(time.Duration(nanoseconds).Abs()) }

func ParseDurationImpl[R any](failed func(error) R, parsed func(int) R, text string) R {
	duration, err := time.ParseDuration(text)
	if err != nil {
		return failed(err)
	}
	return parsed(int(duration))
}

func ShowDurationImpl(nanoseconds int) string { return time.Duration(nanoseconds).String() }

func ToMillisecondsImpl(nanoseconds int) float64 {
	return float64(nanoseconds) / float64(time.Millisecond)
}

func FromMillisecondsImpl(milliseconds float64) int {
	return int(math.Round(milliseconds * float64(time.Millisecond)))
}

func FormatImpl(layout string, moment time.Time) string { return moment.Format(layout) }

func ParseImpl[R any](failed func(error) R, parsed func(time.Time) R, layout string, text string) R {
	moment, err := time.Parse(layout, text)
	if err != nil {
		return failed(err)
	}
	return parsed(moment)
}

func ParseInLocationImpl[R any](failed func(error) R, parsed func(time.Time) R, layout string, location *time.Location, text string) R {
	moment, err := time.ParseInLocation(layout, text, location)
	if err != nil {
		return failed(err)
	}
	return parsed(moment)
}

// FromMillisecondsSinceEpochImpl is the time the milliseconds after 1970 UTC, with their
// fraction to the nanosecond.
func FromMillisecondsSinceEpochImpl(milliseconds float64) time.Time {
	whole := math.Floor(milliseconds)
	fraction := math.Round((milliseconds - whole) * float64(time.Millisecond))
	return time.UnixMilli(int64(whole)).Add(time.Duration(fraction)).UTC()
}

// MillisecondsSinceEpochImpl is the time's whole milliseconds after 1970 UTC, rounded down.
func MillisecondsSinceEpochImpl(moment time.Time) float64 {
	return float64(moment.Unix())*1000 + float64(moment.Nanosecond()/int(time.Millisecond))
}

func SleepImpl(nanoseconds int) { time.Sleep(time.Duration(nanoseconds)) }

func AfterImpl(nanoseconds int) <-chan time.Time { return time.After(time.Duration(nanoseconds)) }

// timer counts its function's pending runs: each holds the program running until it ran or the
// timer stopped it. A reset after a run or a stop adds one.
type timer struct {
	mutex   sync.Mutex
	inner   *time.Timer
	retires []func()
}

// AfterFuncImpl calls the action on a goroutine of its own once the duration has passed.
func AfterFuncImpl(nanoseconds int, action func()) *timer {
	scheduled := &timer{}
	scheduled.mutex.Lock()
	defer scheduled.mutex.Unlock()
	scheduled.retires = append(scheduled.retires, eventloop.Hold())
	scheduled.inner = time.AfterFunc(time.Duration(nanoseconds), func() {
		defer scheduled.retireOne()
		action()
	})
	return scheduled
}

func StopTimer(scheduled *timer) bool {
	scheduled.mutex.Lock()
	defer scheduled.mutex.Unlock()
	stopped := scheduled.inner.Stop()
	if stopped {
		scheduled.popRetire()()
	}
	return stopped
}

func ResetTimerImpl(nanoseconds int, scheduled *timer) bool {
	scheduled.mutex.Lock()
	defer scheduled.mutex.Unlock()
	pending := scheduled.inner.Reset(time.Duration(nanoseconds))
	if !pending {
		scheduled.retires = append(scheduled.retires, eventloop.Hold())
	}
	return pending
}

func (scheduled *timer) retireOne() {
	scheduled.mutex.Lock()
	retire := scheduled.popRetire()
	scheduled.mutex.Unlock()
	retire()
}

// popRetire takes one pending run's retire. The caller holds the mutex.
func (scheduled *timer) popRetire() func() {
	last := len(scheduled.retires) - 1
	retire := scheduled.retires[last]
	scheduled.retires = scheduled.retires[:last]
	return retire
}

func NewTickerImpl(nanoseconds int) *time.Ticker { return time.NewTicker(time.Duration(nanoseconds)) }

func Ticks(ticker *time.Ticker) <-chan time.Time { return ticker.C }

func NextTickImpl(ticker *time.Ticker) time.Time { return <-ticker.C }

// NextTickAffImpl hands the next tick to received, on a goroutine of its own. The function it
// returns stops waiting, if no tick came yet. Until either happens the program keeps running.
func NextTickAffImpl(ticker *time.Ticker, received func(time.Time)) func() {
	ctx, cancel := context.WithCancel(context.Background())
	retire := eventloop.Hold()
	go func() {
		defer retire()
		select {
		case tick := <-ticker.C:
			if ctx.Err() == nil {
				received(tick)
			}
		case <-ctx.Done():
		}
	}()
	return cancel
}

func StopTicker(ticker *time.Ticker) { ticker.Stop() }

func ResetTickerImpl(nanoseconds int, ticker *time.Ticker) { ticker.Reset(time.Duration(nanoseconds)) }
