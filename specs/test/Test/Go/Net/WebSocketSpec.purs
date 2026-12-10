module Test.Go.Net.WebSocketSpec (spec) where

import Prelude

import Data.Array as Array
import Data.Either (Either(..), either, isLeft, isRight)
import Data.Maybe (Maybe(..))
import Data.Newtype (un)
import Data.String as String
import Data.Time.Duration (Milliseconds(..))
import Data.Traversable (traverse)
import Data.Tuple.Nested ((/\))
import Effect.Class (liftEffect)
import Effect.Exception (error)
import Go.Bytes as Bytes
import Go.Error (GoError)
import Go.IO (IO, forkIO, throwIO, toAff)
import Go.IO as IO
import Go.IO.Async (forConcurrently)
import Go.IO.Context (background, cancel, isCancelled, withTimeout)
import Go.IO.MVar (MVar, newEmptyMVar, putMVar, takeMVar)
import Go.Net.HTTP (Address(..), Path(..), Request, Response, Status(..), URL(..))
import Go.Net.HTTP as HTTP
import Go.Net.WebSocket (CloseReason(..), Connection, Ended(..), Message(..), StatusCode(..), Subprotocol(..))
import Go.Net.WebSocket as WebSocket
import Test.Spec (Spec, describe, it)
import Test.Spec.Assertions (fail, shouldEqual, shouldSatisfy)

spec :: Spec Unit
spec = describe "Go.Net.WebSocket" do
  it "echoes text and binary messages" do
    toAff $ withServer \url -> do
      connection <- connected (WebSocket.dial (url "/echo"))
      sent <- WebSocket.sendText connection "moin 👋"
      isRight sent `shouldEqual` true
      echoed <- WebSocket.receive connection
      show echoed `shouldEqual` show (Right (Text "moin 👋") :: Either Ended Message)
      _ <- WebSocket.sendBinary connection (Bytes.fromArray [ 0, 255, 128 ])
      binary <- WebSocket.receive connection
      show binary `shouldEqual` show (Right (Binary (Bytes.fromArray [ 0, 255, 128 ])) :: Either Ended Message)
      closed <- WebSocket.close WebSocket.normalClosure (CloseReason "done") connection
      isRight closed `shouldEqual` true

  it "serves many connections at once, each with its own messages" do
    toAff $ withServer \url -> do
      answers <- forConcurrently (Array.range 1 20) \client -> do
        connection <- connected (WebSocket.dial (url "/echo"))
        replies <- Array.range 1 10 # traverse \message -> do
          _ <- WebSocket.sendText connection (show client <> ":" <> show message)
          WebSocket.receive connection <#> either (const "") textOf
        _ <- WebSocket.close WebSocket.normalClosure (CloseReason "") connection
        pure replies
      answers `shouldEqual` map (\client -> map (\message -> show client <> ":" <> show message) (Array.range 1 10)) (Array.range 1 20)

  it "hands the close code and reason to the other side" do
    toAff $ withServer \url -> do
      connection <- connected (WebSocket.dial (url "/goodbye"))
      ended <- WebSocket.receive connection
      show ended `shouldEqual` show (Left (Closed (StatusCode 4001) (CloseReason "bye")) :: Either Ended Message)

  it "tells the server when the client closes" do
    toAff $ withServer \url -> do
      connection <- connected (WebSocket.dial (url "/report"))
      _ <- WebSocket.close (StatusCode 4002) (CloseReason "leaving") connection
      report <- connected (WebSocket.dial (url "/last-report"))
      WebSocket.receive report <#> either show textOf >>= shouldEqual "(Closed 4002 \"leaving\")"

  it "pings while another thread receives" do
    toAff $ withServer \url -> do
      connection <- connected (WebSocket.dial (url "/echo"))
      received <- newEmptyMVar
      _ <- forkIO (WebSocket.receive connection >>= putMVar received)
      ponged <- WebSocket.ping connection
      isRight ponged `shouldEqual` true
      _ <- WebSocket.close WebSocket.normalClosure (CloseReason "") connection
      ended <- takeMVar received
      isLeft ended `shouldEqual` true

  it "stops waiting once the context is done" do
    toAff $ withServer \url -> do
      connection <- connected (WebSocket.dial (url "/silent"))
      context /\ stop <- withTimeout (Milliseconds 50.0) background
      ended <- WebSocket.receiveWith context connection
      cancel stop
      show ended `shouldEqual` show (Left Cancelled :: Either Ended Message)
      isCancelled (WebSocket.connectionContext connection) >>= shouldEqual true

  it "closes with internalError when the handler throws" do
    toAff $ withServer \url -> do
      connection <- connected (WebSocket.dial (url "/throw"))
      ended <- WebSocket.receive connection
      show ended `shouldEqual` show (Left (Closed WebSocket.internalError (CloseReason "internal error")) :: Either Ended Message)

  it "closes with goingAway when the server shuts down" do
    toAff do
      reports <- newEmptyMVar
      server <- HTTP.start (Address "127.0.0.1:0") (routes reports) # liftEffect >>= orThrow
      connection <- connected (WebSocket.dial (URL ("ws://" <> un Address (HTTP.serverAddress server) <> "/silent")))
      received <- newEmptyMVar
      _ <- forkIO (WebSocket.receive connection >>= putMVar received)
      HTTP.shutdown server
      ended <- takeMVar received
      show ended `shouldEqual` show (Left (Closed WebSocket.goingAway (CloseReason "server shutting down")) :: Either Ended Message)

  it "agrees on a subprotocol both sides speak" do
    toAff $ withServer \url -> do
      connection <- connected
        (WebSocket.dialWith (WebSocket.defaultDialOptions { subprotocols = [ Subprotocol "v2", Subprotocol "chat" ] }) background (url "/chat"))
      WebSocket.subprotocol connection `shouldEqual` Just (Subprotocol "chat")

  it "answers a request that isn't a WebSocket with an error status" do
    toAff $ withServer \url -> do
      answer <- HTTP.get (URL (httpOf (url "/echo"))) >>= orThrow
      HTTP.status answer `shouldEqual` Status 426

  it "fails to dial where nothing listens" do
    toAff do
      dialed <- WebSocket.dial (URL "ws://127.0.0.1:1/")
      isLeft dialed `shouldEqual` true
  where
  textOf = case _ of
    Text text -> text
    Binary bytes -> show bytes

