package ffi

import (
	"errors"
	"io"
	"math"
	"math/big"
	"strconv"
	"strings"
	"time"

	"github.com/i-am-the-slime/iris-go/object"
	"gopkg.in/yaml.v3"
)

// ParseDocumentsImpl reads every document of the stream, each as the Foreign that JSON.parse
// would make of the same data: mappings are objects in the order of their keys, integers Ints,
// or Numbers when an Int can't hold them, timestamps their RFC 3339 text, and an alias the value
// of its anchor. A merge key (<<) adds the keys of its mappings that the mapping doesn't have.
func ParseDocumentsImpl[R any](failed func(int) func(string) R, parsed func([]any) R, text string) R {
	decoder := yaml.NewDecoder(strings.NewReader(text))
	documents := []any{}
	for {
		var document yaml.Node
		err := decoder.Decode(&document)
		if errors.Is(err, io.EOF) {
			return parsed(documents)
		}
		if err != nil {
			line, message := lineOf(err.Error())
			return failed(line)(message)
		}
		converter := converter{aliased: map[*yaml.Node]any{}}
		value, failure := converter.convert(&document)
		if failure != nil {
			return failed(failure.line)(failure.message)
		}
		documents = append(documents, value)
	}
}

// lineOf splits yaml.v3's "yaml: line 3: did not find expected key" into its line, 0 when it
// names none, and the rest. yaml.v3 counts the lines of its scanner's errors from 1 but those of
// its parser's from 0, so a parser's error gets one added.
func lineOf(text string) (int, string) {
	text = strings.TrimPrefix(text, "yaml: ")
	line, message := 0, text
	if rest, ok := strings.CutPrefix(text, "line "); ok {
		if number, rest, ok := strings.Cut(rest, ": "); ok {
			if numbered, err := strconv.Atoi(number); err == nil {
				line, message = numbered, rest
			}
		}
	}
	if parserProblems[message] {
		line++
	}
	return line, message
}

// parserProblems are the problems yaml.v3's parser, rather than its scanner, reports.
var parserProblems = map[string]bool{
	"did not find expected '-' indicator":    true,
	"did not find expected ',' or ']'":       true,
	"did not find expected ',' or '}'":       true,
	"did not find expected <document start>": true,
	"did not find expected <stream-start>":   true,
	"did not find expected key":              true,
	"did not find expected node content":     true,
	"found duplicate %TAG directive":         true,
	"found duplicate %YAML directive":        true,
	"found incompatible YAML document":       true,
	"found undefined tag handle":             true,
}

type failure struct {
	line    int
	message string
}

type converter struct {
	// aliased holds each anchored node's value, made once however often it is aliased, so that
	// a document of nested aliases stays as small as its text.
	aliased map[*yaml.Node]any
}

func (c converter) convert(node *yaml.Node) (any, *failure) {
	switch node.Kind {
	case yaml.DocumentNode:
		if len(node.Content) == 0 {
			return nil, nil
		}
		return c.convert(node.Content[0])
	case yaml.AliasNode:
		return c.alias(node.Alias)
	case yaml.SequenceNode:
		return c.sequence(node)
	case yaml.MappingNode:
		return c.mapping(node)
	}
	return scalar(node)
}

func (c converter) alias(anchored *yaml.Node) (any, *failure) {
	if value, ok := c.aliased[anchored]; ok {
		return value, nil
	}
	value, failure := c.convert(anchored)
	if failure == nil {
		c.aliased[anchored] = value
	}
	return value, failure
}

func (c converter) sequence(node *yaml.Node) (any, *failure) {
	elements := make([]any, len(node.Content))
	for i, element := range node.Content {
		value, failure := c.convert(element)
		if failure != nil {
			return nil, failure
		}
		elements[i] = value
	}
	return elements, nil
}

// entries are a mapping's keys in order, each with its last value.
type entries struct {
	keys     []string
	values   []any
	position map[string]int
}

func (e *entries) set(key string, value any, override bool) {
	if at, ok := e.position[key]; ok {
		if override {
			e.values[at] = value
		}
		return
	}
	e.position[key] = len(e.keys)
	e.keys = append(e.keys, key)
	e.values = append(e.values, value)
}

