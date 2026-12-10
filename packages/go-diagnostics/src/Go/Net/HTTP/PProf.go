package ffi

import (
	"context"
	"net/http"
	"net/http/pprof"
	"strings"
)

// ProfilesImpl serves Go's pprof profiles under /debug/pprof/, as net/http/pprof registers them:
// the index, cmdline, profile (CPU), symbol, trace, and the named ones (heap, goroutine, allocs,
// block, mutex, threadcreate).
var ProfilesImpl = func(writer http.ResponseWriter, request *http.Request, _ context.Context) {
	switch strings.TrimPrefix(request.URL.Path, "/debug/pprof/") {
	case "cmdline":
		pprof.Cmdline(writer, request)
	case "profile":
		pprof.Profile(writer, request)
	case "symbol":
		pprof.Symbol(writer, request)
	case "trace":
		pprof.Trace(writer, request)
	default:
		pprof.Index(writer, request)
	}
}
