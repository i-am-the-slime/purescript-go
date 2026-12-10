module Test.Go.JWTSpec (spec) where

import Prelude

import Data.Either (Either(..), either)
import Data.Foldable (for_)
import Data.Tuple.Nested ((/\))
import Data.Maybe (Maybe(..))
import Data.Newtype (un)
import Data.String.Common (joinWith)
import Data.String.Pattern (Pattern(..))
import Data.String.Common (split) as String
import Data.Time.Duration (Minutes(..), Seconds(..))
import Effect.Class (liftEffect)
import Effect.Exception (throw)
import Go.Bytes as Bytes
import Go.Crypto.ECDSA as ECDSA
import Go.Crypto.Ed25519 as Ed25519
import Go.Crypto.HMAC (MAC(..), hmacKey)
import Go.Crypto.HMAC as HMAC
import Go.Crypto.Hash (Algorithm(..))
import Go.Crypto.JWK (JWKKey(..), KeyId(..), parseJWK)
import Go.Crypto.Key (PrivateKey(..), PublicKey(..), publicKeyPEM)
import Go.Crypto.RSA as RSA
import Go.Encoding.Base64 (Encoding(..))
import Go.Encoding.Base64 as Base64
import Go.IO (toAff)
import Go.JWT (Algorithm(..), JWTError(..), Token(..), VerificationKey(..), edDSA, es256, hs256, keys, rs256, signJWT, verifiedClaims, verifyJWT, withKeyId)
import Test.Spec (Spec, describe, it)
import Test.Spec.Assertions (fail, shouldEqual)

-- | RFC 7515, appendix A.1: an HS256 token and its key.
rfc7515Token :: Token
rfc7515Token = Token "eyJ0eXAiOiJKV1QiLA0KICJhbGciOiJIUzI1NiJ9.eyJpc3MiOiJqb2UiLA0KICJleHAiOjEzMDA4MTkzODAsDQogImh0dHA6Ly9leGFtcGxlLmNvbS9pc19yb290Ijp0cnVlfQ.dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"

rfc7515Key :: String
rfc7515Key = """{"kty":"oct","k":"AyM1SysPpbyDfgZld3umj1qzKObwVMkoqQ-EstJQLr_T-1qS0gZH75aKtMN3Yj0iPS4hcgUuTwjAzZr1Z9CAow"}"""

-- | RFC 8037, appendix A.4: an EdDSA signature over "Example of Ed25519 signing".
rfc8037Token :: Token
rfc8037Token = Token "eyJhbGciOiJFZERTQSJ9.RXhhbXBsZSBvZiBFZDI1NTE5IHNpZ25pbmc.hgyY0il_MGCjP0JzlnLWG1PPOt7-09PGcvMg3AIbQR6dWbhijcNR4ki4iylGjg5BhVsPt9g7sVvpAr_MuM0KAg"

rfc8037Key :: String
rfc8037Key = """{"kty":"OKP","crv":"Ed25519","d":"nWGxne_9WmC6hEr0kuwsxERJxWl7MmkZcDusAxyuf2A","x":"11qYAYKxCrfVS_7TyWQHOg7hcvPapiMlrwIaaPcHURo"}"""

type Claims = { sub :: String, roles :: Array String }

-- | A token with any header and claims, HMAC-signed by hand, for the cases a signer refuses to make.
handMade :: String -> String -> String -> Token
handMade secret header claims = Token (input <> "." <> Base64.encode RawURLEncoding (un MAC (HMAC.sign SHA256 (hmacKey (Bytes.fromString secret)) (Bytes.fromString input))))
  where
  input = Base64.encodeString RawURLEncoding header <> "." <> Base64.encodeString RawURLEncoding claims

