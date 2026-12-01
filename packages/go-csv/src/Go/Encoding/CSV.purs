module Go.Encoding.CSV
  ( ReadOptions
  , FieldsPerRecord(..)
  , CSVError(..)
  , Problem(..)
  , defaultReadOptions
  , forEachRecord
  , foldRecords
  , forEachRecordOf
  , forEachStdinRecord
  , WriteOptions
  , defaultWriteOptions
  , writeFile
  , withFileWriter
  , format
  ) where

import Prelude

import Data.Either (Either(..))
import Data.Enum (fromEnum)
import Data.Maybe (Maybe(..), maybe)
import Data.Newtype (un)
import Effect (Effect)
import Go.Error (GoError)
import Go.FilePath (FilePath(..))
import Go.OS (FSError, classify)
import Go.OS.File (File)

-- | How to read records, as the fields of Go's `csv.Reader`.
type ReadOptions =
  { separator :: Char
  , comment :: Maybe Char
  , fieldsPerRecord :: FieldsPerRecord
  , lazyQuotes :: Boolean
  , trimLeadingSpace :: Boolean
  }

-- | How many fields each record must have.
data FieldsPerRecord
  = SameAsFirst
  | Exactly Int
  | AnyNumber

-- | Comma-separated, no comments, every record as long as the first, quotes as RFC 4180 has them.
defaultReadOptions :: ReadOptions
defaultReadOptions =
  { separator: ','
  , comment: Nothing
  , fieldsPerRecord: SameAsFirst
  , lazyQuotes: false
  , trimLeadingSpace: false
  }

-- | Reading stops at the first error: the file can't be read, or a record isn't valid CSV.
data CSVError
  = FileError FSError
  | ParseError { line :: Int, column :: Int, problem :: Problem }

data Problem
  = BareQuote
  | UnterminatedQuote
  | WrongFieldCount
  | OtherProblem GoError

instance Show CSVError where
  show = case _ of
    FileError error -> "(FileError " <> show error <> ")"
    ParseError { line, column, problem } ->
      "(ParseError { line: " <> show line <> ", column: " <> show column <> ", problem: " <> show problem <> " })"

instance Show Problem where
  show = case _ of
    BareQuote -> "BareQuote"
    UnterminatedQuote -> "UnterminatedQuote"
    WrongFieldCount -> "WrongFieldCount"
    OtherProblem error -> "(OtherProblem " <> show error <> ")"

-- | Reads the file a record at a time, without loading it whole, and hands each record's fields to
-- | the callback.
forEachRecord :: ReadOptions -> FilePath -> (Array String -> Effect Unit) -> Effect (Either CSVError Unit)
forEachRecord options path handle =
  forEachRecordImpl failed (Right unit) (readerSettings options) (un FilePath path) handle

foreign import forEachRecordImpl
  :: forall r. (GoError -> r) -> r -> ReaderSettings -> String -> (Array String -> Effect Unit) -> Effect r

-- | `forEachRecord` that keeps a running result instead of running an effect per record.
foldRecords
  :: forall acc. ReadOptions -> (acc -> Array String -> acc) -> acc -> FilePath -> Effect (Either CSVError acc)
foldRecords options step start path =
  foldRecordsImpl failed Right (readerSettings options) step start (un FilePath path)

foreign import foldRecordsImpl
  :: forall acc r
   . (GoError -> r)
  -> (acc -> r)
  -> ReaderSettings
  -> (acc -> Array String -> acc)
  -> acc
  -> String
  -> Effect r

-- | `forEachRecord` for a file you opened with `Go.OS.File`, from wherever it is up to.
forEachRecordOf :: ReadOptions -> File -> (Array String -> Effect Unit) -> Effect (Either CSVError Unit)
forEachRecordOf options file handle = forEachRecordOfImpl failed (Right unit) (readerSettings options) file handle

