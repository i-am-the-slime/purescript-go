-- | A service you can see into: a trace per request, metrics for Prometheus, logs that name their
-- | trace, health and readiness for the orchestrator, and pprof for when it's slow.
module Main where

import Prelude

import Control.Monad.Reader (ReaderT, runReaderT)
import Data.Either (Either, either)
import Data.Int (toNumber)
import Data.Maybe (fromMaybe, isJust)
import Data.Newtype (un)
import Data.String (Pattern(..))
import Data.String as String
import Data.Tuple.Nested ((/\))
import Effect (Effect)
import Effect.Class (liftEffect)
import Effect.Exception (error)
import Go.Error (GoError)
import Go.IO (IO, launchIO_, throwIO)
import Go.IO.Context (Context, background)
import Go.Log.Slog (class Loggable, Logger)
import Go.Log.Slog as Slog
import Go.Net.HTTP (Address(..), Path(..), QueryName(..), Request, Response)
import Go.Net.HTTP as HTTP
import Go.Net.HTTP.Health (Readiness, liveness, markReady, newReadiness, readinessResponse)
import Go.Net.HTTP.PProf (profilesResponse)
import Go.OTel (class ToAttributeValue, Sampler(..), setup, shutdown, synced)
import Go.OTel.Exporter.Stdout as Stdout
import Go.OTel.Metric (Counter, Histogram, counter, histogram, increment, record, withUnit)
import Go.OTel.Propagation (requestContext)
import Go.OTel.Slog (withCurrentTrace)
import Go.OTel.Trace (addEvent, withSpan, (@~))
import Go.Prometheus (Prometheus)
import Go.Prometheus as Prometheus

type Traced = ReaderT Context IO

-- | Where the service runs, as its resource says.
newtype Environment = Environment String

derive newtype instance ToAttributeValue Environment

-- | Who the service greets, as a span attribute, a metric label and a log field.
newtype GuestName = GuestName String

derive newtype instance ToAttributeValue GuestName
derive newtype instance Loggable GuestName

-- | How many characters a greeting has.
newtype Characters = Characters Int

derive newtype instance ToAttributeValue Characters

greetings :: Counter (guest :: GuestName)
greetings = counter @"greetings" "Greetings said"

greetingLength :: Histogram ()
greetingLength = histogram @"greeting.length" "How long the greetings are" # withUnit "{character}"

main :: Effect Unit
main = launchIO_ do
  spans <- Stdout.spans { pretty: false } >>= orThrow
  prometheus <- Prometheus.new { runtime: true } >>= orThrow
  telemetry <- setup { service: "observed-service", sampler: ParentBased AlwaysOn, spans: [ synced spans ], metrics: [ Prometheus.metricReader prometheus ] } { "deployment.environment": Environment "dev" }
    >>= orThrow
  logger <- Slog.newLogger (Slog.defaultOptions { output = Slog.Stdout }) # liftEffect
  readiness <- newReadiness
  markReady readiness
  Slog.info logger "listening" { address: ":8080" }
  failure <- HTTP.listenAndServe (Address ":8080") (serve logger prometheus readiness)
  Slog.error logger "stopped" { failure }
  shutdown background telemetry >>= orThrow

serve :: Logger -> Prometheus -> Readiness -> Request -> IO Response
serve logger prometheus readiness request = case un Path (HTTP.path request) of
  "/metrics" -> pure (Prometheus.metricsResponse prometheus)
  "/healthz" -> pure liveness
  "/readyz" -> readinessResponse readiness []
  path
    | isJust (String.stripPrefix (Pattern "/debug/pprof/") path) -> pure profilesResponse
    | otherwise -> runReaderT (greet logger request) (requestContext request)

greet :: Logger -> Request -> Traced Response
greet logger request = withSpan "greet" { path: HTTP.path request } do
  let guest = GuestName (fromMaybe "stranger" (HTTP.query (QueryName "name") request))
  greeting <- pure (greetingFor guest) @~ "compose greeting" /\ { guest }
  let characters = String.length greeting
  addEvent "composed" { characters: Characters characters }
  increment greetings { guest }
  record greetingLength (toNumber characters) {}
  traced <- withCurrentTrace logger
  Slog.info traced "greeted" { guest }
  pure (HTTP.ok (greeting <> "\n"))

greetingFor :: GuestName -> String
greetingFor (GuestName name) = "moin " <> name

orThrow :: forall a. Either GoError a -> IO a
orThrow = either (throwIO <<< error <<< show) pure
