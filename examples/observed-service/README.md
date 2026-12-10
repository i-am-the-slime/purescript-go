# observed-service

A web service you can see into. It says `moin`, and every request leaves a trace, metrics and logs
that point at each other.

What it uses:

- `Go.OTel`'s `setup`, with spans printed to standard output by `Go.OTel.Exporter.Stdout` and
  metrics read by `Go.Prometheus`
- `withSpan` and `@~` from `Go.OTel.Trace` for the spans, in a `ReaderT Context IO` that starts
  from `requestContext`, so a request's spans continue its caller's trace
- a `Counter` and a `Histogram` from `Go.OTel.Metric`, their names checked by the compiler, and
  attributes of the service's own types: a `GuestName` newtype derives `ToAttributeValue`
- `withCurrentTrace` from `Go.OTel.Slog`, so a log line names its trace and span
- `/metrics` for Prometheus, `/healthz` and `/readyz` from `Go.Net.HTTP.Health`, and
  `/debug/pprof/` from `Go.Net.HTTP.PProf`

## Running it

It's part of this repository's workspace, so run it from the top:

```bash
googoo run -p observed-service
```

In another terminal, pretend to be a caller that is already in a trace:

```bash
curl 'localhost:8080/?name=Mark' -H 'traceparent: 00-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-01'
```

```
moin Mark
```

The service logs the greeting with the caller's trace id, and prints its spans, `greet` a child of
the caller's span and `compose greeting` a child of `greet`:

```
level=INFO msg=greeted trace_id=4bf92f3577b34da6a3ce929d0e0e4736 span_id=75ae0ec0caa1d3ea guest=Mark
{"Name":"greet","SpanContext":{"TraceID":"4bf92f3577b34da6a3ce929d0e0e4736","SpanID":"75ae0ec0caa1d3ea",…},"Parent":{…,"SpanID":"00f067aa0ba902b7",…,"Remote":true},…}
```

And for the orchestrator and Prometheus:

```
$ curl localhost:8080/readyz
{"status":"ok","ready":true,"checks":{}}
$ curl -s localhost:8080/metrics | grep ^greetings_total
greetings_total{guest="Mark",otel_scope_name="github.com/i-am-the-slime/purescript-go/go-otel",…} 1
```

To send the spans to a collector instead, swap `Stdout.spans` for `OTLPHttp.spans
OTLPHttp.defaultOptions` and `synced` for `batched`: it then follows the standard
`OTEL_EXPORTER_OTLP_*` environment variables.
