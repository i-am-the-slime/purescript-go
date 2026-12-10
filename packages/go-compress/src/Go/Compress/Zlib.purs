-- | Go's `compress/zlib`: zlib, the format of HTTP's `Content-Encoding: deflate` and of PNG's image data.
module Go.Compress.Zlib
  ( module Go.Compress.Level
  , compress
  , decompress
  , decompressingReader
  , withCompressingWriter
  ) where

import Prelude

import Data.Either (Either(..))
import Effect (Effect)
import Go.Bytes (Bytes)
import Go.Compress.Level (Level(..))
import Go.Compress.Level as Level
import Go.Error (GoError)
import Go.IO (IO, onException)
import Go.IO.Internal (IO(..)) as Internal
import Go.IO.Reader (Reader)
import Go.IO.Writer (Writer)

-- | The bytes, compressed in one go.
compress :: Level -> Bytes -> Bytes
compress level bytes = compressImpl (Level.levelNumber level) bytes

foreign import compressImpl :: Int -> Bytes -> Bytes

-- | The bytes compressed data stands for, unless it's broken or not zlib at all.
decompress :: Bytes -> Either GoError Bytes
decompress bytes = decompressImpl Left Right bytes

foreign import decompressImpl :: forall r. (GoError -> r) -> (Bytes -> r) -> Bytes -> r

-- | A `Reader` of what the compressed reader stands for, decompressed a piece at a time as you
-- | read it. Reading the header blocks this thread, and fails if it isn't zlib.
decompressingReader :: Reader -> IO (Either GoError Reader)
decompressingReader compressed = Internal.IO (decompressingReaderImpl Left Right compressed)

foreign import decompressingReaderImpl
  :: forall r. (GoError -> r) -> (Reader -> r) -> Reader -> Effect r

-- | Hands the action a `Writer` that compresses what it gets and writes that on to the
-- | destination. Once the action is done, it writes the rest, so the result is whole only after
-- | `withCompressingWriter` returns.
withCompressingWriter :: forall a. Level -> Writer -> (Writer -> IO a) -> IO (Either GoError a)
withCompressingWriter level destination use = do
  compressor <- Internal.IO (newCompressorImpl (Level.levelNumber level) destination)
  result <- use (compressorWriterImpl compressor) `onException` finish compressor
  finished <- finish compressor
  pure (finished $> result)
  where
  finish compressor = Internal.IO (closeImpl Left (Right unit) compressor)

-- | Go's `*zlib.Writer`.
foreign import data Compressor :: Type

foreign import newCompressorImpl :: Int -> Writer -> Effect Compressor
foreign import compressorWriterImpl :: Compressor -> Writer
foreign import closeImpl :: forall r. (GoError -> r) -> r -> Compressor -> Effect r
