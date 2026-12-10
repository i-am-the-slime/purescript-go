# tiny-service

A web service with what every service needs: flags, logs, and a clean exit. It says `moin`, and
`/slow` takes two seconds, long enough to press Ctrl-C while it runs.

What it uses:

- `execParser` from `go-optparse`'s `Go.Options.Applicative`, optparse as you know it, for the
  flags and `--help`
- `Go.Log.Slog` for the logs, as text or, with `--json`, JSON, and every request with `--verbose`
- `start` and `shutdown` from `Go.Net.HTTP`
- `shutdownGracefully` from `Go.OS.Signal`: on Ctrl-C or `kill` it stops listening and waits up to
  `--grace` milliseconds for the requests in flight

## Running it

It's part of this repository's workspace, so run it from the top:

```bash
googoo run -p tiny-service -- --verbose
```

In another terminal:

```bash
curl localhost:8080/slow
```

```
$ tiny-service --help
tiny-service - says moin over HTTP

Usage: tiny-service [-a|--address HOST:PORT] [--json] [-v|--verbose]
                    [--grace MS]
  Serves until Ctrl-C, then finishes the requests in flight.

Available options:
  -a,--address HOST:PORT   Where to listen (default: :8080)
  --json                   Log JSON instead of text
  -v,--verbose             Log every request
  --grace MS               How long to wait for requests in
                           flight (default: 5000)
  -h,--help                Show this help text
```

## Sample output

Start it, ask for `/slow`, and press Ctrl-C while that runs:

```
time=2026-12-10T10:25:43.234+01:00 level=INFO msg=listening address=[::]:8080
time=2026-12-10T10:25:43.544+01:00 level=DEBUG msg=request method=GET path=/
time=2026-12-10T10:25:43.552+01:00 level=DEBUG msg=request method=GET path=/slow
^Ctime=2026-12-10T10:25:45.941+01:00 level=INFO msg=stopped signal=Interrupt
```

`curl` still gets its `slept well`, and the service exits with 0. If the requests take longer than
the grace period it says so and exits with 1, and a second Ctrl-C makes it stop right away, with
130.
