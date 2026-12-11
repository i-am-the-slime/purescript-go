package ffi

import (
	"context"
	"sync"
)

// Queue holds values in order, each with a weight, under one mutex. Putting a value that fits and
// taking one that's there cost a lock and no allocation; a goroutine that has to wait sleeps on a
// channel until the one that lets it go on wakes it. A put to a queue without capacity hands its
// value straight to a waiting take, as an unbuffered channel does.
type Queue[A any] = *queue[A]

type queue[A any] struct {
	lock     sync.Mutex
	items    []weighed[A]
	head     int
	weight   int
	capacity int
	givers   []*giver[A]
	takers   []*taker[A]
	spare    *taker[A]
	idle     []*giver[A]
}

type weighed[A any] struct {
	value  A
	weight int
}

// giver is a put that waits for room: its value is in the queue, or with a take, once done has a
// token. Givers are kept for later puts, so waiting allocates only while more puts wait than ever
// did before.
type giver[A any] struct {
	weighed[A]
	done chan struct{}
}

// taker is a take that waits: woken to look again, or, from a queue without capacity, handed a
// value directly.
type taker[A any] struct {
	wake   chan struct{}
	value  A
	handed bool
}

func NewQueueImpl[A any](capacity int) *queue[A] {
	return &queue[A]{capacity: max(capacity, 0)}
}

func (q *queue[A]) queued() int { return len(q.items) - q.head }

// fits tells whether a value of the weight may go in now: when the queue has room for it, or, as
// a value heavier than the whole capacity could otherwise never go in, when the queue is empty. A
// queue without capacity holds nothing.
func (q *queue[A]) fits(weight int) bool {
	if q.capacity == 0 {
		return false
	}
	return q.queued() == 0 || q.weight+weight <= q.capacity
}

func (q *queue[A]) push(item weighed[A]) {
	q.items = append(q.items, item)
	q.weight += item.weight
	if next := q.nextTaker(); next != nil {
		next.wake <- struct{}{}
	}
}

func (q *queue[A]) nextTaker() *taker[A] {
	if len(q.takers) == 0 {
		return nil
	}
	next := q.takers[0]
	q.takers[0] = nil
	q.takers = q.takers[1:]
	return next
}

func (q *queue[A]) pop() weighed[A] {
	item := q.items[q.head]
	q.items[q.head] = weighed[A]{}
	q.head++
	if q.head == len(q.items) {
		q.items = q.items[:0]
		q.head = 0
	}
	q.weight -= item.weight
	return item
}

func (q *queue[A]) nextGiver() *giver[A] {
	next := q.givers[0]
	q.givers[0] = nil
	q.givers = q.givers[1:]
	return next
}

// admitGivers moves waiting puts into the queue, first come first, while they fit.
func (q *queue[A]) admitGivers() {
	for len(q.givers) > 0 && q.fits(q.givers[0].weight) {
		next := q.nextGiver()
		q.push(next.weighed)
		next.done <- struct{}{}
	}
}

func PutImpl[A any](ctx context.Context, q *queue[A], weight int, value A) bool {
	if ctx.Err() != nil {
		return false
	}
	q.lock.Lock()
	if len(q.givers) == 0 {
		if q.fits(weight) {
			q.push(weighed[A]{value, weight})
			q.lock.Unlock()
			return true
		}
		if q.capacity == 0 {
			if next := q.nextTaker(); next != nil {
				next.value = value
				next.handed = true
				q.lock.Unlock()
				next.wake <- struct{}{}
				return true
			}
		}
	}
	waiting := q.idleGiver()
	waiting.weighed = weighed[A]{value, weight}
	q.givers = append(q.givers, waiting)
	q.lock.Unlock()
	select {
	case <-waiting.done:
		q.lock.Lock()
		q.keepGiver(waiting)
		q.lock.Unlock()
		return true
	case <-ctx.Done():
		q.lock.Lock()
		defer q.lock.Unlock()
		for index, other := range q.givers {
			if other == waiting {
				q.givers = append(q.givers[:index], q.givers[index+1:]...)
				q.keepGiver(waiting)
				return false
			}
		}
		<-waiting.done
		q.keepGiver(waiting)
		return true
	}
}

// takeReady takes the first value if one is there, or, from a queue without capacity, the value
// of the first waiting put.
func (q *queue[A]) takeReady() (A, bool) {
	if q.queued() > 0 {
		item := q.pop()
		q.admitGivers()
		return item.value, true
	}
	if q.capacity == 0 && len(q.givers) > 0 {
		next := q.nextGiver()
		next.done <- struct{}{}
		return next.value, true
	}
	var none A
	return none, false
}

func TakeImpl[A, R any](cancelled R, taken func(A) R, ctx context.Context, q *queue[A]) R {
	q.lock.Lock()
	if value, ok := q.takeReady(); ok {
		q.lock.Unlock()
		return taken(value)
	}
	waiting := q.spare
	q.spare = nil
	if waiting == nil {
		waiting = &taker[A]{wake: make(chan struct{}, 1)}
	}
	for {
		q.takers = append(q.takers, waiting)
		q.lock.Unlock()
		select {
		case <-waiting.wake:
			q.lock.Lock()
			if waiting.handed {
				return handedTo(q, waiting, taken)
			}
			if value, ok := q.takeReady(); ok {
				q.spare = waiting
				q.lock.Unlock()
				return taken(value)
			}
		case <-ctx.Done():
			q.lock.Lock()
			if q.forgetTaker(waiting) {
				q.spare = waiting
				q.lock.Unlock()
				return cancelled
			}
			// Woken on its way out: it takes a value handed to it, and passes a wake-up on.
			<-waiting.wake
			if waiting.handed {
				return handedTo(q, waiting, taken)
			}
			if next := q.nextTaker(); next != nil {
				next.wake <- struct{}{}
			}
			q.spare = waiting
			q.lock.Unlock()
			return cancelled
		}
	}
}

// handedTo takes the value a put handed to the waiting take, with the queue locked, and unlocks it.
func handedTo[A, R any](q *queue[A], waiting *taker[A], taken func(A) R) R {
	value := waiting.value
	var none A
	waiting.value = none
	waiting.handed = false
	q.spare = waiting
	q.lock.Unlock()
	return taken(value)
}

// forgetTaker removes a waiting take that nothing has woken yet, and says whether it was there.
func (q *queue[A]) forgetTaker(waiting *taker[A]) bool {
	for index, other := range q.takers {
		if other == waiting {
			q.takers = append(q.takers[:index], q.takers[index+1:]...)
			return true
		}
	}
	return false
}

func TryTakeImpl[A, R any](empty R, taken func(A) R, q *queue[A]) R {
	q.lock.Lock()
	value, ok := q.takeReady()
	q.lock.Unlock()
	if ok {
		return taken(value)
	}
	return empty
}

func WeightImpl[A any](q *queue[A]) int {
	q.lock.Lock()
	defer q.lock.Unlock()
	return q.weight
}

func CapacityImpl[A any](q *queue[A]) int { return q.capacity }

func (q *queue[A]) idleGiver() *giver[A] {
	if last := len(q.idle) - 1; last >= 0 {
		kept := q.idle[last]
		q.idle[last] = nil
		q.idle = q.idle[:last]
		return kept
	}
	return &giver[A]{done: make(chan struct{}, 1)}
}

func (q *queue[A]) keepGiver(done *giver[A]) {
	done.weighed = weighed[A]{}
	q.idle = append(q.idle, done)
}
