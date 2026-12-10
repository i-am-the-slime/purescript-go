module Test.Go.Net.SecuritySpec (spec) where

import Prelude

import Data.Array as Array
import Data.Either (Either(..), either, isLeft)
import Data.Maybe (Maybe(..))
import Data.Newtype (un)
import Data.String.CodeUnits as CodeUnits
import Data.Time.Duration (Seconds(..))
import Effect.Class (liftEffect)
import Effect.Exception (throw)
import Go.Crypto.AES (KeySize(..), generateKey)
import Go.IO (toAff)
import Go.Net.HTTP (Address(..), HeaderName(..), HeaderValue(..), Method(..), URL(..), clientRequest, ok, responseBody, responseHeader, send)
import Go.Net.HTTP as HTTP
import Go.Net.HTTP.Cookie (CookieName(..), SameSite(..), cookie, deleteCookie, setCookie)
import Go.Net.HTTP.SecureCookie (openCookie, sealCookie)
import Go.Net.HTTP.TLS (TLSVersion(..), certificateFromPEM, clientTLS, sendWithTLS, serverTLS, startTLS)
import Test.Go.Net.SelfSigned (selfSigned)
import Test.Spec (Spec, describe, it)
import Test.Spec.Assertions (fail, shouldEqual)

spec :: Spec Unit
spec = do
  describe "Go.Net.HTTP.Cookie" do
    it "sets cookies Secure, HttpOnly and SameSite=Lax unless told otherwise" do
      let answer = ok "" # setCookie (CookieName "session") "abc" {} # setCookie (CookieName "theme") "dark" { httpOnly: false, sameSite: Strict, maxAge: Seconds 3600.0 }
      server <- HTTP.start (Address "127.0.0.1:0") (\_ -> pure answer) # liftEffect >>= either (liftEffect <<< throw <<< show) pure
      response <- toAff (send (clientRequest (Method "GET") (URL ("http://" <> un Address (HTTP.serverAddress server) <> "/")))) >>= either (liftEffect <<< throw <<< show) pure
      map (un HeaderName <<< _.name) (HTTP.responseHeaders response) `shouldContain` "Set-Cookie"
      let values = map (un HeaderValue <<< _.value) (HTTP.responseHeaders response)
      values `shouldContain` "session=abc; Path=/; HttpOnly; Secure; SameSite=Lax"
      values `shouldContain` "theme=dark; Path=/; Max-Age=3600; Secure; SameSite=Strict"
      toAff (HTTP.shutdown server)

    it "reads a cookie from a request" do
      server <- HTTP.start (Address "127.0.0.1:0") (\request -> pure (ok (show (cookie (CookieName "session") request)))) # liftEffect >>= either (liftEffect <<< throw <<< show) pure
      let url = URL ("http://" <> un Address (HTTP.serverAddress server) <> "/")
      response <- toAff (send ((clientRequest (Method "GET") url) { headers = [ { name: HeaderName "Cookie", value: HeaderValue "theme=dark; session=abc" } ] })) >>= either (liftEffect <<< throw <<< show) pure
      responseBody response `shouldEqual` "(Just \"abc\")"
      toAff (HTTP.shutdown server)

  describe "Go.Net.HTTP.SecureCookie" do
    it "opens what it sealed, for the same cookie, within the maximum age" do
      key <- liftEffect (generateKey AES256)
      sealed <- liftEffect (sealCookie key (CookieName "session") "user 42")
      liftEffect (openCookie [ key ] (CookieName "session") (Seconds 60.0) sealed) >>= shouldEqual (Just "user 42")
      liftEffect (openCookie [ key ] (CookieName "admin") (Seconds 60.0) sealed) >>= shouldEqual Nothing
      liftEffect (openCookie [ key ] (CookieName "session") (Seconds (-1.0)) sealed) >>= shouldEqual Nothing
      liftEffect (openCookie [ key ] (CookieName "session") (Seconds 60.0) (CodeUnits.drop 1 sealed)) >>= shouldEqual Nothing

    it "opens with a retired key, to rotate keys without logging everyone out" do
      old <- liftEffect (generateKey AES256)
      new <- liftEffect (generateKey AES256)
      sealed <- liftEffect (sealCookie old (CookieName "session") "user 42")
      liftEffect (openCookie [ new, old ] (CookieName "session") (Seconds 60.0) sealed) >>= shouldEqual (Just "user 42")
      liftEffect (openCookie [ new ] (CookieName "session") (Seconds 60.0) sealed) >>= shouldEqual Nothing

  describe "Go.Net.HTTP.TLS" do
    it "serves over TLS to a client that trusts the certificate, and not to one that doesn't" do
      pair <- liftEffect selfSigned
      certificate <- either (liftEffect <<< throw <<< show) pure (certificateFromPEM pair)
      server <- startTLS (serverTLS { certificates: [ certificate ], minimumVersion: TLS12 }) (Address "127.0.0.1:0") (\_ -> pure (ok "secret")) # liftEffect >>= either (liftEffect <<< throw <<< show) pure
      let url = URL ("https://" <> un Address (HTTP.serverAddress server) <> "/")
      trusting <- either (liftEffect <<< throw) pure (clientTLS { roots: [ pair.certificate ], certificates: [], minimumVersion: TLS13 })
      response <- toAff (sendWithTLS trusting (clientRequest (Method "GET") url)) >>= either (liftEffect <<< throw <<< show) pure
      responseBody response `shouldEqual` "secret"
      untrusting <- toAff (send (clientRequest (Method "GET") url))
      isLeft untrusting `shouldEqual` true
      toAff (HTTP.shutdown server)
  where
  shouldContain items item = if Array.elem item items then pure unit else fail (show item <> " not in " <> show items)
