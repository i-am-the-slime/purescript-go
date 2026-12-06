module Test.Go.Net.EventStreamSpec where

import Prelude

import Data.Maybe (Maybe(..))
import Data.Newtype (un)
import Data.Time.Duration (Milliseconds(..))
import Data.Traversable (sequence)
import Effect.Class (liftEffect)
import Go.IO (IO, threadDelay, threadDelayWith, toAff)
import Go.IO.MVar (MVar, newEmptyMVar, putMVar, takeMVar, takeMVarWith)
import Go.Net.HTTP (Address(..), EventData(..), EventName(..), EventSink, HeaderName(..), HeaderValue(..), URL(..))
import Go.Net.HTTP as HTTP
import Test.Go.Net.EventStreamClient (Frame(..), hangUp, nextFrame)
import Test.Go.Net.EventStreamClient as EventStreamClient
import Test.Go.Net.HTTPSpec (orThrow, timed, withServer)
import Test.Spec (Spec, describe, it)
import Test.Spec.Assertions (shouldEqual, shouldSatisfy)

spec :: Spec Unit
spec = describe "Go.Net.HTTP event streams" do
  it "sends each event the moment the producer hands it over, in order, then ends" do
    toAff do
      gate <- newEmptyMVar
      withServer (\_ -> pure (allowingAnyOrigin (HTTP.eventStream (steppedBy gate)))) \url -> do
        client <- EventStreamClient.open (url "/events") >>= orThrow
        EventStreamClient.header (HeaderName "Content-Type") client `shouldEqual` Just (HeaderValue "text/event-stream")
        EventStreamClient.header (HeaderName "Cache-Control") client `shouldEqual` Just (HeaderValue "no-cache")
        EventStreamClient.header (HeaderName "Access-Control-Allow-Origin") client `shouldEqual` Just (HeaderValue "*")
        first <- nextFrame client
        putMVar gate unit
        second <- nextFrame client
        putMVar gate unit
        third <- nextFrame client
        ended <- nextFrame client
        [ first, second, third ] `shouldEqual`
          [ Just (Frame "event: tick\ndata: 1"), Just (Frame "event: tick\ndata: 2"), Just (Frame "data: two\ndata: lines") ]
        ended `shouldEqual` Nothing

  it "tells a producer waiting on the stream's context that the client hung up" do
    toAff do
      seen <- newEmptyMVar
      withServer (\_ -> pure (HTTP.eventStream (waitingForNews seen))) \url -> do
        client <- EventStreamClient.open (url "/events") >>= orThrow
        greeting <- nextFrame client
        hangUp client
        afterHangUp <- takeMVar seen
        greeting `shouldEqual` Just (Frame "data: hello")
        afterHangUp `shouldEqual` { waitedFully: false, sentAfterwards: false }

  it "answers false from send once the client hung up" do
    toAff do
      sent <- newEmptyMVar
      withServer (\_ -> pure (HTTP.eventStream (countingUntilGone sent 0))) \url -> do
        client <- EventStreamClient.open (url "/events") >>= orThrow
        frames <- sequence [ nextFrame client, nextFrame client, nextFrame client ]
        hangUp client
        count <- takeMVar sent
        frames `shouldEqual` [ Just (Frame "data: 0"), Just (Frame "data: 1"), Just (Frame "data: 2") ]
        count `shouldSatisfy` (_ >= 3)

  it "pings a quiet stream" do
    toAff do
      withServer (\_ -> pure (HTTP.eventStream quiet # HTTP.withPings (Milliseconds 20.0))) \url -> do
        client <- EventStreamClient.open (url "/events") >>= orThrow
        frame <- nextFrame client
        hangUp client
        frame `shouldEqual` Just (Frame ": ping")

  it "ends open streams when the server shuts down" do
    toAff do
      seen <- newEmptyMVar
      server <- HTTP.start (Address "127.0.0.1:0") (\_ -> pure (HTTP.eventStream (waitingForNews seen))) # liftEffect >>= orThrow
      client <- EventStreamClient.open (URL ("http://" <> un Address (HTTP.serverAddress server) <> "/events")) >>= orThrow
      greeting <- nextFrame client
      shutdownTook <- timed (HTTP.shutdown server)
      afterShutdown <- takeMVar seen
      ended <- nextFrame client
      greeting `shouldEqual` Just (Frame "data: hello")
      shutdownTook `shouldSatisfy` (_ < Milliseconds 1000.0)
      afterShutdown `shouldEqual` { waitedFully: false, sentAfterwards: false }
      ended `shouldEqual` Nothing

-- | Sends two ticks and a two-line message, each only once the test has opened the gate.
steppedBy :: MVar Unit -> EventSink -> IO Unit
steppedBy gate sink = do
  _ <- HTTP.sendEvent sink (EventName "tick") (EventData "1")
  _ <- takeMVarWith (HTTP.streamContext sink) gate
  _ <- HTTP.sendEvent sink (EventName "tick") (EventData "2")
  _ <- takeMVarWith (HTTP.streamContext sink) gate
  void (HTTP.sendData sink (EventData "two\nlines"))

-- | Says hello, waits for news that never come, and reports whether it waited all the way and
-- | whether it could still send afterwards.
waitingForNews :: MVar { waitedFully :: Boolean, sentAfterwards :: Boolean } -> EventSink -> IO Unit
waitingForNews seen sink = do
  _ <- HTTP.sendData sink (EventData "hello")
  waitedFully <- threadDelayWith (HTTP.streamContext sink) (Milliseconds 5000.0)
  sentAfterwards <- HTTP.sendData sink (EventData "anyone?")
  putMVar seen { waitedFully, sentAfterwards }

-- | Sends the numbers counting up until a send fails, and reports how many got through.
countingUntilGone :: MVar Int -> Int -> EventSink -> IO Unit
countingUntilGone sent count sink = do
  delivered <- HTTP.sendData sink (EventData (show count))
  if delivered then threadDelay (Milliseconds 5.0) *> countingUntilGone sent (count + 1) sink
  else putMVar sent count

quiet :: EventSink -> IO Unit
quiet sink = void (threadDelayWith (HTTP.streamContext sink) (Milliseconds 5000.0))

allowingAnyOrigin :: HTTP.Response -> HTTP.Response
allowingAnyOrigin = HTTP.withHeader (HeaderName "Access-Control-Allow-Origin") (HeaderValue "*")
