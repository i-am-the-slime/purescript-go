package ffi

import (
	"errors"
	"slices"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/BurntSushi/toml"
	"github.com/i-am-the-slime/iris-go/object"
)

// ParseImpl reads a TOML document as the Foreign that JSON.parse would make of the same data:
// tables are objects with their keys in the order the text has them, integers Ints, floats
// Numbers, and dates and times their RFC 3339 text: an offset date-time with its offset, a local
// one without, a local date just the date and a local time just the time.
func ParseImpl[R any](failed func(int) func(int) func(string) R, parsed func(any) R, text string) R {
	var document map[string]any
	metadata, err := toml.Decode(text, &document)
	if err != nil {
		var parseError toml.ParseError
		if errors.As(err, &parseError) {
			line, column := position(text, parseError.Position.Start)
			return failed(line)(column)(parseError.Message)
		}
		return failed(0)(0)(err.Error())
	}
	order := map[string]int{}
	for i, key := range metadata.Keys() {
		path := keyPath(key)
		if _, seen := order[path]; !seen {
			order[path] = i
		}
	}
	return parsed(tomlValue(order, "", document))
}

// position is the line and column of a byte of the text, both counted from 1, the column in
// characters. The parser's own line counts a line break it stopped at as the next line's.
func position(text string, offset int) (line int, column int) {
	offset = min(max(offset, 0), len(text))
	before := text[:offset]
	lineStart := strings.LastIndexByte(before, '\n') + 1
	return strings.Count(before, "\n") + 1, utf8.RuneCountInString(before[lineStart:]) + 1
}

// keyPath is a key's dotted path, with each part quoted so that a dot inside one can't make it
// another key's.
func keyPath(key toml.Key) string {
	var path strings.Builder
	for _, part := range key {
		path.WriteString(`"` + strings.ReplaceAll(part, `"`, `\"`) + `".`)
	}
	return path.String()
}

func tomlValue(order map[string]int, path string, value any) any {
	switch v := value.(type) {
	case map[string]any:
		return table(order, path, v)
	case []map[string]any:
		elements := make([]any, len(v))
		for i, element := range v {
			elements[i] = table(order, path, element)
		}
		return elements
	case []any:
		elements := make([]any, len(v))
		for i, element := range v {
			elements[i] = tomlValue(order, path, element)
		}
		return elements
	case int64:
		return int(v)
	case time.Time:
		return moment(v)
	}
	return value
}

// table is an object of the table's keys in the order the text has them. An array of tables
// shares its keys' paths between its tables, so they come in the order of their first use.
func table(order map[string]int, path string, entries map[string]any) any {
	keys := make([]string, 0, len(entries))
	for key := range entries {
		keys = append(keys, key)
	}
	pathOf := func(key string) string { return path + `"` + strings.ReplaceAll(key, `"`, `\"`) + `".` }
	slices.SortFunc(keys, func(a, b string) int {
		positionA, knownA := order[pathOf(a)]
		positionB, knownB := order[pathOf(b)]
		switch {
		case knownA && knownB && positionA != positionB:
			return positionA - positionB
		case knownA != knownB:
			if knownA {
				return -1
			}
			return 1
		}
		return strings.Compare(a, b)
	})
	values := make([]any, len(keys))
	for i, key := range keys {
		values[i] = tomlValue(order, pathOf(key), entries[key])
	}
	return object.FromEntries(keys, values)
}

func moment(value time.Time) string {
	switch value.Location().String() {
	case "datetime-local":
		return value.Format("2006-01-02T15:04:05.999999999")
	case "date-local":
		return value.Format(time.DateOnly)
	case "time-local":
		return value.Format("15:04:05.999999999")
	}
	return value.Format(time.RFC3339Nano)
}
