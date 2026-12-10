package ffi

import (
	"context"
	"errors"

	"github.com/i-am-the-slime/iris-go/eventloop"
)

// AwaitDoneImpl hands why the context is done to done, on a goroutine of its own, once it is.
// The function it returns stops waiting, if it isn't yet. Until either happens the program keeps
// running.
func AwaitDoneImpl[R any](ctx context.Context, cancelled R, deadlineExceeded R, done func(R)) func() {
	retire := eventloop.Hold()
	stop := context.AfterFunc(ctx, func() {
		if errors.Is(ctx.Err(), context.DeadlineExceeded) {
			done(deadlineExceeded)
		} else {
			done(cancelled)
		}
		retire()
	})
	return func() {
		if stop() {
			retire()
		}
	}
}
