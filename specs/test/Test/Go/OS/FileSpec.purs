module Test.Go.OS.FileSpec (spec) where

import Prelude

import Data.Array as Array
import Data.Either (Either(..), either)
import Data.String as String
import Data.String.CodeUnits (fromCharArray)
import Effect.Aff (Aff)
import Effect.Class (liftEffect)
import Effect.Ref as Ref
import Go.Bytes as Bytes
import Go.FilePath (FilePath(..))
import Go.OS (FSError(..))
import Go.OS as OS
import Go.OS.File as File
import Go.Path.Filepath as Filepath
import Test.Go.OSSpec (expectRight, scratch)
import Test.Spec (Spec, describe, it)
import Test.Spec.Assertions (fail, shouldEqual)

spec :: Spec Unit
spec = describe "Go.OS.File" do
  it "reads a file line by line, with or without a last line ending" do
    file <- fileWith "one\r\ntwo\n\nthree"
    linesOf file >>= shouldEqual [ "one", "two", "", "three" ]

  it "reads lines longer than its buffer whole" do
    file <- fileWith (longLine <> "\nshort\n" <> longLine)
    lengths <- linesOf file <#> map String.length
    lengths `shouldEqual` [ String.length longLine, 5, String.length longLine ]

  it "folds over the lines without an effect per line" do
    file <- fileWith "3\n4\n5\n"
    total <- expectRight =<< liftEffect (File.foldLines (\sum line -> sum + String.length line) 0 file)
    total `shouldEqual` 3

  it "reports a missing file as NotExist" do
    directory <- scratch
    let missing = Filepath.join [ directory, FilePath "missing.txt" ]
    liftEffect (File.forEachLine missing (const (pure unit))) >>= case _ of
      Left (NotExist path) -> path `shouldEqual` missing
      other -> fail ("expected NotExist, got " <> either show show other)

  it "reads the lines of a file it opened, then closes it" do
    file <- fileWith "a\nb\n"
    seen <- liftEffect (Ref.new [])
    read <- expectRight =<< liftEffect (File.withFile file \opened -> File.forEachLineOf opened \line -> Ref.modify_ (_ <> [ line ]) seen)
    expectRight read
    liftEffect (Ref.read seen) >>= shouldEqual [ "a", "b" ]

  it "opens, folds and closes a file by hand" do
    file <- fileWith "x\ny\nz"
    opened <- expectRight =<< liftEffect (File.open file)
    joined <- expectRight =<< liftEffect (File.foldLinesOf (<>) "" opened)
    joined `shouldEqual` "xyz"
    expectRight =<< liftEffect (File.close opened)

  it "tells a file's size and a byte array's size as an Int" do
    file <- fileWith "12345"
    info <- expectRight =<< liftEffect (OS.stat file)
    OS.sizeInt info `shouldEqual` 5
    Bytes.sizeInt (Bytes.fromString "größe") `shouldEqual` 7
  where
  linesOf file = do
    seen <- liftEffect (Ref.new [])
    expectRight =<< liftEffect (File.forEachLine file \line -> Ref.modify_ (_ <> [ line ]) seen)
    liftEffect (Ref.read seen)

fileWith :: String -> Aff FilePath
fileWith contents = do
  directory <- scratch
  let file = Filepath.join [ directory, FilePath "lines.txt" ]
  expectRight =<< liftEffect (OS.writeFile file contents)
  pure file

longLine :: String
longLine = fromCharArray (Array.replicate 200_000 'x')
