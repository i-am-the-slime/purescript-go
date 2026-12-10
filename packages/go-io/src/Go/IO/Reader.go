package ffi

import (
	"bytes"
	"io"
)

// Reader is Go's io.Reader, so that other foreign code takes and returns it as it is.
type Reader = io.Reader

func FromBytesImpl(data []byte) io.Reader { return bytes.NewReader(data) }

// ReadImpl reads at most `most` bytes. A Read that returns no bytes and no error, which io.Reader
// allows, is tried again.
func ReadImpl[R any](failed func(error) R, ended R, read func([]byte) R, most int, reader io.Reader) R {
	buffer := make([]byte, max(most, 1))
	for {
		count, err := reader.Read(buffer)
		if count > 0 {
			return read(buffer[:count:count])
		}
		if err == io.EOF {
			return ended
		}
		if err != nil {
			return failed(err)
		}
	}
}

func ReadAllImpl[R any](failed func(error) R, read func([]byte) R, reader io.Reader) R {
	data, err := io.ReadAll(reader)
	if err != nil {
		return failed(err)
	}
	return read(data)
}
