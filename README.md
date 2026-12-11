# purescript-go

Go's standard library for PureScript. Compile with [googoo](https://github.com/i-am-the-slime/iris-go-backend)
and you get a single native binary that reads files, runs programs, serves HTTP and uses every core
you've got.

```purescript
module Main where

import Prelude

import Data.Maybe (fromMaybe)
import Effect (Effect)
import Go.Error (message)
import Go.IO (launchIO_)
import Go.IO.Console (log)
import Go.Net.HTTP (Address(..), QueryName(..))
import Go.Net.HTTP as HTTP

main :: Effect Unit
main = launchIO_ do
  log "listening on :8080"
  failure <- HTTP.listenAndServe (Address ":8080") \request ->
    pure (HTTP.ok ("hello " <> fromMaybe "stranger" (HTTP.query (QueryName "name") request)))
  log (show (message failure))
```

```
$ googoo run
listening on :8080
$ curl 'localhost:8080/?name=Mark'
hello Mark
```

## Packages

| Package | Modules | |
| --- | --- | --- |
| `go-io` | `Go.IO`, `Go.IO.IORef`, `Go.IO.MVar`, `Go.IO.Chan`, `Go.IO.Select`, `Go.IO.Semaphore`, `Go.IO.Queue`, `Go.IO.Context`, `Go.IO.Context.Aff`, `Go.IO.Async`, `Go.IO.Console`, `Go.IO.Reader`, `Go.IO.Writer`, `Go.IO.Internal`, `Go.Error` | Haskell's `IO` on goroutines, Go's `io.Reader` and `io.Writer`, and Go's `error` |
| `go-os` | `Go.OS`, `Go.OS.File`, `Go.OS.Stdio`, `Go.FilePath`, `Go.Path.Filepath` | files, directories, environment, arguments, exit, standard input and output, paths |
| `go-exec` | `Go.OS.Exec` | run programs, collect their output or hand them the terminal |
| `go-http` | `Go.Net.HTTP`, `Go.Net.HTTP.Cookie`, `Go.Net.HTTP.SecureCookie`, `Go.Net.HTTP.TLS` | a server and a client, cookies, sealed cookies and TLS |
| `go-websocket` | `Go.Net.WebSocket` | WebSockets, served from `go-http` or dialled |
| `go-time` | `Go.Time` | times to the nanosecond in time zones, durations, layouts, timers and tickers |
| `go-bytes` | `Go.Bytes` | `[]byte`, for files and bodies that aren't text |
| `go-crypto` | `Go.Crypto.Hash`, `Go.Crypto.Random`, `Go.Crypto.HMAC`, `Go.Crypto.AES`, `Go.Crypto.Ed25519`, `Go.Crypto.ECDSA`, `Go.Crypto.RSA`, `Go.Crypto.Key`, `Go.Crypto.JWK`, `Go.Crypto.Password` | hashes, random tokens, HMAC, AES-GCM, Ed25519, ECDSA P-256 and RSA signatures, PEM and JWK keys, argon2id passwords (draft API) |
| `go-jwt` | `Go.JWT`, `Go.JWT.Unsafe` | JSON Web Tokens with HS256, RS256, ES256 and EdDSA, typed claims, and JWK Sets that rotate (draft API) |
| `go-oauth` | `Go.OAuth2`, `Go.OIDC` | OAuth 2.0 logins with PKCE, refresh, and OpenID Connect ID tokens (draft API) |
| `go-encoding` | `Go.Encoding.Base64`, `Go.Encoding.Base32`, `Go.Encoding.Hex` | base64, base32 and hex |
| `go-compress` | `Go.Compress.Gzip`, `Go.Compress.Zlib` | gzip and zlib, of bytes in one go or streaming |
| `go-archive` | `Go.Archive`, `Go.Archive.Zip`, `Go.Archive.Tar` | list, read, extract and create `.zip`, `.tar` and `.tar.gz` files |
| `go-csv` | `Go.Encoding.CSV` | read CSV a record at a time, write it |
| `go-map` | `Go.Map` | Go's built-in map, read and written in `Effect` like a `Ref` |
| `go-strings` | `Go.Strings.Builder` | build a long string a piece at a time, like Go's `strings.Builder` |
| `go-optparse` | `Go.Options.Applicative` | [optparse](https://pursuit.purescript.org/packages/purescript-optparse)'s `execParser`, on Go's `os` |
| `go-slog` | `Go.Log.Slog` | structured logs with `log/slog`, as text or JSON |
| `go-signal` | `Go.OS.Signal` | Ctrl-C, `kill` and a graceful shutdown |
| `go-sql` | `Go.Database.SQL`, `Go.Database.SQL.SQLite`, `Go.Database.SQL.Typed` | `database/sql` and SQLite without cgo, rows read into records |
| `go-config` | `Go.Config`, `Go.Config.DotEnv`, `Go.Config.YAML`, `Go.Config.TOML` | `.env` files, YAML and TOML, read into records |
| `go-otel` | `Go.OTel`, `Go.OTel.Trace`, `Go.OTel.Metric`, `Go.OTel.Propagation`, `Go.OTel.Slog`, `Go.OTel.Exporter.Stdout`, `Go.OTel.Exporter.OTLPHttp`, `Go.OTel.Exporter.OTLPGrpc`, `Go.OTel.Exporter.Memory` | OpenTelemetry traces and metrics, W3C trace context across HTTP, logs that name their trace |
| `go-prometheus` | `Go.Prometheus` | the metrics for Prometheus to scrape, with Go's runtime metrics |
| `go-diagnostics` | `Go.Net.HTTP.Health`, `Go.Net.HTTP.PProf` | `/healthz`, `/readyz` and Go's pprof profiles for `go-http` servers |
| `go-spec` | `Test.Spec.Runner.Go` | run purescript-spec specs and exit with their result |

Take what you need, each one brings along the ones it builds on.

## Examples

- [largest-files](examples/largest-files): the ten largest files under a directory, one goroutine
  per directory, a typed channel, and a deadline that stops every one of them cleanly. Next to it,
  the same program in plain Go.
- [tiny-service](examples/tiny-service): a web service that reads its flags with optparse, logs
  with `log/slog` and, on Ctrl-C, answers the requests it's in the middle of before it exits.
- [chat-relay](examples/chat-relay): a WebSocket chat room in one binary. The server relays every
  message to everyone else, each connection on its own thread, and the same binary is a terminal
  client too.
- [notes-in-sqlite](examples/notes-in-sqlite): reads its settings from `config.yaml` and `.env`
  and stores notes in SQLite, all of them in one transaction.
- [observed-service](examples/observed-service): a service you can see into: a trace per request
  that continues its caller's, metrics for Prometheus, logs that name their trace, health and
  readiness, and pprof.

## Installing

You need [googoo](https://github.com/i-am-the-slime/iris-go-backend), the PureScript compiler with
a Go backend, Go 1.27 or later, and Spago:

```bash
brew install spago i-am-the-slime/tap/googoo
```

The packages are in the [Go package set](https://github.com/rowtype-yoga/purescript-go-package-sets).
Point your `spago.yaml` at it and list the ones you use:

```yaml
package:
  name: my-app
  dependencies:
    - effect
    - go-exec
    - go-io
    - go-os
    - prelude
workspace:
  packageSet:
    url: https://raw.githubusercontent.com/rowtype-yoga/purescript-go-package-sets/go-0.1.18-20261127/packages.json
```

Then run your program with `googoo run`, or build it with `googoo go`, which prints where it put
the binary. `googoo add go-time` adds another one.

There are no `.js` files: this only works with googoo's Go backend. `googoo build`, `googoo test`
and `spago build` go the JavaScript way and complain about missing foreign modules.

## go-io

If you know Haskell's `IO`, this is that. `IO` actions run on goroutines, beside your `Aff` fibers, so
they really run at the same time, on every core:

```purescript
module Main where

import Prelude

import Data.Array as Array
import Data.Foldable (sum)
import Effect (Effect)
import Go.IO (IO, getNumCapabilities, launchIO_)
import Go.IO.Async (mapConcurrently)
import Go.IO.Console (log)

main :: Effect Unit
main = launchIO_ do
  cores <- getNumCapabilities
  counts <- mapConcurrently primesBetween chunks
  log (show (sum counts) <> " primes below 8000000, counted on " <> show cores <> " cores")
  where
  chunks = map (\i -> { from: i * 1_000_000, to: (i + 1) * 1_000_000 }) (Array.range 0 7)

primesBetween :: { from :: Int, to :: Int } -> IO Int
primesBetween { from, to } = pure (Array.length (Array.filter isPrime (Array.range from (to - 1))))

isPrime :: Int -> Boolean
isPrime n = n > 1 && noDivisorFrom 2
  where
  noDivisorFrom d = d * d > n || (n `mod` d /= 0 && noDivisorFrom (d + 1))
```

```
539777 primes below 8000000, counted on 18 cores
```

That takes 1.2 seconds here, and 5.8 with `GOMAXPROCS=1`. `mapConcurrently` calls
`primesBetween` on each chunk's own thread, so the counting happens there, even though `pure`
gets its argument worked out first. `concurrently` and `race` take actions that are already
built, so for pure work hand the inputs to `mapConcurrently` or `forConcurrently`.

The names are Haskell's: `forkIO`, `forkFinally`, `threadDelay`, `newIORef`, `atomicModifyIORef'`,
`newMVar`, `takeMVar`, `putMVar`, `modifyMVar_`, and from `Go.IO.Async`, `async`, `wait`,
`concurrently`, `race` and `mapConcurrently`. `throwIO`, `catch`, `try`, `bracket` and `finally`
work as you'd expect, and `catch` even catches a panic in Go code.

`Go.IO.Console` has `log`, `logShow`, `warn`, `error` and friends for `IO`. They print right from
the thread, and threads printing at the same time each get whole lines.

### Channels, select and contexts

When the Haskell names run out, there's Go's own: `Go.IO.Chan` is Go's typed channels,
`Go.IO.Select` is its `select`, and `Go.IO.Context` is `context.Context`, so a thread can stop
waiting once whoever it works for gives up:

```purescript
module Main where

import Prelude

import Data.Array as Array
import Data.Maybe (Maybe(..))
import Data.Time.Duration (Milliseconds(..))
import Data.Tuple.Nested ((/\))
import Effect (Effect)
import Go.IO (IO, forkIO, launchIO_)
import Go.IO.Chan (Chan, close, newChan, sendAll)
import Go.IO.Console (log)
import Go.IO.Context (Context, background, cancel, err, withTimeout)
import Go.IO.Select (onDone, onReceive, select2)

main :: Effect Unit
main = launchIO_ do
  context /\ stop <- withTimeout (Milliseconds 200.0) background
  numbers <- newChan
  _ <- forkIO (sendAll numbers (Array.range 1 100) *> close numbers)
  total <- sumUntilClosed context numbers 0
  log ("the sum is " <> show total)
  nobody <- newChan
  answer <- receiveBefore context nobody
  reason <- err context
  log ("then " <> show (answer :: Maybe String) <> ", because " <> show reason)
  cancel stop

sumUntilClosed :: Context -> Chan Int -> Int -> IO Int
sumUntilClosed context numbers total = do
  next <- receiveBefore context numbers
  case next of
    Just number -> sumUntilClosed context numbers (total + number)
    Nothing -> pure total

-- | The next value, or `Nothing` once the channel is closed or the context is done.
receiveBefore :: forall a. Context -> Chan a -> IO (Maybe a)
receiveBefore context channel = select2
  (onReceive channel pure)
  (onDone context (pure Nothing))
```

```
the sum is 5050
then Nothing, because (Just DeadlineExceeded)
```

A `Chan Int` is a real `chan int32` in Go, without boxing. `newChan` has no room, so each send
waits for a receiver; `newBufferedChan n` has room for `n`. `receive` gives you `Nothing` once the
channel is closed and empty, and `trySend` and `tryReceive` never wait.

`select2` and `select3` wait on that many cases (`onReceive`, `onSend`, `onDone`) and run whichever
goes first; `trySelect1` and `trySelect2` take a default that runs when none can go right away.
`withCancel`, `withTimeout` and `withDeadline` make contexts, and `threadDelayWith`,
`takeMVarWith`, `putMVarWith` and `readMVarWith` stop waiting once theirs is cancelled.

### Contexts in Aff

`Go.IO.Context.Aff` ties a context to a fiber. `withTimeoutAff` and `withCancelAff` hand your `Aff`
a context that's cancelled once the `Aff` is done, has thrown, or its fiber got killed, so the Go
calls you gave it stop waiting too. `untilDone` goes the other way and kills the `Aff` once the
context is done:

```purescript
main :: Effect Unit
main = launchAff_ do
  slept <- withTimeoutAff (Milliseconds 100.0) background \context ->
    toAff (threadDelayWith context (Milliseconds 5000.0))
  logShow slept
  outcome <- withTimeoutAff (Milliseconds 100.0) background \context ->
    untilDone context (delay (Milliseconds 5000.0) $> "finished")
  logShow outcome
```

```
false
(Left DeadlineExceeded)
```

Both give up after 100 ms. `awaitDone` waits in the fiber until a context is done and tells you why.

### Sharing state between threads

An `Effect.Ref` isn't safe between parallel `IO` threads. Two threads that `modify` the same `Ref`
at once can lose an update. Use an `MVar` (`modifyMVar_`, `withMVar`) or an `IORef` with
`atomicModifyIORef'` instead: those are atomic, however many threads hit them. googoo's
[Effect, Aff and IO](https://github.com/i-am-the-slime/iris-go-backend/blob/main/documentation/go/effects.md)
guide has the details.

Writing Go for a foreign import that takes an `IORef`? On the Go side it's a pointer with
`.Load()`, `.Store(value)` and `.Modify(f)`, and `New(value)` makes one. googoo calls these methods
directly for `readIORef`, `writeIORef` and `newIORef`, so your Go and the compiled PureScript read
the same way.

### ParIO

`ParIO` is to `IO` what `ParAff` is to `Aff`: its `<*>` runs both sides at the same time, so
everything in `Control.Parallel` works on `IO`:

```purescript
pages :: Array URL -> IO (Array String)
pages = parTraverse fetch

fastest :: IO String
fastest = parOneOf [ fromCache, fromNetwork ]
```

`parTraverse` keeps the order, and `parOneOf` returns whichever finishes first. If one side throws,
the whole throws right away, without waiting for the rest.

### IO and the rest of your program

`IO` and the rest of the program meet in three places:

- `toAff` runs an `IO` action from `Aff`. The fiber waits, the event loop doesn't: other fibers and
  HTTP handlers keep going.
- `liftEffect` runs an `Effect` from inside `IO`, so `Effect.Class.Console.log` just works in `IO`.
  It runs right there on the thread, at the same time as the other threads and the fibers, and costs
  nothing: it compiles to the `Effect`'s own code. So a `Ref` that a thread and a fiber both change
  is a data race, as it would be between two threads. Share an `IORef`, an `MVar` or a `Chan`
  instead. Starting a fiber with `launchAff_` from a thread is fine.
- `launchIO_` starts an `IO` action from `Effect`, like `launchAff_` does for `Aff`, and returns
  right away. `launchIO action callback` hands the callback an `Either Error a` on the action's
  thread once it's done.

### Different from GHC

- `threadDelay` takes `Milliseconds`, not microseconds.
- There's no `killThread`, and `race` doesn't cancel the loser. Go can't stop a goroutine from
  outside, so the loser runs to its end and its result is dropped. If a thread should stop early,
  hand it a `Context` and have it wait with `select2`, `threadDelayWith` or the `…With` MVar
  functions.
- `mapConcurrently`, `forConcurrently`, `replicateConcurrently` and their `_` versions take and
  return an `Array`, not any `Traversable`.
- The program doesn't wait for its threads. Wait for them with an `MVar` or `Async`.
- `unsafePerformEffect` inside `IO` is as unsupported as `unsafePerformIO` is risky in Haskell: the
  `Effect` runs on whatever goroutine evaluates it.
- No STM.

### Readers and writers

`Go.IO.Reader` and `Go.IO.Writer` are Go's `io.Reader` and `io.Writer`, so bytes can flow from one
place to another a piece at a time. Standard input, `Go.OS.File`s and bytes in memory are readers;
standard output, files and a `Buffer` are writers; and `go-compress` hands you more of both:

```purescript
main :: Effect Unit
main = launchIO_ do
  copied <- Writer.copy Stdio.stdout Stdio.stdin
  logShow copied
```

```
$ printf 'moin\nwelt\n' | googoo run
moin
welt
(Right 10)
```

`read` gives you the next piece, or `Nothing` at the end, `readAll` all of it, `write` and
`writeString` write, and `copy` is Go's `io.Copy`, destination first. They block their thread, like
the rest of `IO`. `File.create` opens a file for writing, and `File.reader` and `File.writer` turn a
`File` into one or the other.

### Errors are values

Go returns errors, so these bindings do too. Things that can fail return an `Either`, and `Go.Error`
has Go's `error` as `GoError`, with `message` to get at its text.

## go-os

```purescript
module Main where

import Prelude

import Data.Either (Either(..))
import Data.Maybe (maybe)
import Data.Newtype (un)
import Effect (Effect)
import Effect.Class.Console (log)
import Go.FilePath (FilePath(..))
import Go.OS (EnvName(..), EnvValue(..), FSError(..))
import Go.OS as OS
import Go.Path.Filepath as Filepath

main :: Effect Unit
main = do
  home <- OS.lookupEnv (EnvName "HOME")
  let notes = Filepath.join [ maybe (FilePath ".") (FilePath <<< un EnvValue) home, FilePath "notes.txt" ]
  OS.readFile notes >>= case _ of
    Right text -> log text
    Left (NotExist _) -> log ("nothing in " <> un FilePath notes <> " yet")
    Left other -> log (show other)
```

`Go.OS` sorts file system errors the way Go's `errors.Is` does: `NotExist`, `Exist`, `Permission`, or
`OtherError` with the original `GoError`. `Go.Path.Filepath` joins, splits, cleans and globs paths.

### Big files, a line at a time

`Go.OS.File`'s `forEachLine` reads a file a line at a time, without loading it whole, so this counts
the lines of a log of any size:

```purescript
main :: Effect Unit
main = do
  count <- Ref.new 0
  result <- File.forEachLine (FilePath "access.log") \_ -> Ref.modify_ (_ + 1) count
  case result of
    Right _ -> Ref.read count >>= logShow
    Left error -> log (show error)
```

Lines come without their `\n` or `\r\n`, and can be any length. `foldLines` does the same with a
plain function instead of an effect per line, and `forEachLineOf` and `foldLinesOf` take a `File`
you opened yourself with `open` or `withFile`.

### Standard input and output

`Go.OS.Stdio`'s `forEachLine` reads standard input a line at a time, as it arrives, so this is
`cat -n`:

```purescript
main :: Effect Unit
main = do
  count <- Ref.new 0
  result <- Stdio.forEachLine \line -> do
    number <- Ref.modify (_ + 1) count
    void (Stdio.writeStdout (show number <> " " <> line <> "\n"))
  either (log <<< show) pure result
```

Writes aren't buffered, so there's nothing to flush, and they come out in the order you make them,
mixed with `log` too. `readChunk` blocks its `IO` thread until the next piece of standard input
arrives, such as a key press.

### Text and bytes

Files come as `String` or as `Bytes`. A `String` is UTF-8 text: bytes that aren't valid UTF-8 turn
into U+FFFD, the replacement character. Want the bytes as they are? Use the `Bytes` version:
`readFileBytes`, `writeFileBytes`, `readAllBytes`.

## go-exec

A program that exits with a non-zero code isn't an error, it's output:

```purescript
module Main where

import Prelude

import Data.Either (Either(..))
import Effect (Effect)
import Effect.Class.Console (log)
import Go.OS (Arg(..), ExitCode(..))
import Go.OS.Exec (ExecError(..), Program(..), command)
import Go.OS.Exec as Exec

main :: Effect Unit
main = Exec.run (command (Program "git") [ Arg "status", Arg "--short" ]) >>= case _ of
  Right { exitCode: ExitCode 0, stdout } -> log stdout
  Right { stderr } -> log ("git failed: " <> stderr)
  Left (ProgramNotFound _) -> log "no git"
  Left (StartFailed error) -> log (show error)
```

`Arg`, `ExitCode` and the environment types come from `Go.OS`, so you'll want `go-os` too.

A command inherits your environment. Add variables with `Inherited`, or start from nothing with
`Only`:

```purescript
Exec.run ((command (Program "sh") [ Arg "-c", Arg "echo $GREETING" ])
  { environment = Inherited [ { name: EnvName "GREETING", value: EnvValue "moin" } ] })
```

`run` blocks until the command ends, like Go's `cmd.Run`. Want a few at once? `start` gives you the
running `Process`, and `wait` blocks only its own `IO` thread, like `cmd.Wait`, so these two sleep
at the same time:

```purescript
sleep seconds = do
  process <- Exec.start (command (Program "sleep") [ Arg seconds ]) # liftEffect
  traverse Exec.wait process

both <- mapConcurrently sleep [ "2", "2" ]
```

`kill` ends a started `Process`, and every thread that `wait`s for it gets the same output.

Pick where each stream goes with `stdin`, `stdout` and `stderr`. `Parent` passes a stream through to
your own, `Capture` collects it in the result:

```purescript
Exec.run ((command (Program "gum") [ Arg "choose", Arg "red", Arg "blue" ])
  { stdin = ParentStdin, stderr = Parent })
```

For programs that talk to the user, like an editor or `git commit`, `runInteractive` hands them your
terminal and gives you back their exit code:

```purescript
Exec.runInteractive (command (Program "vim") [ Arg "notes.md" ])
```

## go-http

The example at the top is a whole server. It's Go's `net/http`, and it blocks like it:
`listenAndServe` holds its thread for as long as it serves, `get` and `send` hold theirs until the
whole response is there, and `shutdown` until the requests in flight are answered. Bodies come as
`String` or, with `bodyBytes` and `responseBodyBytes`, as `Bytes`.

### A thread per request

A handler is `Request -> IO Response`, and Go runs each request's handler on a goroutine of its
own. So handlers really run at the same time, and one that waits for a database, another server or
a `threadDelay` blocks only its own request. Share state between them in an `IORef` or `MVar`, not
a `Ref`:

```purescript
count <- newIORef 0
server <- HTTP.start (Address ":8080") (visitor count) # liftEffect

visitor count _ = do
  visits <- atomicModifyIORef' count \seen -> (seen + 1) /\ (seen + 1)
  pure (HTTP.ok ("visitor " <> show visits))
```

A handler can call another server, even one in the same program, without anything getting stuck.

### Still in Aff?

`getAff`, `sendAff`, `shutdownAff`, `listenAndServeAff` and `fromAffHandler` (for `start`), and
`Exec.runAff`, `Exec.waitAff` and `Stdio.readChunkAff`, keep `Aff` programs compiling, with a
deprecation warning. Each is `toAff` of the blocking one, so you can do that yourself too:
`toAff (HTTP.get url)`.

## go-websocket

WebSockets, on [coder/websocket](https://github.com/coder/websocket). A server answers a `go-http`
request with `accept`, a client `dial`s:

```purescript
module Main where

import Prelude

import Data.Either (Either(..))
import Effect (Effect)
import Effect.Class (liftEffect)
import Go.IO (IO, launchIO_)
import Go.IO.Console (log, logShow)
import Go.Net.HTTP (Address(..), URL(..))
import Go.Net.HTTP as HTTP
import Go.Net.WebSocket (CloseReason(..), Connection, defaultAcceptOptions, normalClosure)
import Go.Net.WebSocket as WebSocket

main :: Effect Unit
main = launchIO_ do
  started <- HTTP.start (Address "localhost:8080") (\_ -> pure (WebSocket.accept defaultAcceptOptions echo)) # liftEffect
  case started of
    Left failure -> logShow failure
    Right server -> do
      talkTo (URL "ws://localhost:8080")
      HTTP.shutdown server

echo :: Connection -> IO Unit
echo connection = WebSocket.receive connection >>= case _ of
  Right message -> WebSocket.send connection message *> echo connection
  Left ended -> log ("server: the client left with " <> show ended)

talkTo :: URL -> IO Unit
talkTo url = WebSocket.dial url >>= case _ of
  Left failure -> logShow failure
  Right connection -> do
    _ <- WebSocket.sendText connection "moin"
    WebSocket.receive connection >>= logShow
    void (WebSocket.close normalClosure (CloseReason "done") connection)
```

```
(Right (Text "moin"))
server: the client left with (Closed 1000 "done")
```

It's all `IO`. A connection's handler runs on its request's thread, `receive` blocks its thread
until the next message comes and `send` until the message is out. One thread can `receive` while
others `send`, and messages from several threads arrive whole. In `Aff`, it's
`toAff (WebSocket.receive connection)`.

A message is `Text` or `Binary`. Once `receive` says `Left`, the connection is gone, and it says
why: `Closed` with the code and reason one side closed it with, `Cancelled` when the context you
gave `receiveWith` was done first, or `Broken` with the `GoError`. The connection is closed with
`normalClosure` when the handler returns, with `internalError` when it throws, and with `goingAway`
when the server shuts down, so a handler waiting in `receive` doesn't keep it waiting.
`connectionContext` is done once the connection is closed, for anything else that should stop then.

`ping` waits for the pong, which comes in through `receive`, so ping from another thread than the
one that receives. `receive` takes messages up to 32 KiB unless you `setReadLimit`.

By default only pages from the server's own host can connect, so another site can't use your
visitors' cookies. List the others in `originPatterns`. Subprotocols go in `subprotocols` on both
sides, and `subprotocol` says which one they agreed on.

`upgrade` gives you the same thing as a `TakeOver`, for other servers, such as
[yoga-go-http-om](https://github.com/rowtype-yoga/purescript-yoga-go-http-om)'s `addTakeOver`.

`googoo run` fetches coder/websocket by itself. With `googoo go`, run `go mod tidy` in the output
directory before `go build`.

## go-time

Go's `time`, as it is: a `Time` is Go's `time.Time`, to the nanosecond and in a time zone, and a
`Duration` is Go's, nanoseconds in an `Int`:

```purescript
module Main where

import Prelude

import Data.Date.Component (Month(..))
import Data.Either (Either(..))
import Effect (Effect)
import Effect.Class.Console (log)
import Go.Time (LocationName(..), rfc3339)
import Go.Time as Time

main :: Effect Unit
main = do
  started <- Time.now
  Time.loadLocation (LocationName "Europe/Berlin") >>= case _ of
    Left error -> log (show error)
    Right berlin -> do
      let noon = Time.date { year: 2024, month: March, day: 30, hour: 12, minute: 0, second: 0, nanosecond: 0 } berlin
      log (Time.format rfc3339 noon)
      log (Time.format rfc3339 (Time.addDate 0 0 1 noon))
      log (Time.format rfc3339 (Time.add (Time.hours 24) noon))
  log (show (Time.parseDuration "1h30m" <#> Time.inMinutes))
  log (show (Time.minutes 90 <> Time.milliseconds 1500))
  elapsed <- Time.since started
  log (if elapsed < Time.seconds 1 then "fast" else "slow")
```

```
2024-03-30T12:00:00+01:00
2024-03-31T12:00:00+02:00
2024-03-31T13:00:00+02:00
(Right 90.0)
1h30m1.5s
fast
```

Berlin switched to summer time that night, so a day later is still noon, but 24 hours later is
one o'clock. `now` reads the monotonic clock too, so `since` measures how long something took
even if the system clock gets set in between.

Layouts are Go's: write how Go's reference time, Monday 2 January 2006 at 15:04:05, would look,
or take one of Go's own, `rfc3339`, `rfc3339Nano`, `kitchen`, `dateTime`, `dateOnly` and the rest.
`parse` reads them back, and `parseInLocation` reads a wall clock in a time zone.

Two `Time`s are equal when they're the same instant, wherever they're shown, as Go's `Equal`
says. `year`, `month`, `weekday`, `isoWeek` and friends read the wall clock where the time is
shown; `inLocation`, `toUTC` and `toLocal` move it. `loadLocation` reads the time zones from the
system.

### Timers

`sleep`, `after` and tickers are Go's, in `IO`, and `after` and `ticks` are channels for
`Go.IO.Select`:

```purescript
main :: Effect Unit
main = do
  _ <- Time.afterFunc (Time.milliseconds 500) (log "half a second later")
  launchIO_ do
    ticker <- Time.newTicker (Time.milliseconds 100) # liftEffect
    deadline <- Time.after (Time.milliseconds 350)
    ticked <- ticksUntil deadline ticker 0
    Time.stopTicker ticker # liftEffect
    log (show ticked <> " ticks")

ticksUntil :: ReceiveChan Time -> Ticker -> Int -> IO Int
ticksUntil deadline ticker count = select2
  (onReceive (Time.ticks ticker) \_ -> ticksUntil deadline ticker (count + 1))
  (onReceive deadline \_ -> pure count)
```

```
3 ticks
half a second later
```

`afterFunc` runs its `IO` action on a thread of its own, and the program waits for it unless you
`stopTimer` it first. In `Aff`, `sleepAff` and `nextTickAff` wait in the fiber, and killing the
fiber stops them.

### Instant, DateTime and JSDate

Libraries that speak `datetime` or `js-date`, such as yoga-json, get theirs with `toInstant`,
`toDateTime` and `toJSDate`, and you get a `Time` back with `fromInstant`, `fromDateTime` and
`fromJSDate`:

```purescript
main :: Effect Unit
main = do
  let moment = Time.toUTC (Time.fromUnix 1_700_000_000 0)
  JSDate.toISOString (Time.toJSDate moment) >>= log
  log (show (Time.toInstant moment))
  log (show (Time.format rfc3339 <<< Time.fromDateTime <$> Time.toDateTime moment))
```

```
2023-11-14T22:13:20.000Z
(Just (Instant (Milliseconds 1700000000000.0)))
(Just "2023-11-14T22:13:20Z")
```

They keep the milliseconds; an `Instant` or a `DateTime` is read as UTC. `toInstant` and
`toDateTime` are `Nothing` for years `Instant` can't hold, and `fromJSDate` for an invalid date.

## go-bytes

```purescript
module Main where

import Prelude

import Effect (Effect)
import Effect.Class.Console (log)
import Go.Bytes (ByteCount(..))
import Go.Bytes as Bytes

main :: Effect Unit
main = do
  let greeting = Bytes.fromString "moin, Welt 👋"
  log (show (Bytes.size greeting) <> " bytes")
  log (Bytes.toString (Bytes.slice (ByteCount 6.0) (ByteCount 10.0) greeting))
  log (show (Bytes.toArray (Bytes.fromString "hi")))
```

```
15.0 bytes
Welt
[104,105]
```

Sizes are `ByteCount`s, a `Number`, as they would be on JavaScript, where an `Int` has 32 bits.
Under googoo an `Int` is Go's 64-bit `int`, so `Bytes.sizeInt` and `OS.sizeInt` give you an `Int`
that fits any file. `Bytes` never change: everything that makes bytes makes new ones.

## go-crypto

```purescript
module Main where

import Prelude

import Data.Either (Either(..))
import Effect (Effect)
import Effect.Class.Console (log)
import Go.Crypto.Hash (Algorithm(..), Digest(..), hashFile, hashString)
import Go.FilePath (FilePath(..))

main :: Effect Unit
main = do
  log (show (hashString SHA256 "moin"))
  hashFile SHA256 (FilePath "spago.yaml") >>= case _ of
    Right (Digest digest) -> log digest
    Left error -> log (show error)
```

Digests are lowercase hex, as `sha256sum` prints them. `hashFile` reads the file a piece at a time,
so it can be any size. There's `MD5`, `SHA1`, `SHA224`, `SHA256`, `SHA384`, `SHA512`, `SHA3_256` and
`SHA3_512`; MD5 and SHA-1 are only good for checksums other programs expect.

The rest of go-crypto, go-jwt and go-oauth are drafts whose API is still being designed. What
they hold to already: secrets (keys, passwords, tokens) show as `<…>` and have no `Eq`, comparisons
of MACs and hashes take constant time, a JWT's algorithm comes from the key that verifies it and
never from its header (`none` and HMAC-with-a-public-key tokens are refused), argon2id hashes at
OWASP's cost, RSA keys have at least 2048 bits, and JWK Sets are fetched again for an unknown key
id at most every 30 seconds and never read past 1 MiB.

## go-encoding

```purescript
module Main where

import Prelude

import Effect (Effect)
import Effect.Console (log, logShow)
import Go.Bytes as Bytes
import Go.Encoding.Base64 (Encoding(..))
import Go.Encoding.Base64 as Base64
import Go.Encoding.Hex as Hex

main :: Effect Unit
main = do
  log (Base64.encodeString StdEncoding "moin 👋")
  log (Base64.encode RawURLEncoding (Bytes.fromArray [ 251, 255, 191 ]))
  logShow (Base64.decodeString StdEncoding "bW9pbiDwn5GL")
  log (Hex.encodeString "moin")
  logShow (Hex.decode "6d6f696g")
```

```
bW9pbiDwn5GL
-_-_
(Right "moin 👋")
6d6f696e
(Left (InvalidCharacter 'g'))
```

Base64 has Go's four encodings: `StdEncoding` with `+` and `/`, `URLEncoding` with `-` and `_`,
and the `Raw` ones of each, without `=` padding. Base32 has `StdEncoding` and `HexEncoding`, and
their `Raw` ones. A broken input says where it breaks, `CorruptInput 4`. `Hex.dump` prints bytes
the way `hexdump -C` does.

## go-compress

```purescript
module Main where

import Prelude

import Data.Array as Array
import Data.Either (Either(..))
import Effect (Effect)
import Effect.Class (liftEffect)
import Go.Bytes as Bytes
import Go.Compress.Gzip (Level(..))
import Go.Compress.Gzip as Gzip
import Go.FilePath (FilePath(..))
import Go.IO (launchIO_)
import Go.IO.Console (log, logShow)
import Go.IO.Writer as Writer
import Go.OS.File as File
import Go.OS.Stdio as Stdio

main :: Effect Unit
main = launchIO_ do
  let poem = Bytes.fromString "Der Mond ist aufgegangen, die goldnen Sternlein prangen. "
  let verses = Array.fold (Array.replicate 100 poem)
  log (show (Bytes.sizeInt verses) <> " bytes, gzipped " <> show (Bytes.sizeInt (Gzip.compress BestCompression verses)))
  logShow (Bytes.toString <$> Gzip.decompress (Gzip.compress BestSpeed poem))
  File.create (FilePath "stdin.gz") # liftEffect >>= case _ of
    Left failure -> logShow failure
    Right file -> do
      copied <- Gzip.withCompressingWriter DefaultCompression (File.writer file) \gzip ->
        Writer.copy gzip Stdio.stdin
      _ <- File.close file # liftEffect
      logShow copied
```

```
$ seq 1 100000 | googoo run
5700 bytes, gzipped 104
(Right "Der Mond ist aufgegangen, die goldnen Sternlein prangen. ")
(Right (Right 588895))
$ gunzip -c stdin.gz | tail -1
100000
```

`compress` and `decompress` do it in one go, on `Bytes`. For anything big, stream it:
`withCompressingWriter` hands you a `Writer` that compresses into another one, and writes gzip's
end once your action is done (the outer `Either` says whether that worked, the inner one is your
action's). `decompressingReader` turns a `Reader` of gzip into a `Reader` of what's in it. The same
four are in `Go.Compress.Zlib`, for zlib.

## go-archive

```purescript
module Main where

import Prelude

import Data.Either (Either(..))
import Data.Foldable (for_)
import Effect (Effect)
import Go.Archive (EntryName(..))
import Go.Archive.Tar (Compression(..))
import Go.Archive.Tar as Tar
import Go.Archive.Zip as Zip
import Go.Bytes as Bytes
import Go.FilePath (FilePath(..))
import Go.IO (launchIO_)
import Go.IO.Console (log, logShow)

main :: Effect Unit
main = launchIO_ do
  let notes = [ { name: EntryName "notes/monday.txt", contents: Bytes.fromString "moin" } ]
  _ <- Zip.create (FilePath "notes.zip") notes
  Zip.entries (FilePath "notes.zip") >>= case _ of
    Right entries -> for_ entries \{ name, size } -> log (show name <> " " <> show size)
    Left error -> logShow error
  Zip.extract (FilePath "notes.zip") (FilePath "unpacked") >>= logShow
  _ <- Tar.createFromDirectory Gzipped (FilePath "unpacked.tar.gz") (FilePath "unpacked")
  Tar.readEntry Gzipped (EntryName "notes/monday.txt") (FilePath "unpacked.tar.gz")
    >>= (map Bytes.toString >>> logShow)
```

```
"notes/monday.txt" 4
(Right unit)
(Right "moin")
```

`Go.Archive.Zip` and `Go.Archive.Tar` do the same five things: `entries` lists, `readEntry` reads
one file, `extract` unpacks into a directory, `create` packs `Bytes` you have, and
`createFromDirectory` packs a directory. Tar takes `Uncompressed` or `Gzipped` first.

`extract` checks every name before it writes anything. A name like `../../.bashrc` or `/etc/passwd`
gets you `UnsafeEntryName` and an untouched disk, and it writes through Go's `os.Root`, so a link
that's already in the directory can't lead out of it either. Links in the archive are skipped.
Errors are `FileError` with `go-os`'s `FSError`, `Corrupt` when the file isn't that kind of
archive, and `NoSuchEntry`.

## go-csv

```purescript
module Main where

import Prelude

import Data.Either (Either(..))
import Effect (Effect)
import Effect.Class.Console (log)
import Go.Encoding.CSV (defaultReadOptions, defaultWriteOptions)
import Go.Encoding.CSV as CSV
import Go.FilePath (FilePath(..))

main :: Effect Unit
main = do
  read <- CSV.forEachRecord (defaultReadOptions { separator = ';' }) (FilePath "prices.csv") \record ->
    log (show record)
  case read of
    Right _ -> log (CSV.format defaultWriteOptions [ [ "name", "says" ], [ "ada", "hi, there" ] ])
    Left error -> log (show error)
```

`forEachRecord` reads a record at a time, without loading the file whole, and hands you its fields
as an `Array String`. `foldRecords` keeps a running result instead, `forEachRecordOf` reads a
`Go.OS.File`, and `forEachStdinRecord` reads standard input. The options are Go's: `separator`,
`comment`, `fieldsPerRecord` (`SameAsFirst`, `Exactly n` or `AnyNumber`), `lazyQuotes` and
`trimLeadingSpace`. A broken record stops the reading with a `ParseError` that says where and why.

`writeFile` writes all records at once, and `withFileWriter` hands you a function that writes one
record at a time, for when they come out of a loop. Fields get quotes only when they need them.

## go-map

```purescript
module Main where

import Prelude

import Data.Foldable (for_)
import Data.Maybe (Maybe(..), maybe)
import Effect (Effect)
import Effect.Console (logShow)
import Go.Map as GoMap

main :: Effect Unit
main = do
  counts <- GoMap.new
  for_ [ "to", "be", "or", "not", "to", "be" ] \word ->
    GoMap.alter (Just <<< maybe 1 (_ + 1)) word counts
  GoMap.size counts >>= logShow
  GoMap.lookup "to" counts >>= logShow
  GoMap.entries counts >>= logShow
```

```
4
(Just 2)
[(Tuple "be" 2),(Tuple "not" 1),(Tuple "or" 1),(Tuple "to" 2)]
```

A `GoMap` is Go's `map[K]V`: you change it in place, in `Effect`, like a `Ref`. Keys are `Int`,
`String`, `Char` or `Number`. Go visits a map in random order, so `entries`, `keys` and `values`
sort by key.

Reach for it when a map lives on and keeps changing, say a cache your program updates all the time.
A `Data.Map` that only one loop builds already becomes a Go map when googoo compiles it, so start
with that.

### Going through a map in Go's order

```purescript
module Main where

import Prelude

import Effect (Effect)
import Effect.Console (logShow)
import Go.Map as GoMap

main :: Effect Unit
main = do
  stock <- GoMap.new
  GoMap.insert "apples" 12 stock
  GoMap.insert "pears" 7 stock
  GoMap.insert "plums" 30 stock
  GoMap.foldUnordered (\total _ count -> total + count) 0 stock >>= logShow
  lowOnStock <- GoMap.new
  GoMap.forEachUnordered (\fruit count -> when (count < 10) (GoMap.insert fruit count lowOnStock)) stock
  GoMap.entries lowOnStock >>= logShow
```

```
49
[(Tuple "pears" 7)]
```

`foldUnordered` and `forEachUnordered` are Go's `for key, value := range m`: every entry once, no
sorting, no array in between. Summing the values of a million entries takes about 5 ms, as long as
the Go loop does, where `values` and a `foldl` take about 90 ms.

The catch is the order. It's whatever Go feels like, and it changes from one run to the next, so
only compute things that come out the same either way: sums, counts, the largest value, another
map. If you need the entries in order, use `entries`.

## go-strings

```purescript
module Main where

import Prelude

import Data.Foldable (for_)
import Effect (Effect)
import Effect.Console (log, logShow)
import Go.Strings.Builder as Builder

main :: Effect Unit
main = do
  table <- Builder.new
  for_ [ { name: "Ada", age: 36 }, { name: "Grace", age: 85 } ] \{ name, age } -> do
    Builder.append name table
    Builder.appendChar ',' table
    Builder.appendInt age table
    Builder.appendChar '\n' table
  Builder.toString table >>= log
  Builder.length table >>= logShow
```

```
Ada,36
Grace,85

16
```

A `Builder` is Go's `strings.Builder`: you append to it in place, in `Effect`, and a million
appends take a few milliseconds, about what Go takes. googoo already turns a fold or a `Ref` that
builds a string with `<>` into one buffer, so start with that. Reach for a `Builder` when the pieces
come from all over: from callbacks, from several functions, or from a loop that does more than
build.

You get what `<>` would give you, even when one piece ends in the first half of an emoji and the
next one starts with the second. `length` counts UTF-16 code units, like
`Data.String.CodeUnits.length`. `toString` doesn't copy, and the string it gives you stays the same
however much you append afterwards. `reset` starts over, and `newWithCapacity` makes room for that
many bytes up front.

## go-optparse

[optparse](https://pursuit.purescript.org/packages/purescript-optparse) works on Go as it is,
except for the three functions that talk to Node: `execParser`, `customExecParser` and
`handleParseResult`. `Go.Options.Applicative` is all of `Options.Applicative` with those three on
Go's `os`, so import it instead and you're done:

```purescript
module Main where

import Prelude

import Data.Monoid (power)
import Effect (Effect)
import Effect.Class.Console (log)
import Go.Options.Applicative (Parser, execParser, fullDesc, help, helper, info, int, long, metavar, option, progDesc, short, showDefault, strArgument, value, (<**>))

type Greeting = { name :: String, times :: Int }

greeting :: Parser Greeting
greeting = ado
  name <- strArgument (metavar "NAME" <> help "Who to greet")
  times <- option int (long "times" <> short 'n' <> metavar "N" <> value 1 <> showDefault <> help "How often")
  in { name, times }

main :: Effect Unit
main = do
  { name, times } <- execParser (info (greeting <**> helper) (fullDesc <> progDesc "Says moin"))
  log (power ("moin " <> name <> "! ") times)
```

```
$ greet Ada -n 2
moin Ada! moin Ada!
$ greet
Missing: NAME

Usage: greet NAME [-n|--times N]
  Says moin
$ echo $?
1
```

Help, errors, exit codes and bash completion come out byte for byte as on Node: `--help` goes to
standard output with 0, mistakes to standard error with 1 (or your `failureCode`). The program's
name in the usage is the binary's.

## go-slog

```purescript
module Main where

import Prelude

import Data.Time.Duration (Milliseconds(..))
import Effect (Effect)
import Go.Log.Slog (Format(..), Level(..), defaultOptions)
import Go.Log.Slog as Log

main :: Effect Unit
main = do
  logger <- Log.newLogger defaultOptions
  Log.info logger "listening" { address: ":8080", tls: false }
  Log.warn (Log.withGroup "request" logger) "slow" { path: "/report", took: Milliseconds 1250.0 }
  json <- Log.newLogger (defaultOptions { format = JSON, level = Debug })
  Log.debug (Log.with { service: "api" } json) "cache" { hits: 41, keys: [ "a", "b" ], user: { id: 7, name: "Ada" } }
```

```
time=2026-12-10T10:24:31.373+01:00 level=INFO msg=listening address=:8080 tls=false
time=2026-12-10T10:24:31.374+01:00 level=WARN msg=slow request.path=/report request.took=1.25s
{"time":"2026-12-10T10:24:31.374067+01:00","level":"DEBUG","msg":"cache","service":"api","hits":41,"keys":["a","b"],"user":{"id":7,"name":"Ada"}}
```

It's Go's `log/slog`, and the attributes are a record. Strings, numbers, booleans, arrays,
`Milliseconds` (a duration), `Instant`s, `GoError`s and nested records (a group) all work, and a
field that's `Nothing` is left out. Fields come in the order of their labels, A to Z.

`with` adds attributes to every record a logger writes, `withGroup` puts them in a group, and
`enabled` tells you whether a level gets through, for logs that are expensive to put together.
The options pick `Text` or `JSON`, the lowest `Level`, `Stdout` or `Stderr`, and `timestamps: false`
leaves out the time, when journald or Docker add one anyway.

Logging works in `Effect`, `Aff` and `IO`, from any thread: each record comes out whole.

## go-signal

```purescript
module Main where

import Prelude

import Effect (Effect)
import Effect.Aff (launchAff_)
import Effect.Class.Console (log)
import Go.OS.Signal (Signal(..), awaitSignalAff)

main :: Effect Unit
main = launchAff_ do
  log "press Ctrl-C"
  signal <- awaitSignalAff [ Interrupt, Terminate ]
  log ("got " <> show signal <> ", cleaning up")
```

```
press Ctrl-C
^Cgot Interrupt, cleaning up
```

While something waits for a signal, it doesn't end the program. Once nothing does any more, it
does again, so a second Ctrl-C still gets through. `awaitSignal` blocks an `IO` thread instead,
`awaitSignalWith` gives up once its context is done, `onSignal` calls you back for every signal
until you `stopListening`, and `notifyContext` is Go's `signal.NotifyContext`.

### Shutting down gracefully

`shutdownGracefully` waits for Ctrl-C or `kill`, then stops your server and lets the requests in
flight finish. Hand it go-http's `shutdown` or yoga-go-http-om's `close`:

```purescript
serve logger settings = HTTP.start settings.address (answer logger) # liftEffect >>= case _ of
  Left failure -> do
    Log.error logger "could not listen" { address: un Address settings.address, error: failure }
    OS.exit (ExitCode 1) # liftEffect
  Right server -> do
    Log.info logger "listening" { address: un Address (HTTP.serverAddress server) }
    outcome <- shutdownGracefully settings.grace (HTTP.shutdown server)
    reportAndExit logger outcome
```

It gives you `Stopped` once everything's answered, `GraceExpired` if that took longer than the
grace period, and `Forced` if a second signal came first. In the last two cases the server is
still finishing, so `exit` if you don't want to wait for it. `shutdownGracefullyAff` does the same
in `Aff`, with `closeAff`, and kills a stop that takes too long. The whole program is
[tiny-service](examples/tiny-service).

## go-sql

Go's `database/sql`, with SQLite built in. The SQLite is [modernc.org/sqlite](https://pkg.go.dev/modernc.org/sqlite),
SQLite translated to Go, so there's no cgo and your binary still cross-compiles:

```purescript
module Main where

import Prelude

import Data.Either (Either(..))
import Data.Foldable (for_)
import Effect (Effect)
import Effect.Class (liftEffect)
import Go.Database.SQL (Constraint(..), SQL(..), SQLError(..))
import Go.Database.SQL as SQL
import Go.Database.SQL.SQLite as SQLite
import Go.Database.SQL.Typed (executeMutation, executeSql)
import Go.IO (launchIO_)
import Go.IO.Console (log)
import Yoga.SQL.Types (int, sql, str, (^))

type Person = { name :: String, age :: Int }

main :: Effect Unit
main = launchIO_ do
  opened <- SQLite.openInMemory # liftEffect
  for_ opened \db -> do
    _ <- SQL.execute (SQL "CREATE TABLE people (name TEXT PRIMARY KEY, age INTEGER NOT NULL)") [] db
    for_ [ { name: "Ada", age: 36 }, { name: "Grace", age: 85 }, { name: "Ada", age: 37 } ] \person ->
      executeMutation insert person db >>= case _ of
        Right _ -> pure unit
        Left (ConstraintViolation PrimaryKey _) -> log (person.name <> " is already there")
        Left error -> log (show error)
    people <- executeSql @_ @Person olderThan { age: 40 } db
    log (show people)
  where
  insert = sql ("INSERT INTO people VALUES (" ^ str @"name" ^ ", " ^ int @"age" ^ ")")
  olderThan = sql ("SELECT name, age FROM people WHERE age > " ^ int @"age")
```

```
Ada is already there
(Right [{ age: 85, name: "Grace" }])
```

Queries are [yoga-sql-types](https://github.com/rowtype-yoga/purescript-yoga-sql-types)' typed
ones: the record you pass has a field for each parameter, and rows come back read by yoga-json.
`executeSql`, `executeSqlOne` and `executeMutation` are named and ordered like yoga-postgres's
`TypedQuery`, and `Go.Database.SQL` has its `query`, `queryOne`, `execute`, `prepare`,
`withTransaction` and friends, so code moves between Postgres and SQLite mostly by its imports.
Write queries with `Yoga.SQL.Types`, whose parameters are SQLite's `?`. Unlike yoga-postgres,
nothing throws: you get an `Either` with an `SQLError` that says which constraint broke, that the
database was busy, or that the statement ran out of time.

Statements are `IO`: each one blocks its thread until SQLite answers, like `database/sql` does, so
threads query at the same time. From `Aff`, run them with `toAff`, and your other fibers keep
going meanwhile. To have a killed fiber cancel its statement, give it a context that ends with the
fiber:

```purescript
olderThan :: Int -> Connection -> Aff (Either QueryError (Array Person))
olderThan age db = withCancelAff background \context ->
  executeSql @_ @Person query { age } (withContext context db) # toAff
  where
  query = sql ("SELECT name, age FROM people WHERE age > " ^ int @"age")
```

Some more:

- `withTransaction` runs an action in a transaction, on a `Connection` of its own. It commits a
  `Right`, and rolls back a `Left` or an exception.
- `prepare` a statement once and run it with `queryPrepared` or `executePrepared`, on a
  transaction's `Connection` too.
- `withTimeout (Milliseconds 500.0) db` cancels each statement that takes longer, with `TimedOut`,
  and `withContext` runs them under a `Go.IO.Context`, failing with `Canceled` once it's done.
- `setPoolSettings` sets how many connections the pool opens and keeps, and for how long.
- `SQLite.open` opens a file, with foreign keys on and up to five seconds of waiting for another
  writer. `SQLite.openInMemory` keeps exactly one connection, since each new one would be a new,
  empty database.

A row is a `Foreign` object of its columns. Integers come as `Int`s (64 bits here, so ids are
safe), and those of a `BOOLEAN` column as `Boolean`s, since SQLite stores them as 0 and 1. A
`DATETIME` comes as its RFC 3339 text, `NULL` as `null`, so `Maybe` fields work, and a blob as
`Bytes` that `readBytes` reads. `bytesParameter` stores some.

## go-config

Settings from `.env`, YAML and TOML files, read into records with yoga-json:

```purescript
module Main where

import Prelude

import Data.Either (Either(..))
import Data.Maybe (Maybe(..))
import Data.Newtype (un)
import Effect (Effect)
import Effect.Class.Console (log)
import Go.Config (ConfigError(..), Line(..))
import Go.Config.DotEnv as DotEnv
import Go.Config.YAML as YAML
import Go.Error (ErrorMessage(..))
import Go.FilePath (FilePath(..))
import Go.OS (EnvName(..))
import Go.OS as OS

type Config = { server :: { host :: String, port :: Int }, admins :: Array String }

main :: Effect Unit
main = do
  _ <- DotEnv.load (FilePath ".env")
  token <- OS.lookupEnv (EnvName "API_TOKEN")
  YAML.readFile @Config (FilePath "config.yaml") >>= case _ of
    Right config -> log (config.server.host <> ":" <> show config.server.port <> ", token " <> show token)
    Left (SyntaxError { line: Just (Line line), message }) -> log ("config.yaml:" <> show line <> ": " <> un ErrorMessage message)
    Left error -> log (show error)
```

With this `config.yaml` and `.env`:

```yaml
defaults: &defaults
  host: localhost
  port: 8080
server:
  <<: *defaults
  port: 9090
admins: [ada, grace]
```

```bash
API_TOKEN="s3cret" # not in git
```

```
localhost:9090, token (Just "s3cret")
```

and with `host: [localhost` in the YAML:

```
config.yaml:2: did not find expected ',' or ']'
```

`Go.Config.YAML` reads with [yaml.v3](https://pkg.go.dev/gopkg.in/yaml.v3) and
`Go.Config.TOML` with [BurntSushi/toml](https://pkg.go.dev/github.com/BurntSushi/toml). Both give
you `decode` for a string, `readFile` for a file and `parse` for the `Foreign` itself, the one
`JSON.parse` would make of the same data, with keys in the file's order. YAML's anchors, aliases
and merge keys (`<<`) are resolved, and `parseDocuments` and `decodeDocuments` read every document
of a `---` stream. Dates and times become their RFC 3339 text, a date on its own just the date.

Integers are 64-bit `Int`s in the `Foreign`, exactly. A YAML integer beyond that becomes the
nearest `Number`, and TOML refuses one. yoga-json reads an `Int` by way of a `Number`, though, so
an `Int` field takes integers up to 2^53 exactly.

Everything that goes wrong is a `ConfigError`: a `SyntaxError` with its line and, for TOML and
`.env`, its column, a `DecodeError` with yoga-json's errors, or a `FileError`.

`DotEnv.load` sets the file's variables that aren't set yet, so your shell wins, and
`loadOverriding` sets them all. Values can be quoted, double quotes take `\n` and friends, `export `
in front is fine, a `#` after a space starts a comment, and `${NAME}` or `$NAME` is a variable set
before. `DotEnv.parse` gives you the variables without touching the environment.

## go-spec

spec-node's `runSpecAndExitProcess`, for Go. Make it your test main:

```purescript
module Test.Main where

import Prelude

import Effect (Effect)
import Test.Spec (describe, it)
import Test.Spec.Assertions (shouldEqual)
import Test.Spec.Reporter.Console (consoleReporter)
import Test.Spec.Runner.Go (runSpecAndExitProcess)

main :: Effect Unit
main = runSpecAndExitProcess [ consoleReporter ] do
  describe "addition" do
    it "adds" do
      (1 + 1) `shouldEqual` 2
```

```
$ googoo run --main Test.Main
addition
  ✓︎ adds

Summary
1/1 test passed

$ echo $?
0
```

The program exits with 0 when every spec passed and 1 when one failed. spec's own `runSpec` would
work too, but it prints a warning about Node.js first. `runSpecAndExitProcess'` takes a `Config`
for timeouts, `failFast` and filtering; its `exit` doesn't matter, it always exits.

List `go-spec` and `spec` as your test dependencies:

```yaml
  test:
    main: Test.Main
    dependencies:
      - go-spec
      - spec
```

## Testing

```bash
./test.sh
```

compiles the specs of every package with googoo and runs them. Set `IRIS_GO` to a local iris-go
checkout to build against that.
