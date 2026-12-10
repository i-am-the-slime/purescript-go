module Main where

import Prelude

import Data.Array as Array
import Data.Either (Either(..))
import Data.Foldable (for_)
import Data.Maybe (Maybe(..), fromMaybe)
import Data.Newtype (un)
import Data.String as String
import Data.Tuple.Nested ((/\))
import Effect (Effect)
import Effect.Class (liftEffect)
import Go.IO (IO, bracket_, forkIO, launchIO_)
import Go.IO.Async (forConcurrently_)
import Go.IO.Console (log)
import Go.IO.IORef (IORef, atomicModifyIORef', newIORef)
import Go.IO.MVar (MVar, modifyMVar_, newMVar, readMVar)
import Go.Net.HTTP (Address(..), HeaderName(..), HeaderValue(..), Path(..), QueryName(..), Request, Response, URL(..))
import Go.Net.HTTP as HTTP
import Go.Net.WebSocket (Connection, Ended(..), Message(..))
import Go.Net.WebSocket as WebSocket
import Go.OS (Arg(..))
import Go.OS as OS
import Go.OS.Stdio as Stdio

-- | Everyone in the room, each with the connection to send to.
type Room = MVar (Array Member)

type Member = { id :: Int, name :: String, connection :: Connection }

main :: Effect Unit
main = launchIO_ do
  arguments <- OS.args # liftEffect
  case arguments of
    [ Arg "client", Arg url, Arg name ] -> chatFromTheTerminal (URL (url <> "?name=" <> name))
    _ -> serve (Address ":8080")

-- | Relays every message to everyone else in the room, each connection on a thread of its own.
serve :: Address -> IO Unit
serve address = do
  room <- newMVar []
  ids <- newIORef 0
  log ("relaying on " <> un Address address <> ", open http://localhost" <> un Address address)
  stopped <- HTTP.listenAndServe address (routes room ids)
  log (show stopped)

routes :: Room -> IORef Int -> Request -> IO Response
routes room ids request = case HTTP.path request of
  Path "/" -> pure (HTTP.withHeader (HeaderName "Content-Type") (HeaderValue "text/html; charset=utf-8") (HTTP.ok page))
  Path "/chat" -> do
    id <- atomicModifyIORef' ids \last -> (last + 1) /\ (last + 1)
    pure (WebSocket.accept WebSocket.defaultAcceptOptions (chat room id nameAsked))
  _ -> pure HTTP.notFound
  where
  nameAsked = fromMaybe "someone" (HTTP.query (QueryName "name") request)

chat :: Room -> Int -> String -> Connection -> IO Unit
chat room id name connection = bracket_ joined left relayEverything
  where
  member = { id, name, connection }
  joined = modifyMVar_ room (pure <<< flip Array.snoc member) *> tellEveryone (name <> " joined")
  left = modifyMVar_ room (pure <<< Array.filter (_.id >>> notEq id)) *> tellEveryone (name <> " left")
  relayEverything = WebSocket.receive connection >>= case _ of
    Right (Text text) -> tellEveryone (name <> ": " <> text) *> relayEverything
    Right (Binary _) -> relayEverything
    Left _ -> pure unit
  tellEveryone text = do
    everyone <- readMVar room
    forConcurrently_ (Array.filter (_.id >>> notEq id) everyone) \other ->
      void (WebSocket.sendText other.connection text)
    log text

-- | Sends each line typed to the relay and prints what the others say, until either side stops.
chatFromTheTerminal :: URL -> IO Unit
chatFromTheTerminal url = WebSocket.dial url >>= case _ of
  Left failure -> log ("could not connect: " <> show failure)
  Right connection -> do
    _ <- forkIO (printEverything connection)
    sendTyped connection
    void (WebSocket.close WebSocket.normalClosure (WebSocket.CloseReason "bye") connection)
  where
  printEverything connection = WebSocket.receive connection >>= case _ of
    Right (Text text) -> log text *> printEverything connection
    Right (Binary _) -> printEverything connection
    Left (Closed code _) | code == WebSocket.normalClosure -> pure unit
    Left ended -> log ("the relay is gone: " <> show ended)
  sendTyped connection = Stdio.readChunk >>= case _ of
    Right (Just typed) -> do
      for_ (lines typed) (WebSocket.sendText connection)
      sendTyped connection
    _ -> pure unit
  lines = Array.filter (not String.null) <<< String.split (String.Pattern "\n")

page :: String
page =
  """<!doctype html>
<meta charset="utf-8">
<title>chat relay</title>
<pre id="log"></pre>
<form><input id="line" autofocus placeholder="say something"></form>
<script>
  const name = prompt("your name") || "someone"
  const socket = new WebSocket(`ws://${location.host}/chat?name=${encodeURIComponent(name)}`)
  const log = text => document.getElementById("log").textContent += text + "\n"
  socket.onmessage = event => log(event.data)
  document.querySelector("form").onsubmit = event => {
    event.preventDefault()
    const line = document.getElementById("line")
    socket.send(line.value)
    log(name + ": " + line.value)
    line.value = ""
  }
</script>
"""
