module Go.Net.HTTP
  ( Address(..)
  , Method(..)
  , Path(..)
  , URL(..)
  , Status(..)
  , HeaderName(..)
  , HeaderValue(..)
  , QueryName(..)
  , Request
  , Response
  , Handler
  , AffHandler
  , Server
  , Header
  , ClientRequest
  , ClientResponse
  , listenAndServe
  , start
  , GoHandler
  , goHandler
  , serverAddress
  , shutdown
  , method
  , path
  , query
  , header
  , body
  , bodyBytes
  , response
  , responseBytes
  , withHeader
  , ok
  , notFound
  , get
  , clientRequest
  , send
  , status
  , responseHeader
  , responseHeaders
  , responseURL
  , responseBody
  , responseBodyBytes
  , listenAndServeAff
  , shutdownAff
  , getAff
  , sendAff
  , fromAffHandler
  , EventSink
  , EventName(..)
  , EventData(..)
  , eventStream
  , withPings
  , sendEvent
  , sendData
  , ping
  , streamContext
  , TakeOver
  , takeOver
  , TLSConfig
  , answer
  , startTLSImpl
  , sendWithTLSImpl
  ) where

import Prelude

import Data.Either (Either(..), either)
import Data.Maybe (Maybe(..))
import Data.Newtype (class Newtype, un)
import Data.Time.Duration (Milliseconds(..))
import Effect (Effect)
import Effect.Aff (Aff, attempt)
import Go.Bytes (Bytes)
import Go.Error (GoError)
import Go.IO (throwIO, toAff, try)
import Go.IO.Context (Context)
import Go.IO.Internal (IO(..))
import Prim.TypeError (class Warn, Text)

-- | Where a server listens: `:8080`, or `localhost:0` for any free port.
newtype Address = Address String

derive instance Newtype Address _
derive newtype instance Eq Address
derive newtype instance Show Address

newtype Method = Method String

derive instance Newtype Method _
derive newtype instance Eq Method
derive newtype instance Show Method

newtype Path = Path String

derive instance Newtype Path _
derive newtype instance Eq Path
derive newtype instance Show Path

newtype URL = URL String

derive instance Newtype URL _
derive newtype instance Eq URL
derive newtype instance Show URL

newtype Status = Status Int

derive instance Newtype Status _
derive newtype instance Eq Status
derive newtype instance Ord Status
derive newtype instance Show Status

-- | A header name. Lookups ignore its case.
newtype HeaderName = HeaderName String

derive instance Newtype HeaderName _
derive newtype instance Eq HeaderName
derive newtype instance Show HeaderName

newtype HeaderValue = HeaderValue String

derive instance Newtype HeaderValue _
derive newtype instance Eq HeaderValue
derive newtype instance Show HeaderValue

newtype QueryName = QueryName String

derive instance Newtype QueryName _
derive newtype instance Show QueryName

-- | A request a server received.
foreign import data Request :: Type

-- | What a handler answers with.
foreign import data Response :: Type

-- | Answers a request, on the request's own thread, as net/http calls a handler on a goroutine of
-- | its own. Handlers of different requests run at the same time, and each one blocks only its
-- | own thread, say on `send` or `threadDelay`. Share state between them in an `MVar` or `IORef`.
type Handler = Request -> IO Response

-- | A handler that runs as a fiber, for servers that still live in `Aff`. See `fromAffHandler`.
type AffHandler = Request -> Aff Response

-- | A server listening in the background.
foreign import data Server :: Type

type Header = { name :: HeaderName, value :: HeaderValue }

-- | What `send` sends.
type ClientRequest =
  { method :: Method
  , url :: URL
  , headers :: Array Header
  , body :: String
  }

-- | What a server answered `send`.
foreign import data ClientResponse :: Type

-- | Serves requests until the server fails, and returns why. It blocks this thread meanwhile, as
-- | Go's `http.ListenAndServe` does.
listenAndServe :: Address -> Handler -> IO GoError
listenAndServe address handler = IO (listenAndServeImpl (un Address address) (answer handler))

