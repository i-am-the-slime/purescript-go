-- | Counters, up-down counters, histograms and gauges. DRAFT: the user-facing API is still being
-- | designed.
-- |
-- | An instrument's name is a type-level string the compiler checks against OpenTelemetry's
-- | rules, and its attributes are a row in its type, so every measurement names the same fields:
-- |
-- | ```purescript
-- | requests :: Counter (path :: Path, status :: Status)
-- | requests = counter @"http.server.requests" "Requests served"
-- |
-- | increment requests { path: HTTP.path request, status: Status 200 }
-- | ```
-- |
-- | Attribute values are domain types with a `ToAttributeValue` instance, which a newtype derives:
-- |
-- | ```purescript
-- | newtype Plan = Plan String
-- | derive newtype instance ToAttributeValue Plan
-- | ```
module Go.OTel.Metric
  ( Instrument
  , CounterKind
  , UpDownCounterKind
  , HistogramKind
  , GaugeKind
  , Counter
  , UpDownCounter
  , Histogram
  , Gauge
  , counter
  , upDownCounter
  , histogram
  , gauge
  , withUnit
  , withBuckets
  , class Additive
  , class Recorded
  , add
  , increment
  , record
  , addIn
  , recordIn
  ) where

import Prelude

import Data.Symbol (class IsSymbol, reflectSymbol)
import Effect (Effect)
import Effect.Class (liftEffect)
import Go.IO.Context (Context)
import Go.OTel (class Attributes, Attribute, attributes)
import Go.OTel.Metric.Name (class ValidInstrumentName)
import Go.OTel.Trace (class MonadTrace, traceContext)
import Type.Proxy (Proxy(..))

foreign import data InstrumentImpl :: Type

-- | An instrument of a kind, whose measurements carry the fields of the row.
newtype Instrument :: Type -> Row Type -> Type
newtype Instrument kind fields = Instrument InstrumentImpl

data CounterKind
data UpDownCounterKind
data HistogramKind
data GaugeKind

-- | Counts up: requests served, bytes sent.
type Counter = Instrument CounterKind

-- | Counts up and down: requests in flight, items in a queue.
type UpDownCounter = Instrument UpDownCounterKind

-- | A distribution of values: latencies, sizes.
type Histogram = Instrument HistogramKind

-- | The current value of something: a temperature, a pool's size.
type Gauge = Instrument GaugeKind

counter :: forall @name fields. IsSymbol name => ValidInstrumentName name => String -> Counter fields
counter = instrument @name 0

upDownCounter :: forall @name fields. IsSymbol name => ValidInstrumentName name => String -> UpDownCounter fields
upDownCounter = instrument @name 1

histogram :: forall @name fields. IsSymbol name => ValidInstrumentName name => String -> Histogram fields
histogram = instrument @name 2

gauge :: forall @name fields. IsSymbol name => ValidInstrumentName name => String -> Gauge fields
gauge = instrument @name 3

instrument :: forall @name kind fields. IsSymbol name => Int -> String -> Instrument kind fields
instrument kind description = Instrument (makeInstrumentImpl kind (reflectSymbol (Proxy :: Proxy name)) description)

-- | The unit of the measurements, in UCUM: `"ms"`, `"By"`, `"{request}"`.
withUnit :: forall kind fields. String -> Instrument kind fields -> Instrument kind fields
withUnit unit (Instrument made) = Instrument (withUnitImpl unit made)

-- | The upper bounds of a histogram's buckets, in place of the SDK's defaults.
withBuckets :: forall fields. Array Number -> Histogram fields -> Histogram fields
withBuckets buckets (Instrument made) = Instrument (withBucketsImpl buckets made)

-- | Instruments that `add` to.
class Additive :: Type -> Constraint
class Additive kind

instance Additive CounterKind
instance Additive UpDownCounterKind

-- | Instruments that `record` values.
class Recorded :: Type -> Constraint
class Recorded kind

instance Recorded HistogramKind
instance Recorded GaugeKind

-- | Adds to a counter or an up-down counter, in the current span's context for exemplars. A
-- | counter only counts up: the SDK drops what goes down.
add :: forall m kind fields. MonadTrace m => Additive kind => Attributes fields => Instrument kind fields -> Number -> Record fields -> m Unit
add made value fields = traceContext >>= \context -> addIn context made value fields # liftEffect

increment :: forall m kind fields. MonadTrace m => Additive kind => Attributes fields => Instrument kind fields -> Record fields -> m Unit
increment made = add made 1.0

-- | Records a value of a histogram, or a gauge's current value.
record :: forall m kind fields. MonadTrace m => Recorded kind => Attributes fields => Instrument kind fields -> Number -> Record fields -> m Unit
record made value fields = traceContext >>= \context -> recordIn context made value fields # liftEffect

addIn :: forall kind fields. Additive kind => Attributes fields => Context -> Instrument kind fields -> Number -> Record fields -> Effect Unit
addIn context (Instrument made) value fields = addImpl context made value (attributes fields)

recordIn :: forall kind fields. Recorded kind => Attributes fields => Context -> Instrument kind fields -> Number -> Record fields -> Effect Unit
recordIn context (Instrument made) value fields = recordImpl context made value (attributes fields)

foreign import makeInstrumentImpl :: Int -> String -> String -> InstrumentImpl
foreign import withUnitImpl :: String -> InstrumentImpl -> InstrumentImpl
foreign import withBucketsImpl :: Array Number -> InstrumentImpl -> InstrumentImpl
foreign import addImpl :: Context -> InstrumentImpl -> Number -> Array Attribute -> Effect Unit
foreign import recordImpl :: Context -> InstrumentImpl -> Number -> Array Attribute -> Effect Unit
