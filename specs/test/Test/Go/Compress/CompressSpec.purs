module Test.Go.Compress.CompressSpec (spec) where

import Prelude

import Data.Array as Array
import Data.Either (Either(..), hush, isLeft)
import Data.Maybe (Maybe(..))
import Data.Foldable (for_)
import Data.String as String
import Effect.Class (liftEffect)
import Go.Bytes as Bytes
import Go.Compress.Gzip (Level(..))
import Go.Compress.Gzip as Gzip
import Go.Compress.Zlib as Zlib
import Go.IO (toAff)
import Go.IO.Reader as Reader
import Go.IO.Writer as Writer
import Test.Spec (Spec, describe, it)
import Test.Spec.Assertions (fail, shouldEqual, shouldSatisfy)

spec :: Spec Unit
spec = describe "Go.Compress" do
  it "gzips and gunzips bytes in one go, at every level" do
    for_ [ DefaultCompression, BestSpeed, BestCompression, NoCompression, HuffmanOnly, Level 5, Level 42 ] \level ->
      hush (Gzip.decompress (Gzip.compress level poem)) `shouldEqual` Just poem

  it "makes repetitive text smaller, and starts with gzip's magic bytes" do
    let compressed = Gzip.compress BestCompression poem
    Bytes.sizeInt compressed `shouldSatisfy` (_ < Bytes.sizeInt poem / 10)
    Array.take 2 (Bytes.toArray compressed) `shouldEqual` [ 31, 139 ]

  it "zlib round-trips too, and isn't gzip" do
    let compressed = Zlib.compress DefaultCompression poem
    hush (Zlib.decompress compressed) `shouldEqual` Just poem
    Gzip.decompress compressed `shouldSatisfy` isLeft

  it "refuses bytes that aren't compressed" do
    Gzip.decompress (Bytes.fromString "plain") `shouldSatisfy` isLeft
    Zlib.decompress (Bytes.fromString "plain") `shouldSatisfy` isLeft

  it "streams through a compressing writer and a decompressing reader" do
    buffer <- Writer.newBuffer # liftEffect
    written <- toAff $ Gzip.withCompressingWriter BestSpeed (Writer.bufferWriter buffer) \compressor -> do
      _ <- Writer.writeString compressor "first half, "
      _ <- Writer.writeString compressor "second half"
      pure "both written"
    hush written `shouldEqual` Just "both written"
    compressed <- Writer.bufferBytes buffer # liftEffect
    source <- Reader.fromBytes compressed # liftEffect
    toAff (Gzip.decompressingReader source) >>= case _ of
      Left error -> fail (show error)
      Right decompressing -> do
        plain <- toAff (Reader.readAll decompressing)
        hush (map Bytes.toString plain) `shouldEqual` Just "first half, second half"

  it "says when a stream isn't gzip before reading any of it" do
    source <- Reader.fromString "not gzip at all" # liftEffect
    decompressing <- toAff (Gzip.decompressingReader source)
    isLeft decompressing `shouldEqual` true
  where
  poem = Bytes.fromString (String.joinWith "\n" (Array.replicate 200 "Der Mond ist aufgegangen, die goldnen Sternlein prangen"))