foreign import listenAndServeImpl :: String -> (Request -> IO Response) -> Effect GoError

-- | Starts listening, and serves requests in the background until `shutdown`. Until then, the
-- | server keeps the program running.
start :: Address -> Handler -> Effect (Either GoError Server)
start address handler = startImpl Left Right (un Address address) (answer handler)

-- | Go's `http.Handler`.
foreign import data GoHandler :: Type

-- | The handler as Go's `http.Handler`, for what serves requests other than `start`, such as a
-- | desktop window's own scheme. It answers 500 when the handler throws, as `start` does.
goHandler :: Handler -> GoHandler
goHandler handler = goHandlerImpl (answer handler)

foreign import goHandlerImpl :: (Request -> IO Response) -> GoHandler

-- | The address the server listens on, with the port it was given for `:0`.
serverAddress :: Server -> Address
serverAddress server = Address (serverAddressImpl server)

-- | Stops listening and blocks this thread until the requests in flight are answered. Open event
-- | streams see their `streamContext` done, and end once their producers return.
shutdown :: Server -> IO Unit
shutdown server = IO (shutdownImpl server)

foreign import shutdownImpl :: Server -> Effect Unit

-- | The handler, answering 500 when it throws.
answer :: Handler -> Request -> IO Response
answer handler request = try (handler request) <#> either (const internalServerError) identity

internalServerError :: Response
internalServerError = response (Status 500) "500 internal server error\n"

method :: Request -> Method
method request = Method (methodImpl request)

path :: Request -> Path
path request = Path (pathImpl request)

-- | The first value of the query parameter.
query :: QueryName -> Request -> Maybe String
query name request = queryImpl Nothing Just (un QueryName name) request

-- | The first value of the header.
header :: HeaderName -> Request -> Maybe HeaderValue
header name request = headerImpl Nothing (Just <<< HeaderValue) (un HeaderName name) request

-- | Reads the whole request body, blocking this thread until the client has sent it.
body :: Request -> IO (Either GoError String)
body request = IO (bodyImpl Left Right request)

foreign import bodyImpl :: forall r. (GoError -> r) -> (String -> r) -> Request -> Effect r

-- | Reads the whole request body, blocking this thread until the client has sent it.
bodyBytes :: Request -> IO (Either GoError Bytes)
bodyBytes request = IO (bodyBytesImpl Left Right request)

foreign import bodyBytesImpl :: forall r. (GoError -> r) -> (Bytes -> r) -> Request -> Effect r

response :: Status -> String -> Response
response code text = responseImpl (un Status code) text

responseBytes :: Status -> Bytes -> Response
responseBytes code data_ = responseBytesImpl (un Status code) data_

withHeader :: HeaderName -> HeaderValue -> Response -> Response
withHeader name value answer = withHeaderImpl (un HeaderName name) (un HeaderValue value) answer

ok :: String -> Response
ok = response (Status 200)

notFound :: Response
notFound = response (Status 404) "404 page not found\n"

-- | A GET request without headers or body.
clientRequest :: Method -> URL -> ClientRequest
clientRequest requestMethod url = { method: requestMethod, url, headers: [], body: "" }

get :: URL -> IO (Either GoError ClientResponse)
get url = send (clientRequest (Method "GET") url)

-- | Sends the request and reads the whole response, blocking this thread until it's there, as
-- | Go's `http.Client.Do` does. Other threads, and the handlers of a server in the same program,
-- | keep running. An error status is a response, not an error.
send :: ClientRequest -> IO (Either GoError ClientResponse)
send request = IO (sendImpl Left Right request)

foreign import sendImpl
  :: forall r. (GoError -> r) -> (ClientResponse -> r) -> ClientRequest -> Effect r

status :: ClientResponse -> Status
status answer = Status (statusImpl answer)

