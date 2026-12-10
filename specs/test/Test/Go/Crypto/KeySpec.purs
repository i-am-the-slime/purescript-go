module Test.Go.Crypto.KeySpec (spec) where

import Prelude

import Data.Array as Array
import Data.Either (Either(..), isLeft)
import Data.Maybe (Maybe(..))
import Effect.Class (liftEffect)
import Go.Crypto.ECDSA as ECDSA
import Go.Crypto.Ed25519 as Ed25519
import Go.Crypto.JWK (JWKKey(..), KeyId(..), parseJWK, parseJWKSet, privateJWK, publicJWK)
import Go.Crypto.Key (KeyError(..), PrivateKey(..), PublicKey(..), parsePrivateKeyPEM, parsePublicKeyPEM, privateKeyPEM, publicKey, publicKeyPEM)
import Go.Crypto.RSA as RSA
import Go.Encoding.Hex as Hex
import Test.Spec (Spec, describe, it)
import Test.Spec.Assertions (fail, shouldEqual)

-- | RFC 8037, appendix A.1: the Ed25519 key of RFC 8032's first test vector.
rfc8037Key :: String
rfc8037Key = """{"kty":"OKP","crv":"Ed25519","d":"nWGxne_9WmC6hEr0kuwsxERJxWl7MmkZcDusAxyuf2A","x":"11qYAYKxCrfVS_7TyWQHOg7hcvPapiMlrwIaaPcHURo"}"""

spec :: Spec Unit
spec = describe "Go.Crypto.Key and Go.Crypto.JWK" do
  it "reads RFC 8037's Ed25519 JWK" do
    case parseJWK rfc8037Key of
      Right { key: PrivateJWK (Ed25519Private key) } ->
        Hex.encode (Ed25519.publicKeyBytes (Ed25519.publicKey key)) `shouldEqual` "d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a"
      other -> fail ("read " <> show (map _.key other))

  it "refuses a JWK whose public part doesn't match its private part" do
    let mismatched = """{"kty":"OKP","crv":"Ed25519","d":"nWGxne_9WmC6hEr0kuwsxERJxWl7MmkZcDusAxyuf2A","x":"AAqYAYKxCrfVS_7TyWQHOg7hcvPapiMlrwIaaPcHURo"}"""
    isLeft (parseJWK mismatched) `shouldEqual` true

  it "writes and reads back JWKs of every kind, with their key ids" do
    ed <- Ed25519Private <$> liftEffect Ed25519.generate
    ec <- ECDSAPrivate <$> liftEffect ECDSA.generate
    rsa <- liftEffect (RSA.generate 2048) >>= case _ of
      Right key -> pure (RSAPrivate key)
      Left tooSmall -> fail (show tooSmall) *> map ECDSAPrivate (liftEffect ECDSA.generate)
    for [ ed, ec, rsa ] \key -> do
      case parseJWK (privateJWK (Just (KeyId "k1")) key) of
        Right { keyId, key: PrivateJWK read } -> do
          keyId `shouldEqual` Just (KeyId "k1")
          publicKeyPEM (publicKey read) `shouldEqual` publicKeyPEM (publicKey key)
        other -> fail ("private " <> show (map _.key other))
      case parseJWK (publicJWK Nothing (publicKey key)) of
        Right { keyId: Nothing, key: PublicJWK read } -> publicKeyPEM read `shouldEqual` publicKeyPEM (publicKey key)
        other -> fail ("public " <> show (map _.key other))

  it "reads every key of a set, a key of an unknown kind among the others" do
    let set = """{"keys":[""" <> rfc8037Key <> """,{"kty":"EC","crv":"P-521","x":"AA","y":"AA"},{"kty":"oct","k":"c2VjcmV0","kid":"hs"}]}"""
    case parseJWKSet set of
      Right keys -> do
        Array.length keys `shouldEqual` 3
        map isLeft keys `shouldEqual` [ false, true, false ]
      Left problem -> fail (show problem)

  it "writes PEM and reads it back, for every kind of key" do
    ed <- Ed25519Private <$> liftEffect Ed25519.generate
    ec <- ECDSAPrivate <$> liftEffect ECDSA.generate
    for [ ed, ec ] \key -> do
      case parsePrivateKeyPEM (privateKeyPEM key) of
        Right read -> publicKeyPEM (publicKey read) `shouldEqual` publicKeyPEM (publicKey key)
        Left problem -> fail (show problem)
      case parsePublicKeyPEM (publicKeyPEM (publicKey key)) of
        Right read -> publicKeyPEM read `shouldEqual` publicKeyPEM (publicKey key)
        Left problem -> fail (show problem)

  it "says what isn't a key" do
    parsePrivateKeyPEM "hello" `shouldEqualKey` Left NotPEM
    isLeft (parsePrivateKeyPEM "-----BEGIN PRIVATE KEY-----\nAAAA\n-----END PRIVATE KEY-----\n") `shouldEqual` true
  where
  for :: forall a m. Monad m => Array a -> (a -> m Unit) -> m Unit
  for items action = Array.foldM (\_ item -> action item) unit items
  shouldEqualKey result expected = case result, expected of
    Left problem, Left wanted -> problem `shouldEqual` wanted
    _, _ -> fail "expected an error"
