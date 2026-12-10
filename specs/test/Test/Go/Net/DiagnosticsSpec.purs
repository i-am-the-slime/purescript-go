module Test.Go.Net.DiagnosticsSpec where

import Prelude

import Data.Either (either)
import Data.Maybe (Maybe(..))
import Data.Newtype (un)
import Data.String (Pattern(..))
import Data.String as String
import Effect.Class (liftEffect)
import Effect.Exception (error)
import Go.IO (IO, throwIO, toAff)
import Go.IO as IO
import Go.Net.HTTP (Address(..), Handler, Path(..), Status(..), URL(..))
import Go.Net.HTTP as HTTP
import Go.Net.HTTP.Health (Readiness, liveness, markNotReady, markReady, newReadiness, readinessResponse)
import Go.Net.HTTP.PProf (profilesResponse)
import Test.Spec (Spec, describe, it)
import Test.Spec.Assertions (shouldEqual, shouldSatisfy)

spec :: Spec Unit
spec = describe "Go.Net.HTTP.Health and PProf" do
  it "answers liveness, and readiness once ready and while its checks pass" do
    toAff do
      readiness <- newReadiness
      withServer (diagnostics readiness) \url -> do
        alive <- fetched (url "/healthz")
        HTTP.status alive `shouldEqual` Status 200
        HTTP.responseBody alive `shouldEqual` "{\"status\":\"ok\"}"
        starting <- fetched (url "/readyz")
        HTTP.status starting `shouldEqual` Status 503
        markReady readiness
        ready <- fetched (url "/readyz")
        HTTP.status ready `shouldEqual` Status 200
        HTTP.responseBody ready `shouldEqual` "{\"status\":\"ok\",\"ready\":true,\"checks\":{\"cache\":\"ok\"}}"
        failing <- fetched (url "/readyz?fail=1")
        HTTP.status failing `shouldEqual` Status 503
        HTTP.responseBody failing `shouldEqual` "{\"status\":\"unavailable\",\"ready\":true,\"checks\":{\"cache\":\"failing\"}}"
        markNotReady readiness
        draining <- fetched (url "/readyz")
        HTTP.status draining `shouldEqual` Status 503

  it "serves pprof's profiles" do
    toAff $ withServer (\_ -> pure profilesResponse) \url -> do
      index <- fetched (url "/debug/pprof/")
      HTTP.status index `shouldEqual` Status 200
      HTTP.responseBody index `shouldSatisfy` String.contains (Pattern "goroutine")
      heap <- fetched (url "/debug/pprof/heap?debug=1")
      HTTP.status heap `shouldEqual` Status 200

diagnostics :: Readiness -> Handler
diagnostics readiness request = case HTTP.path request of
  Path "/healthz" -> pure liveness
  _ -> readinessResponse readiness [ { name: "cache", check: pure (HTTP.query (HTTP.QueryName "fail") request == Nothing) } ]

fetched :: URL -> IO HTTP.ClientResponse
fetched url = HTTP.get url >>= either (throwIO <<< error <<< show) pure

withServer :: Handler -> ((String -> URL) -> IO Unit) -> IO Unit
withServer handler test = IO.bracket started HTTP.shutdown \server ->
  test \route -> URL ("http://" <> un Address (HTTP.serverAddress server) <> route)
  where
  started = HTTP.start (Address "127.0.0.1:0") handler # liftEffect >>= either (throwIO <<< error <<< show) pure
