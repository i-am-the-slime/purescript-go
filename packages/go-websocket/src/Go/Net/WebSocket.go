package ffi

import (
	"context"
	"errors"
	"net"
	"net/http"
	"strings"
	"sync"
	"unicode/utf8"

	"github.com/coder/websocket"
)

// Connection is a coder/websocket connection and a context that is done once it is closed.
type Connection = *connection

type connection struct {
	conn    *websocket.Conn
	ctx     context.Context
	cancel  context.CancelFunc
	closing sync.Once
}

func newConnection(conn *websocket.Conn) *connection {
	ctx, cancel := context.WithCancel(context.Background())
	return &connection{conn: conn, ctx: ctx, cancel: cancel}
}

// UpgradeImpl accepts the WebSocket and runs the handler on the request's goroutine, an IO thread.
// It closes the connection once the handler returns, and with StatusGoingAway once the server
// is stopping.
func UpgradeImpl(subprotocols []string, originPatterns []string, handle func(*connection)) func(http.ResponseWriter, *http.Request, context.Context) {
	return func(writer http.ResponseWriter, request *http.Request, stopping context.Context) {
		conn, err := websocket.Accept(writer, request, &websocket.AcceptOptions{Subprotocols: subprotocols, OriginPatterns: originPatterns})
		if err != nil {
			return
		}
		accepted := newConnection(conn)
		stopWatching := context.AfterFunc(stopping, func() {
			accepted.close(websocket.StatusGoingAway, "server shutting down")
		})
		defer stopWatching()
		defer accepted.close(websocket.StatusNormalClosure, "")
		handle(accepted)
	}
}

func DialImpl[R any](failed func(error) R, dialed func(*connection) R, ctx context.Context, url string, subprotocols []string, headerNames []string, headerValues []string) R {
	header := http.Header{}
	for index, name := range headerNames {
		header.Add(name, headerValues[index])
	}
	conn, _, err := websocket.Dial(ctx, url, &websocket.DialOptions{Subprotocols: subprotocols, HTTPHeader: header})
	if err != nil {
		return failed(err)
	}
	return dialed(newConnection(conn))
}

func ReceiveImpl[R any](text func(string) R, binary func([]byte) R, closed func(int) func(string) R, cancelled R, broken func(error) R, ctx context.Context, c *connection) R {
	kind, data, err := c.conn.Read(ctx)
	if err != nil {
		c.cancel()
		return ended(closed, cancelled, broken, ctx, err)
	}
	if kind == websocket.MessageText {
		return text(validText(data))
	}
	return binary(data)
}

func SendImpl[R any](sent R, closed func(int) func(string) R, cancelled R, broken func(error) R, ctx context.Context, c *connection, isText bool, data []byte) R {
	kind := websocket.MessageBinary
	if isText {
		kind = websocket.MessageText
	}
	if err := c.conn.Write(ctx, kind, data); err != nil {
		return ended(closed, cancelled, broken, ctx, err)
	}
	return sent
}

func PingImpl[R any](ponged R, closed func(int) func(string) R, cancelled R, broken func(error) R, ctx context.Context, c *connection) R {
	if err := c.conn.Ping(ctx); err != nil {
		return ended(closed, cancelled, broken, ctx, err)
	}
	return ponged
}

// CloseImpl closes once: a second close, or one after the other side closed, does nothing.
func CloseImpl[R any](failed func(error) R, done R, code int, reason string, c *connection) R {
	if err := c.close(websocket.StatusCode(code), reason); err != nil {
		return failed(err)
	}
	return done
}

func (c *connection) close(code websocket.StatusCode, reason string) error {
	var err error
	c.closing.Do(func() {
		err = c.conn.Close(code, reason)
		c.cancel()
		if errors.Is(err, net.ErrClosed) || websocket.CloseStatus(err) != -1 {
			err = nil
		}
	})
	return err
}

func SubprotocolImpl[R any](none R, agreed func(string) R, c *connection) R {
	if protocol := c.conn.Subprotocol(); protocol != "" {
		return agreed(protocol)
	}
	return none
}

func SetReadLimitImpl(limit int, c *connection) { c.conn.SetReadLimit(int64(limit)) }

func ConnectionContextImpl(c *connection) context.Context { return c.ctx }

// ended tells a close, from either side, from a context that was done and from a broken
// connection.
func ended[R any](closed func(int) func(string) R, cancelled R, broken func(error) R, ctx context.Context, err error) R {
	var closeError websocket.CloseError
	switch {
	case errors.As(err, &closeError):
		return closed(int(closeError.Code))(closeError.Reason)
	case ctx.Err() != nil:
		return cancelled
	}
	return broken(err)
}

// validText replaces each byte that is not part of valid UTF-8 with U+FFFD, as Go.Bytes.toString
// does.
func validText(data []byte) string {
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
