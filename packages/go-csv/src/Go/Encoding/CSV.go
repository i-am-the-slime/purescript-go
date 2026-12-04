package ffi

import (
	"bufio"
	"encoding/csv"
	"errors"
	"io"
	"os"
	"strings"

	"github.com/i-am-the-slime/iris-go/eventloop"
)

type ReaderSettings struct {
	Separator        int
	Comment          int
	FieldsPerRecord  int
	LazyQuotes       bool
	TrimLeadingSpace bool
}

type WriterSettings struct {
	Separator int
	Crlf      bool
}

func ForEachRecordImpl[R any](failed func(error) R, done R, settings ReaderSettings, path string, handle func([]string)) R {
	file, err := os.Open(path)
	if err != nil {
		return failed(err)
	}
	defer file.Close()
	return outcome(failed, done, eachRecord(file, settings, handle))
}

func FoldRecordsImpl[A, R any](failed func(error) R, folded func(A) R, settings ReaderSettings, step func(A) func([]string) A, start A, path string) R {
	file, err := os.Open(path)
	if err != nil {
		return failed(err)
	}
	defer file.Close()
	result := start
	if err := eachRecord(file, settings, func(record []string) { result = step(result)(record) }); err != nil {
		return failed(err)
	}
	return folded(result)
}

func ForEachRecordOfImpl[R any](failed func(error) R, done R, settings ReaderSettings, file *os.File, handle func([]string)) R {
	return outcome(failed, done, eachRecord(file, settings, handle))
}

func ForEachStdinRecordImpl[R any](failed func(error) R, done R, settings ReaderSettings, handle func([]string)) R {
	return outcome(failed, done, eachRecord(unlockedReader{os.Stdin}, settings, handle))
}

// eachRecord hands out a fresh slice per record, never ReuseRecord's shared one, since PureScript
// may keep the array. Go's reader already keeps a record's fields in one string.
// unlockedReader waits for its source without the event loop's lock, so Aff fibers run while
// standard input is slow; the record callback runs with it.
type unlockedReader struct{ source io.Reader }

func (reader unlockedReader) Read(buffer []byte) (count int, err error) {
	eventloop.Unlocked(func() { count, err = reader.source.Read(buffer) })
	return count, err
}

func eachRecord(source io.Reader, settings ReaderSettings, handle func([]string)) error {
	reader := csv.NewReader(bufio.NewReaderSize(source, 64*1024))
	reader.Comma = rune(settings.Separator)
	reader.Comment = rune(settings.Comment)
	reader.FieldsPerRecord = settings.FieldsPerRecord
	reader.LazyQuotes = settings.LazyQuotes
	reader.TrimLeadingSpace = settings.TrimLeadingSpace
	for {
		record, err := reader.Read()
		if errors.Is(err, io.EOF) {
			return nil
		}
		if err != nil {
			return err
		}
		handle(record)
	}
}

func WriteFileImpl[R any](failed func(error) R, done R, settings WriterSettings, path string, records [][]string) R {
	return outcome(failed, done, writeFile(settings, path, func(writer *csv.Writer) { writer.WriteAll(records) }))
}

func WithFileWriterImpl[A, R any](failed func(error) R, used func(A) R, settings WriterSettings, path string, use func(func([]string)) A) R {
	var result A
	err := writeFile(settings, path, func(writer *csv.Writer) {
		result = use(func(record []string) { writer.Write(record) })
	})
	if err != nil {
		return failed(err)
	}
	return used(result)
}

// writeFile buffers the writes, so a csv.Writer's first error is the one it reports once flushed.
func writeFile(settings WriterSettings, path string, write func(*csv.Writer)) error {
	file, err := os.Create(path)
	if err != nil {
		return err
	}
	writer := writerFor(file, settings)
	write(writer)
	writer.Flush()
	return errors.Join(writer.Error(), file.Close())
}

func FormatImpl(settings WriterSettings, records [][]string) string {
	var text strings.Builder
	writer := writerFor(&text, settings)
	writer.WriteAll(records)
	return text.String()
}

func writerFor(target io.Writer, settings WriterSettings) *csv.Writer {
	writer := csv.NewWriter(target)
	writer.Comma = rune(settings.Separator)
	writer.UseCRLF = settings.Crlf
	return writer
}

func ClassifyImpl[R, P any](parse func(int) func(int) func(P) R, other func(error) R, bareQuote, unterminatedQuote, wrongFieldCount P, otherProblem func(error) P, err error) R {
	var parseError *csv.ParseError
	if !errors.As(err, &parseError) {
		return other(err)
	}
	problem := otherProblem(parseError.Err)
	switch {
	case errors.Is(parseError.Err, csv.ErrBareQuote):
		problem = bareQuote
	case errors.Is(parseError.Err, csv.ErrQuote):
		problem = unterminatedQuote
	case errors.Is(parseError.Err, csv.ErrFieldCount):
		problem = wrongFieldCount
	}
	return parse(parseError.Line)(parseError.Column)(problem)
}

func outcome[R any](failed func(error) R, done R, err error) R {
	if err != nil {
		return failed(err)
	}
	return done
}
