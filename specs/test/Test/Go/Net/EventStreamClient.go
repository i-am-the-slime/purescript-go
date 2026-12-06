package ffi

import (
	"bufio"
	"context"
	"net/http"
	"strings"
)

type EventStreamClient = *eventStreamClient

type eventStreamClient struct {
	response *http.Response
	lines    *bufio.Reader
	cancel   context.CancelFunc
}

func OpenImpl[R any](failed func(error) R, opened func(EventStreamClient) R, url string) R {
	ctx, cancel := context.WithCancel(context.Background())
	request, err := http.NewRequestWithContext(ctx, "GET", url, nil)
	if err != nil {
		cancel()
		return failed(err)
	}
	response, err := http.DefaultClient.Do(request)
	if err != nil {
		cancel()
		return failed(err)
	}
	return opened(&eventStreamClient{response: response, lines: bufio.NewReader(response.Body), cancel: cancel})
}

func HeaderImpl[R any](missing R, found func(string) R, name string, client EventStreamClient) R {
	values := client.response.Header.Values(name)
	if len(values) == 0 {
		return missing
	}
	return found(values[0])
}

// NextFrameImpl reads lines up to the next blank one.
func NextFrameImpl[R any](ended R, frame func(string) R, client EventStreamClient) R {
	var lines []string
	for {
		line, err := client.lines.ReadString('\n')
		if err != nil {
			return ended
		}
		line = strings.TrimSuffix(line, "\n")
		if line == "" {
			return frame(strings.Join(lines, "\n"))
		}
		lines = append(lines, line)
	}
}

func HangUpImpl(client EventStreamClient) {
	client.cancel()
	client.response.Body.Close()
}
