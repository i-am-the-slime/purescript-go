package ffi

import (
	"context"
	"time"

	"go.opentelemetry.io/otel/exporters/otlp/otlpmetric/otlpmetrichttp"
	"go.opentelemetry.io/otel/exporters/otlp/otlptrace/otlptracehttp"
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
	options := []otlptracehttp.Option{otlptracehttp.WithHeaders(headersOf(names, values))}
	if endpoint != "" {
		options = append(options, otlptracehttp.WithEndpoint(endpoint))
	}
	if insecure {
		options = append(options, otlptracehttp.WithInsecure())
	}
	exporter, err := otlptracehttp.New(context.Background(), options...)
	if err != nil {
		return failed(err)
	}
	return made(exporter)
}

// MetricsImpl exports metrics over OTLP every interval and at shutdown.
func MetricsImpl[R any](failed func(error) R, made func(sdkmetric.Reader) R, endpoint string, insecure bool, names []string, values []string, milliseconds float64) R {
	options := []otlpmetrichttp.Option{otlpmetrichttp.WithHeaders(headersOf(names, values))}
	if endpoint != "" {
		options = append(options, otlpmetrichttp.WithEndpoint(endpoint))
	}
	if insecure {
		options = append(options, otlpmetrichttp.WithInsecure())
	}
	exporter, err := otlpmetrichttp.New(context.Background(), options...)
	if err != nil {
		return failed(err)
	}
	return made(sdkmetric.NewPeriodicReader(exporter, sdkmetric.WithInterval(time.Duration(milliseconds*float64(time.Millisecond)))))
}