withServer :: ((String -> URL) -> IO Unit) -> IO Unit
withServer test = newEmptyMVar >>= \reports -> IO.bracket (started reports) HTTP.shutdown \server ->
  test \route -> URL ("ws://" <> un Address (HTTP.serverAddress server) <> route)
  where
  started reports = HTTP.start (Address "127.0.0.1:0") (routes reports) # liftEffect >>= orThrow

routes :: MVar String -> Request -> IO Response
routes reports request = pure case HTTP.path request of
    Path "/echo" -> WebSocket.accept WebSocket.defaultAcceptOptions echo
    Path "/goodbye" -> WebSocket.accept WebSocket.defaultAcceptOptions \connection ->
      void (WebSocket.close (StatusCode 4001) (CloseReason "bye") connection)
    Path "/report" -> WebSocket.accept WebSocket.defaultAcceptOptions \connection ->
      WebSocket.receive connection >>= \ended -> putMVar reports (either show show ended)
    Path "/last-report" -> WebSocket.accept WebSocket.defaultAcceptOptions \connection ->
      takeMVar reports >>= \report -> void (WebSocket.sendText connection report)
    Path "/silent" -> WebSocket.accept WebSocket.defaultAcceptOptions \connection ->
      void (WebSocket.receive connection)
    Path "/throw" -> WebSocket.accept WebSocket.defaultAcceptOptions \_ ->
      throwIO (error "boom")
    Path "/chat" -> WebSocket.accept (WebSocket.defaultAcceptOptions { subprotocols = [ Subprotocol "chat" ] }) \connection ->
      void (WebSocket.receive connection)
    _ -> HTTP.notFound
  where
  echo :: Connection -> IO Unit
  echo connection = WebSocket.receive connection >>= case _ of
    Right message -> WebSocket.send connection message *> echo connection
    Left _ -> pure unit

connected :: IO (Either GoError Connection) -> IO Connection
connected dialing = dialing >>= orThrow

httpOf :: URL -> String
httpOf (URL url) = "http" <> String.drop 2 url

orThrow :: forall error a. Show error => Either error a -> IO a
orThrow = either (throwIO <<< error <<< show) pure
