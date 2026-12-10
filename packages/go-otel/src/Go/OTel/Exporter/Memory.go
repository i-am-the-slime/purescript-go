package ffi

import (
	"context"

	"go.opentelemetry.io/otel/attribute"
	"go.opentelemetry.io/otel/codes"
	sdkmetric "go.opentelemetry.io/otel/sdk/metric"
	"go.opentelemetry.io/otel/sdk/metric/metricdata"
	sdktrace "go.opentelemetry.io/otel/sdk/trace"
	"go.opentelemetry.io/otel/sdk/trace/tracetest"
)

// MemorySpans keeps finished spans in memory.
type MemorySpans = *tracetest.InMemoryExporter

// FinishedSpan is a span as it ended.
type FinishedSpan = tracetest.SpanStub

// MemoryMetrics is a reader that collects when asked.
type MemoryMetrics = *sdkmetric.ManualReader

func NewMemorySpansImpl() MemorySpans { return tracetest.NewInMemoryExporter() }

func SpanExporterImpl(spans MemorySpans) sdktrace.SpanExporter { return spans }

func FinishedSpansImpl(spans MemorySpans) []tracetest.SpanStub { return spans.GetSpans() }

func ResetImpl(spans MemorySpans) { spans.Reset() }

func NameImpl(span tracetest.SpanStub) string { return span.Name }

func TraceIdImpl(span tracetest.SpanStub) string { return span.SpanContext.TraceID().String() }

func SpanIdImpl(span tracetest.SpanStub) string { return span.SpanContext.SpanID().String() }

func ParentSpanIdImpl[R any](nothing R, just func(string) R, span tracetest.SpanStub) R {
	if !span.Parent.HasSpanID() {
		return nothing
	}
	return just(span.Parent.SpanID().String())
}

func IsRemoteParentImpl(span tracetest.SpanStub) bool { return span.Parent.IsRemote() }

// StatusImpl is "Unset", "Ok" or "Error", and the description of an error.
func StatusImpl[R any](status func(string) func(string) R, span tracetest.SpanStub) R {
	switch span.Status.Code {
	case codes.Ok:
		return status("Ok")("")
	case codes.Error:
		return status("Error")(span.Status.Description)
	}
	return status("Unset")("")
}

func AttributeImpl[R any](nothing R, just func(string) R, key string, span tracetest.SpanStub) R {
	return lookup(nothing, just, key, span.Attributes)
}

func EventNamesImpl(span tracetest.SpanStub) []string {
	names := make([]string, len(span.Events))
	for index, event := range span.Events {
		names[index] = event.Name
	}
	return names
}

func lookup[R any](nothing R, just func(string) R, key string, attributes []attribute.KeyValue) R {
	for _, found := range attributes {
		if string(found.Key) == key {
			return just(found.Value.Emit())
		}
	}
	return nothing
}

func NewMemoryMetricsImpl() MemoryMetrics { return sdkmetric.NewManualReader() }

func MetricReaderImpl(metrics MemoryMetrics) sdkmetric.Reader { return metrics }

// ValueImpl is the total of a counter's or up-down counter's points, the last value of a gauge,
// or the number of a histogram's measurements, over every set of attributes.
func ValueImpl[R any](failed func(error) R, nothing R, just func(float64) R, name string, metrics MemoryMetrics) R {
	var collected metricdata.ResourceMetrics
	if err := metrics.Collect(context.Background(), &collected); err != nil {
		return failed(err)
	}
	for _, scope := range collected.ScopeMetrics {
		for _, found := range scope.Metrics {
			if found.Name != name {
				continue
			}
			switch data := found.Data.(type) {
			case metricdata.Sum[float64]:
				total := 0.0
				for _, point := range data.DataPoints {
					total += point.Value
				}
				return just(total)
			case metricdata.Gauge[float64]:
				if len(data.DataPoints) == 0 {
					return nothing
				}
				return just(data.DataPoints[len(data.DataPoints)-1].Value)
			case metricdata.Histogram[float64]:
				count := 0.0
				for _, point := range data.DataPoints {
					count += float64(point.Count)
				}
				return just(count)
			}
		}
	}
	return nothing
}
