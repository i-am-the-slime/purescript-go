module Test.Go.Archive.ArchiveSpec (spec) where

import Prelude

import Data.Array as Array
import Data.Either (Either(..), hush, isLeft)
import Data.Maybe (Maybe(..))
import Data.Foldable (for_)
import Effect.Aff (Aff)
import Effect.Class (liftEffect)
import Effect.Exception (throw)
import Go.Archive (ArchiveError(..), EntryName(..), NewEntry)
import Go.Archive.Tar (Compression(..))
import Go.Archive.Tar as Tar
import Go.Archive.Zip as Zip
import Go.Bytes as Bytes
import Go.Encoding.Base64 (Encoding(..))
import Go.Encoding.Base64 as Base64
import Go.FilePath (FilePath(..))
import Go.IO (toAff)
import Go.OS as OS
import Go.Path.Filepath as Filepath
import Test.Go.OSSpec (expectRight, scratch)
import Test.Spec (Spec, describe, it)
import Test.Spec.Assertions (fail, shouldEqual)

spec :: Spec Unit
spec = describe "Go.Archive" do
  describe "Zip" do
    it "creates an archive, lists it and reads an entry back" do
      archive <- inScratch "notes.zip"
      archived =<< toAff (Zip.create archive notes)
      listed <- archived =<< toAff (Zip.entries archive)
      map _.name listed `shouldEqual` [ EntryName "hello.txt", EntryName "deep/down/binary.bin" ]
      map _.size listed `shouldEqual` [ 4, 3 ]
      read <- archived =<< toAff (Zip.readEntry (EntryName "deep/down/binary.bin") archive)
      read `shouldEqual` Bytes.fromArray [ 0, 255, 7 ]

    it "extracts into a directory, making the directories on the way" do
      archive <- inScratch "notes.zip"
      archived =<< toAff (Zip.create archive notes)
      into <- inScratch "out"
      archived =<< toAff (Zip.extract archive into)
      OS.readFile (Filepath.join [ into, FilePath "hello.txt" ]) # liftEffect <#> hush >>= shouldEqual (Just "moin")
      OS.readFileBytes (Filepath.join [ into, FilePath "deep", FilePath "down", FilePath "binary.bin" ]) # liftEffect
        <#> hush >>= shouldEqual (Just (Bytes.fromArray [ 0, 255, 7 ]))

    it "archives a directory and extracts it elsewhere" do
      source <- scratch
      expectRight =<< liftEffect (OS.writeFile (Filepath.join [ source, FilePath "top.txt" ]) "top")
      expectRight =<< liftEffect (OS.mkdirAll (Filepath.join [ source, FilePath "sub" ]))
      expectRight =<< liftEffect (OS.writeFile (Filepath.join [ source, FilePath "sub", FilePath "inner.txt" ]) "inner")
      archive <- inScratch "tree.zip"
      archived =<< toAff (Zip.createFromDirectory archive source)
      listed <- archived =<< toAff (Zip.entries archive)
      Array.sort (map _.name (Array.filter (not <<< _.isDirectory) listed))
        `shouldEqual` [ EntryName "sub/inner.txt", EntryName "top.txt" ]
      into <- inScratch "copy"
      archived =<< toAff (Zip.extract archive into)
      OS.readFile (Filepath.join [ into, FilePath "sub", FilePath "inner.txt" ]) # liftEffect <#> hush >>= shouldEqual (Just "inner")

    it "says which entry is missing, and when a file isn't a zip" do
      archive <- inScratch "notes.zip"
      archived =<< toAff (Zip.create archive notes)
      toAff (Zip.readEntry (EntryName "nope.txt") archive) >>= case _ of
        Left (NoSuchEntry name) -> name `shouldEqual` EntryName "nope.txt"
        other -> fail ("expected NoSuchEntry, got " <> show other)
      plain <- inScratch "plain.txt"
      expectRight =<< liftEffect (OS.writeFile plain "not a zip")
      toAff (Zip.entries plain) >>= case _ of
        Left (Corrupt _) -> pure unit
        other -> fail ("expected Corrupt, got " <> show (map (map _.name) other))
      toAff (Zip.entries (FilePath "/no/such/archive.zip")) >>= case _ of
        Left (FileError _) -> pure unit
        other -> fail ("expected FileError, got " <> show (map (map _.name) other))

    it "won't write an entry whose name leaves the directory" do
      archive <- inScratch "evil.zip"
      toAff (Zip.create archive [ { name: EntryName "../evil.txt", contents: Bytes.fromString "x" } ]) >>= case _ of
        Left (UnsafeEntryName name) -> name `shouldEqual` EntryName "../evil.txt"
        other -> fail ("expected UnsafeEntryName, got " <> show other)

    it "extracts nothing from an archive with a name that leaves the directory" do
      archive <- inScratch "evil.zip"
      expectRight =<< liftEffect (OS.writeFileBytes archive evilZip)
      into <- inScratch "out"
      toAff (Zip.extract archive into) >>= case _ of
        Left (UnsafeEntryName name) -> name `shouldEqual` EntryName "../evil.txt"
        other -> fail ("expected UnsafeEntryName, got " <> show other)
      OS.stat into # liftEffect <#> isLeft >>= shouldEqual true

  describe "Tar" do
    it "creates, lists, reads and extracts, plain and gzipped" do
      for_ [ Uncompressed, Gzipped ] \compression -> do
        archive <- inScratch "notes.tar"
        archived =<< toAff (Tar.create compression archive notes)
        listed <- archived =<< toAff (Tar.entries compression archive)
        map _.name listed `shouldEqual` [ EntryName "hello.txt", EntryName "deep/down/binary.bin" ]
        read <- archived =<< toAff (Tar.readEntry compression (EntryName "hello.txt") archive)
        Bytes.toString read `shouldEqual` "moin"
        into <- inScratch "out"
        archived =<< toAff (Tar.extract compression archive into)
        OS.readFileBytes (Filepath.join [ into, FilePath "deep", FilePath "down", FilePath "binary.bin" ]) # liftEffect
          <#> hush >>= shouldEqual (Just (Bytes.fromArray [ 0, 255, 7 ]))

    it "archives a directory as a .tar.gz" do
      source <- scratch
      expectRight =<< liftEffect (OS.writeFile (Filepath.join [ source, FilePath "a.txt" ]) "a")
      archive <- inScratch "tree.tgz"
      archived =<< toAff (Tar.createFromDirectory Gzipped archive source)
      read <- archived =<< toAff (Tar.readEntry Gzipped (EntryName "a.txt") archive)
      Bytes.toString read `shouldEqual` "a"

    it "says when a .tar.gz isn't gzipped" do
      archive <- inScratch "plain.tar"
      archived =<< toAff (Tar.create Uncompressed archive notes)
      toAff (Tar.entries Gzipped archive) >>= case _ of
        Left (Corrupt _) -> pure unit
        other -> fail ("expected Corrupt, got " <> show (map (map _.name) other))

