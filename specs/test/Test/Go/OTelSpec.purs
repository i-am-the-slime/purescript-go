module Test.Go.OTelSpec where

import Prelude

import Control.Monad.Reader (ReaderT, runReaderT)
import Control.Monad.Error.Class (throwError)
import Control.Monad.Trans.Class (lift)
import Data.Array as Array
import Data.Either (Either(..), either)
import Data.Maybe (Maybe(..))
import Data.Newtype (un)
import Data.Tuple.Nested ((/\))
import Effect.Class (liftEffect)
import Effect.Exception (error, message, throw)
import Effect.Ref as Ref
import Effect.Unsafe (unsafePerformEffect)
import Go.IO (IO, throwIO, toAff, try)
import Go.IO.Internal (IO(..))
import Go.IO as IO
import Go.IO.Context (Context, background)
import Go.Net.HTTP (Address(..), Handler, Method(..), Path(..), Status(..), URL(..))
import Go.Net.HTTP as HTTP
import Data.String (Pattern(..))
import Data.String as String
import Go.IO.MVar (newEmptyMVar, putMVar, takeMVar)
import Go.OTel (class ToAttributeValue, Sampler(..), batched, setup, shutdown, synced)
import Go.OTel.Exporter.OTLPHttp as OTLPHttp
import Go.Prometheus (Prometheus)
import Go.Prometheus as Prometheus
import Go.OTel.Exporter.Memory (FinishedSpan, FinishedStatus(..), MemoryMetrics, MemorySpans)
import Go.OTel.Exporter.Memory as Memory
import Go.OTel.Metric (Counter, Gauge, Histogram, UpDownCounter, add, counter, gauge, histogram, increment, record, upDownCounter)
import Go.OTel.Propagation (injectHeaders, requestContext)
import Go.OTel.Trace (SpanName(..), spanOf, addEvent, currentSpan, setStatus, spanId, spanName, traceId, withSpan, withSpanIn, (@~))
import Go.OTel.Trace as Trace
import Test.Spec (Spec, describe, it)
import Test.Spec.Assertions (shouldEqual, shouldSatisfy)
import Yoga.Om as Om

type Traced = ReaderT Context IO

-- | One setup for every spec, as a program has: OpenTelemetry's globals are installed once.
installed :: { spans :: MemorySpans, metrics :: MemoryMetrics, prometheus :: Prometheus }
installed = unsafePerformEffect do
  spans <- un IO Memory.spans
  metrics <- un IO Memory.metrics
  prometheus <- un IO (Prometheus.new { runtime: true }) >>= either (throw <<< show) pure
  let readers = [ Memory.metricReader metrics, Prometheus.metricReader prometheus ]
  un IO (setup { service: "specs", sampler: AlwaysOn, spans: [ synced (Memory.spanExporter spans) ], metrics: readers } { suite: "go-otel" })
    >>= either (throw <<< show) (const (pure { spans, metrics, prometheus }))

traced :: forall a. Traced a -> IO a
traced action = runReaderT action background

finished :: IO (Array FinishedSpan)
finished = Memory.finished installed.spans

named :: String -> Array FinishedSpan -> Maybe FinishedSpan
named name = Array.find (\span -> Memory.name span == SpanName name)

found :: String -> Array FinishedSpan -> IO FinishedSpan
found name spans = case named name spans of
  Just span -> pure span
  Nothing -> throwIO (error ("no span " <> name))

requests :: Counter (route :: Path, status :: Status)
requests = counter @"specs.requests" "Requests served"

inFlight :: UpDownCounter (queue :: QueueName)
inFlight = upDownCounter @"specs.in_flight" "Requests in flight"

latency :: Histogram (route :: Path)
latency = histogram @"specs.latency" "How long requests take"

temperature :: Gauge ()
temperature = gauge @"specs.temperature" "The current temperature"

-- | A queue's name, an attribute by its newtype-derived instance.
newtype QueueName = QueueName String

derive newtype instance ToAttributeValue QueueName

metric :: String -> IO (Maybe Number)
metric name = Memory.value name installed.metrics >>= either (throwIO <<< error <<< show) pure