spec :: Spec Unit
spec = describe "Go.JWT" do
  let secret = hmacKey (Bytes.fromString "a secret of at least thirty-two bytes!")
  let verifier = keys [ HS256Key Nothing secret ]

  it "verifies RFC 7515's HS256 example, and finds it expired since 2011" do
    case parseJWK rfc7515Key of
      Right { key: SymmetricJWK key } -> do
        old <- toAff (verifyJWT @{ iss :: String } (keys [ HS256Key Nothing key ]) { leeway: Seconds 1.0e10 } rfc7515Token)
        (map (_.iss <<< verifiedClaims) old) `shouldEqual` Right "joe"
        now <- toAff (verifyJWT @{ iss :: String } (keys [ HS256Key Nothing key ]) {} rfc7515Token)
        (map (_.iss <<< verifiedClaims) now) `shouldEqual` Left (Expired "2011-03-22T18:43:00Z")
      _ -> fail "RFC 7515's key"

  it "verifies RFC 8037's EdDSA signature" do
    case parseJWK rfc8037Key of
      Right { key: PrivateJWK (Ed25519Private key) } -> do
        result <- toAff (verifyJWT @{ iss :: String } (keys [ EdDSAKey Nothing (Ed25519.publicKey key) ]) {} rfc8037Token)
        -- the signature checks out; its payload is text, not claims
        (map verifiedClaims result) `shouldEqual` Left (Malformed "the claims are not a JSON object")
      _ -> fail "RFC 8037's key"

  it "signs and verifies claims with each algorithm" do
    ed <- liftEffect Ed25519.generate
    ec <- liftEffect ECDSA.generate
    rsa <- liftEffect (RSA.generate 2048) >>= either (liftEffect <<< throw <<< show) pure
    let claims = { sub: "u1", roles: [ "admin" ] }
    let cases =
          [ hs256 secret /\ HS256Key Nothing secret
          , edDSA ed /\ EdDSAKey Nothing (Ed25519.publicKey ed)
          , es256 ec /\ ES256Key Nothing (ECDSA.publicKey ec)
          , rs256 rsa /\ RS256Key Nothing (RSA.publicKey rsa)
          ]
    for_ cases \(signing /\ verifying) -> do
      token <- liftEffect (signJWT signing { expiresIn: Minutes 15.0, audience: "api" } claims)
      result <- toAff (verifyJWT @Claims (keys [ verifying ]) { audience: "api" } token)
      (map verifiedClaims result) `shouldEqual` Right claims

  it "refuses a tampered token" do
    Token token <- liftEffect (signJWT (hs256 secret) {} { sub: "u1", roles: [] :: Array String })
    let tampered = case String.split (Pattern ".") token of
          [ header, _, signature ] -> joinWith "." [ header, Base64.encodeString RawURLEncoding """{"sub":"admin","roles":["admin"]}""", signature ]
          _ -> token
    result <- toAff (verifyJWT @Claims verifier {} (Token tampered))
    (map verifiedClaims result) `shouldEqual` Left BadSignature

  it "refuses alg none" do
    let unsigned = Token (Base64.encodeString RawURLEncoding """{"alg":"none"}""" <> "." <> Base64.encodeString RawURLEncoding """{"sub":"u1","roles":[]}""" <> ".")
    result <- toAff (verifyJWT @Claims verifier {} unsigned)
    (map verifiedClaims result) `shouldEqual` Left (AlgorithmNotAllowed "none")

  it "refuses an algorithm the options leave out" do
    token <- liftEffect (signJWT (hs256 secret) {} { sub: "u1", roles: [] :: Array String })
    result <- toAff (verifyJWT @Claims verifier { algorithms: [ RS256 ] } token)
    (map verifiedClaims result) `shouldEqual` Left (AlgorithmNotAllowed "HS256")

  it "refuses an HS256 token signed with an RSA public key, the key confusion attack" do
    rsa <- liftEffect (RSA.generate 2048) >>= either (liftEffect <<< throw <<< show) pure
    -- an attacker who knows the public key HMACs with its PEM text and claims HS256
    let forged = handMade (publicKeyPEM (RSAPublic (RSA.publicKey rsa))) """{"alg":"HS256","typ":"JWT"}""" """{"sub":"admin","roles":["admin"]}"""
    result <- toAff (verifyJWT @Claims (keys [ RS256Key Nothing (RSA.publicKey rsa) ]) {} forged)
    (map verifiedClaims result) `shouldEqual` Left (UnknownKey Nothing)

  it "refuses expired, not yet valid and future tokens, with leeway for clock skew" do
    let expired = handMade "a secret of at least thirty-two bytes!" """{"alg":"HS256"}""" """{"sub":"u1","roles":[],"exp":1000000000}"""
    (map verifiedClaims <$> toAff (verifyJWT @Claims verifier {} expired)) >>= shouldEqual (Left (Expired "2001-09-09T01:46:40Z"))
    early <- liftEffect (signJWT (hs256 secret) { notBefore: Minutes 10.0 } { sub: "u1", roles: [] :: Array String })
    result <- toAff (verifyJWT @Claims verifier {} early)
    case result of
      Left (NotYetValid _) -> pure unit
      other -> fail ("not yet valid: " <> show (map verifiedClaims other))
    lenient <- toAff (verifyJWT @Claims verifier { leeway: Seconds 900.0 } early)
    (map verifiedClaims lenient) `shouldEqual` Right { sub: "u1", roles: [] }

  it "checks the audience and the issuer" do
    token <- liftEffect (signJWT (hs256 secret) { audience: "api", issuer: "auth" } { sub: "u1", roles: [] :: Array String })
    (map verifiedClaims <$> toAff (verifyJWT @Claims verifier { audience: "billing" } token)) >>= shouldEqual (Left (WrongAudience "\"api\""))
    (map verifiedClaims <$> toAff (verifyJWT @Claims verifier { issuer: "other" } token)) >>= shouldEqual (Left (WrongIssuer "auth"))
    (map verifiedClaims <$> toAff (verifyJWT @Claims verifier { audience: "api", issuer: "auth" } token)) >>= shouldEqual (Right { sub: "u1", roles: [] })

  it "picks the key by kid, and doesn't know one it wasn't given" do
    old <- liftEffect Ed25519.generate
    new <- liftEffect Ed25519.generate
    let verifying = keys [ EdDSAKey (Just (KeyId "2024")) (Ed25519.publicKey old), EdDSAKey (Just (KeyId "2025")) (Ed25519.publicKey new) ]
    token <- liftEffect (signJWT (withKeyId (KeyId "2025") (edDSA new)) {} { sub: "u1", roles: [] :: Array String })
    (map verifiedClaims <$> toAff (verifyJWT @Claims verifying {} token)) >>= shouldEqual (Right { sub: "u1", roles: [] })
    stranger <- liftEffect (signJWT (withKeyId (KeyId "2026") (edDSA new)) {} { sub: "u1", roles: [] :: Array String })
    (map verifiedClaims <$> toAff (verifyJWT @Claims verifying {} stranger)) >>= shouldEqual (Left (UnknownKey (Just (KeyId "2026"))))

  it "says when the claims don't decode" do
    token <- liftEffect (signJWT (hs256 secret) {} { sub: 7 })
    result <- toAff (verifyJWT @Claims verifier {} token)
    case result of
      Left (ClaimsDoNotDecode _) -> pure unit
      other -> fail ("decoded " <> show (map verifiedClaims other))
