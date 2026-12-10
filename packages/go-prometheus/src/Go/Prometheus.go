package ffi

import (
	"context"
	"net/http"

	"github.com/prometheus/client_golang/prometheus"
	"github.com/prometheus/client_golang/prometheus/collectors"
	"github.com/prometheus/client_golang/prometheus/promhttp"
	otelprometheus "go.opentelemetry.io/otel/exporters/prometheus"
	sdkmetric "go.opentelemetry.io/otel/sdk/metric"
)

// Prometheus is a registry of its own, with OpenTelemetry's metrics in it.
type Prometheus = *prometheusMetrics

type prometheusMetrics struct {
	registry *prometheus.Registry
	reader   sdkmetric.Reader
	handler  http.Handler
}

// NewImpl is a registry with the OpenTelemetry exporter in it, and Go's runtime and the process's
// own metrics if asked for.
func NewImpl[R any](failed func(error) R, made func(Prometheus) R, runtime bool) R {
	registry := prometheus.NewRegistry()
	if runtime {
		registry.MustRegister(collectors.NewGoCollector(), collectors.NewProcessCollector(collectors.ProcessCollectorOpts{}))
	}
	exporter, err := otelprometheus.New(otelprometheus.WithRegisterer(registry))
	if err != nil {
		return failed(err)
	}
	handler := promhttp.HandlerFor(registry, promhttp.HandlerOpts{Registry: registry})
	return made(&prometheusMetrics{registry: registry, reader: exporter, handler: handler})
}

func MetricReaderImpl(metrics Prometheus) sdkmetric.Reader { return metrics.reader }

// MetricsImpl answers a scrape with the registry's metrics in Prometheus's text format.
func MetricsImpl(metrics Prometheus) func(http.ResponseWriter, *http.Request, context.Context) {
	return func(writer http.ResponseWriter, request *http.Request, _ context.Context) {
		metrics.handler.ServeHTTP(writer, request)
	}
}

func GoHandlerImpl(metrics Prometheus) http.Handler { return metrics.handler }