responseHeader :: HeaderName -> ClientResponse -> Maybe HeaderValue
responseHeader name answer =
  responseHeaderImpl Nothing (Just <<< HeaderValue) (un HeaderName name) answer

-- | Every header of the response, in the order Go sorts them, one entry per value. Names are in
-- | Go's canonical form, such as `Content-Type`.
responseHeaders :: ClientResponse -> Array Header
responseHeaders = responseHeadersImpl

-- | Where the response came from, after following redirects.
responseURL :: ClientResponse -> URL
responseURL answer = URL (responseURLImpl answer)

-- | The body as UTF-8 text. Each byte that is not part of valid UTF-8 becomes U+FFFD.
responseBody :: ClientResponse -> String
responseBody = responseBodyImpl

responseBodyBytes :: ClientResponse -> Bytes
responseBodyBytes = responseBodyBytesImpl

foreign import startImpl
  :: forall r
   . (GoError -> r)
  -> (Server -> r)
  -> String
  -> (Request -> IO Response)
  -> Effect r
foreign import serverAddressImpl :: Server -> String
foreign import methodImpl :: Request -> String
foreign import pathImpl :: Request -> String
foreign import queryImpl :: forall r. r -> (String -> r) -> String -> Request -> r
foreign import headerImpl :: forall r. r -> (String -> r) -> String -> Request -> r
foreign import responseImpl :: Int -> String -> Response
foreign import responseBytesImpl :: Int -> Bytes -> Response
foreign import withHeaderImpl :: String -> String -> Response -> Response
foreign import statusImpl :: ClientResponse -> Int
foreign import responseHeaderImpl :: forall r. r -> (String -> r) -> String -> ClientResponse -> r
foreign import responseHeadersImpl :: ClientResponse -> Array Header
foreign import responseURLImpl :: ClientResponse -> String
foreign import responseBodyImpl :: ClientResponse -> String
foreign import responseBodyBytesImpl :: ClientResponse -> Bytes

-- | `listenAndServe` for `Aff`, with a handler that runs as a fiber, on a thread of its own so that
-- | other fibers keep going.
listenAndServeAff
  :: Warn (Text "Go.Net.HTTP.listenAndServeAff is deprecated: listenAndServe blocks in IO, with a handler in IO")
  => Address
  -> AffHandler
  -> Aff GoError
listenAndServeAff address handler = toAff (listenAndServe address (runningAsFiber handler))

-- | `shutdown` for `Aff`, on a thread of its own so that other fibers keep going.
shutdownAff
  :: Warn (Text "Go.Net.HTTP.shutdownAff is deprecated: shutdown blocks in IO; from Aff, toAff (shutdown server)")
  => Server
  -> Aff Unit
shutdownAff server = toAff (shutdown server)

-- | `get` for `Aff`, on a thread of its own so that other fibers keep going.
getAff
  :: Warn (Text "Go.Net.HTTP.getAff is deprecated: get blocks in IO; from Aff, toAff (get url)")
  => URL
  -> Aff (Either GoError ClientResponse)
getAff url = toAff (get url)

-- | `send` for `Aff`, on a thread of its own so that other fibers keep going.
sendAff
  :: Warn (Text "Go.Net.HTTP.sendAff is deprecated: send blocks in IO; from Aff, toAff (send request)")
  => ClientRequest
  -> Aff (Either GoError ClientResponse)
sendAff request = toAff (send request)

-- | A handler that runs as a fiber, for `start`. The fiber runs on the request's thread and takes
-- | the event loop like any other: while it waits, only this request does.
fromAffHandler
  :: Warn (Text "Go.Net.HTTP.fromAffHandler is deprecated: write the handler in IO")
  => AffHandler
  -> Handler
fromAffHandler = runningAsFiber

-- | The fiber of an `Aff` handler on the request's thread, rethrowing what it fails with so that
-- | `answer` answers 500.
runningAsFiber :: AffHandler -> Handler
runningAsFiber handler request = IO (runHereImpl (attempt (handler request))) >>= either throwIO pure

