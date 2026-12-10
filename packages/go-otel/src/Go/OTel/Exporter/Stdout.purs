-- | Spans and metrics written to standard output as JSON, for development.
-- |
-- | ```purescript
-- | spans <- Stdout.spans { pretty: true } >>= either throwIO pure
-- | setup { …, spans: [ synced spans ] } {}
-- | ```
module Go.OTel.Exporter.Stdout
  ( spans
  , metrics
  ) where

import Prelude

import Data.Either (Either(..))
import Data.Time.Duration (Milliseconds(..))
import Effect (Effect)
import Go.Error (GoError)
import Go.IO (IO)
import Go.IO.Internal as Internal
import Go.OTel (MetricReader, RawSpanExporter)

-- | Each span as a JSON object, one per line, or indented with `pretty`.
spans :: { pretty :: Boolean } -> IO (Either GoError RawSpanExporter)
spans { pretty } = Internal.IO (spansImpl Left Right pretty)

-- | The metrics as JSON, every interval and at shutdown.
metrics :: { pretty :: Boolean, interval :: Milliseconds } -> IO (Either GoError MetricReader)
metrics { pretty, interval: Milliseconds interval } = Internal.IO (metricsImpl Left Right pretty interval)

foreign import spansImpl :: forall r. (GoError -> r) -> (RawSpanExporter -> r) -> Boolean -> Effect r
foreign import metricsImpl :: forall r. (GoError -> r) -> (MetricReader -> r) -> Boolean -> Number -> Effect r