notes :: Array NewEntry
notes =
  [ { name: EntryName "hello.txt", contents: Bytes.fromString "moin" }
  , { name: EntryName "deep/down/binary.bin", contents: Bytes.fromArray [ 0, 255, 7 ] }
  ]

inScratch :: String -> Aff FilePath
inScratch name = scratch <#> \directory -> Filepath.join [ directory, FilePath name ]

archived :: forall a. Either ArchiveError a -> Aff a
archived = case _ of
  Right value -> pure value
  Left error -> liftEffect (throw (show error))

-- | A zip that Info-ZIP made of `../evil.txt`.
evilZip :: Bytes.Bytes
evilZip = case Base64.decode StdEncoding "UEsDBAoAAAAAAE9Sil0fCOpGAgAAAAIAAAALABwALi4vZXZpbC50eHRVVAkAA2ZuGmtmbhprdXgLAAEE9QEAAAQAAAAAeApQSwECHgMKAAAAAABPUopdHwjqRgIAAAACAAAACwAYAAAAAAABAAAApIEAAAAALi4vZXZpbC50eHRVVAUAA2ZuGmt1eAsAAQT1AQAABAAAAABQSwUGAAAAAAEAAQBRAAAARwAAAAAA" of
  Right bytes -> bytes
  Left _ -> mempty
