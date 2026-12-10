module Test.Go.JWKSSpec (spec) where

import Prelude

import Data.Either (Either(..), either)
import Data.Traversable (traverse)
import Data.String.Common (joinWith)
import Data.Maybe (Maybe(..))
import Data.Newtype (un)
import Data.Time.Duration (Minutes(..), Seconds(..))
import Effect.Class (liftEffect)
import Effect.Exception (throw)
import Go.Crypto.ECDSA as ECDSA
import Go.Crypto.Ed25519 as Ed25519
import Go.Crypto.JWK (KeyId(..), publicJWK)
import Go.Crypto.Key (PublicKey(..))
import Go.IO (toAff)
import Go.IO.IORef (newIORef, readIORef, writeIORef, modifyIORef)
import Go.JWT (JWTError(..), edDSA, es256, jwksWith, signJWT, verifiedClaims, verifyJWT, withKeyId)
import Go.Net.HTTP (Address(..))
import Go.Net.HTTP as HTTP
import Test.Spec (Spec, describe, it)
import Test.Spec.Assertions (shouldEqual)

type Claims = { sub :: String }

spec :: Spec Unit
spec = describe "Go.JWT with a JWK Set" do
  it "fetches the set, verifies by kid, and picks up a rotated key" do
    first <- liftEffect ECDSA.generate
    second <- liftEffect Ed25519.generate
    let firstSet = set [ publicJWK (Just (KeyId "first")) (ECDSAPublic (ECDSA.publicKey first)) ]
    let bothSet = set [ publicJWK (Just (KeyId "first")) (ECDSAPublic (ECDSA.publicKey first)), publicJWK (Just (KeyId "second")) (Ed25519Public (Ed25519.publicKey second)) ]
    served <- toAff (newIORef firstSet)
    fetches <- toAff (newIORef 0)
    server <- HTTP.start (Address "127.0.0.1:0") (\_ -> modifyIORef fetches (_ + 1) *> (HTTP.ok <$> readIORef served)) # liftEffect >>= either (liftEffect <<< throw <<< show) pure
    let url = "http://" <> un Address (HTTP.serverAddress server) <> "/jwks.json"
    let verifier = jwksWith { refreshEvery: Minutes 60.0, minimumRefetch: Seconds 0.0 } url
    early <- liftEffect (signJWT (withKeyId (KeyId "first") (es256 first)) {} { sub: "u1" })
    (map verifiedClaims <$> toAff (verifyJWT @Claims verifier {} early)) >>= shouldEqual (Right { sub: "u1" })
    -- the identity provider rotates in a new key
    toAff (writeIORef served bothSet)
    late <- liftEffect (signJWT (withKeyId (KeyId "second") (edDSA second)) {} { sub: "u2" })
    (map verifiedClaims <$> toAff (verifyJWT @Claims verifier {} late)) >>= shouldEqual (Right { sub: "u2" })
    toAff (readIORef fetches) >>= shouldEqual 2
    toAff (HTTP.shutdown server)

  it "doesn't fetch again for every unknown kid" do
    key <- liftEffect ECDSA.generate
    served <- toAff (newIORef (set [ publicJWK (Just (KeyId "known")) (ECDSAPublic (ECDSA.publicKey key)) ]))
    fetches <- toAff (newIORef 0)
    server <- HTTP.start (Address "127.0.0.1:0") (\_ -> modifyIORef fetches (_ + 1) *> (HTTP.ok <$> readIORef served)) # liftEffect >>= either (liftEffect <<< throw <<< show) pure
    let url = "http://" <> un Address (HTTP.serverAddress server) <> "/jwks.json"
    let verifier = jwksWith { refreshEvery: Minutes 60.0, minimumRefetch: Seconds 60.0 } url
    forged <- liftEffect (signJWT (withKeyId (KeyId "forged") (es256 key)) {} { sub: "u1" })
    for_ [ 1, 2, 3, 4, 5 ] \_ ->
      (map verifiedClaims <$> toAff (verifyJWT @Claims verifier {} forged)) >>= shouldEqual (Left (UnknownKey (Just (KeyId "forged"))))
    toAff (readIORef fetches) >>= shouldEqual 1
    toAff (HTTP.shutdown server)

  it "says when the set can't be fetched" do
    let verifier = jwksWith { refreshEvery: Minutes 60.0, minimumRefetch: Seconds 0.0 } "http://127.0.0.1:1/jwks.json"
    key <- liftEffect ECDSA.generate
    token <- liftEffect (signJWT (withKeyId (KeyId "k") (es256 key)) {} { sub: "u1" })
    result <- toAff (verifyJWT @Claims verifier {} token)
    case result of
      Left (KeysUnavailable _) -> pure unit
      other -> shouldEqual "KeysUnavailable" (either show (const "verified") other)
  where
  set keys = """{"keys":[""" <> joinWith "," keys <> "]}"
  for_ items action = void (traverse action items)
