package ffi

import (
	"context"
	"io"
	"log/slog"
	"os"
	"time"
)

// Logger is Go's *slog.Logger.
type Logger = *slog.Logger

// AttrType is Go's slog.Attr, Attr in PureScript, whose name the class method attr takes.
type AttrType = slog.Attr

func NewLoggerImpl(json bool, level int, toStdout bool, timestamps bool) *slog.Logger {
	var output io.Writer = os.Stderr
	if toStdout {
		output = os.Stdout
	}
	options := &slog.HandlerOptions{Level: slog.Level(level)}
	if !timestamps {
		options.ReplaceAttr = withoutTime
	}
	if json {
		return slog.New(slog.NewJSONHandler(output, options))
	}
	return slog.New(slog.NewTextHandler(output, options))
}

// withoutTime drops the record's own time, but not a time among its attributes.
func withoutTime(groups []string, attr slog.Attr) slog.Attr {
	if len(groups) == 0 && attr.Key == slog.TimeKey {
		return slog.Attr{}
	}
	return attr
}

func DefaultLoggerImpl() *slog.Logger { return slog.Default() }

func SetDefaultImpl(logger *slog.Logger) { slog.SetDefault(logger) }

func LogImpl(logger *slog.Logger, level int, message string, attrs []slog.Attr) {
	logger.LogAttrs(context.Background(), slog.Level(level), message, attrs...)
}

func WithImpl(attrs []slog.Attr, logger *slog.Logger) *slog.Logger {
	if len(attrs) == 0 {
		return logger
	}
	return slog.New(logger.Handler().WithAttrs(attrs))
}

func WithGroupImpl(name string, logger *slog.Logger) *slog.Logger { return logger.WithGroup(name) }

func EnabledImpl(level int, logger *slog.Logger) bool {
	return logger.Enabled(context.Background(), slog.Level(level))
}

func StringAttrImpl(key string, value string) slog.Attr { return slog.String(key, value) }

func IntAttrImpl(key string, value int) slog.Attr { return slog.Int(key, value) }

func NumberAttrImpl(key string, value float64) slog.Attr { return slog.Float64(key, value) }

func BooleanAttrImpl(key string, value bool) slog.Attr { return slog.Bool(key, value) }

func DurationAttrImpl(key string, milliseconds float64) slog.Attr {
	return slog.Duration(key, time.Duration(milliseconds*float64(time.Millisecond)))
}

func TimeAttrImpl(key string, millisecondsSinceEpoch float64) slog.Attr {
	return slog.Time(key, time.UnixMicro(int64(millisecondsSinceEpoch*1000)).UTC())
}

func ErrorAttrImpl(key string, err error) slog.Attr { return slog.Any(key, err) }

// OmittedAttr is the empty Attr, which handlers leave out.
var OmittedAttrImpl = slog.Attr{}

// ArrayAttrImpl holds the elements' values as a []any, which the JSON handler writes as an array
// and the text handler as [a b c]. A group among them becomes a map.
func ArrayAttrImpl(key string, elements []slog.Attr) slog.Attr {
	values := make([]any, len(elements))
	for index, element := range elements {
		values[index] = plain(element.Value)
	}
	return slog.Any(key, values)
}

func GroupAttrImpl(key string, attrs []slog.Attr) slog.Attr {
	return slog.Attr{Key: key, Value: slog.GroupValue(attrs...)}
}

// plain is the value as encoding/json would write it, with a group as a map of its attributes.
func plain(value slog.Value) any {
	if value.Kind() != slog.KindGroup {
		return value.Any()
	}
	fields := map[string]any{}
	for _, attr := range value.Group() {
		if attr.Key != "" {
			fields[attr.Key] = plain(attr.Value)
		}
	}
	return fields
}
