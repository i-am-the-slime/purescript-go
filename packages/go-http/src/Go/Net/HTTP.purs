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
  ) where

import Prelude

import Data.Either (Either(..), either)
import Data.Maybe (Maybe(..))
import Data.Newtype (class Newtype, un)
import Effect (Effect)
import Effect.Aff (Aff, attempt)
import Go.Bytes (Bytes)
import Go.Error (GoError)
import Go.IO (throwIO, toAff, try)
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

-- | The address the server listens on, with the port it was given for `:0`.
serverAddress :: Server -> Address
serverAddress server = Address (serverAddressImpl server)

-- | Stops listening and blocks this thread until the requests in flight are answered.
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
