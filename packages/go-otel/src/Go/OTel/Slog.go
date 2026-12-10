package ffi

import (
	"context"
	"log/slog"

	"go.opentelemetry.io/otel/trace"
)

// WithTraceImpl is the logger with the context's trace and span ids on every record, or the logger
// itself outside any span.
func WithTraceImpl(ctx context.Context, logger *slog.Logger) *slog.Logger {
	span := trace.SpanContextFromContext(ctx)
	if !span.IsValid() {
		return logger
	}
	return logger.With(slog.String("trace_id", span.TraceID().String()), slog.String("span_id", span.SpanID().String()))
}
