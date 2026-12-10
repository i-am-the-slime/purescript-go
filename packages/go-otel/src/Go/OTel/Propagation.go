package ffi

import (
	"context"
	"net/http"
	"sort"
	"strings"

	"go.opentelemetry.io/otel"
	"go.opentelemetry.io/otel/propagation"
)

// RequestContextImpl is the request's context with the span context and baggage its headers carry,
// as the caller's span the server's spans continue.
func RequestContextImpl(request *http.Request) context.Context {
	return otel.GetTextMapPropagator().Extract(request.Context(), propagation.HeaderCarrier(request.Header))
}

// InjectImpl is the headers that carry the context's span context and baggage to another service,
// in the order of their names.
func InjectImpl[R any](header func(string) func(string) R, ctx context.Context) []R {
	carrier := propagation.MapCarrier{}
	otel.GetTextMapPropagator().Inject(ctx, carrier)
	names := carrier.Keys()
	sort.Strings(names)
	headers := make([]R, len(names))
	for index, name := range names {
		headers[index] = header(name)(carrier.Get(name))
	}
	return headers
}

// ExtractImpl is the context with the span context and baggage that the headers carry.
func ExtractImpl(parent context.Context, names []string, values []string) context.Context {
	carrier := propagation.MapCarrier{}
	for index, name := range names {
		carrier.Set(strings.ToLower(name), values[index])
	}
	return otel.GetTextMapPropagator().Extract(parent, carrier)
}
