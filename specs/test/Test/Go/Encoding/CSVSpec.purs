module Test.Go.Encoding.CSVSpec (spec) where

import Prelude

import Data.Array as Array
import Data.Either (Either(..), either)
import Data.Maybe (Maybe(..))
import Effect.Aff (Aff)
import Effect.Class (liftEffect)
import Effect.Exception (throw)
import Effect.Ref as Ref
import Go.Encoding.CSV (CSVError(..), FieldsPerRecord(..), Problem(..), ReadOptions, defaultReadOptions, defaultWriteOptions)
import Go.Encoding.CSV as CSV
import Go.FilePath (FilePath(..))
import Go.OS (FSError(..))
import Go.OS as OS
import Go.OS.File as File
import Go.Path.Filepath as Filepath
import Test.Go.OSSpec (expectRight, scratch)
import Test.Spec (Spec, describe, it)
import Test.Spec.Assertions (fail, shouldEqual)

spec :: Spec Unit
spec = describe "Go.Encoding.CSV" do
  it "reads records, with quoted separators, quotes and line breaks" do
    file <- fileWith "name,note\nada,\"says \"\"hi\"\", then, leaves\"\nbob,\"two\nlines\"\n"
    records <- recordsOf defaultReadOptions file
    records `shouldEqual` [ [ "name", "note" ], [ "ada", "says \"hi\", then, leaves" ], [ "bob", "two\nlines" ] ]

  it "reads with another separator, comments and trimmed leading space" do
    file <- fileWith "# header comment\na; b\nc;  d\n"
    records <- recordsOf (defaultReadOptions { separator = ';', comment = Just '#', trimLeadingSpace = true }) file
    records `shouldEqual` [ [ "a", "b" ], [ "c", "d" ] ]

  it "stops at a record with another number of fields, unless any number goes" do
    file <- fileWith "a,b\nc\n"
    failedRead <- read defaultReadOptions file
    case failedRead of
      Left (ParseError { line: 2, problem: WrongFieldCount }) -> pure unit
      other -> fail ("expected WrongFieldCount on line 2, got " <> either show show other)
    records <- recordsOf (defaultReadOptions { fieldsPerRecord = AnyNumber }) file
    records `shouldEqual` [ [ "a", "b" ], [ "c" ] ]
    exactly <- read (defaultReadOptions { fieldsPerRecord = Exactly 3 }) file
    case exactly of
      Left (ParseError { line: 1, problem: WrongFieldCount }) -> pure unit
      other -> fail ("expected WrongFieldCount on line 1, got " <> either show show other)

  it "takes a bare quote only when quotes are lazy" do
    file <- fileWith "a\"b,c\n"
    strict <- read defaultReadOptions file
    case strict of
      Left (ParseError { problem: BareQuote }) -> pure unit
      other -> fail ("expected BareQuote, got " <> either show show other)
    records <- recordsOf (defaultReadOptions { lazyQuotes = true }) file
    records `shouldEqual` [ [ "a\"b", "c" ] ]

  it "reports a missing file as a FileError" do
    directory <- scratch
    let missing = Filepath.join [ directory, FilePath "missing.csv" ]
    read defaultReadOptions missing >>= case _ of
      Left (FileError (NotExist path)) -> path `shouldEqual` missing
      other -> fail ("expected NotExist, got " <> either show show other)

  it "folds over the records of a file" do
    file <- fileWith "x,1\ny,2\nz,3\n"
    fields <- expectCSV =<< liftEffect (CSV.foldRecords defaultReadOptions (\count record -> count + Array.length record) 0 file)
    fields `shouldEqual` 6

  it "reads the records of a file it opened" do
    file <- fileWith "p,q\n"
    seen <- liftEffect (Ref.new [])
    read' <- expectRight =<< liftEffect (File.withFile file \opened -> CSV.forEachRecordOf defaultReadOptions opened \record -> Ref.modify_ (_ <> [ record ]) seen)
    expectCSV read'
    liftEffect (Ref.read seen) >>= shouldEqual [ [ "p", "q" ] ]

  it "writes records, quoting only the fields that need it, and reads them back" do
    directory <- scratch
    let file = Filepath.join [ directory, FilePath "out.csv" ]
    let records = [ [ "plain", "with,comma" ], [ "with \"quote\"", "two\nlines" ] ]
    expectRight =<< liftEffect (CSV.writeFile defaultWriteOptions file records)
    liftEffect (OS.readFile file) >>= expectRight >>= shouldEqual "plain,\"with,comma\"\n\"with \"\"quote\"\"\",\"two\nlines\"\n"
    recordsOf defaultReadOptions file >>= shouldEqual records

  it "writes records as they come" do
    directory <- scratch
    let file = Filepath.join [ directory, FilePath "streamed.csv" ]
    written <- expectRight =<< liftEffect (CSV.withFileWriter (defaultWriteOptions { separator = '\t' }) file \write -> do
      write [ "a", "b" ]
      write [ "c", "d" ]
      pure 2)
    written `shouldEqual` 2
    liftEffect (OS.readFile file) >>= expectRight >>= shouldEqual "a\tb\nc\td\n"

  it "formats records as text, with CRLF if asked" do
    CSV.format (defaultWriteOptions { crlf = true }) [ [ "a", "b c" ], [ "" ] ] `shouldEqual` "a,b c\r\n\r\n"

read :: ReadOptions -> FilePath -> Aff (Either CSVError (Array (Array String)))
read options file = liftEffect do
  seen <- Ref.new []
  result <- CSV.forEachRecord options file \record -> Ref.modify_ (_ <> [ record ]) seen
  records <- Ref.read seen
  pure (result $> records)

recordsOf :: ReadOptions -> FilePath -> Aff (Array (Array String))
recordsOf options file = read options file >>= expectCSV

expectCSV :: forall a. Either CSVError a -> Aff a
expectCSV = either (liftEffect <<< throw <<< show) pure

fileWith :: String -> Aff FilePath
fileWith contents = do
  directory <- scratch
  let file = Filepath.join [ directory, FilePath "records.csv" ]
  expectRight =<< liftEffect (OS.writeFile file contents)
  pure file
