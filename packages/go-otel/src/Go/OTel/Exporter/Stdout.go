package ffi

import (
	"os"
	"time"

	"go.opentelemetry.io/otel/exporters/stdout/stdoutmetric"
	"go.opentelemetry.io/otel/exporters/stdout/stdouttrace"
	sdkmetric "go.opentelemetry.io/otel/sdk/metric"
	sdktrace "go.opentelemetry.io/otel/sdk/trace"
)

func SpansImpl[R any](failed func(error) R, made func(sdktrace.SpanExporter) R, pretty bool) R {
	options := []stdouttrace.Option{stdouttrace.WithWriter(os.Stdout)}
	if pretty {
		options = append(options, stdouttrace.WithPrettyPrint())
	}
	exporter, err := stdouttrace.New(options...)
	if err != nil {
		return failed(err)
	}
	return made(exporter)
}

func MetricsImpl[R any](failed func(error) R, made func(sdkmetric.Reader) R, pretty bool, milliseconds float64) R {
	options := []stdoutmetric.Option{stdoutmetric.WithWriter(os.Stdout)}
	if pretty {
		options = append(options, stdoutmetric.WithPrettyPrint())
	}
	exporter, err := stdoutmetric.New(options...)
	if err != nil {
		return failed(err)
	}
	return made(sdkmetric.NewPeriodicReader(exporter, sdkmetric.WithInterval(time.Duration(milliseconds*float64(time.Millisecond)))))
}
