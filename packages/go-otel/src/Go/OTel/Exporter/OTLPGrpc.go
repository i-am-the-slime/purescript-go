package ffi

import (
	"context"
	"time"

	"go.opentelemetry.io/otel/exporters/otlp/otlpmetric/otlpmetricgrpc"
	"go.opentelemetry.io/otel/exporters/otlp/otlptrace/otlptracegrpc"
	sdkmetric "go.opentelemetry.io/otel/sdk/metric"
	sdktrace "go.opentelemetry.io/otel/sdk/trace"
)

func headersOf(names []string, values []string) map[string]string {
	headers := make(map[string]string, len(names))
	for index, name := range names {
		headers[name] = values[index]
	}
	return headers
}

// SpansImpl exports spans over OTLP. An empty endpoint leaves it to OTEL_EXPORTER_OTLP_ENDPOINT
// and OTEL_EXPORTER_OTLP_TRACES_ENDPOINT, or the default, localhost.
func SpansImpl[R any](failed func(error) R, made func(sdktrace.SpanExporter) R, endpoint string, insecure bool, names []string, values []string) R {
	options := []otlptracegrpc.Option{otlptracegrpc.WithHeaders(headersOf(names, values))}
	if endpoint != "" {
		options = append(options, otlptracegrpc.WithEndpoint(endpoint))
	}
	if insecure {
		options = append(options, otlptracegrpc.WithInsecure())
	}
	exporter, err := otlptracegrpc.New(context.Background(), options...)
	if err != nil {
		return failed(err)
	}
	return made(exporter)
}

// MetricsImpl exports metrics over OTLP every interval and at shutdown.
func MetricsImpl[R any](failed func(error) R, made func(sdkmetric.Reader) R, endpoint string, insecure bool, names []string, values []string, milliseconds float64) R {
	options := []otlpmetricgrpc.Option{otlpmetricgrpc.WithHeaders(headersOf(names, values))}
	if endpoint != "" {
		options = append(options, otlpmetricgrpc.WithEndpoint(endpoint))
	}
	if insecure {
		options = append(options, otlpmetricgrpc.WithInsecure())
	}
	exporter, err := otlpmetricgrpc.New(context.Background(), options...)
	if err != nil {
		return failed(err)
	}
	return made(sdkmetric.NewPeriodicReader(exporter, sdkmetric.WithInterval(time.Duration(milliseconds*float64(time.Millisecond)))))
}
