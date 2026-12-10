module Go.OS.Stdio
  ( readAll
  , readAllBytes
  , forEachLine
  , readChunk
  , readChunkAff
  , writeStdout
  , writeStdoutBytes
  , writeStderr
  , writeStderrBytes
  , stdinIsTerminal
  , stdoutIsTerminal
  , stdin
  , stdout
  , stderr
  ) where

import Prelude

import Data.Either (Either(..))
import Data.Maybe (Maybe(..))
import Effect (Effect)
import Effect.Aff (Aff)
import Go.Bytes (Bytes)
import Go.Error (GoError)
import Go.IO (toAff)
import Go.IO.Internal (IO(..))
import Go.IO.Reader (Reader)
import Go.IO.Writer (Writer)
import Prim.TypeError (class Warn, Text)

-- | Reads standard input to its end, as UTF-8 text.
readAll :: Effect (Either GoError String)
readAll = readAllImpl Left Right

readAllBytes :: Effect (Either GoError Bytes)
readAllBytes = readAllBytesImpl Left Right

-- | Reads standard input a line at a time, as it arrives, and hands each line to the callback
-- | without its line ending (`\n` or `\r\n`). A last line without a line ending counts too. Lines
-- | can be any length.
forEachLine :: (String -> Effect Unit) -> Effect (Either GoError Unit)
forEachLine handle = forEachLineImpl Left (Right unit) handle

-- | Waits for the next piece of standard input and returns what arrived, such as a single key
-- | press when the terminal is in raw mode. `Nothing` means the input has ended. It blocks this
-- | thread, as a read in Go does, and other threads keep running. A character split between two
-- | reads comes whole with the second. Threads reading at once each get different pieces.
readChunk :: IO (Either GoError (Maybe String))
readChunk = IO (readChunkImpl Left (Right Nothing) (Right <<< Just))

foreign import readChunkImpl :: forall r. (GoError -> r) -> r -> (String -> r) -> Effect r

-- | `readChunk` for `Aff`, on a thread of its own so that other fibers keep going.
readChunkAff
  :: Warn (Text "Go.OS.Stdio.readChunkAff is deprecated: readChunk blocks in IO; from Aff, toAff readChunk")
  => Aff (Either GoError (Maybe String))
readChunkAff = toAff readChunk

-- | Writes the text to standard output as it is, without adding a newline. Writes aren't
-- | buffered, so there is nothing to flush, and they interleave with `Effect.Console.log` in
-- | program order.
writeStdout :: String -> Effect (Either GoError Unit)
writeStdout = writeStdoutImpl Left (Right unit)

writeStdoutBytes :: Bytes -> Effect (Either GoError Unit)
writeStdoutBytes = writeStdoutBytesImpl Left (Right unit)

-- | Like `writeStdout`, for standard error.
writeStderr :: String -> Effect (Either GoError Unit)
writeStderr = writeStderrImpl Left (Right unit)

writeStderrBytes :: Bytes -> Effect (Either GoError Unit)
writeStderrBytes = writeStderrBytesImpl Left (Right unit)

-- | Whether standard input is a terminal rather than a file or a pipe. It checks for a character
-- | device, so `/dev/null` counts as a terminal too.
stdinIsTerminal :: Effect Boolean
stdinIsTerminal = stdinIsTerminalImpl

-- | Whether standard output is a terminal rather than a file or a pipe, as `stdinIsTerminal`
-- | checks.
stdoutIsTerminal :: Effect Boolean
stdoutIsTerminal = stdoutIsTerminalImpl

foreign import readAllImpl :: forall r. (GoError -> r) -> (String -> r) -> Effect r
foreign import readAllBytesImpl :: forall r. (GoError -> r) -> (Bytes -> r) -> Effect r
foreign import forEachLineImpl :: forall r. (GoError -> r) -> r -> (String -> Effect Unit) -> Effect r
foreign import writeStdoutImpl :: forall r. (GoError -> r) -> r -> String -> Effect r
foreign import writeStdoutBytesImpl :: forall r. (GoError -> r) -> r -> Bytes -> Effect r
foreign import writeStderrImpl :: forall r. (GoError -> r) -> r -> String -> Effect r
foreign import writeStderrBytesImpl :: forall r. (GoError -> r) -> r -> Bytes -> Effect r
foreign import stdinIsTerminalImpl :: Effect Boolean
foreign import stdoutIsTerminalImpl :: Effect Boolean

-- | Standard input as a `Reader`, for `Go.IO.Reader` and `Go.IO.Writer.copy`. It shares standard
-- | input with `forEachLine` and `readChunk`, so whatever one of them read is gone for the others.
stdin :: Reader
stdin = stdinImpl

foreign import stdinImpl :: Reader

-- | Standard output as a `Writer`. Writes aren't buffered, as with `writeStdout`.
stdout :: Writer
stdout = stdoutImpl

foreign import stdoutImpl :: Writer

stderr :: Writer
stderr = stderrImpl

foreign import stderrImpl :: Writer
