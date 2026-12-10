package ffi

import (
	"context"
	"crypto/tls"
	"io"
	"net"
	"net/http"
	"sort"
	"strings"
	"sync"
	"time"
	"unicode/utf8"

	"github.com/i-am-the-slime/iris-go/aff"
	"github.com/i-am-the-slime/iris-go/eventloop"
)

type Request = *http.Request

// ResponseType is what a handler answers with. Adding a header copies it. A response with a
// stream writes no body: it runs the stream once its headers are sent.
type ResponseType struct {
	status   int
	header   http.Header
	body     []byte
	stream   *eventStream
	takeOver TakeOverType
}

// eventStream is the producer of an event-stream response, and how often it pings.
type eventStream struct {
	produce func(EventSink)
	pings   time.Duration
}

type Server struct {
	server   *http.Server
	listener net.Listener
	retire   func()
	stopped  *sync.Once
}

type ClientResponse struct {
	status int
	header http.Header
	body   []byte
	url    string
}

// ListenAndServeImpl serves on the calling thread, as http.ListenAndServe does, and returns why
// the server stopped.
func ListenAndServeImpl(address string, handler func(*http.Request) ResponseType) error {
	return http.ListenAndServe(address, serve(handler, context.Background()))
}

// StartImpl listens and serves in the background, keeping the program running until
// ShutdownImpl.
func StartImpl[R any](failed func(error) R, started func(Server) R, address string, handler func(*http.Request) ResponseType) R {
	listener, err := net.Listen("tcp", address)
	if err != nil {
		return failed(err)
	}
	stopping, stop := context.WithCancel(context.Background())
	server := &http.Server{Handler: serve(handler, stopping)}
	server.RegisterOnShutdown(stop)
	running := Server{server: server, listener: listener, retire: eventloop.Hold(), stopped: &sync.Once{}}
	go server.Serve(listener)
	return started(running)
}

type GoHandlerType = http.Handler

// GoHandlerImpl is the handler as Go's http.Handler. Event streams on it end when their client
// goes, as nothing shuts it down.
func GoHandlerImpl(handler func(*http.Request) ResponseType) GoHandlerType {
	return serve(handler, context.Background())
}

func ServerAddressImpl(server Server) string { return server.listener.Addr().String() }

// ShutdownImpl stops listening and blocks the calling thread until the requests in flight are
// answered, as http.Server.Shutdown does.
func ShutdownImpl(server Server) {
	server.server.Shutdown(context.Background())
	server.stopped.Do(server.retire)
}

func MethodImpl(request *http.Request) string { return request.Method }

func PathImpl(request *http.Request) string { return request.URL.Path }

func QueryImpl[R any](missing R, found func(string) R, name string, request *http.Request) R {
	values, ok := request.URL.Query()[name]
	if !ok || len(values) == 0 {
		return missing
	}
	return found(values[0])
}

func HeaderImpl[R any](missing R, found func(string) R, name string, request *http.Request) R {
	values := request.Header.Values(name)
	if len(values) == 0 {
		return missing
	}
	return found(values[0])
}

func BodyImpl[R any](failed func(error) R, read func(string) R, request *http.Request) R {
	data, err := io.ReadAll(request.Body)
	if err != nil {
		return failed(err)
	}
	return read(text(data))
}

func BodyBytesImpl[R any](failed func(error) R, read func([]byte) R, request *http.Request) R {
	data, err := io.ReadAll(request.Body)
	if err != nil {
		return failed(err)
	}
	return read(data)
}

func ResponseImpl(status int, body string) ResponseType {
	return ResponseType{status: status, header: http.Header{}, body: []byte(body)}
}

func ResponseBytesImpl(status int, body []byte) ResponseType {
	return ResponseType{status: status, header: http.Header{}, body: body}
}

func WithHeaderImpl(name string, value string, response ResponseType) ResponseType {
	header := response.header.Clone()
	header.Add(name, value)
	response.header = header
	return response
}

type Header struct {
	Name  string
	Value string
}

type ClientRequest struct {
	Method  string
	Url     string
	Headers []Header
	Body    string
}

// SendImpl blocks the calling thread until the whole response is there, as http.Client.Do does.
func SendImpl[R any](failed func(error) R, received func(ClientResponse) R, outgoing ClientRequest) R {
	answer, err := exchange(outgoing)
	if err != nil {
		return failed(err)
	}
	return received(answer)
}

func exchange(outgoing ClientRequest) (ClientResponse, error) {
	return exchangeWith(http.DefaultClient, outgoing)
}

