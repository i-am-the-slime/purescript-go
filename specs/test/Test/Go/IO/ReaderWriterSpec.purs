module Test.Go.IO.ReaderWriterSpec (spec) where

import Prelude

import Data.Either (Either(..), hush)
import Data.Maybe (Maybe(..))
import Effect.Class (liftEffect)
import Go.Bytes as Bytes
import Go.FilePath (FilePath(..))
import Go.IO (toAff)
import Go.IO.Reader as Reader
import Go.IO.Writer as Writer
import Go.OS.File as File
import Go.OS as OS
import Go.Path.Filepath as Filepath
import Test.Go.OSSpec (expectRight, scratch)
import Test.Spec (Spec, describe, it)
import Test.Spec.Assertions (shouldEqual)

spec :: Spec Unit
spec = describe "Go.IO.Reader and Go.IO.Writer" do
  it "reads bytes a piece at a time, then Nothing at the end" do
    reader <- Reader.fromString "moin!" # liftEffect
    pieces <- toAff do
      first <- Reader.read 4 reader
      second <- Reader.read 4 reader
      third <- Reader.read 4 reader
      pure [ first, second, third ]
    map hush pieces `shouldEqual`
      [ Just (Just (Bytes.fromString "moin")), Just (Just (Bytes.fromString "!")), Just Nothing ]

  it "copies a reader into a buffer" do
    reader <- Reader.fromBytes (Bytes.fromArray [ 1, 2, 3 ]) # liftEffect
    buffer <- Writer.newBuffer # liftEffect
    copied <- toAff do
      _ <- Writer.writeString (Writer.bufferWriter buffer) "ab"
      Writer.copy (Writer.bufferWriter buffer) reader
    hush copied `shouldEqual` Just 3
    contents <- Writer.bufferBytes buffer # liftEffect
    contents `shouldEqual` Bytes.fromArray [ 97, 98, 1, 2, 3 ]

  it "writes a created file and reads it back as a reader" do
    directory <- scratch
    let path = Filepath.join [ directory, FilePath "written.txt" ]
    created <- expectRight =<< liftEffect (File.create path)
    _ <- toAff (Writer.writeString (File.writer created) "a file, written")
    expectRight =<< liftEffect (File.close created)
    opened <- expectRight =<< liftEffect (File.open path)
    contents <- toAff (Reader.readAll (File.reader opened))
    expectRight =<< liftEffect (File.close opened)
    hush (map Bytes.toString contents) `shouldEqual` Just "a file, written"
    OS.readFile path # liftEffect <#> hush >>= shouldEqual (Just "a file, written")
