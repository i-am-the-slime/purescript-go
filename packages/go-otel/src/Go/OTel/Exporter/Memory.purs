-- | Spans and metrics kept in memory, for tests that check what code records.
-- |
-- | ```purescript
-- | spans <- Memory.spans
-- | metrics <- Memory.metrics
-- | _ <- setup { service: "test", sampler: AlwaysOn, spans: [ synced (Memory.spanExporter spans) ], metrics: [ Memory.metricReader metrics ] } {}
-- | runReaderT (withSpan "work" {} (pure unit)) background
-- | Memory.finished spans <#> map Memory.name -- [ "work" ]
-- | ```
module Go.OTel.Exporter.Memory
  ( MemorySpans
  , FinishedSpan
  , MemoryMetrics
  , FinishedStatus(..)
  , spans
  , spanExporter
  , finished
  , reset
  , name
  , traceId
  , spanId
  , parentSpanId
  , hasRemoteParent
  , status
  , attribute
  , eventNames
  , metrics
  , metricReader
  , value
  ) where

import Prelude

import Data.Either (Either(..))
import Data.Maybe (Maybe(..))
import Effect (Effect)
import Go.Error (GoError)
import Go.IO (IO)
import Go.IO.Internal as Internal
import Go.OTel (MetricReader, RawSpanExporter)
import Go.OTel.Trace (SpanName(..))

foreign import data MemorySpans :: Type
foreign import data FinishedSpan :: Type
foreign import data MemoryMetrics :: Type

data FinishedStatus
  = Unset
  | Ok
  | Error String

derive instance Eq FinishedStatus

instance Show FinishedStatus where
  show = case _ of
    Unset -> "Unset"
    Ok -> "Ok"
    Error description -> "(Error " <> show description <> ")"

spans :: IO MemorySpans
spans = Internal.IO newMemorySpansImpl

-- | Hand it to `synced`, so each span is there as soon as it ends.
spanExporter :: MemorySpans -> RawSpanExporter
spanExporter = spanExporterImpl

-- | The spans that ended so far, in the order they ended.
finished :: MemorySpans -> IO (Array FinishedSpan)
finished memory = Internal.IO (finishedSpansImpl memory)

reset :: MemorySpans -> IO Unit
reset memory = Internal.IO (resetImpl memory)

name :: FinishedSpan -> SpanName
name span = SpanName (nameImpl span)

traceId :: FinishedSpan -> String
traceId = traceIdImpl

spanId :: FinishedSpan -> String
spanId = spanIdImpl

parentSpanId :: FinishedSpan -> Maybe String
parentSpanId = parentSpanIdImpl Nothing Just

-- | Whether its parent came from another service, through a `traceparent` header.
hasRemoteParent :: FinishedSpan -> Boolean
hasRemoteParent = isRemoteParentImpl

status :: FinishedSpan -> FinishedStatus
status = statusImpl \code description -> case code of
  "Ok" -> Ok
  "Error" -> Error description
  _ -> Unset

-- | The attribute's value as text.
attribute :: String -> FinishedSpan -> Maybe String
attribute = attributeImpl Nothing Just

eventNames :: FinishedSpan -> Array String
eventNames = eventNamesImpl

metrics :: IO MemoryMetrics
metrics = Internal.IO newMemoryMetricsImpl

metricReader :: MemoryMetrics -> MetricReader
metricReader = metricReaderImpl

-- | Collects now: a counter's total, a gauge's last value or how many values a histogram got,
-- | over all its attributes.
value :: String -> MemoryMetrics -> IO (Either GoError (Maybe Number))
value metric memory = Internal.IO (valueImpl Left (Right Nothing) (Right <<< Just) metric memory)

foreign import newMemorySpansImpl :: Effect MemorySpans
foreign import spanExporterImpl :: MemorySpans -> RawSpanExporter
foreign import finishedSpansImpl :: MemorySpans -> Effect (Array FinishedSpan)
foreign import resetImpl :: MemorySpans -> Effect Unit
foreign import nameImpl :: FinishedSpan -> String
foreign import traceIdImpl :: FinishedSpan -> String
foreign import spanIdImpl :: FinishedSpan -> String
foreign import parentSpanIdImpl :: forall r. r -> (String -> r) -> FinishedSpan -> r
foreign import isRemoteParentImpl :: FinishedSpan -> Boolean
foreign import statusImpl :: forall r. (String -> String -> r) -> FinishedSpan -> r
foreign import attributeImpl :: forall r. r -> (String -> r) -> String -> FinishedSpan -> r
foreign import eventNamesImpl :: FinishedSpan -> Array String
foreign import newMemoryMetricsImpl :: Effect MemoryMetrics
foreign import metricReaderImpl :: MemoryMetrics -> MetricReader
foreign import valueImpl :: forall r. (GoError -> r) -> r -> (Number -> r) -> String -> MemoryMetrics -> Effect r
