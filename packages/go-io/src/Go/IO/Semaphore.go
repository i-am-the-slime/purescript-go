package ffi

import (
	"context"
	"sync"
)

// Semaphore counts free units under a mutex. A waiter sleeps on a channel that the next release
// closes, so taking units that are free costs a lock and no allocation, and only a waiter makes a
// channel.
type Semaphore = *weighted

type weighted struct {
	lock    sync.Mutex
	free    int
	size    int
	changed chan struct{}
}

func NewSemaphoreImpl(units int) *weighted {
	return &weighted{free: units, size: units}
}

func AcquireImpl(ctx context.Context, s *weighted, units int) bool {
	for {
		if ctx.Err() != nil {
			return false
		}
		s.lock.Lock()
		if s.free >= units {
			s.free -= units
			s.lock.Unlock()
			return true
		}
		if s.changed == nil {
			s.changed = make(chan struct{})
		}
		changed := s.changed
		s.lock.Unlock()
		select {
		case <-changed:
		case <-ctx.Done():
			return false
		}
	}
}

func TryAcquireImpl(s *weighted, units int) bool {
	s.lock.Lock()
	defer s.lock.Unlock()
	if s.free < units {
		return false
	}
	s.free -= units
	return true
}

func ReleaseImpl(s *weighted, units int) {
	s.lock.Lock()
	s.free += units
	if s.changed != nil {
		close(s.changed)
		s.changed = nil
	}
	s.lock.Unlock()
}

func SizeImpl(s *weighted) int { return s.size }
