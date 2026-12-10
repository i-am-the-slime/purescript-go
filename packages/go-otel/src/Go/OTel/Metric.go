package ffi

import (
	"context"
	"sync"

	"go.opentelemetry.io/otel"
	"go.opentelemetry.io/otel/attribute"
	"go.opentelemetry.io/otel/metric"
)

// InstrumentImpl is an instrument of one kind, made on its first use from the global meter
// provider, whichever provider setup has installed by then.
type InstrumentImpl = *instrument

const (
	counterKind = iota
	upDownCounterKind
	histogramKind
	gaugeKind
)

type instrument struct {
	kind        int
	name        string
	description string
	unit        string
	buckets     []float64
	made        sync.Once
	counter     metric.Float64Counter
	upDown      metric.Float64UpDownCounter
	histogram   metric.Float64Histogram
	gauge       metric.Float64Gauge
}

const scope = "github.com/i-am-the-slime/purescript-go/go-otel"

func MakeInstrumentImpl(kind int, name string, description string) InstrumentImpl {
	return &instrument{kind: kind, name: name, description: description}
}

func WithUnitImpl(unit string, original InstrumentImpl) InstrumentImpl {
	return &instrument{kind: original.kind, name: original.name, description: original.description, unit: unit, buckets: original.buckets}
}

func WithBucketsImpl(buckets []float64, original InstrumentImpl) InstrumentImpl {
	return &instrument{kind: original.kind, name: original.name, description: original.description, unit: original.unit, buckets: buckets}
}

// make creates the SDK instrument. The name was checked by the compiler, so an error is left to
// the SDK's own logging, which then hands out an instrument that records nothing.
func (made *instrument) make() {
	made.made.Do(func() {
		meter := otel.Meter(scope)
		switch made.kind {
		case counterKind:
			made.counter, _ = meter.Float64Counter(made.name, metric.WithDescription(made.description), metric.WithUnit(made.unit))
		case upDownCounterKind:
			made.upDown, _ = meter.Float64UpDownCounter(made.name, metric.WithDescription(made.description), metric.WithUnit(made.unit))
		case histogramKind:
			options := []metric.Float64HistogramOption{metric.WithDescription(made.description), metric.WithUnit(made.unit)}
			if made.buckets != nil {
				options = append(options, metric.WithExplicitBucketBoundaries(made.buckets...))
			}
			made.histogram, _ = meter.Float64Histogram(made.name, options...)
		case gaugeKind:
			made.gauge, _ = meter.Float64Gauge(made.name, metric.WithDescription(made.description), metric.WithUnit(made.unit))
		}
	})
}

// AddImpl adds to a counter or an up-down counter, with the context for its exemplars.
func AddImpl(ctx context.Context, made InstrumentImpl, value float64, attributes []attribute.KeyValue) {
	made.make()
	switch made.kind {
	case counterKind:
		made.counter.Add(ctx, value, metric.WithAttributes(attributes...))
	case upDownCounterKind:
		made.upDown.Add(ctx, value, metric.WithAttributes(attributes...))
	}
}

// RecordImpl records a value of a histogram, or the current value of a gauge.
func RecordImpl(ctx context.Context, made InstrumentImpl, value float64, attributes []attribute.KeyValue) {
	made.make()
	switch made.kind {
	case histogramKind:
		made.histogram.Record(ctx, value, metric.WithAttributes(attributes...))
	case gaugeKind:
		made.gauge.Record(ctx, value, metric.WithAttributes(attributes...))
	}
}
