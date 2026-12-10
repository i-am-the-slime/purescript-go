-- | Prometheus metrics: what go-otel's instruments measure, served for a Prometheus server to
-- | scrape.
-- |
-- | ```purescript
-- | prometheus <- Prometheus.new { runtime: true } >>= either throwIO pure
-- | telemetry <- setup { service: "users", sampler: AlwaysOn, spans: [], metrics: [ Prometheus.metricReader prometheus ] } {}
-- |   >>= either throwIO pure
-- | let handler request = if HTTP.path request == Path "/metrics" then pure (Prometheus.metricsResponse prometheus) else app request
-- | ```
module Go.Prometheus
  ( Prometheus
  , new
  , metricReader
  , metrics
  , metricsResponse
  , goHandler
  ) where

import Prelude

import Data.Either (Either(..))
import Effect (Effect)
import Go.Error (GoError)
import Go.IO (IO)
import Go.IO.Internal as Internal
import Go.Net.HTTP (GoHandler, Response, TakeOver, takeOver)
import Go.OTel (MetricReader)

-- | A Prometheus registry of its own, which OpenTelemetry's metrics go into.
foreign import data Prometheus :: Type

-- | With `runtime`, the registry also has Go's runtime metrics (`go_*`: goroutines, memory, GC)
-- | and the process's (`process_*`: CPU, open files).
new :: { runtime :: Boolean } -> IO (Either GoError Prometheus)
new { runtime } = Internal.IO (newImpl Left Right runtime)

-- | For `Go.OTel.setup`'s `metrics`.
metricReader :: Prometheus -> MetricReader
metricReader = metricReaderImpl

-- | Answers a scrape, for servers that take a `TakeOver`, such as yoga-go-http-om's `addTakeOver`.
metrics :: Prometheus -> TakeOver
metrics = metricsImpl

-- | Answers a scrape from a `Go.Net.HTTP` handler.
metricsResponse :: Prometheus -> Response
metricsResponse prometheus = takeOver (metrics prometheus)

-- | The scrape endpoint as Go's `http.Handler`.
goHandler :: Prometheus -> GoHandler
goHandler = goHandlerImpl

foreign import newImpl :: forall r. (GoError -> r) -> (Prometheus -> r) -> Boolean -> Effect r
foreign import metricReaderImpl :: Prometheus -> MetricReader
foreign import metricsImpl :: Prometheus -> TakeOver
foreign import goHandlerImpl :: Prometheus -> GoHandler
