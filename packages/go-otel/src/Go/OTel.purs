-- | OpenTelemetry on Go's SDK: set it up once at the start, shut it down at the end.
-- |
-- | ```purescript
-- | spans <- OTLPHttp.spans OTLPHttp.defaultOptions >>= either throwIO pure
-- | telemetry <- setup { service: "users", sampler: ParentBased AlwaysOn, spans: [ spans ], metrics: [] } { "deployment.environment": Environment "prod" }
-- |   >>= either throwIO pure
-- | ```
-- |
-- | `setup` installs the providers as OpenTelemetry's globals, with the W3C trace context and
-- | baggage propagators, so `Go.OTel.Trace` and `Go.OTel.Metric` need no handle to them.
module Go.OTel
  ( Telemetry
  , SpanExporter
  , RawSpanExporter
  , MetricReader
  , Sampler(..)
  , Options
  , Attribute
  , class Attributes
  , attributes
  , class AttributeFields
  , attributeFields
  , class ToAttributeValue
  , attribute
  , batched
  , synced
  , setup
  , shutdown
  , forceFlush
  ) where

import Prelude

import Data.Either (Either(..))
import Data.Maybe (Maybe(..))
import Data.Newtype (un)
import Data.Symbol (class IsSymbol, reflectSymbol)
import Effect (Effect)
import Go.Error (GoError)
import Go.IO (IO)
import Go.IO.Context (Context)
import Go.Net.HTTP (Method(..), Path(..), Status(..), URL(..))
import Go.IO.Internal as Internal
import Prim.Row as Row
import Prim.RowList (class RowToList, RowList)
import Prim.RowList as RowList
import Record as Record
import Type.Proxy (Proxy(..))

-- | The providers `setup` installed.
foreign import data Telemetry :: Type

-- | Where finished spans go, batched or one at a time.
foreign import data SpanExporter :: Type

-- | An exporter of `Go.OTel.Exporter.*`, before `batched` or `synced`.
foreign import data RawSpanExporter :: Type

-- | Where metrics go: a periodic reader around an exporter, a manual reader, or Prometheus's.
foreign import data MetricReader :: Type

-- | One key and its value.
foreign import data Attribute :: Type

-- | Which traces to keep. `ParentBased` follows the caller's choice when a request carries one.
data Sampler
  = AlwaysOn
  | AlwaysOff
  | Ratio Number
  | ParentBased Sampler

type Options =
  { service :: String
  , sampler :: Sampler
  , spans :: Array SpanExporter
  , metrics :: Array MetricReader
  }

-- | Hands the exporter its spans in batches, in the background: what production wants.
batched :: RawSpanExporter -> SpanExporter
batched = batchedSpansImpl

-- | Hands the exporter each span as it ends: for the console and tests.
synced :: RawSpanExporter -> SpanExporter
synced = syncedSpansImpl

foreign import batchedSpansImpl :: RawSpanExporter -> SpanExporter
foreign import syncedSpansImpl :: RawSpanExporter -> SpanExporter

-- | Installs tracing and metrics for the service, with the record's fields as resource attributes
-- | next to `service.name` and what the SDK detects itself.
setup :: forall resource. Attributes resource => Options -> Record resource -> IO (Either GoError Telemetry)
setup options resource = Internal.IO (setupImpl Left Right options.service (sampler options.sampler) options.spans options.metrics (attributes resource))

foreign import setupImpl
  :: forall r
   . (GoError -> r)
  -> (Telemetry -> r)
  -> String
  -> SamplerImpl
  -> Array SpanExporter
  -> Array MetricReader
  -> Array Attribute
  -> Effect r

-- | Exports what the exporters still hold and stops them, giving up once the context is done.
shutdown :: Context -> Telemetry -> IO (Either GoError Unit)
shutdown context telemetry = Internal.IO (shutdownImpl Left (Right unit) context telemetry)

foreign import shutdownImpl :: forall r. (GoError -> r) -> r -> Context -> Telemetry -> Effect r

-- | Exports what the exporters hold now, and keeps them running.
forceFlush :: Context -> Telemetry -> IO (Either GoError Unit)
forceFlush context telemetry = Internal.IO (forceFlushImpl Left (Right unit) context telemetry)

