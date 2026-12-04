package ffi

import (
	"bytes"
	"errors"
	"io"
	"os"
	"os/exec"
	"strconv"
	"strings"
	"sync"
	"syscall"

	"github.com/i-am-the-slime/iris-go/eventloop"
)

type Output struct {
	Stdout   string
	Stderr   string
	ExitCode int
	Signal   string
}

type Prepared struct {
	Program      string
	Args         []string
	Dir          string
	Inherit      bool
	EnvNames     []string
	EnvValues    []string
	StdinText    string
	StdinParent  bool
	StdoutParent bool
	StderrParent bool
}

// Process is a started program. The first wait collects its exit, and every later one, on any
// thread, gets the same.
type Process = *running

type running struct {
	command *exec.Cmd
	stdout  bytes.Buffer
	stderr  bytes.Buffer
	waited  sync.Once
	code    int
	err     error
}

func RunImpl[R any](
	notFound func(string) R,
	failed func(error) R,
	finished func(Output) R,
	prepared Prepared,
) R {
	process, err := launch(prepared)
	switch {
	case errors.Is(err, exec.ErrNotFound):
		return notFound(prepared.Program)
	case err != nil:
		return failed(err)
	}
	if err := process.waitUnlocked(); err != nil {
		return failed(err)
	}
	return finished(process.output())
}

func StartImpl[R any](
	notFound func(string) R,
	failed func(error) R,
	started func(Process) R,
	prepared Prepared,
) R {
	process, err := launch(prepared)
	switch {
	case errors.Is(err, exec.ErrNotFound):
		return notFound(prepared.Program)
	case err != nil:
		return failed(err)
	}
	return started(process)
}

// WaitImpl blocks the calling thread until the program ends, as cmd.Wait does.
func WaitImpl[R any](failed func(error) R, ended func(Output) R, process Process) R {
	if err := process.wait(); err != nil {
		return failed(err)
	}
	return ended(process.output())
}

// KillImpl signals the program, which is done already if it ended and was waited for.
func KillImpl[R any](failed func(error) R, done R, process Process) R {
	if err := process.command.Process.Signal(syscall.SIGKILL); err != nil && !errors.Is(err, os.ErrProcessDone) {
		return failed(err)
	}
	return done
}

// launch starts the program without waiting for it.
func launch(prepared Prepared) (*running, error) {
	process := &running{command: start(prepared)}
	command := process.command
	if prepared.StdinParent {
		command.Stdin = os.Stdin
	} else {
		command.Stdin = strings.NewReader(prepared.StdinText)
	}
	command.Stdout = sink(prepared.StdoutParent, os.Stdout, &process.stdout)
	command.Stderr = sink(prepared.StderrParent, os.Stderr, &process.stderr)
	if err := command.Start(); err != nil {
		return nil, err
	}
	return process, nil
}

// wait blocks until the program ends. The first call waits for it, the others for the first.
// waitUnlocked waits without the event loop's lock, so Aff fibers run while the program does.
func (process *running) waitUnlocked() (err error) {
	eventloop.Unlocked(func() { err = process.wait() })
	return err
}

func (process *running) wait() error {
	process.waited.Do(func() {
		process.code, process.err = exitCode(process.command.Wait())
	})
	return process.err
}

func sink(parent bool, own *os.File, captured *bytes.Buffer) io.Writer {
	if parent {
		return own
	}
	return captured
}

func (process *running) output() Output {
	return Output{
		Stdout:   process.stdout.String(),
		Stderr:   process.stderr.String(),
		ExitCode: process.code,
		Signal:   signalName(process.command.ProcessState),
	}
}

func RunInteractiveImpl[R any](
	notFound func(string) R,
	failed func(error) R,
	finished func(int) R,
	prepared Prepared,
) R {
	command := start(prepared)
	command.Stdin, command.Stdout, command.Stderr = os.Stdin, os.Stdout, os.Stderr
	var code int
	var err error
	eventloop.Unlocked(func() { code, err = exitCode(command.Run()) })
	switch {
	case errors.Is(err, exec.ErrNotFound):
		return notFound(prepared.Program)
	case err != nil:
		return failed(err)
	}
	return finished(code)
}

func start(prepared Prepared) *exec.Cmd {
	command := exec.Command(prepared.Program, prepared.Args...)
	command.Dir = prepared.Dir
	environment := []string{}
	if prepared.Inherit {
		environment = os.Environ()
	}
	for index, name := range prepared.EnvNames {
		environment = append(environment, name+"="+prepared.EnvValues[index])
	}
	command.Env = environment
	return command
}

// exitCode is the exit code of a program that ran to its end, and the error of one that did not.
// A Unix exit code fits a byte. A Windows one, such as an NTSTATUS crash code, can pass 2^31-1
// and is that positive Int, as Go reports it.
func exitCode(err error) (int, error) {
	var exitError *exec.ExitError
	if errors.As(err, &exitError) {
		return exitError.ExitCode(), nil
	}
	return 0, err
}

// signalName names the signal that ended the program, or is empty if it exited by itself.
func signalName(state *os.ProcessState) string {
	if state == nil {
		return ""
	}
	status, ok := state.Sys().(syscall.WaitStatus)
	if !ok || !status.Signaled() {
		return ""
	}
	if name, known := signalNames[status.Signal()]; known {
		return name
	}
	return "SIG" + strconv.Itoa(int(status.Signal()))
}

var signalNames = map[syscall.Signal]string{
	syscall.SIGHUP:  "SIGHUP",
	syscall.SIGINT:  "SIGINT",
	syscall.SIGQUIT: "SIGQUIT",
	syscall.SIGABRT: "SIGABRT",
	syscall.SIGKILL: "SIGKILL",
	syscall.SIGSEGV: "SIGSEGV",
	syscall.SIGPIPE: "SIGPIPE",
	syscall.SIGALRM: "SIGALRM",
	syscall.SIGTERM: "SIGTERM",
	syscall.SIGUSR1: "SIGUSR1",
	syscall.SIGUSR2: "SIGUSR2",
}
