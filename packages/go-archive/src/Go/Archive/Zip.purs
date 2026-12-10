-- | Go's `archive/zip`: list, read, extract and create `.zip` files.
module Go.Archive.Zip
  ( entries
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

-- | Every file and directory in the archive, in the order it stores them.
entries :: FilePath -> IO (Either ArchiveError (Array Entry))
entries archive = IO (entriesImpl failures.fileFailed failures.corrupt Right entry (un FilePath archive))

-- | The uncompressed contents of the file with that name.
readEntry :: EntryName -> FilePath -> IO (Either ArchiveError Bytes)
readEntry name archive =
  IO (readEntryImpl failures.fileFailed failures.corrupt failures.missing Right (un EntryName name) (un FilePath archive))

-- | Writes the archive's files and directories into the directory, making it if it isn't there.
-- | Files that are there already are overwritten. Links are skipped, and nothing lands outside the
-- | directory: one unsafe name and nothing is written at all.
extract :: FilePath -> FilePath -> IO (Either ArchiveError Unit)
extract archive directory =
  IO (extractImpl failures.fileFailed failures.corrupt failures.unsafe (Right unit) (un FilePath archive) (un FilePath directory))

-- | Writes a new archive holding the files, compressed with deflate.
create :: FilePath -> Array NewEntry -> IO (Either ArchiveError Unit)
create archive files =
  IO (createImpl failures.fileFailed failures.unsafe (Right unit) (un FilePath archive) (map (un EntryName <<< _.name) files) (map _.contents files))

-- | Writes a new archive of everything under the directory, with names relative to it. The archive
-- | itself must be somewhere else.
createFromDirectory :: FilePath -> FilePath -> IO (Either ArchiveError Unit)
createFromDirectory archive directory =
  IO (createFromDirectoryImpl failures.fileFailed (Right unit) (un FilePath archive) (un FilePath directory))

foreign import entriesImpl
  :: forall r. (GoError -> r) -> (GoError -> r) -> (Array Entry -> r) -> EntryMaker -> String -> Effect r

foreign import readEntryImpl
  :: forall r. (GoError -> r) -> (GoError -> r) -> (String -> r) -> (Bytes -> r) -> String -> String -> Effect r

foreign import extractImpl
  :: forall r. (GoError -> r) -> (GoError -> r) -> (String -> r) -> r -> String -> String -> Effect r

foreign import createImpl
  :: forall r. (GoError -> r) -> (String -> r) -> r -> String -> Array String -> Array Bytes -> Effect r

foreign import createFromDirectoryImpl :: forall r. (GoError -> r) -> r -> String -> String -> Effect r
