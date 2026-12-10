module Test.Go.Crypto.PrimitivesSpec (spec) where

import Prelude

import Data.Either (Either(..), isLeft)
import Data.Newtype (un)
import Effect.Class (liftEffect)
import Go.Bytes (Bytes)
import Go.Bytes as Bytes
import Go.Crypto.AES (AssociatedData(..), CannotOpen(..), KeySize(..), Sealed(..), WrongKeySize(..))
import Go.Crypto.AES as AES
import Go.Crypto.ECDSA as ECDSA
import Go.Crypto.Ed25519 as Ed25519
import Go.Crypto.HMAC (MAC(..), hmacKey)
import Go.Crypto.HMAC as HMAC
import Go.Crypto.Hash (Algorithm(..), Digest(..), hashString)
import Go.Crypto.RSA (KeyTooSmall(..))
import Go.Crypto.RSA as RSA
import Go.Crypto.Random (randomBytes, revealToken, token)
import Go.Encoding.Hex as Hex
import Data.String.CodeUnits as CodeUnits
import Test.Spec (Spec, describe, it)
import Test.Spec.Assertions (fail, shouldEqual)

spec :: Spec Unit
spec = do
  describe "Go.Crypto.Hash, SHA-2 and SHA-3" do
    it "hashes \"abc\" as FIPS 180-4 and FIPS 202 say" do
      hashString SHA224 "abc" `shouldEqual` Digest "23097d223405d8228642a477bda255b32aadbce4bda0b3f7e36c9da7"
      hashString SHA384 "abc" `shouldEqual` Digest "cb00753f45a35e8bb5a03d699ac65007272c32ab0eded1631a8b605a43ff5bed8086072ba1e7cc2358baeca134c825a7"
      hashString SHA3_256 "abc" `shouldEqual` Digest "3a985da74fe225b2045c172d6bd390bd855f086e3e9d525b46bfe24511431532"
      hashString SHA3_512 "abc" `shouldEqual` Digest "b751850b1a57168a5693cd924b6b096e08f621827444f70d884f5d0240d2712e10e116e9192af3c91a7ec57647e3934057340b4cf408d5a56592f8274eec53f0"

  describe "Go.Crypto.Random" do
    it "gives fresh bytes of the length asked for" do
      first <- liftEffect (randomBytes 32)
      second <- liftEffect (randomBytes 32)
      Bytes.sizeInt first `shouldEqual` 32
      (first == second) `shouldEqual` false

    it "gives tokens in unpadded base64url that show as <token>" do
      secret <- liftEffect (token 32)
      CodeUnits.length (revealToken secret) `shouldEqual` 43
      show secret `shouldEqual` "<token>"

  describe "Go.Crypto.HMAC" do
    -- RFC 4231, test case 2
    let key = hmacKey (Bytes.fromString "Jefe")
    let message = Bytes.fromString "what do ya want for nothing?"
    it "signs RFC 4231's test case 2" do
      hex (un MAC (HMAC.sign SHA256 key message)) `shouldEqual` "5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843"
      hex (un MAC (HMAC.sign SHA512 key message)) `shouldEqual` "164b7a7bfcf819e2e395fbe73b56e0a387bd64222e831fd610270cd7ea2505549758bf75c05a994a6d034f65f8f0e6fdcaeab1a34d4a6b4b636e070a38bce737"

    it "verifies its own tag and nothing else" do
      let tag = HMAC.sign SHA256 key message
      HMAC.verify SHA256 key message tag `shouldEqual` true
      HMAC.verify SHA256 key (Bytes.fromString "what do ya want for something?") tag `shouldEqual` false
      HMAC.verify SHA256 (hmacKey (Bytes.fromString "Jeff")) message tag `shouldEqual` false
      HMAC.verify SHA512 key message tag `shouldEqual` false

    it "shows keys as <HMACKey>" do
      show key `shouldEqual` "<HMACKey>"

  describe "Go.Crypto.AES" do
    it "opens what it sealed, only with the same key and associated data" do
      key <- liftEffect (AES.generateKey AES256)
      other <- liftEffect (AES.generateKey AES256)
      let row = AssociatedData (Bytes.fromString "row 7")
      Sealed sealed <- liftEffect (AES.seal key row (Bytes.fromString "the secret"))
      (Bytes.toString <$> AES.open key row (Sealed sealed)) `shouldEqual` Right "the secret"
      (Bytes.toString <$> AES.open other row (Sealed sealed)) `shouldEqual` Left CannotOpen
      (Bytes.toString <$> AES.open key (AssociatedData (Bytes.fromString "row 8")) (Sealed sealed)) `shouldEqual` Left CannotOpen
      let truncated = Bytes.slice (Bytes.ByteCount 0.0) (Bytes.ByteCount 20.0) sealed
      (Bytes.toString <$> AES.open key row (Sealed truncated)) `shouldEqual` Left CannotOpen

    it "seals the same plaintext differently each time" do
      key <- liftEffect (AES.generateKey AES128)
      Sealed first <- liftEffect (AES.seal key (AssociatedData mempty) (Bytes.fromString "same"))
      Sealed second <- liftEffect (AES.seal key (AssociatedData mempty) (Bytes.fromString "same"))
      (first == second) `shouldEqual` false

    it "refuses keys of the wrong size" do
      (isLeft (AES.keyFromBytes (Bytes.fromString "short"))) `shouldEqual` true
      case AES.keyFromBytes (Bytes.fromString "short") of
        Left size -> size `shouldEqual` WrongKeySize 5
        Right _ -> fail "a 5-byte key"

  describe "Go.Crypto.Ed25519" do
    -- RFC 8032, section 7.1, test 1
    it "signs RFC 8032's first test vector" do
      case Ed25519.fromSeed (unhex "9d61b19deffd5a60ba844af492ec2cc44449c5697b326919703bac031cae7f60") of
        Left size -> fail ("seed " <> show size)
        Right key -> do
          hex (Ed25519.publicKeyBytes (Ed25519.publicKey key)) `shouldEqual` "d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a"
          let Ed25519.Signature signature = Ed25519.sign key mempty
          hex signature `shouldEqual` "e5564300c360ac729086e2cc806e828a84877f1eb8e5d974d873e065224901555fb8821590a33bacc61e39701cf9b46bd25bf5f0595bbe24655141438e7a100b"
          Ed25519.verify (Ed25519.publicKey key) mempty (Ed25519.Signature signature) `shouldEqual` true
          Ed25519.verify (Ed25519.publicKey key) (Bytes.fromString "x") (Ed25519.Signature signature) `shouldEqual` false

  describe "Go.Crypto.ECDSA" do
    it "verifies its own signatures over P-256 and refuses others" do
      key <- liftEffect ECDSA.generate
      other <- liftEffect ECDSA.generate
      signature <- liftEffect (ECDSA.sign key (Bytes.fromString "message"))
      Bytes.sizeInt (un ECDSA.Signature signature) `shouldEqual` 64
      ECDSA.verify (ECDSA.publicKey key) (Bytes.fromString "message") signature `shouldEqual` true
      ECDSA.verify (ECDSA.publicKey other) (Bytes.fromString "message") signature `shouldEqual` false
      ECDSA.verify (ECDSA.publicKey key) (Bytes.fromString "massage") signature `shouldEqual` false

  describe "Go.Crypto.RSA" do
    it "refuses keys of fewer than 2048 bits" do
      result <- liftEffect (RSA.generate 1024)
      case result of
        Left tooSmall -> tooSmall `shouldEqual` KeyTooSmall 1024
        Right _ -> fail "made a 1024-bit key"

    it "signs and verifies with PKCS #1 v1.5 and SHA-256" do
      result <- liftEffect (RSA.generate 2048)
      case result of
        Left tooSmall -> fail (show tooSmall)
        Right key -> do
          let signature = RSA.sign key (Bytes.fromString "message")
          RSA.verify (RSA.publicKey key) (Bytes.fromString "message") signature `shouldEqual` true
          RSA.verify (RSA.publicKey key) (Bytes.fromString "other") signature `shouldEqual` false
          RSA.size (RSA.publicKey key) `shouldEqual` 2048

hex :: Bytes -> String
hex = Hex.encode

unhex :: String -> Bytes
unhex text = case Hex.decode text of
  Right bytes -> bytes
  Left _ -> mempty
