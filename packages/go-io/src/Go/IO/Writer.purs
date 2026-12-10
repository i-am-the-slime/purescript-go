-- | Go's `io.Writer`: somewhere bytes go, such as a file, standard output, a compressor or a
-- | `Buffer` in memory.
module Go.IO.Writer
  ( Writer
  , Buffer
  , newBuffer
  , bufferWriter
  , bufferBytes
  , write
  , writeString
  , copy
  ) where

import Prelude

import Data.Either (Either(..))
import Effect (Effect)
import Go.Bytes (Bytes)
import Go.Bytes as Bytes
import Go.Error (GoError)
import Go.IO.Internal (IO(..))
import Go.IO.Reader (Reader)

-- | A Go `io.Writer`.
foreign import data Writer :: Type

-- | Bytes collected in memory, Go's `bytes.Buffer`. Write to one from one thread at a time.
foreign import data Buffer :: Type

newBuffer :: Effect Buffer
newBuffer = newBufferImpl

foreign import newBufferImpl :: Effect Buffer

bufferWriter :: Buffer -> Writer
bufferWriter = bufferWriterImpl

foreign import bufferWriterImpl :: Buffer -> Writer

-- | What was written to the buffer so far.
bufferBytes :: Buffer -> Effect Bytes
bufferBytes = bufferBytesImpl

foreign import bufferBytesImpl :: Buffer -> Effect Bytes

-- | Writes all of the bytes, blocking this thread until they're written.
write :: Writer -> Bytes -> IO (Either GoError Unit)
write writer bytes = IO (writeImpl Left (Right unit) writer bytes)

foreign import writeImpl :: forall r. (GoError -> r) -> r -> Writer -> Bytes -> Effect r

-- | Writes the string's UTF-8 encoding.
writeString :: Writer -> String -> IO (Either GoError Unit)
writeString writer text = write writer (Bytes.fromString text)

-- | Writes everything the reader has until its end, a piece at a time, like Go's
-- | `io.Copy(destination, source)`, and says how many bytes that was.
copy :: Writer -> Reader -> IO (Either GoError Int)
copy destination source = IO (copyImpl Left Right destination source)

foreign import copyImpl :: forall r. (GoError -> r) -> (Int -> r) -> Writer -> Reader -> Effect r