spec :: Spec Unit
spec = describe "Go.OTel" do
  it "records a span with its attributes, events and children" do
    toAff do
      traced do
        withSpan "outer" { queue: QueueName "mail", method: Method "GET", user: "ada", plan: Just "pro", tags: [ "a", "b" ], age: 36, ratio: 0.5, admin: true, missing: (Nothing :: Maybe Int) } do
          addEvent "validated" { fields: 3 }
          withSpan "inner" {} (pure unit)
      spans <- finished
      outer <- found "outer" spans
      inner <- found "inner" spans
      Memory.attribute "user" outer `shouldEqual` Just "ada"
      Memory.attribute "queue" outer `shouldEqual` Just "mail"
      Memory.attribute "method" outer `shouldEqual` Just "GET"
      Memory.attribute "plan" outer `shouldEqual` Just "pro"
      Memory.attribute "tags" outer `shouldEqual` Just "[\"a\",\"b\"]"
      Memory.attribute "age" outer `shouldEqual` Just "36"
      Memory.attribute "admin" outer `shouldEqual` Just "true"
      Memory.attribute "missing" outer `shouldEqual` Nothing
      Memory.eventNames outer `shouldEqual` [ "validated" ]
      Memory.traceId inner `shouldEqual` Memory.traceId outer
      Memory.parentSpanId inner `shouldEqual` Just (Memory.spanId outer)
      Memory.parentSpanId outer `shouldEqual` Nothing
      Memory.status outer `shouldEqual` Unset

  it "marks a span failed, records the exception, and rethrows" do
    toAff do
      result <- try (traced (withSpan "failing" {} (throwError (error "boom") :: Traced Unit)))
      either message (const "no failure") result `shouldEqual` "boom"
      failing <- finished >>= found "failing"
      Memory.status failing `shouldEqual` Error "boom"
      Memory.eventNames failing `shouldEqual` [ "exception" ]

  it "names spans with @~, with and without attributes" do
    toAff do
      traced do
        pure unit @~ "plain"
        pure unit @~ "with attributes" /\ { table: "users" }
      spans <- finished
      map Memory.name (named "plain" spans) `shouldEqual` Just (SpanName "plain")
      (named "with attributes" spans >>= Memory.attribute "table") `shouldEqual` Just "users"

  it "reads the current span's ids and name" do
    toAff do
      inside <- traced (withSpan "current" {} (currentSpan <#> \span -> { trace: traceId span, id: spanId span, name: spanName span }))
      current <- finished >>= found "current"
      inside.trace `shouldEqual` Just (Memory.traceId current)
      inside.id `shouldEqual` Just (Memory.spanId current)
      inside.name `shouldEqual` Just (SpanName "current")
      outside <- traced (currentSpan <#> traceId)
      outside `shouldEqual` Nothing

  it "sets a span's status" do
    toAff do
      traced (withSpan "settled" {} (setStatus Trace.Ok))
      settled <- finished >>= found "settled"
      Memory.status settled `shouldEqual` Memory.Ok

  it "continues the caller's trace across HTTP" do
    toAff do
      withServer continuing \url -> do
        traced $ withSpan "client call" {} do
          outgoing <- injectHeaders (HTTP.clientRequest (Method "GET") (url "/work"))
          answer <- HTTP.send outgoing >>= either (throwIO <<< error <<< show) pure # lift
          HTTP.status answer `shouldEqual` HTTP.Status 200
      spans <- finished
      client <- found "client call" spans
      server <- found "server work" spans
      Memory.traceId server `shouldEqual` Memory.traceId client
      Memory.parentSpanId server `shouldEqual` Just (Memory.spanId client)
      Memory.hasRemoteParent server `shouldEqual` true

  it "starts spans in Om from the context in its goContext" do
    goContext <- Ref.new background # liftEffect
    Om.runOm { goContext } { exception: \failure -> liftEffect (throw (message failure)) } do
      withSpan "in om" { layer: "om" } (withSpan "in om child" {} (pure unit))
    toAff do
      spans <- finished
      inOm <- found "in om" spans
      child <- found "in om child" spans
      Memory.attribute "layer" inOm `shouldEqual` Just "om"
      Memory.parentSpanId child `shouldEqual` Just (Memory.spanId inOm)
    restored <- Ref.read goContext # liftEffect
    (traceId (spanOf restored)) `shouldEqual` Nothing

  it "records an Om error by its label and rethrows it unchanged" do
    goContext <- Ref.new background # liftEffect
    outcome <- Om.runOm { goContext } { exception: \failure -> pure ("exception " <> message failure), notFound: \id -> pure ("notFound " <> show id) } do
      withSpan "om failing" {} (Om.throw { notFound: 7 }) $> "no failure"
    outcome `shouldEqual` "notFound 7"
    toAff do
      failing <- finished >>= found "om failing"
      Memory.status failing `shouldEqual` Error "notFound"
      Memory.attribute "error.type" failing `shouldEqual` Just "notFound"
      Memory.eventNames failing `shouldEqual` [ "exception" ]

  it "passes the context by hand with withSpanIn" do
    toAff do
      withSpanIn background "by hand" {} \context ->
        withSpanIn context "by hand child" {} \_ -> pure unit
      spans <- finished
      parent <- found "by hand" spans
      child <- found "by hand child" spans
      Memory.parentSpanId child `shouldEqual` Just (Memory.spanId parent)

  it "counts, records and gauges" do
    toAff do
      traced do
        add requests 2.0 { route: Path "/users", status: Status 200 }
        increment requests { route: Path "/users", status: Status 404 }
        add inFlight 3.0 { queue: QueueName "mail" }
        add inFlight (-1.0) { queue: QueueName "mail" }
        record latency 12.5 { route: Path "/users" }
        record latency 30.0 { route: Path "/users" }
        record temperature 21.5 {}
      metric "specs.requests" >>= shouldEqual (Just 3.0)
      metric "specs.in_flight" >>= shouldEqual (Just 2.0)
      metric "specs.latency" >>= shouldEqual (Just 2.0)
      metric "specs.temperature" >>= shouldEqual (Just 21.5)

  it "serves the metrics for Prometheus to scrape" do
    toAff do
      traced (increment requests { route: Path "/scraped", status: Status 200 })
      withServer (\_ -> pure (Prometheus.metricsResponse installed.prometheus)) \url -> do
        scraped <- HTTP.get (url "/metrics") >>= either (throwIO <<< error <<< show) pure
        HTTP.status scraped `shouldEqual` HTTP.Status 200
        let body = HTTP.responseBody scraped
        body `shouldSatisfy` String.contains (Pattern "specs_requests_total{")
        body `shouldSatisfy` String.contains (Pattern "route=\"/scraped\"")
        body `shouldSatisfy` String.contains (Pattern "go_goroutines")

  it "exports spans over OTLP/HTTP" do
    toAff do
      received <- newEmptyMVar
      let collector request = putMVar received { method: HTTP.method request, path: HTTP.path request, contentType: HTTP.header (HTTP.HeaderName "Content-Type") request } $> HTTP.ok ""
      withServer collector \url -> do
        let endpoint = String.drop (String.length "http://") (un URL (url ""))
        exporter <- OTLPHttp.spans OTLPHttp.defaultOptions { endpoint = Just endpoint, insecure = true } >>= either (throwIO <<< error <<< show) pure
        telemetry <- setup { service: "exporting", sampler: AlwaysOn, spans: [ batched exporter ], metrics: [] } {} >>= either (throwIO <<< error <<< show) pure
        traced (withSpan "exported" {} (pure unit))
        shutdown background telemetry >>= either (throwIO <<< error <<< show) pure
        request <- takeMVar received
        request.method `shouldEqual` Method "POST"
        request.path `shouldEqual` HTTP.Path "/v1/traces"
        request.contentType `shouldEqual` Just (HTTP.HeaderValue "application/x-protobuf")

continuing :: Handler
continuing request = withSpanIn (requestContext request) "server work" {} \_ -> pure (HTTP.ok "done")

withServer :: Handler -> ((String -> URL) -> IO Unit) -> IO Unit
withServer handler test = IO.bracket started HTTP.shutdown \server ->
  test \route -> URL ("http://" <> un Address (HTTP.serverAddress server) <> route)
  where
  started = HTTP.start (Address "127.0.0.1:0") handler # liftEffect >>= either (throwIO <<< error <<< show) pure
