-- | `/healthz` and `/readyz` for Kubernetes and load balancers: alive as long as the process
-- | answers, ready once it says so and while its checks pass.
-- |
-- | ```purescript
-- | readiness <- newReadiness
-- | let
-- |   handler request = case HTTP.path request of
-- |     Path "/healthz" -> pure liveness
-- |     Path "/readyz" -> readinessResponse readiness [ { name: "database", check: ping database } ]
-- |     _ -> app request
-- | -- once connected and warmed up:
-- | markReady readiness
-- | ```
module Go.Net.HTTP.Health
  ( Readiness
  , Check
  , newReadiness
  , markReady
  , markNotReady
  , isReady
  , liveness
  , readinessResponse
  ) where

import Prelude

import Data.Array as Array
import Data.Either (either)
import Data.String as String
import Data.Traversable (for)
import Data.Tuple.Nested ((/\))
import Go.IO (IO, try)
import Go.IO.IORef (IORef, newIORef, readIORef, writeIORef)
import Go.Net.HTTP (HeaderName(..), HeaderValue(..), Response, Status(..), response, withHeader)

-- | Whether the service takes traffic. It starts out not ready.
newtype Readiness = Readiness (IORef Boolean)

-- | A dependency readiness asks after: true while it works. A check that throws counts as failing.
type Check = { name :: String, check :: IO Boolean }

newReadiness :: IO Readiness
newReadiness = Readiness <$> newIORef false

markReady :: Readiness -> IO Unit
markReady (Readiness ready) = writeIORef ready true

-- | Takes the service out of rotation, as when it starts shutting down.
markNotReady :: Readiness -> IO Unit
markNotReady (Readiness ready) = writeIORef ready false

isReady :: Readiness -> IO Boolean
isReady (Readiness ready) = readIORef ready

-- | 200 `{"status":"ok"}`: the process is alive and answering.
liveness :: Response
liveness = json (Status 200) "{\"status\":\"ok\"}"

-- | 200 when marked ready and every check passes, 503 otherwise, with each check's result:
-- | `{"status":"unavailable","checks":{"database":"failing"}}`.
readinessResponse :: Readiness -> Array Check -> IO Response
readinessResponse readiness checks = do
  ready <- isReady readiness
  results <- for checks \{ name, check } -> try check <#> \outcome -> name /\ either (const false) identity outcome
  let passing = ready && Array.all (\(_ /\ ok) -> ok) results
  pure (json (Status (if passing then 200 else 503)) (body passing ready results))
  where
  body passing ready results = "{\"status\":" <> quoted (if passing then "ok" else "unavailable")
    <> ",\"ready\":" <> show ready
    <> ",\"checks\":{" <> String.joinWith "," (results <#> \(name /\ ok) -> quoted name <> ":" <> quoted (if ok then "ok" else "failing")) <> "}}"

json :: Status -> String -> Response
json status text = response status text # withHeader (HeaderName "Content-Type") (HeaderValue "application/json")

-- | A JSON string. Names come from the code, so escaping quotes and backslashes is enough.
quoted :: String -> String
quoted text = "\"" <> String.replaceAll (String.Pattern "\"") (String.Replacement "\\\"") (String.replaceAll (String.Pattern "\\") (String.Replacement "\\\\") text) <> "\""
