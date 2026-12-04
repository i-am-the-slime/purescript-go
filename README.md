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
| `go-io` | `Go.IO`, `Go.IO.IORef`, `Go.IO.MVar`, `Go.IO.Chan`, `Go.IO.Select`, `Go.IO.Context`, `Go.IO.Async`, `Go.IO.Console`, `Go.IO.Internal`, `Go.Error` | Haskell's `IO` on goroutines, and Go's `error` |
| `go-os` | `Go.OS`, `Go.OS.File`, `Go.OS.Stdio`, `Go.FilePath`, `Go.Path.Filepath` | files, directories, environment, arguments, exit, standard input and output, paths |
| `go-exec` | `Go.OS.Exec` | run programs, collect their output or hand them the terminal |
| `go-http` | `Go.Net.HTTP` | a server and a client |
| `go-time` | `Go.Time` | Go's time layouts, sleep |
| `go-bytes` | `Go.Bytes` | `[]byte`, for files and bodies that aren't text |
| `go-crypto` | `Go.Crypto.Hash` | MD5, SHA-1, SHA-256 and SHA-512 of strings, bytes and files |
| `go-csv` | `Go.Encoding.CSV` | read CSV a record at a time, write it |
| `go-map` | `Go.Map` | Go's built-in map, read and written in `Effect` like a `Ref` |
| `go-strings` | `Go.Strings.Builder` | build a long string a piece at a time, like Go's `strings.Builder` |
| `go-spec` | `Test.Spec.Runner.Go` | run purescript-spec specs and exit with their result |

Take what you need, each one brings along the ones it builds on.

## Examples

- [largest-files](examples/largest-files): the ten largest files under a directory, one goroutine
  per directory, a typed channel, and a deadline that stops every one of them cleanly. Next to it,
  the same program in plain Go.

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

If you know Haskell's `IO`, this is that. `IO` actions run on goroutines, off the event loop, so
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
  In a program that uses `Aff` anywhere (`launchAff_`, an `AVar`, a `Promise`, also inside a
  library), it waits for the program's main event loop and runs the `Effect` there, where the
  fibers live. Keep these short, no fiber runs while one does. Each trip to the event loop and back
  costs about 80 ns, so a hot loop keeps its state in an `IORef`, which never leaves the thread's
  goroutine. Without any `Aff` there are no fibers to wait for, and `liftEffect` runs the `Effect`
  right there on the thread, at the same time as the others.
- `launchIO_` starts an `IO` action from `Effect`, like `launchAff_` does for `Aff`, and returns
  right away. `launchIO action callback` hands the callback an `Either Error a` on the event loop
  once the action is done.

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
  `Effect` runs on whatever goroutine evaluates it, off the event loop.
- No STM.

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

## go-time

```purescript
module Main where

import Prelude

import Data.Either (Either(..))
import Effect (Effect)
import Effect.Class.Console (log)
import Go.Error (message)
import Go.Time (Layout(..), dateOnly, rfc3339)
import Go.Time as Time

main :: Effect Unit
main = case Time.parse rfc3339 "2026-11-23T09:30:00Z" of
  Right instant -> do
    log (Time.format dateOnly instant)
    log (Time.format (Layout "Mon, 02 Jan 2006 15:04") instant)
  Left error -> log (show (message error))
```

```
2026-11-23
Mon, 23 Nov 2026 09:30
```

Layouts are Go's: write how Go's reference time, Monday 2 January 2006 at 15:04:05, would look.
Times are `Instant`s, formatted in UTC.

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
so it can be any size. There's `MD5`, `SHA1`, `SHA256` and `SHA512`; MD5 and SHA-1 are only good
for checksums other programs expect.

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
