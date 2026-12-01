module Test.Go.Crypto.HashSpec (spec) where

import Prelude

import Data.Either (Either(..), either)
import Effect.Class (liftEffect)
import Go.Bytes as Bytes
import Go.Crypto.Hash (Algorithm(..), Digest(..), hashBytes, hashFile, hashString)
import Go.FilePath (FilePath(..))
import Go.OS (FSError(..))
import Go.OS as OS
import Go.Path.Filepath as Filepath
import Test.Go.OSSpec (expectRight, scratch)
import Test.Spec (Spec, describe, it)
import Test.Spec.Assertions (fail, shouldEqual)

spec :: Spec Unit
spec = describe "Go.Crypto.Hash" do
  it "hashes a string in lowercase hex, as sha256sum prints it" do
    hashString MD5 "abc" `shouldEqual` Digest "900150983cd24fb0d6963f7d28e17f72"
    hashString SHA1 "abc" `shouldEqual` Digest "a9993e364706816aba3e25717850c26c9cd0d89d"
    hashString SHA256 "abc" `shouldEqual` Digest "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
    hashString SHA512 "abc" `shouldEqual`
      Digest "ddaf35a193617abacc417349ae20413112e6fa4e89a97ea20a9eeee64b55d39a2192992a274fc1a836ba3c23a3feebbd454d4423643ce80e2a9ac94fa54ca49f"

  it "hashes bytes like the string they encode" do
    hashBytes SHA256 (Bytes.fromString "größe ✓") `shouldEqual` hashString SHA256 "größe ✓"

  it "hashes a file like its contents" do
    directory <- scratch
    let file = Filepath.join [ directory, FilePath "contents.txt" ]
    expectRight =<< liftEffect (OS.writeFile file "abc")
    digest <- expectRight =<< liftEffect (hashFile SHA256 file)
    digest `shouldEqual` hashString SHA256 "abc"

  it "reports a missing file as NotExist" do
    directory <- scratch
    let missing = Filepath.join [ directory, FilePath "missing.txt" ]
    liftEffect (hashFile SHA1 missing) >>= case _ of
      Left (NotExist path) -> path `shouldEqual` missing
      other -> fail ("expected NotExist, got " <> either show show other)
