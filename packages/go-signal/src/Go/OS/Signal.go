package ffi

import (
	"context"
	"os"
	"os/signal"
	"syscall"

	"github.com/i-am-the-slime/iris-go/eventloop"
)

// OSSignal is Go's os.Signal.
type OSSignal = os.Signal

// Listening stops listening for signals when called.
type Listening = func()

func StopListeningImpl(listening func()) { listening() }

var InterruptSignal os.Signal = os.Interrupt

var TerminateSignal os.Signal = syscall.SIGTERM

var HangupSignal os.Signal = syscall.SIGHUP

var QuitSignal os.Signal = syscall.SIGQUIT

var User1Signal os.Signal = syscall.SIGUSR1

var User2Signal os.Signal = syscall.SIGUSR2

func RaiseImpl(signal os.Signal) {
	if self, err := os.FindProcess(os.Getpid()); err == nil {
		self.Signal(signal)
	}
}

// AwaitImpl blocks until one of the signals arrives and returns it. No signals is a wait for
// nothing, forever.
func AwaitImpl[A any](signals []A, toOS func(A) os.Signal) A {
	channel, stop := notify(signals, toOS)
	defer stop()
	return which(signals, toOS, <-channel)
}

// AwaitWithImpl is AwaitImpl that gives up once the context is done.
func AwaitWithImpl[A, R any](ctx context.Context, signals []A, toOS func(A) os.Signal, cancelled R, received func(A) R) R {
	if ctx.Err() != nil {
		return cancelled
	}
	channel, stop := notify(signals, toOS)
	defer stop()
	select {
	case got := <-channel:
		return received(which(signals, toOS, got))
	case <-ctx.Done():
		return cancelled
	}
}

// AwaitAffImpl listens for the signals and hands the first one to received, on a goroutine of
// its own. The function it returns stops listening right away, if no signal came yet. Until
// either happens the program keeps running.
func AwaitAffImpl[A any](signals []A, toOS func(A) os.Signal, received func(A)) func() {
	ctx, cancel := context.WithCancel(context.Background())
	channel, stop := notify(signals, toOS)
	retire := eventloop.Hold()
	go func() {
		defer retire()
		select {
		case got := <-channel:
			stop()
			if ctx.Err() == nil {
				received(which(signals, toOS, got))
			}
		case <-ctx.Done():
		}
	}()
	return stoppingNow(stop, cancel)
}

// OnSignalImpl calls the handler for every one of the signals that arrives, one after another,
// on a goroutine of its own, until the function it returns is called. Listening alone doesn't
// keep the program running; a handler that runs does.
func OnSignalImpl[A any](signals []A, toOS func(A) os.Signal, handler func(A)) func() {
	ctx, cancel := context.WithCancel(context.Background())
	channel, stop := notify(signals, toOS)
	go func() {
		for {
			select {
			case got := <-channel:
				if ctx.Err() != nil {
					return
				}
				retire := eventloop.Hold()
				handler(which(signals, toOS, got))
				retire()
			case <-ctx.Done():
				return
			}
		}
	}()
	return stoppingNow(stop, cancel)
}

// stoppingNow stops relaying signals before it returns, so that a signal raised right after is
// no longer caught, and then ends the goroutine that waited for them.
func stoppingNow(stop func(), cancel context.CancelFunc) func() {
	return func() {
		stop()
		cancel()
	}
}

// NotifyContextImpl is signal.NotifyContext: a child of the parent that is done once one of the
// signals arrives. No signals is a plain context.WithCancel.
func NotifyContextImpl[A, R any](made func(context.Context) func(context.CancelFunc) R, parent context.Context, signals []A, toOS func(A) os.Signal) R {
	if len(signals) == 0 {
		child, cancel := context.WithCancel(parent)
		return made(child)(cancel)
	}
	child, stop := signal.NotifyContext(parent, osSignals(signals, toOS)...)
	return made(child)(stop)
}

// notify relays the signals to a new channel until the function it returns stops it. For no
// signals the channel stays empty: signal.Notify would relay every signal.
func notify[A any](signals []A, toOS func(A) os.Signal) (chan os.Signal, func()) {
	channel := make(chan os.Signal, 1)
	if len(signals) == 0 {
		return channel, func() {}
	}
	signal.Notify(channel, osSignals(signals, toOS)...)
	return channel, func() { signal.Stop(channel) }
}

func osSignals[A any](signals []A, toOS func(A) os.Signal) []os.Signal {
	converted := make([]os.Signal, len(signals))
	for index, each := range signals {
		converted[index] = toOS(each)
	}
	return converted
}

// which is the signal among the ones asked for that arrived. signal.Notify relays only those, so
// there always is one.
func which[A any](signals []A, toOS func(A) os.Signal, got os.Signal) A {
	for _, each := range signals {
		if toOS(each) == got {
			return each
		}
	}
	return signals[0]
}
