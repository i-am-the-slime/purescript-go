package ffi

import (
	"context"

	"go.opentelemetry.io/otel"
	"go.opentelemetry.io/otel/attribute"
	"go.opentelemetry.io/otel/codes"
	"go.opentelemetry.io/otel/trace"
)

// Span is OpenTelemetry's trace.Span.
type Span = trace.Span

// scope names the instrumentation that starts the spans.
const scope = "github.com/i-am-the-slime/purescript-go/go-otel"

// StartSpanImpl starts a child of the context's span, or a root, and hands over the context that
// carries it.
func StartSpanImpl[R any](started func(context.Context) func(trace.Span) R, ctx context.Context, name string, attributes []attribute.KeyValue) R {
	// The tracer comes from the provider installed now, so a later setup takes over.
	child, span := otel.Tracer(scope).Start(ctx, name, trace.WithAttributes(attributes...))
	return started(child)(span)
}

func EndSpanImpl(span trace.Span) { span.End() }

// FailSpanImpl records the failure as OpenTelemetry's semantic conventions say: error.type on the
// span, an exception event with its type and message, and the span's status failed.
func FailSpanImpl(span trace.Span, kind string, message string) {
	span.SetAttributes(attribute.String("error.type", kind))
	span.AddEvent("exception", trace.WithAttributes(attribute.String("exception.type", kind), attribute.String("exception.message", message)))
	span.SetStatus(codes.Error, message)
}

func SpanFromContextImpl(ctx context.Context) trace.Span { return trace.SpanFromContext(ctx) }

func IsRecordingImpl(span trace.Span) bool { return span.IsRecording() }

func SetAttributesImpl(span trace.Span, attributes []attribute.KeyValue) {
	span.SetAttributes(attributes...)
}

func AddEventImpl(span trace.Span, name string, attributes []attribute.KeyValue) {
	span.AddEvent(name, trace.WithAttributes(attributes...))
}

func SetOkImpl(span trace.Span) { span.SetStatus(codes.Ok, "") }

func SetErrorImpl(span trace.Span, description string) { span.SetStatus(codes.Error, description) }

func RecordErrorImpl(span trace.Span, err error) {
	span.RecordError(err)
	span.SetStatus(codes.Error, err.Error())
}

func TraceIdImpl[R any](nothing R, just func(string) R, span trace.Span) R {
	context := span.SpanContext()
	if !context.HasTraceID() {
		return nothing
	}
	return just(context.TraceID().String())
}

func SpanIdImpl[R any](nothing R, just func(string) R, span trace.Span) R {
	context := span.SpanContext()
	if !context.HasSpanID() {
		return nothing
	}
	return just(context.SpanID().String())
}

// SpanNameImpl is the name of a span the SDK records; spans that only carry a remote parent's ids,
// or that no provider records, have none.
func SpanNameImpl[R any](nothing R, just func(string) R, span trace.Span) R {
	named, ok := span.(interface{ Name() string })
	if !ok || !span.IsRecording() {
		return nothing
	}
	return just(named.Name())
}

func SetNameImpl(span trace.Span, name string) { span.SetName(name) }