func exchangeWith(client *http.Client, outgoing ClientRequest) (ClientResponse, error) {
	request, err := http.NewRequest(outgoing.Method, outgoing.Url, strings.NewReader(outgoing.Body))
	if err != nil {
		return ClientResponse{}, err
	}
	for _, header := range outgoing.Headers {
		request.Header.Add(header.Name, header.Value)
	}
	answer, err := client.Do(request)
	if err != nil {
		return ClientResponse{}, err
	}
	defer answer.Body.Close()
	data, err := io.ReadAll(answer.Body)
	if err != nil {
		return ClientResponse{}, err
	}
	return ClientResponse{status: answer.StatusCode, header: answer.Header, body: data, url: answer.Request.URL.String()}, nil
}

func StatusImpl(response ClientResponse) int { return response.status }

func ResponseHeaderImpl[R any](missing R, found func(string) R, name string, response ClientResponse) R {
	values := response.header.Values(name)
	if len(values) == 0 {
		return missing
	}
	return found(values[0])
}

func ResponseHeadersImpl(response ClientResponse) []Header {
	names := make([]string, 0, len(response.header))
	for name := range response.header {
		names = append(names, name)
	}
	sort.Strings(names)
	headers := []Header{}
	for _, name := range names {
		for _, value := range response.header[name] {
			headers = append(headers, Header{Name: name, Value: value})
		}
	}
	return headers
}

func ResponseURLImpl(response ClientResponse) string { return response.url }

func ResponseBodyImpl(response ClientResponse) string { return text(response.body) }

func ResponseBodyBytesImpl(response ClientResponse) []byte { return response.body }

// serve calls the handler, an IO action, on each request's goroutine and waits there for the
// response. An event stream runs there too, until its producer is done, the client is gone or
// the server is stopping.
func serve(handler func(*http.Request) ResponseType, stopping context.Context) http.Handler {
	return http.HandlerFunc(func(writer http.ResponseWriter, request *http.Request) {
		response := handler(request)
		for name, values := range response.header {
			for _, value := range values {
				writer.Header().Add(name, value)
			}
		}
		if response.takeOver != nil {
			response.takeOver(writer, request, stopping)
			return
		}
		if response.stream != nil {
			streamEvents(writer, request, response.status, *response.stream, stopping)
			return
		}
		writer.WriteHeader(response.status)
		writer.Write(response.body)
	})
}

// RunHereImpl runs the Aff as a fiber on the calling goroutine and waits there for its result.
func RunHereImpl[A any](action func() A) A {
	return aff.RunHere(action)
}

// text decodes UTF-8, replacing each byte that is not part of a valid encoding with U+FFFD, as
// Go.Bytes.toString does.
func text(data []byte) string {
	if utf8.Valid(data) {
		return string(data)
	}
	var decoded strings.Builder
	for len(data) > 0 {
		character, width := utf8.DecodeRune(data)
		decoded.WriteRune(character)
		data = data[width:]
	}
	return decoded.String()
}

// EventSink is where an event-stream producer sends events: the open response of one client.
type EventSink = *eventSink

type eventSink struct {
	writer     io.Writer
	controller *http.ResponseController
	ctx        context.Context
	cancel     context.CancelFunc
	lock       sync.Mutex
}

// EventStreamImpl is a response that sends events as the producer hands them over.
func EventStreamImpl(produce func(EventSink)) ResponseType {
	return ResponseType{status: http.StatusOK, header: http.Header{}, stream: &eventStream{produce: produce}}
}

// WithPingsImpl makes an event stream send a comment every so many milliseconds, so that proxies
// and browsers keep a quiet stream open. Other responses stay as they are.
func WithPingsImpl(milliseconds float64, response ResponseType) ResponseType {
	if response.stream == nil {
		return response
	}
	pinging := *response.stream
	pinging.pings = time.Duration(milliseconds * float64(time.Millisecond))
	response.stream = &pinging
	return response
}

// streamEvents sends the headers at once, then runs the producer on this goroutine. Its context
// is done once the client hangs up or the server is stopping, and once the producer returns. A
// send from a thread the producer left behind then writes nothing, as net/http forbids writing
// after the handler returns.
func streamEvents(writer http.ResponseWriter, request *http.Request, status int, stream eventStream, stopping context.Context) {
	ctx, cancel := context.WithCancel(request.Context())
	stopWatching := context.AfterFunc(stopping, cancel)
	defer stopWatching()
	headers := writer.Header()
	headers.Set("Content-Type", "text/event-stream")
	headers.Set("Cache-Control", "no-cache")
	headers.Set("X-Accel-Buffering", "no")
	writer.WriteHeader(status)
	sink := &eventSink{writer: writer, controller: http.NewResponseController(writer), ctx: ctx, cancel: cancel}
	defer sink.close()
	if sink.controller.Flush() != nil {
		return
	}
	if stream.pings > 0 {
		pinged := make(chan struct{})
		go sink.ping(stream.pings, pinged)
		defer func() { <-pinged }()
		defer sink.close()
	}
	stream.produce(sink)
}

