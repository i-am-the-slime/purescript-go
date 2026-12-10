-- | What `Go.Archive.Zip` and `Go.Archive.Tar` have in common.
module Go.Archive
  ( EntryName(..)
  , Entry
  , NewEntry
  , ArchiveError(..)
  , EntryMaker
  , Failures
  , failures
  , entry
  ) where

import Prelude

import Data.Either (Either(..))
import Data.Generic.Rep (class Generic)
import Data.Newtype (class Newtype)
import Data.Show.Generic (genericShow)
import Go.Bytes (Bytes)
import Go.Error (GoError)
import Go.OS (FSError, classify)

-- | A path inside an archive, with `/` between directories, as the archive stores it.
newtype EntryName = EntryName String

derive instance Newtype EntryName _
derive newtype instance Eq EntryName
derive newtype instance Ord EntryName
derive newtype instance Show EntryName

-- | A file or directory an archive holds. `size` is the uncompressed size in bytes.
type Entry = { name :: EntryName, size :: Int, isDirectory :: Boolean }

-- | A file to put into a new archive.
type NewEntry = { name :: EntryName, contents :: Bytes }

data ArchiveError
  -- | Opening, creating or writing a file failed.
  = FileError FSError
  -- | The file isn't an archive of that kind, or is broken.
  | Corrupt GoError
  | NoSuchEntry EntryName
  -- | The name would land outside the directory, such as `../evil` or `/etc/passwd`. `extract`
  -- | checks every name before it writes anything.
  | UnsafeEntryName EntryName

derive instance Generic ArchiveError _

instance Show ArchiveError where
  show = genericShow

-- | How the foreign functions build an `Entry`.
type EntryMaker = String -> Int -> Boolean -> Entry

entry :: EntryMaker
entry name size isDirectory = { name: EntryName name, size, isDirectory }

-- | The constructors the foreign functions fail with.
type Failures a =
  { fileFailed :: GoError -> Either ArchiveError a
  , corrupt :: GoError -> Either ArchiveError a
  , missing :: String -> Either ArchiveError a
  , unsafe :: String -> Either ArchiveError a
  }

failures :: forall a. Failures a
failures =
  { fileFailed: Left <<< FileError <<< classify
  , corrupt: Left <<< Corrupt
  , missing: Left <<< NoSuchEntry <<< EntryName
  , unsafe: Left <<< UnsafeEntryName <<< EntryName
  }
