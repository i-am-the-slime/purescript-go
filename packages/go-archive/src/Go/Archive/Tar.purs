-- | Go's `archive/tar`: list, read, extract and create `.tar` and `.tar.gz` files.
module Go.Archive.Tar
  ( Compression(..)
  , entries
  , readEntry
  , extract
  , create
  , createFromDirectory
  ) where

import Prelude

import Data.Either (Either(..))
import Data.Newtype (un)
import Effect (Effect)
import Go.Archive (ArchiveError, Entry, EntryMaker, EntryName(..), NewEntry, entry, failures)
import Go.Bytes (Bytes)
import Go.Error (GoError)
import Go.FilePath (FilePath(..))
import Go.IO.Internal (IO(..))

-- | A plain `.tar`, or a `.tar.gz` (`.tgz`).
data Compression = Uncompressed | Gzipped

derive instance Eq Compression

instance Show Compression where
  show = case _ of
    Uncompressed -> "Uncompressed"
    Gzipped -> "Gzipped"

-- | Every entry in the archive, in the order it stores them, links and devices included.
entries :: Compression -> FilePath -> IO (Either ArchiveError (Array Entry))
entries compression archive =
  IO (entriesImpl failures.fileFailed failures.corrupt Right entry (gzipped compression) (un FilePath archive))

-- | The contents of the regular file with that name.
readEntry :: Compression -> EntryName -> FilePath -> IO (Either ArchiveError Bytes)
readEntry compression name archive =
  IO (readEntryImpl failures.fileFailed failures.corrupt failures.missing Right (gzipped compression) (un EntryName name) (un FilePath archive))

-- | Writes the archive's regular files and directories into the directory, making it if it isn't
-- | there. Files that are there already are overwritten. Links and devices are skipped, and nothing
-- | lands outside the directory: one unsafe name and nothing is written at all.
extract :: Compression -> FilePath -> FilePath -> IO (Either ArchiveError Unit)
extract compression archive directory =
  IO (extractImpl failures.fileFailed failures.corrupt failures.unsafe (Right unit) (gzipped compression) (un FilePath archive) (un FilePath directory))

-- | Writes a new archive holding the files.
create :: Compression -> FilePath -> Array NewEntry -> IO (Either ArchiveError Unit)
create compression archive files =
  IO (createImpl failures.fileFailed failures.unsafe (Right unit) (gzipped compression) (un FilePath archive) (map (un EntryName <<< _.name) files) (map _.contents files))

-- | Writes a new archive of everything under the directory, with names relative to it. The archive
-- | itself must be somewhere else.
createFromDirectory :: Compression -> FilePath -> FilePath -> IO (Either ArchiveError Unit)
createFromDirectory compression archive directory =
  IO (createFromDirectoryImpl failures.fileFailed (Right unit) (gzipped compression) (un FilePath archive) (un FilePath directory))

gzipped :: Compression -> Boolean
gzipped = eq Gzipped

foreign import entriesImpl
  :: forall r. (GoError -> r) -> (GoError -> r) -> (Array Entry -> r) -> EntryMaker -> Boolean -> String -> Effect r

foreign import readEntryImpl
  :: forall r. (GoError -> r) -> (GoError -> r) -> (String -> r) -> (Bytes -> r) -> Boolean -> String -> String -> Effect r

foreign import extractImpl
  :: forall r. (GoError -> r) -> (GoError -> r) -> (String -> r) -> r -> Boolean -> String -> String -> Effect r

foreign import createImpl
  :: forall r. (GoError -> r) -> (String -> r) -> r -> Boolean -> String -> Array String -> Array Bytes -> Effect r

foreign import createFromDirectoryImpl :: forall r. (GoError -> r) -> r -> Boolean -> String -> String -> Effect r
