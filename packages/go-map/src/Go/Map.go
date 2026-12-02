package ffi

import (
	"cmp"
	"maps"
	"slices"
)

// GoMap is Go's own map. Every read and write is an effect.
type GoMap[K cmp.Ordered, V any] = map[K]V

func NewImpl[K cmp.Ordered, V any](capacity int) map[K]V { return make(map[K]V, capacity) }

func LookupImpl[K cmp.Ordered, V, M any](just func(V) M, nothing M, key K, entries map[K]V) M {
	if value, found := entries[key]; found {
		return just(value)
	}
	return nothing
}

func MemberImpl[K cmp.Ordered, V any](key K, entries map[K]V) bool {
	_, found := entries[key]
	return found
}

func InsertImpl[K cmp.Ordered, V any](key K, value V, entries map[K]V) { entries[key] = value }

func DeleteImpl[K cmp.Ordered, V any](key K, entries map[K]V) { delete(entries, key) }

func SizeImpl[K cmp.Ordered, V any](entries map[K]V) int { return len(entries) }

func EntriesImpl[K cmp.Ordered, V, T any](pair func(K) func(V) T, entries map[K]V) []T {
	keys := slices.Collect(maps.Keys(entries))
	values := make([]V, len(keys))
	order := make([]keyed[K, V], len(keys))
	for read := range len(keys) {
		values[read] = entries[keys[read]]
		order[read] = keyed[K, V]{keys[read], read}
	}
	slices.SortFunc(order, byKey)
	sorted := make([]T, len(order))
	for at, entry := range order {
		sorted[at] = pair(entry.key)(values[entry.position])
	}
	return sorted
}

func KeysImpl[K cmp.Ordered, V any](entries map[K]V) []K {
	return slices.Sorted(maps.Keys(entries))
}

func ValuesImpl[K cmp.Ordered, V any](entries map[K]V) []V {
	keys := slices.Collect(maps.Keys(entries))
	values := make([]V, len(keys))
	order := make([]keyed[K, V], len(keys))
	for read := range len(keys) {
		values[read] = entries[keys[read]]
		order[read] = keyed[K, V]{keys[read], read}
	}
	slices.SortFunc(order, byKey)
	sorted := make([]V, len(order))
	for at, entry := range order {
		sorted[at] = values[entry.position]
	}
	return sorted
}

func FoldUnorderedImpl[K cmp.Ordered, V, A any](step func(A, K, V) A, start A, entries map[K]V) A {
	result := start
	for key, value := range entries {
		result = step(result, key, value)
	}
	return result
}

func ForEachUnorderedImpl[K cmp.Ordered, V any](visit func(K, V), entries map[K]V) {
	for key, value := range entries {
		visit(key, value)
	}
}

// keyed is a key and the position its value was read at. Entries and values read the values in
// the order Go keeps them and sort these, as looking each sorted key up instead jumps all over the
// map. It names V, which it does not hold, so that Iris sees what it carries belongs with the
// values and keeps V the values' own Go type.
type keyed[K, V any] struct {
	key      K
	position int
}

func byKey[K cmp.Ordered, V any](left, right keyed[K, V]) int {
	if left.key < right.key {
		return -1
	}
	if right.key < left.key {
		return 1
	}
	return 0
}