foreign import runHereImpl :: forall a. Aff a -> Effect a

-- | Where an event stream's producer sends events: the open response to one client, such as a
-- | browser's `EventSource`.
foreign import data EventSink :: Type

-- | What an `EventSource` listens for with `addEventListener`.
newtype EventName = EventName String

derive instance Newtype EventName _
derive newtype instance Eq EventName
derive newtype instance Show EventName

-- | What an event carries, as text. Each of its lines goes out as a `data:` line, and the browser
-- | joins them back with `\n`.
newtype EventData = EventData String

derive instance Newtype EventData _
derive newtype instance Eq EventData
derive newtype instance Show EventData

-- | A response that stays open and sends Server-Sent Events: `200`, `text/event-stream`, its
-- | headers sent right away. The producer runs on the request's thread once they are, and sends
-- | each event the moment it hands it over. The stream ends when the producer returns, and the
-- | producer learns that the client hung up, or that the server is shutting down, from a send that
-- | returns `false` or from `streamContext`.
eventStream :: (EventSink -> IO Unit) -> Response
eventStream producer = eventStreamImpl producer

foreign import eventStreamImpl :: (EventSink -> IO Unit) -> Response

-- | An event stream that also sends a `: ping` comment at the interval while it's open, so that
-- | proxies and browsers keep a quiet stream alive. Other responses stay as they are.
withPings :: Milliseconds -> Response -> Response
withPings (Milliseconds interval) answer = withPingsImpl interval answer

foreign import withPingsImpl :: Number -> Response -> Response

-- | Sends an event with a name, and flushes it. `false` once the client is gone, and then forever.
sendEvent :: EventSink -> EventName -> EventData -> IO Boolean
sendEvent sink name eventData = IO (sendEventImpl sink (un EventName name) (un EventData eventData))

foreign import sendEventImpl :: EventSink -> String -> String -> Effect Boolean

-- | Sends an event without a name, an EventSource's `message`, and flushes it. `false` once the
-- | client is gone.
sendData :: EventSink -> EventData -> IO Boolean
sendData sink eventData = IO (sendDataImpl sink (un EventData eventData))

foreign import sendDataImpl :: EventSink -> String -> Effect Boolean

-- | Sends a `: ping` comment, which an `EventSource` ignores. `false` once the client is gone.
ping :: EventSink -> IO Boolean
ping sink = IO (pingImpl sink)

foreign import pingImpl :: EventSink -> Effect Boolean

-- | Done once the client hangs up, the server shuts down or the producer returns. Wait on it with
-- | `threadDelayWith` or `Go.IO.Select`, to stop waiting for news nobody will read.
streamContext :: EventSink -> Context
streamContext sink = streamContextImpl sink

foreign import streamContextImpl :: EventSink -> Context

-- | A Go function that answers a request itself, with Go's `http.ResponseWriter` and
-- | `*http.Request`, and a `context.Context` that is done once the server shuts down. Packages
-- | that take a connection over, such as `Go.Net.WebSocket`, make these.
foreign import data TakeOver :: Type

-- | A response the function writes itself, on the request's thread. Headers added with
-- | `withHeader` are on the writer by then.
takeOver :: TakeOver -> Response
takeOver = takeOverImpl

foreign import takeOverImpl :: TakeOver -> Response

-- | The TLS of a server or a client; `Go.Net.HTTP.TLS` makes them.
foreign import data TLSConfig :: Type

instance Show TLSConfig where
  show _ = "<TLSConfig>"

-- | For `Go.Net.HTTP.TLS.startTLS`.
foreign import startTLSImpl
  :: forall r
   . (GoError -> r)
  -> (Server -> r)
  -> TLSConfig
  -> String
  -> (Request -> IO Response)
  -> Effect r

-- | For `Go.Net.HTTP.TLS.sendWithTLS`.
foreign import sendWithTLSImpl
  :: forall r. (GoError -> r) -> (ClientResponse -> r) -> TLSConfig -> ClientRequest -> Effect r
