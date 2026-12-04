package ffi

import (
	"time"

	"github.com/i-am-the-slime/iris-go/eventloop"
)

func FormatImpl(layout string, milliseconds float64) string {
	return time.UnixMilli(int64(milliseconds)).UTC().Format(layout)
}

func ParseImpl[R any](failed func(error) R, parsed func(float64) R, layout string, text string) R {
	moment, err := time.Parse(layout, text)
	if err != nil {
		return failed(err)
	}
	return parsed(float64(moment.UnixMilli()))
}

// SleepImpl sleeps without the event loop's lock, so Aff fibers run meanwhile.
func SleepImpl(milliseconds float64) {
	eventloop.Unlocked(func() { time.Sleep(time.Duration(milliseconds * float64(time.Millisecond))) })
}
