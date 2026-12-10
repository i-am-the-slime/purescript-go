-- | Spans and metrics sent to an OpenTelemetry collector over OTLP/gRPC, port 4317 by default.
-- | Without an `endpoint` the standard `OTEL_EXPORTER_OTLP_*` environment variables decide.
module Go.OTel.Exporter.OTLPGrpc
  ( Options
  , defaultOptions
  , spans
  , metrics
  ) where

import Prelude

import Data.Either (Either(..))
import Data.Maybe (Maybe(..), fromMaybe)
import Data.Time.Duration (Milliseconds(..))
import Effect (Effect)
import Go.Error (GoError)
import Go.IO (IO)
import Go.IO.Internal as Internal
import Go.OTel (MetricReader, RawSpanExporter)

-- | `endpoint` is `host:port`; `insecure` sends without TLS; `headers` go with every export,
-- | such as a vendor's API key.
type Options =
  { endpoint :: Maybe String
  , insecure :: Boolean
  , headers :: Array { name :: String, value :: String }
  }

defaultOptions :: Options
defaultOptions = { endpoint: Nothing, insecure: false, headers: [] }

spans :: Options -> IO (Either GoError RawSpanExporter)
spans options = Internal.IO (spansImpl Left Right (fromMaybe "" options.endpoint) options.insecure (map _.name options.headers) (map _.value options.headers))

-- | The metrics, every interval and at shutdown.
metrics :: Options -> Milliseconds -> IO (Either GoError MetricReader)
metrics options (Milliseconds interval) = Internal.IO (metricsImpl Left Right (fromMaybe "" options.endpoint) options.insecure (map _.name options.headers) (map _.value options.headers) interval)

foreign import spansImpl :: forall r. (GoError -> r) -> (RawSpanExporter -> r) -> String -> Boolean -> Array String -> Array String -> Effect r
foreign import metricsImpl :: forall r. (GoError -> r) -> (MetricReader -> r) -> String -> Boolean -> Array String -> Array String -> Number -> Effect r