foreign import forceFlushImpl :: forall r. (GoError -> r) -> r -> Context -> Telemetry -> Effect r

foreign import data SamplerImpl :: Type

foreign import alwaysOnImpl :: SamplerImpl
foreign import alwaysOffImpl :: SamplerImpl
foreign import ratioImpl :: Number -> SamplerImpl
foreign import parentBasedImpl :: SamplerImpl -> SamplerImpl

sampler :: Sampler -> SamplerImpl
sampler = case _ of
  AlwaysOn -> alwaysOnImpl
  AlwaysOff -> alwaysOffImpl
  Ratio fraction -> ratioImpl fraction
  ParentBased root -> parentBasedImpl (sampler root)


-- | A value an attribute can hold. Give your domain types an instance, as most are newtypes of a
-- | string or a number:
-- |
-- | ```purescript
-- | newtype CustomerId = CustomerId String
-- | derive newtype instance ToAttributeValue CustomerId
-- | ```
-- |
-- | The primitives underneath are strings, numbers, booleans and arrays of them. `Nothing` leaves
-- | its field out. `Go.Net.HTTP`'s `Method`, `Status`, `Path` and `URL` have instances.

class ToAttributeValue a where
  attribute :: String -> a -> Array Attribute

instance ToAttributeValue String where
  attribute key value = [ stringAttributeImpl key value ]

instance ToAttributeValue Int where
  attribute key value = [ intAttributeImpl key value ]

instance ToAttributeValue Number where
  attribute key value = [ numberAttributeImpl key value ]

instance ToAttributeValue Boolean where
  attribute key value = [ booleanAttributeImpl key value ]

instance ToAttributeValue (Array String) where
  attribute key values = [ stringsAttributeImpl key values ]

instance ToAttributeValue (Array Int) where
  attribute key values = [ intsAttributeImpl key values ]

instance ToAttributeValue (Array Number) where
  attribute key values = [ numbersAttributeImpl key values ]

instance ToAttributeValue (Array Boolean) where
  attribute key values = [ booleansAttributeImpl key values ]

instance ToAttributeValue a => ToAttributeValue (Maybe a) where
  attribute key = case _ of
    Just value -> attribute key value
    Nothing -> []

foreign import stringAttributeImpl :: String -> String -> Attribute
foreign import intAttributeImpl :: String -> Int -> Attribute
foreign import numberAttributeImpl :: String -> Number -> Attribute
foreign import booleanAttributeImpl :: String -> Boolean -> Attribute
foreign import stringsAttributeImpl :: String -> Array String -> Attribute
foreign import intsAttributeImpl :: String -> Array Int -> Attribute
foreign import numbersAttributeImpl :: String -> Array Number -> Attribute
foreign import booleansAttributeImpl :: String -> Array Boolean -> Attribute

-- | A record whose fields are all `ToAttributeValue`s, as attributes named by their labels.
class Attributes (fields :: Row Type) where
  attributes :: Record fields -> Array Attribute

instance (RowToList fields list, AttributeFields list fields) => Attributes fields where
  attributes = attributeFields (Proxy :: Proxy list)

class AttributeFields (list :: RowList Type) (fields :: Row Type) where
  attributeFields :: Proxy list -> Record fields -> Array Attribute

instance AttributeFields RowList.Nil fields where
  attributeFields _ _ = []

instance
  ( IsSymbol label
  , ToAttributeValue value
  , Row.Cons label value others fields
  , AttributeFields rest fields
  ) =>
  AttributeFields (RowList.Cons label value rest) fields where
  attributeFields _ fields = attribute (reflectSymbol label) (Record.get label fields) <> attributeFields (Proxy :: Proxy rest) fields
    where
    label = Proxy :: Proxy label

instance ToAttributeValue Method where
  attribute key = attribute key <<< un Method

instance ToAttributeValue Status where
  attribute key = attribute key <<< un Status

instance ToAttributeValue Path where
  attribute key = attribute key <<< un Path

instance ToAttributeValue URL where
  attribute key = attribute key <<< un URL
