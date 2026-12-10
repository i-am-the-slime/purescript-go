-- | Go's `io.Reader`: bytes that come a piece at a time, from a file, standard input, a
-- | decompressor or bytes you already have.
module Go.IO.Reader
  ( Reader
  , fromBytes
  , fromString
  , read
  , readAll
  ) where

import Prelude

import Data.Either (Either(..))
import Data.Maybe (Maybe(..))
import Effect (Effect)
import Go.Bytes (Bytes)
import Go.Bytes as Bytes
import Go.Error (GoError)
import Go.IO.Internal (IO(..))

-- | A Go `io.Reader`. Reading moves it along, so read one from one thread at a time.
foreign import data Reader :: Type

-- | Reads the bytes from the start, like Go's `bytes.NewReader`.
fromBytes :: Bytes -> Effect Reader
fromBytes = fromBytesImpl

foreign import fromBytesImpl :: Bytes -> Effect Reader

-- | Reads the string's UTF-8 encoding.
fromString :: String -> Effect Reader
fromString text = fromBytes (Bytes.fromString text)

-- | The next piece, at most that many bytes, or `Nothing` once the reader is at its end. It
-- | blocks this thread until there is something to read.
read :: Int -> Reader -> IO (Either GoError (Maybe Bytes))
read most reader = IO (readImpl Left (Right Nothing) (Right <<< Just) most reader)

foreign import readImpl
  :: forall r. (GoError -> r) -> r -> (Bytes -> r) -> Int -> Reader -> Effect r

-- | Everything up to the end, like Go's `io.ReadAll`.
readAll :: Reader -> IO (Either GoError Bytes)
readAll reader = IO (readAllImpl Left Right reader)

foreign import readAllImpl :: forall r. (GoError -> r) -> (Bytes -> r) -> Reader -> Effect r
