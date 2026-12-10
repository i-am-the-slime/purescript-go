package ffi

import (
	"bytes"
	"compress/zlib"
	"io"
)

type Compressor = *zlib.Writer

// CompressImpl never fails: a bytes.Buffer takes every write, and the level is one Go knows.
func CompressImpl(level int, data []byte) []byte {
	var compressed bytes.Buffer
	compressor, _ := zlib.NewWriterLevel(&compressed, level)
	compressor.Write(data)
	compressor.Close()
	return compressed.Bytes()
}

func DecompressImpl[R any](failed func(error) R, decompressed func([]byte) R, data []byte) R {
	reader, err := zlib.NewReader(bytes.NewReader(data))
	if err != nil {
		return failed(err)
	}
	plain, err := io.ReadAll(reader)
	if err != nil {
		return failed(err)
	}
	return decompressed(plain)
}

func DecompressingReaderImpl[R any](failed func(error) R, opened func(io.Reader) R, compressed io.Reader) R {
	reader, err := zlib.NewReader(compressed)
	if err != nil {
		return failed(err)
	}
	return opened(reader)
}

func NewCompressorImpl(level int, destination io.Writer) *zlib.Writer {
	compressor, _ := zlib.NewWriterLevel(destination, level)
	return compressor
}

func CompressorWriterImpl(compressor *zlib.Writer) io.Writer { return compressor }

func CloseImpl[R any](failed func(error) R, closed R, compressor *zlib.Writer) R {
	if err := compressor.Close(); err != nil {
		return failed(err)
	}
	return closed
}