foreign import forEachRecordOfImpl
  :: forall r. (GoError -> r) -> r -> ReaderSettings -> File -> (Array String -> Effect Unit) -> Effect r

-- | `forEachRecord` for standard input. It reads standard input on its own, so don't mix it with
-- | `Go.OS.Stdio`'s reads.
forEachStdinRecord :: ReadOptions -> (Array String -> Effect Unit) -> Effect (Either CSVError Unit)
forEachStdinRecord options handle = forEachStdinRecordImpl failed (Right unit) (readerSettings options) handle

foreign import forEachStdinRecordImpl
  :: forall r. (GoError -> r) -> r -> ReaderSettings -> (Array String -> Effect Unit) -> Effect r

-- | How to write records, as the fields of Go's `csv.Writer`. A field gets quotes only when it
-- | needs them.
type WriteOptions =
  { separator :: Char
  , crlf :: Boolean
  }

-- | Comma-separated, each record ending in `\n`.
defaultWriteOptions :: WriteOptions
defaultWriteOptions = { separator: ',', crlf: false }

-- | Creates or truncates the file and writes the records to it.
writeFile :: WriteOptions -> FilePath -> Array (Array String) -> Effect (Either FSError Unit)
writeFile options path records =
  writeFileImpl (Left <<< classify) (Right unit) (writerSettings options) (un FilePath path) records

foreign import writeFileImpl
  :: forall r. (GoError -> r) -> r -> WriterSettings -> String -> Array (Array String) -> Effect r

-- | Creates or truncates the file and hands the action a function that writes one record to it,
-- | so records can be written as they come. They're buffered, and flushed when the action is done.
withFileWriter
  :: forall a. WriteOptions -> FilePath -> ((Array String -> Effect Unit) -> Effect a) -> Effect (Either FSError a)
withFileWriter options path use =
  withFileWriterImpl (Left <<< classify) Right (writerSettings options) (un FilePath path) use

foreign import withFileWriterImpl
  :: forall a r
   . (GoError -> r)
  -> (a -> r)
  -> WriterSettings
  -> String
  -> ((Array String -> Effect Unit) -> Effect a)
  -> Effect r

-- | The records as CSV text.
format :: WriteOptions -> Array (Array String) -> String
format options records = formatImpl (writerSettings options) records

foreign import formatImpl :: WriterSettings -> Array (Array String) -> String

-- | `ReadOptions` the way Go's `csv.Reader` takes them: characters as code points, no comment
-- | character as 0, and `FieldsPerRecord`'s 0 for "as the first", -1 for "any".
type ReaderSettings =
  { separator :: Int
  , comment :: Int
  , fieldsPerRecord :: Int
  , lazyQuotes :: Boolean
  , trimLeadingSpace :: Boolean
  }

readerSettings :: ReadOptions -> ReaderSettings
readerSettings options =
  { separator: fromEnum options.separator
  , comment: maybe 0 fromEnum options.comment
  , fieldsPerRecord: fieldCount options.fieldsPerRecord
  , lazyQuotes: options.lazyQuotes
  , trimLeadingSpace: options.trimLeadingSpace
  }
  where
  fieldCount = case _ of
    SameAsFirst -> 0
    Exactly count -> count
    AnyNumber -> -1

type WriterSettings = { separator :: Int, crlf :: Boolean }

writerSettings :: WriteOptions -> WriterSettings
writerSettings options = { separator: fromEnum options.separator, crlf: options.crlf }

failed :: forall a. GoError -> Either CSVError a
failed = Left <<< classifyImpl parseError (FileError <<< classify) BareQuote UnterminatedQuote WrongFieldCount OtherProblem
  where
  parseError line column problem = ParseError { line, column, problem }

foreign import classifyImpl
  :: forall r
   . (Int -> Int -> Problem -> r)
  -> (GoError -> r)
  -> Problem
  -> Problem
  -> Problem
  -> (GoError -> Problem)
  -> GoError
  -> r
