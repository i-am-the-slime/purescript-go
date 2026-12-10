package ffi

import (
	"bufio"
	"errors"
	"io"
	"os"
	"strings"
	"sync"
	"unicode/utf8"

	"github.com/i-am-the-slime/iris-go/eventloop"
)

// stdin is shared by forEachLine and readChunk, so that neither loses what the other buffered.
var stdin = bufio.NewReader(os.Stdin)

// pending holds the start of a character that a read split, until the next read completes it.
var pending []byte

var reading sync.Mutex

func ReadAllImpl[R any](failed func(error) R, read func(string) R) R {
	data, err := readAllStdin()
	if err != nil {
		return failed(err)
	}
	return read(string(data))
}

func ReadAllBytesImpl[R any](failed func(error) R, read func([]byte) R) R {
	data, err := readAllStdin()
	if err != nil {
		return failed(err)
	}
	return read(data)
}

// ForEachLineImpl reads with ReadString rather than a bufio.Scanner, whose tokens are limited to
// 64 KiB, so that a line can be any length.
func ForEachLineImpl[R any](failed func(error) R, done R, handle func(string)) R {
	for {
		line, err := nextLineUnlocked()
		if len(line) > 0 {
			handle(strings.TrimSuffix(strings.TrimSuffix(line, "\n"), "\r"))
		}
		if errors.Is(err, io.EOF) {
			return done
		}
		if err != nil {
			return failed(err)
		}
	}
}

// ReadChunkImpl blocks the calling thread until standard input has more, or ends.
func ReadChunkImpl[R any](failed func(error) R, ended R, read func(string) R) R {
	text, err := nextChunk()
	switch {
	case text != "":
		return read(text)
	case errors.Is(err, io.EOF):
		return ended
	default:
		return failed(err)
	}
}

// nextChunk returns the next complete characters of standard input, keeping a split one for later.
func nextChunk() (string, error) {
	reading.Lock()
	defer reading.Unlock()
	buffer := make([]byte, 4096)
	for {
		count, err := stdin.Read(buffer)
		data := append(pending, buffer[:count]...)
		complete := len(data)
		if err == nil {
			complete = completeLength(data)
		}
		pending = append([]byte(nil), data[complete:]...)
		if complete > 0 || err != nil {
			return string(data[:complete]), err
		}
	}
}

// readAllStdin waits for the end of standard input without the event loop's lock, so Aff fibers
// run meanwhile.
func readAllStdin() (data []byte, err error) {
	eventloop.Unlocked(func() { data, err = io.ReadAll(os.Stdin) })
	return data, err
}

// nextLineUnlocked waits for the next line without the event loop's lock; forEachLine's callback
// runs with it.
func nextLineUnlocked() (line string, err error) {
	eventloop.Unlocked(func() { line, err = nextLine() })
	return line, err
}

func nextLine() (string, error) {
	reading.Lock()
	defer reading.Unlock()
	return stdin.ReadString('\n')
}

// completeLength is the length of the longest prefix of data that does not end inside a character.
func completeLength(data []byte) int {
	for back := 1; back <= utf8.UTFMax && back <= len(data); back++ {
		start := len(data) - back
		if utf8.RuneStart(data[start]) {
			if utf8.FullRune(data[start:]) {
				return len(data)
			}
			return start
		}
	}
	return len(data)
}

func WriteStdoutImpl[R any](failed func(error) R, done R, text string) R {
	return written(failed, done, os.Stdout, []byte(text))
}

func WriteStdoutBytesImpl[R any](failed func(error) R, done R, data []byte) R {
	return written(failed, done, os.Stdout, data)
}

func WriteStderrImpl[R any](failed func(error) R, done R, text string) R {
	return written(failed, done, os.Stderr, []byte(text))
}

func WriteStderrBytesImpl[R any](failed func(error) R, done R, data []byte) R {
	return written(failed, done, os.Stderr, data)
}

func StdinIsTerminalImpl() bool { return isTerminal(os.Stdin) }

func StdoutIsTerminalImpl() bool { return isTerminal(os.Stdout) }

func written[R any](failed func(error) R, done R, file *os.File, data []byte) R {
	if _, err := file.Write(data); err != nil {
		return failed(err)
	}
	return done
}

// isTerminal tells a terminal by its file being a character device, as the standard library
// alone can.
func isTerminal(file *os.File) bool {
	info, err := file.Stat()
	return err == nil && info.Mode()&os.ModeCharDevice != 0
}

// stdinReader reads standard input as bytes, taking what readChunk kept of a split character
// first, so that it shares standard input with forEachLine and readChunk.
type stdinReader struct{}

func (stdinReader) Read(buffer []byte) (int, error) {
	reading.Lock()
	defer reading.Unlock()
	if len(pending) > 0 {
		count := copy(buffer, pending)
		pending = pending[count:]
		return count, nil
	}
	return stdin.Read(buffer)
}

var StdinImpl io.Reader = stdinReader{}

var StdoutImpl io.Writer = os.Stdout

var StderrImpl io.Writer = os.Stderr
