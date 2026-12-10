package ffi

import (
	"bytes"
	"io"
	"slices"
)

// Writer is Go's io.Writer, so that other foreign code takes and returns it as it is.
type Writer = io.Writer

type Buffer = *bytes.Buffer

func NewBufferImpl() *bytes.Buffer { return &bytes.Buffer{} }

func BufferWriterImpl(buffer *bytes.Buffer) io.Writer { return buffer }

// BufferBytesImpl copies, so that later writes don't change the bytes it returned.
func BufferBytesImpl(buffer *bytes.Buffer) []byte { return slices.Clone(buffer.Bytes()) }

func WriteImpl[R any](failed func(error) R, written R, writer io.Writer, data []byte) R {
	if _, err := writer.Write(data); err != nil {
		return failed(err)
	}
	return written
}

func CopyImpl[R any](failed func(error) R, copied func(int) R, destination io.Writer, source io.Reader) R {
	count, err := io.Copy(destination, source)
	if err != nil {
		return failed(err)
	}
	return copied(int(count))
}