// close ends the stream, waiting for a write in progress.
func (sink *eventSink) close() {
	sink.lock.Lock()
	defer sink.lock.Unlock()
	sink.cancel()
}

// write sends the frame and flushes it, and says whether the client is still there.
func (sink *eventSink) write(frame []byte) bool {
	sink.lock.Lock()
	defer sink.lock.Unlock()
	if sink.ctx.Err() != nil {
		return false
	}
	if _, err := sink.writer.Write(frame); err != nil {
		return false
	}
	if err := sink.controller.Flush(); err != nil {
		return false
	}
	return sink.ctx.Err() == nil
}

func (sink *eventSink) ping(every time.Duration, pinged chan<- struct{}) {
	defer close(pinged)
	ticker := time.NewTicker(every)
	defer ticker.Stop()
	for {
		select {
		case <-sink.ctx.Done():
			return
		case <-ticker.C:
			if !sink.write([]byte(": ping\n\n")) {
				return
			}
		}
	}
}

// SendEventImpl sends an event with a name, the `event` an EventSource listens for.
func SendEventImpl(sink EventSink, name string, data string) bool {
	var frame strings.Builder
	frame.WriteString("event: ")
	frame.WriteString(oneLine(name))
	frame.WriteString("\n")
	writeData(&frame, data)
	return sink.write([]byte(frame.String()))
}

// SendDataImpl sends an event without a name, a `message` to an EventSource.
func SendDataImpl(sink EventSink, data string) bool {
	var frame strings.Builder
	writeData(&frame, data)
	return sink.write([]byte(frame.String()))
}

func PingImpl(sink EventSink) bool { return sink.write([]byte(": ping\n\n")) }

func StreamContextImpl(sink EventSink) context.Context { return sink.ctx }

// writeData writes a `data:` field for each line, ending the event with a blank line. CR, LF and
// CRLF all end a line, as they do for an EventSource.
func writeData(frame *strings.Builder, data string) {
	for _, line := range lines(data) {
		frame.WriteString("data: ")
		frame.WriteString(line)
		frame.WriteString("\n")
	}
	frame.WriteString("\n")
}

func lines(text string) []string {
	return strings.Split(strings.ReplaceAll(strings.ReplaceAll(text, "\r\n", "\n"), "\r", "\n"), "\n")
}

// oneLine drops line breaks from an event name, which would otherwise end its field.
func oneLine(text string) string {
	return strings.NewReplacer("\r", "", "\n", "").Replace(text)
}

// TakeOverType answers a request itself, with Go's writer and request, as another package does that
// upgrades it to a WebSocket. The context is done once the server is shutting down: http.Server's
// Shutdown neither closes nor waits for a connection that was hijacked.
type TakeOverType = func(http.ResponseWriter, *http.Request, context.Context)

// TakeOverImpl is a response that the function writes itself, once the response's headers are
// added to the writer's.
func TakeOverImpl(takeOver TakeOverType) ResponseType {
	return ResponseType{status: http.StatusOK, header: http.Header{}, takeOver: takeOver}
}

// TLSConfig is the TLS of a server or a client.
type TLSConfig = *tls.Config

// StartTLSImpl is StartImpl over TLS, the certificates from the config.
func StartTLSImpl[R any](failed func(error) R, started func(Server) R, config TLSConfig, address string, handler func(*http.Request) ResponseType) R {
	plain, err := net.Listen("tcp", address)
	if err != nil {
		return failed(err)
	}
	listener := tls.NewListener(plain, config)
	stopping, stop := context.WithCancel(context.Background())
	server := &http.Server{Handler: serve(handler, stopping), TLSConfig: config}
	server.RegisterOnShutdown(stop)
	running := Server{server: server, listener: listener, retire: eventloop.Hold(), stopped: &sync.Once{}}
	go server.Serve(listener)
	return started(running)
}

// SendWithTLSImpl is SendImpl with a client that speaks TLS as the config says: its trusted roots,
// its minimum version and its client certificate.
func SendWithTLSImpl[R any](failed func(error) R, received func(ClientResponse) R, config TLSConfig, outgoing ClientRequest) R {
	client := &http.Client{Transport: &http.Transport{TLSClientConfig: config, Proxy: http.ProxyFromEnvironment}}
	answer, err := exchangeWith(client, outgoing)
	if err != nil {
		return failed(err)
	}
	return received(answer)
}
