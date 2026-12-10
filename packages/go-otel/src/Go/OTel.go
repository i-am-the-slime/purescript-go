package ffi

import (
	"context"
	"errors"

	"go.opentelemetry.io/otel"
	"go.opentelemetry.io/otel/attribute"
	"go.opentelemetry.io/otel/propagation"
	sdkmetric "go.opentelemetry.io/otel/sdk/metric"
	"go.opentelemetry.io/otel/sdk/resource"
	sdktrace "go.opentelemetry.io/otel/sdk/trace"
)

// Telemetry is the tracer and meter providers setup installed as OpenTelemetry's globals.
type Telemetry = *telemetry

type telemetry struct {
	tracers *sdktrace.TracerProvider
	meters  *sdkmetric.MeterProvider
}

// SpanExporter is an exporter with how its spans reach it: in batches, or one at a time as each
// ends, which tests and the console want.
type SpanExporter = *spanExporter

type spanExporter struct {
	exporter sdktrace.SpanExporter
	batched  bool
}

// MetricReader is the SDK's metric.Reader: a periodic reader around an exporter, a manual reader
// for tests, or Prometheus's.
type MetricReader = sdkmetric.Reader

// RawSpanExporter is an SDK exporter before it is batched or synced.
type RawSpanExporter = sdktrace.SpanExporter

// SamplerImpl is the SDK's Sampler.
type SamplerImpl = sdktrace.Sampler

// AttributeType is attribute.KeyValue, Attribute in PureScript, whose name the class method attribute takes.
type AttributeType = attribute.KeyValue

// BatchedSpansImpl hands the exporter its spans in batches, as production wants.
func BatchedSpansImpl(exporter sdktrace.SpanExporter) SpanExporter {
	return &spanExporter{exporter: exporter, batched: true}
}

// SyncedSpansImpl hands the exporter each span as it ends.
func SyncedSpansImpl(exporter sdktrace.SpanExporter) SpanExporter {
	return &spanExporter{exporter: exporter, batched: false}
}

var AlwaysOnImpl sdktrace.Sampler = sdktrace.AlwaysSample()

var AlwaysOffImpl sdktrace.Sampler = sdktrace.NeverSample()

func RatioImpl(fraction float64) sdktrace.Sampler { return sdktrace.TraceIDRatioBased(fraction) }

func ParentBasedImpl(root sdktrace.Sampler) sdktrace.Sampler { return sdktrace.ParentBased(root) }

// SetupImpl builds the providers for the service and its resource attributes, and installs them
// and the W3C trace context and baggage propagators as OpenTelemetry's globals.
func SetupImpl[R any](failed func(error) R, done func(Telemetry) R, service string, sampler sdktrace.Sampler, spans []SpanExporter, readers []sdkmetric.Reader, attributes []attribute.KeyValue) R {
	described, err := resource.Merge(resource.Default(), resource.NewSchemaless(append([]attribute.KeyValue{attribute.String("service.name", service)}, attributes...)...))
	if err != nil {
		return failed(err)
	}
	traceOptions := []sdktrace.TracerProviderOption{sdktrace.WithResource(described), sdktrace.WithSampler(sampler)}
	for _, spans := range spans {
		if spans.batched {
			traceOptions = append(traceOptions, sdktrace.WithBatcher(spans.exporter))
		} else {
			traceOptions = append(traceOptions, sdktrace.WithSyncer(spans.exporter))
		}
	}
	metricOptions := []sdkmetric.Option{sdkmetric.WithResource(described)}
	for _, reader := range readers {
		metricOptions = append(metricOptions, sdkmetric.WithReader(reader))
	}
	installed := &telemetry{tracers: sdktrace.NewTracerProvider(traceOptions...), meters: sdkmetric.NewMeterProvider(metricOptions...)}
	otel.SetTracerProvider(installed.tracers)
	otel.SetMeterProvider(installed.meters)
	otel.SetTextMapPropagator(propagation.NewCompositeTextMapPropagator(propagation.TraceContext{}, propagation.Baggage{}))
	return done(installed)
}

// ShutdownImpl flushes what the exporters still hold and stops them, giving up once the context
// is done.
func ShutdownImpl[R any](failed func(error) R, done R, ctx context.Context, installed Telemetry) R {
	if err := errors.Join(installed.tracers.Shutdown(ctx), installed.meters.Shutdown(ctx)); err != nil {
		return failed(err)
	}
	return done
}

// ForceFlushImpl exports what the exporters hold, without stopping them.
func ForceFlushImpl[R any](failed func(error) R, done R, ctx context.Context, installed Telemetry) R {
	if err := errors.Join(installed.tracers.ForceFlush(ctx), installed.meters.ForceFlush(ctx)); err != nil {
		return failed(err)
	}
	return done
}

func StringAttributeImpl(key string, value string) attribute.KeyValue {
	return attribute.String(key, value)
}

func IntAttributeImpl(key string, value int) attribute.KeyValue { return attribute.Int(key, value) }

func NumberAttributeImpl(key string, value float64) attribute.KeyValue {
	return attribute.Float64(key, value)
}

func BooleanAttributeImpl(key string, value bool) attribute.KeyValue {
	return attribute.Bool(key, value)
}

func StringsAttributeImpl(key string, values []string) attribute.KeyValue {
	return attribute.StringSlice(key, values)
}

func IntsAttributeImpl(key string, values []int) attribute.KeyValue {
	return attribute.IntSlice(key, values)
}

func NumbersAttributeImpl(key string, values []float64) attribute.KeyValue {
	return attribute.Float64Slice(key, values)
}

func BooleansAttributeImpl(key string, values []bool) attribute.KeyValue {
	return attribute.BoolSlice(key, values)
}
