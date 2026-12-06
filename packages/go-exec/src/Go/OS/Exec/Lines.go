package ffi

import (
	"bufio"
	"errors"
	"io"
	"io/fs"
	"os"
	"os/exec"
	"strings"
	"sync"
)

// LineProcess is a started program whose stdin takes lines and whose stdout gives them.
type LineProcess = *lineProcess

type lineProcess struct {
	command *exec.Cmd
	in      io.WriteCloser
	out     *bufio.Reader
	writing sync.Mutex
	reading sync.Mutex
	reaping sync.Once
}

func SpawnImpl[R any](
	started func(LineProcess) R,
	programNotFound R,
	directoryNotFound R,
	failed func(error) R,
	program string,
	arguments []string,
	directory string,
) R {
	if info, err := os.Stat(directory); err != nil || !info.IsDir() {
		return directoryNotFound
	}
	command := exec.Command(program, arguments...)
	command.Dir = directory
	command.Stderr = os.Stderr
	if command.Err != nil {
		return classifyStart(command.Err, programNotFound, failed)
	}
	in, err := command.StdinPipe()
	if err != nil {
		return failed(err)
	}
	out, err := command.StdoutPipe()
	if err != nil {
		return failed(err)
	}
	if err := command.Start(); err != nil {
		return classifyStart(err, programNotFound, failed)
	}
	return started(&lineProcess{command: command, in: in, out: bufio.NewReaderSize(out, 1<<20)})
}

// classifyStart tells a program that isn't there, on the PATH or at its path, from other failures.
func classifyStart[R any](err error, programNotFound R, failed func(error) R) R {
	if errors.Is(err, exec.ErrNotFound) || errors.Is(err, fs.ErrNotExist) {
		return programNotFound
	}
	return failed(err)
}

func SendImpl(process LineProcess, line string) bool {
	process.writing.Lock()
	defer process.writing.Unlock()
	_, err := io.WriteString(process.in, line+"\n")
	return err == nil
}

// ReceiveImpl blocks the calling thread until the next line, as bufio's ReadString does. Once
// stdout ends it reaps the program, so it doesn't linger as a zombie.
func ReceiveImpl[R any](ended R, got func(string) R, process LineProcess) R {
	process.reading.Lock()
	line, err := process.out.ReadString('\n')
	process.reading.Unlock()
	if err != nil && line == "" {
		go process.reap()
		return ended
	}
	return got(strings.TrimRight(line, "\r\n"))
}

func StopImpl(process LineProcess) {
	process.in.Close()
	if process.command.Process != nil {
		process.command.Process.Kill()
	}
	go process.reap()
}

// reap waits for the program once, which also closes its stdout, so a waiting receive ends.
func (process *lineProcess) reap() {
	process.reaping.Do(func() { process.command.Wait() })
}
