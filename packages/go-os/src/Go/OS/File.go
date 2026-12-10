package ffi

import (
	"bufio"
	"errors"
	"io"
	"os"
)

type File = *os.File

func ForEachLineImpl[R any](failed func(error) R, done R, path string, handle func(string)) R {
	file, err := os.Open(path)
	if err != nil {
		return failed(err)
	}
	defer file.Close()
	return ForEachLineOfImpl(failed, done, file, handle)
}

func FoldLinesImpl[A, R any](failed func(error) R, folded func(A) R, step func(A) func(string) A, start A, path string) R {
	file, err := os.Open(path)
	if err != nil {
		return failed(err)
	}
	defer file.Close()
	return FoldLinesOfImpl(failed, folded, step, start, file)
}

func WithFileImpl[A, R any](failed func(error) R, used func(A) R, path string, use func(*os.File) A) R {
	file, err := os.Open(path)
	if err != nil {
		return failed(err)
	}
	defer file.Close()
	return used(use(file))
}

func OpenImpl[R any](failed func(error) R, opened func(*os.File) R, path string) R {
	file, err := os.Open(path)
	if err != nil {
		return failed(err)
	}
	return opened(file)
}

func CloseImpl[R any](failed func(error) R, done R, file *os.File) R {
	if err := file.Close(); err != nil {
		return failed(err)
	}
	return done
}

func ForEachLineOfImpl[R any](failed func(error) R, done R, file *os.File, handle func(string)) R {
	if err := eachLine(file, handle); err != nil {
		return failed(err)
	}
	return done
}

func FoldLinesOfImpl[A, R any](failed func(error) R, folded func(A) R, step func(A) func(string) A, start A, file *os.File) R {
	result := start
	if err := eachLine(file, func(line string) { result = step(result)(line) }); err != nil {
		return failed(err)
	}
	return folded(result)
}

// eachLine reads with ReadSlice, which hands out the reader's own buffer, so the line ending is cut
// off before the one copy that makes the line a string. Only a line longer than the buffer gets
// collected in a slice of its own first, so a line can be any length.
func eachLine(reader io.Reader, handle func(string)) error {
	buffered := bufio.NewReaderSize(reader, 64*1024)
	var long []byte
	for {
		fragment, err := buffered.ReadSlice('\n')
		if errors.Is(err, bufio.ErrBufferFull) {
			long = append(long, fragment...)
			continue
		}
		line := fragment
		if len(long) > 0 {
			long = append(long, fragment...)
			line = long
		}
		if len(line) > 0 {
			handle(string(withoutLineEnding(line)))
		}
		long = long[:0]
		if errors.Is(err, io.EOF) {
			return nil
		}
		if err != nil {
			return err
		}
	}
}

func withoutLineEnding(line []byte) []byte {
	if len(line) > 0 && line[len(line)-1] == '\n' {
		line = line[:len(line)-1]
		if len(line) > 0 && line[len(line)-1] == '\r' {
			line = line[:len(line)-1]
		}
	}
	return line
}

func CreateImpl[R any](failed func(error) R, created func(*os.File) R, path string) R {
	file, err := os.Create(path)
	if err != nil {
		return failed(err)
	}
	return created(file)
}

func ReaderImpl(file *os.File) io.Reader { return file }

func WriterImpl(file *os.File) io.Writer { return file }
