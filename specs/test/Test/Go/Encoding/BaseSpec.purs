module Test.Go.Encoding.BaseSpec (spec) where

import Prelude

import Data.Either (Either(..))
import Go.Bytes as Bytes
import Go.Encoding.Base32 as Base32
import Go.Encoding.Base64 (CorruptInput(..), Encoding(..))
import Go.Encoding.Base64 as Base64
import Go.Encoding.Hex (HexError(..))
import Go.Encoding.Hex as Hex
import Test.Spec (Spec, describe, it)
import Test.Spec.Assertions (shouldEqual)

spec :: Spec Unit
spec = do
  describe "Go.Encoding.Base64" do
    it "encodes with each of Go's four encodings" do
      let bytes = Bytes.fromArray [ 251, 255, 191, 0 ]
      Base64.encode StdEncoding bytes `shouldEqual` "+/+/AA=="
      Base64.encode RawStdEncoding bytes `shouldEqual` "+/+/AA"
      Base64.encode URLEncoding bytes `shouldEqual` "-_-_AA=="
      Base64.encode RawURLEncoding bytes `shouldEqual` "-_-_AA"

    it "encodes and decodes a string's UTF-8" do
      Base64.encodeString StdEncoding "moin 👋" `shouldEqual` "bW9pbiDwn5GL"
      Base64.decodeString StdEncoding "bW9pbiDwn5GL" `shouldEqual` Right "moin 👋"

    it "round-trips bytes that aren't UTF-8" do
      let bytes = Bytes.fromArray [ 0, 255, 128, 7 ]
      Base64.decode RawURLEncoding (Base64.encode RawURLEncoding bytes) `shouldEqual` Right bytes

    it "says where the input stops being base64" do
      Base64.decode StdEncoding "bW9p*W4=" `shouldEqual` Left (CorruptInput 4)
      Base64.decode RawStdEncoding "bW9pbg==" `shouldEqual` Left (CorruptInput 6)

  describe "Go.Encoding.Base32" do
    it "encodes padded and raw, in both alphabets" do
      Base32.encodeString Base32.StdEncoding "moin" `shouldEqual` "NVXWS3Q="
      Base32.encodeString Base32.RawStdEncoding "moin" `shouldEqual` "NVXWS3Q"
      Base32.encodeString Base32.HexEncoding "moin" `shouldEqual` "DLNMIRG="
      Base32.decodeString Base32.RawHexEncoding "DLNMIRG" `shouldEqual` Right "moin"

    it "says where the input stops being base32" do
      Base32.decode Base32.StdEncoding "NVXW!3Q=" `shouldEqual` Left (CorruptInput 4)

  describe "Go.Encoding.Hex" do
    it "encodes lowercase and decodes either case" do
      Hex.encode (Bytes.fromArray [ 0, 171, 255 ]) `shouldEqual` "00abff"
      Hex.decode "00ABff" `shouldEqual` Right (Bytes.fromArray [ 0, 171, 255 ])
      Hex.decodeString (Hex.encodeString "größe") `shouldEqual` Right "größe"

    it "tells a character that's no hex digit from an odd length" do
      Hex.decode "0g" `shouldEqual` Left (InvalidCharacter 'g')
      Hex.decode "abc" `shouldEqual` Left OddLength

    it "dumps like hexdump -C" do
      Hex.dump (Bytes.fromString "moin") `shouldEqual`
        "00000000  6d 6f 69 6e                                       |moin|\n"
