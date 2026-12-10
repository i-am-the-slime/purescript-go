module Go.OS.File
  ( File
  , forEachLine
  , foldLines
  , withFile
  , open
  , close
  , forEachLineOf
  , foldLinesOf
  , create
  , reader
  , writer
  ) where

import Prelude

import Data.Either (Either(..))
import Data.Newtype (un)
import Effect (Effect)
import Go.Error (GoError)
import Go.FilePath (FilePath(..))
import Go.IO.Reader (Reader)
import Go.IO.Writer (Writer)
import Go.OS (FSError, classify)

-- | An open file, Go's `*os.File`: one `open` opened for reading, or one `create` made for writing.
foreign import data File :: Type

-- | Reads the file a line at a time, without loading it whole, and hands each line to the
-- | callback without its line ending (`\n` or `\r\n`). A last line without a line ending counts
-- | too. Lines can be any length.
forEachLine :: FilePath -> (String -> Effect Unit) -> Effect (Either FSError Unit)
forEachLine path handle = forEachLineImpl failed (Right unit) (un FilePath path) handle

foreign import forEachLineImpl :: forall r. (GoError -> r) -> r -> String -> (String -> Effect Unit) -> Effect r

-- | `forEachLine` that keeps a running result instead of running an effect per line.
foldLines :: forall acc. (acc -> String -> acc) -> acc -> FilePath -> Effect (Either FSError acc)
foldLines step start path = foldLinesImpl failed Right step start (un FilePath path)

foreign import foldLinesImpl
  :: forall acc r. (GoError -> r) -> (acc -> r) -> (acc -> String -> acc) -> acc -> String -> Effect r

-- | Opens the file, hands it to the action and closes it again, also when the action throws.
withFile :: forall a. FilePath -> (File -> Effect a) -> Effect (Either FSError a)
withFile path use = withFileImpl failed Right (un FilePath path) use

foreign import withFileImpl :: forall a r. (GoError -> r) -> (a -> r) -> String -> (File -> Effect a) -> Effect r

-- | Opens the file for reading. `close` it when you're done, or use `withFile`.
open :: FilePath -> Effect (Either FSError File)
open path = openImpl failed Right (un FilePath path)

foreign import openImpl :: forall r. (GoError -> r) -> (File -> r) -> String -> Effect r

close :: File -> Effect (Either FSError Unit)
close file = closeImpl failed (Right unit) file

foreign import closeImpl :: forall r. (GoError -> r) -> r -> File -> Effect r

-- | `forEachLine` from wherever the file is up to, to its end.
forEachLineOf :: File -> (String -> Effect Unit) -> Effect (Either FSError Unit)
forEachLineOf file handle = forEachLineOfImpl failed (Right unit) file handle

foreign import forEachLineOfImpl :: forall r. (GoError -> r) -> r -> File -> (String -> Effect Unit) -> Effect r

-- | `foldLines` from wherever the file is up to, to its end.
foldLinesOf :: forall acc. (acc -> String -> acc) -> acc -> File -> Effect (Either FSError acc)
foldLinesOf step start file = foldLinesOfImpl failed Right step start file

foreign import foldLinesOfImpl
  :: forall acc r. (GoError -> r) -> (acc -> r) -> (acc -> String -> acc) -> acc -> File -> Effect r

failed :: forall a. GoError -> Either FSError a
failed = Left <<< classify

-- | Creates the file for writing, or empties it if it's there, like Go's `os.Create`. `close` it
-- | when you're done.
create :: FilePath -> Effect (Either FSError File)
create path = createImpl failed Right (un FilePath path)

foreign import createImpl :: forall r. (GoError -> r) -> (File -> r) -> String -> Effect r

-- | The file as a `Reader`, from wherever it is up to.
reader :: File -> Reader
reader = readerImpl

foreign import readerImpl :: File -> Reader

-- | The file as a `Writer`. Writes go straight to the file, unbuffered.
writer :: File -> Writer
writer = writerImpl

foreign import writerImpl :: File -> Writer