func (c converter) mapping(node *yaml.Node) (any, *failure) {
	own := &entries{position: map[string]int{}}
	keyLines := map[string]int{}
	var merged []*yaml.Node
	for i := 0; i+1 < len(node.Content); i += 2 {
		key, valueNode := node.Content[i], node.Content[i+1]
		if key.Kind == yaml.ScalarNode && key.ShortTag() == "!!merge" {
			merged = append(merged, valueNode)
			continue
		}
		if key.Kind != yaml.ScalarNode && key.Kind != yaml.AliasNode {
			return nil, &failure{key.Line, "a mapping key must be a scalar"}
		}
		text := keyText(key)
		if first, repeated := keyLines[text]; repeated {
			return nil, &failure{key.Line, "mapping key " + strconv.Quote(text) + " already defined at line " + strconv.Itoa(first)}
		}
		keyLines[text] = key.Line
		value, failure := c.convert(valueNode)
		if failure != nil {
			return nil, failure
		}
		own.set(text, value, true)
	}
	for _, source := range merged {
		if failure := c.merge(own, source); failure != nil {
			return nil, failure
		}
	}
	return object.FromEntries(own.keys, own.values), nil
}

// merge adds the keys of a merge key's mapping, or of each mapping in its sequence, the earlier
// ones first, that the mapping doesn't have.
func (c converter) merge(into *entries, source *yaml.Node) *failure {
	resolved := source
	if resolved.Kind == yaml.AliasNode {
		resolved = resolved.Alias
	}
	switch resolved.Kind {
	case yaml.MappingNode:
		value, failure := c.convert(source)
		if failure != nil {
			return failure
		}
		table := value.(objectTable)
		for i, key := range table.Keys {
			into.set(key, table.Vals[i], false)
		}
		return nil
	case yaml.SequenceNode:
		for _, element := range resolved.Content {
			target := element
			if target.Kind == yaml.AliasNode {
				target = target.Alias
			}
			if target.Kind != yaml.MappingNode {
				return &failure{element.Line, "a merge key takes a mapping or a sequence of mappings"}
			}
			if failure := c.merge(into, element); failure != nil {
				return failure
			}
		}
		return nil
	}
	return &failure{source.Line, "a merge key takes a mapping or a sequence of mappings"}
}

type objectTable = *struct {
	Index object.Index
	Ints  int
	Keys  []string
	Vals  []any
}

func keyText(key *yaml.Node) string {
	if key.Kind == yaml.AliasNode {
		return keyText(key.Alias)
	}
	return key.Value
}

func scalar(node *yaml.Node) (any, *failure) {
	switch node.ShortTag() {
	case "!!null":
		return nil, nil
	case "!!bool":
		var value bool
		if err := node.Decode(&value); err != nil {
			return nil, &failure{node.Line, err.Error()}
		}
		return value, nil
	case "!!int":
		return integer(node)
	case "!!float":
		var value float64
		if err := node.Decode(&value); err != nil {
			return nil, &failure{node.Line, err.Error()}
		}
		return value, nil
	case "!!timestamp":
		var moment time.Time
		if err := node.Decode(&moment); err != nil {
			return node.Value, nil
		}
		if isDate(node.Value) {
			return moment.Format(time.DateOnly), nil
		}
		return moment.Format(time.RFC3339Nano), nil
	}
	return node.Value, nil
}

// integer is an Int, or the nearest Number to one an Int can't hold.
func integer(node *yaml.Node) (any, *failure) {
	var value int64
	if err := node.Decode(&value); err == nil {
		return int(value), nil
	}
	digits := strings.ReplaceAll(node.Value, "_", "")
	whole, ok := new(big.Int).SetString(digits, 0)
	if !ok {
		return nil, &failure{node.Line, "not an integer: " + node.Value}
	}
	number, _ := new(big.Float).SetInt(whole).Float64()
	if math.IsInf(number, 0) {
		return nil, &failure{node.Line, "integer out of range: " + node.Value}
	}
	return number, nil
}

func isDate(text string) bool {
	_, err := time.Parse(time.DateOnly, text)
	return err == nil
}

// NullImpl is null as a Foreign.
var NullImpl any = nil
