module Test.Go.OAuthSpec (spec) where

import Prelude

import Data.Either (Either(..), either)
import Data.Maybe (Maybe(..), isJust, maybe)
import Data.Newtype (un)
import Data.String (Pattern(..), contains)
import Data.Time.Duration (Minutes(..))
import Effect.Class (liftEffect)
import Effect.Exception (throw)
import Go.Crypto.ECDSA as ECDSA
import Go.Crypto.JWK (KeyId(..), publicJWK)
import Go.Crypto.Key (PublicKey(..))
import Go.IO (toAff)
import Go.IO.Context (background)
import Go.IO.IORef (newIORef, readIORef, writeIORef)
import Go.JWT (Token(..), es256, signJWT, withKeyId)
import Go.Net.HTTP (Address(..), HeaderName(..), HeaderValue(..), Path(..), Status(..), ok, response, withHeader)
import Go.Net.HTTP as HTTP
import Go.OAuth2 (AuthorizationCode(..), ClientId(..), ClientSecret(..), OAuthError(..), Scope(..), authorizationURL, exchange, newPKCEVerifier, newState, refresh, revealAccessToken, stateText)
import Go.OIDC (Issuer(..), Nonce(..), OIDCError(..), client, discover, idTokenClaims, verifyIDToken)
import Test.Spec (Spec, describe, it)
import Test.Spec.Assertions (fail, shouldEqual)

spec :: Spec Unit
spec = describe "Go.OAuth2 and Go.OIDC" do
  it "logs in with the authorization code flow and PKCE, and verifies the ID token" do
    key <- liftEffect ECDSA.generate
    issuerRef <- toAff (newIORef "")
    server <- HTTP.start (Address "127.0.0.1:0") (provider key issuerRef) # liftEffect >>= either (liftEffect <<< throw <<< show) pure
    let issuer = "http://" <> un Address (HTTP.serverAddress server)
    toAff (writeIORef issuerRef issuer)
    found <- toAff (discover background (Issuer issuer)) >>= either (liftEffect <<< throw <<< show) pure
    let app = client found { clientId: ClientId "app", clientSecret: ClientSecret "s3cret", redirectURL: "http://localhost/callback", scopes: [ Scope "openid" ] }
    state <- liftEffect newState
    verifier <- liftEffect newPKCEVerifier
    let url = authorizationURL app state verifier
    contains (Pattern "code_challenge_method=S256") url `shouldEqual` true
    contains (Pattern ("state=" <> stateText state)) url `shouldEqual` true
    tokens <- toAff (exchange background app (AuthorizationCode "good") verifier) >>= either (liftEffect <<< throw <<< show) pure
    revealAccessToken tokens.accessToken `shouldEqual` "access-1"
    isJust tokens.refreshToken `shouldEqual` true
    case tokens.idToken of
      Nothing -> fail "no ID token"
      Just idToken -> do
        verified <- toAff (verifyIDToken @{ sub :: String, email :: String } background found (ClientId "app") (Just (Nonce "n-1")) idToken)
        (map idTokenClaims verified) `shouldEqual` Right { sub: "u1", email: "u1@example.com" }
        wrongNonce <- toAff (verifyIDToken @{ sub :: String } background found (ClientId "app") (Just (Nonce "n-2")) idToken)
        case wrongNonce of
          Left (InvalidIDToken _) -> pure unit
          other -> fail ("nonce: " <> show (map idTokenClaims other))
        otherClient <- toAff (verifyIDToken @{ sub :: String } background found (ClientId "other") Nothing idToken)
        case otherClient of
          Left (InvalidIDToken _) -> pure unit
          other -> fail ("audience: " <> show (map idTokenClaims other))
    case tokens.refreshToken of
      Just refreshing -> do
        renewed <- toAff (refresh background app refreshing) >>= either (liftEffect <<< throw <<< show) pure
        revealAccessToken renewed.accessToken `shouldEqual` "access-2"
      Nothing -> fail "no refresh token"
    refused <- toAff (exchange background app (AuthorizationCode "bad") verifier)
    case refused of
      Left (OAuthError { code }) -> code `shouldEqual` "invalid_grant"
      Right _ -> fail "exchanged a bad code"
    toAff (HTTP.shutdown server)
  where
  json text = ok text # withHeader (HeaderName "Content-Type") (HeaderValue "application/json")
  provider key issuerRef request = do
    issuer <- readIORef issuerRef
    case un Path (HTTP.path request) of
      "/.well-known/openid-configuration" -> pure $ json $
        """{"issuer":""" <> show issuer <> ""","authorization_endpoint":""" <> show (issuer <> "/authorize") <> ""","token_endpoint":""" <> show (issuer <> "/token")
          <> ""","jwks_uri":""" <> show (issuer <> "/jwks") <> ""","id_token_signing_alg_values_supported":["ES256"]}"""
      "/jwks" -> pure (json ("""{"keys":[""" <> publicJWK (Just (KeyId "k")) (ECDSAPublic (ECDSA.publicKey key)) <> "]}"))
      "/token" -> do
        form <- HTTP.body request
        let text = either (const "") identity form
        if contains (Pattern "code=good") text && contains (Pattern "code_verifier=") text then do
          idToken <- signJWT (withKeyId (KeyId "k") (es256 key)) { expiresIn: Minutes 5.0, audience: "app", issuer } { sub: "u1", email: "u1@example.com", nonce: "n-1" } # liftEffect
          pure (json ("""{"access_token":"access-1","token_type":"Bearer","expires_in":3600,"refresh_token":"refresh-1","id_token":""" <> show (un Token idToken) <> "}"))
        else if contains (Pattern "grant_type=refresh_token") text then
          pure (json """{"access_token":"access-2","token_type":"Bearer","expires_in":3600}""")
        else pure (response (Status 400) """{"error":"invalid_grant","error_description":"bad code"}""" # withHeader (HeaderName "Content-Type") (HeaderValue "application/json"))
      _ -> pure HTTP.notFound
