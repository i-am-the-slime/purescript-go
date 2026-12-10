-- | WebSockets, on [coder/websocket](https://github.com/coder/websocket).
-- |
-- | A server answers a `Go.Net.HTTP` request with `accept`, and gets the `Connection` on the
-- | request's own thread. A client gets one from `dial`. Either way, `receive` blocks its thread
-- | until the next message comes, and `send` until the message is written, so a connection is
-- | plain `IO` code, and from `Aff` it's `toAff (receive connection)`.
module Go.Net.WebSocket
  ( Connection
  , Message(..)
  , StatusCode(..)
  , CloseReason(..)
  , Ended(..)
  , Subprotocol(..)
  , OriginPattern(..)
  , AcceptOptions
  , defaultAcceptOptions
  , DialOptions
  , defaultDialOptions
  , accept
  , upgrade
  , dial
  , dialWith
  , receive
  , receiveWith
  , send
  , sendWith
  , sendText
  , sendBinary
  , ping
  , pingWith
  , close
  , subprotocol
  , setReadLimit
  , connectionContext
  , normalClosure
  , goingAway
  , protocolError
  , unsupportedData
  , policyViolation
  , messageTooBig
  , internalError
  ) where

import Prelude

import Data.Either (Either(..))
import Data.Generic.Rep (class Generic)
import Data.Maybe (Maybe(..))
import Data.Newtype (class Newtype, un)
import Data.Show.Generic (genericShow)
import Effect (Effect)
import Go.Bytes (Bytes)
import Go.Bytes as Bytes
import Go.Error (GoError)
import Go.IO (IO, catch)
import Go.IO.Context (Context, background)
import Go.IO.Internal (IO(..)) as Internal
import Go.Net.HTTP (Header, HeaderName(..), HeaderValue(..), Response, TakeOver, URL(..))
import Go.Net.HTTP as HTTP

-- | An open WebSocket. One thread can `receive` while others `send`, `ping` and `close`.
foreign import data Connection :: Type

-- | A text message is UTF-8: bytes that aren't valid UTF-8 arrive as U+FFFD.
data Message = Text String | Binary Bytes

derive instance Eq Message
derive instance Generic Message _

instance Show Message where
  show = genericShow

-- | A close code, such as `normalClosure`, 1000. Applications have 4000 to 4999 to themselves.
newtype StatusCode = StatusCode Int

derive instance Newtype StatusCode _
derive newtype instance Eq StatusCode
derive newtype instance Ord StatusCode
derive newtype instance Show StatusCode

-- | Why a connection was closed, in at most 123 bytes.
newtype CloseReason = CloseReason String

derive instance Newtype CloseReason _
derive newtype instance Eq CloseReason
derive newtype instance Show CloseReason

-- | Why a connection can't be used any longer.
data Ended
  -- | One side closed it with this code and reason.
  = Closed StatusCode CloseReason
  -- | The context was done first. That closes the connection too.
  | Cancelled
  -- | The network or the other side failed, without a close.
  | Broken GoError

derive instance Generic Ended _

instance Show Ended where
  show = genericShow

-- | A subprotocol a client asks for and a server agrees to, such as `graphql-transport-ws`.
newtype Subprotocol = Subprotocol String

derive instance Newtype Subprotocol _
derive newtype instance Eq Subprotocol
derive newtype instance Show Subprotocol

-- | A host pattern, such as `example.com` or `*.example.com`, whose pages may connect.
newtype OriginPattern = OriginPattern String

derive instance Newtype OriginPattern _
derive newtype instance Eq OriginPattern
derive newtype instance Show OriginPattern

-- | `subprotocols` are the ones the server speaks, in the order it prefers them.
-- | `originPatterns` are the other origins whose browser pages may connect: by default only pages
-- | from the server's own host can, which stops other sites from using a visitor's cookies.
type AcceptOptions =
  { subprotocols :: Array Subprotocol
  , originPatterns :: Array OriginPattern
  }

defaultAcceptOptions :: AcceptOptions
defaultAcceptOptions = { subprotocols: [], originPatterns: [] }

type DialOptions =
  { subprotocols :: Array Subprotocol
  , headers :: Array Header
  }

defaultDialOptions :: DialOptions
defaultDialOptions = { subprotocols: [], headers: [] }

normalClosure :: StatusCode
normalClosure = StatusCode 1000

-- | What a server closes its connections with when it shuts down.
goingAway :: StatusCode
goingAway = StatusCode 1001

protocolError :: StatusCode
protocolError = StatusCode 1002

unsupportedData :: StatusCode
unsupportedData = StatusCode 1003

policyViolation :: StatusCode
policyViolation = StatusCode 1008

-- | What a connection is closed with when a message is larger than its read limit.
messageTooBig :: StatusCode
messageTooBig = StatusCode 1009

-- | What a connection is closed with when its handler throws.
internalError :: StatusCode
internalError = StatusCode 1011

-- | Answers a request by upgrading it to a WebSocket, or with an error status when it isn't a
-- | WebSocket request. The handler runs on the request's thread, and the connection is closed with
-- | `normalClosure` when it returns, or with `internalError` when it throws. When the server shuts
-- | down, the connection is closed with `goingAway`, so a waiting `receive` gets `Closed`.
accept :: AcceptOptions -> (Connection -> IO Unit) -> Response
accept options handler = HTTP.takeOver (upgrade options handler)

-- | `accept` for servers other than `Go.Net.HTTP`'s that take a `TakeOver`.
upgrade :: AcceptOptions -> (Connection -> IO Unit) -> TakeOver
upgrade { subprotocols, originPatterns } handler =
  upgradeImpl (map (un Subprotocol) subprotocols) (map (un OriginPattern) originPatterns) closingOnFailure
  where
  closingOnFailure connection =
    handler connection `catch` \_ -> void (close internalError (CloseReason "internal error") connection)

foreign import upgradeImpl :: Array String -> Array String -> (Connection -> IO Unit) -> TakeOver

-- | Connects to a `ws://` or `wss://` URL, blocking this thread until the server agreed.
dial :: URL -> IO (Either GoError Connection)
dial = dialWith defaultDialOptions background

-- | `dial` with subprotocols to ask for and headers to send, that gives up once the context is done.
dialWith :: DialOptions -> Context -> URL -> IO (Either GoError Connection)
dialWith { subprotocols, headers } context url = Internal.IO
  (dialImpl Left Right context (un URL url) (map (un Subprotocol) subprotocols) (map (un HeaderName <<< _.name) headers) (map (un HeaderValue <<< _.value) headers))

foreign import dialImpl
  :: forall r
   . (GoError -> r)
  -> (Connection -> r)
  -> Context
  -> String
  -> Array String
  -> Array String
  -> Array String
  -> Effect r

-- | Blocks this thread until the next message comes. Once it's `Left`, the connection is gone.
receive :: Connection -> IO (Either Ended Message)
receive = receiveWith background

-- | `receive` that gives up once the context is done. Giving up closes the connection, since the
-- | rest of a message might still come.
receiveWith :: Context -> Connection -> IO (Either Ended Message)
receiveWith context connection = Internal.IO
  (receiveImpl (Right <<< Text) (Right <<< Binary) closed (Left Cancelled) (Left <<< Broken) context connection)

foreign import receiveImpl
  :: forall r
   . (String -> r)
  -> (Bytes -> r)
  -> (Int -> String -> r)
  -> r
  -> (GoError -> r)
  -> Context
  -> Connection
  -> Effect r

-- | Sends the message, blocking this thread until it's written. Messages several threads send
-- | arrive whole, one after the other.
send :: Connection -> Message -> IO (Either Ended Unit)
send = sendWith background

sendWith :: Context -> Connection -> Message -> IO (Either Ended Unit)
sendWith context connection message = Internal.IO case message of
  Text text -> sendImpl (Right unit) closed (Left Cancelled) (Left <<< Broken) context connection true (Bytes.fromString text)
  Binary bytes -> sendImpl (Right unit) closed (Left Cancelled) (Left <<< Broken) context connection false bytes

foreign import sendImpl
  :: forall r
   . r
  -> (Int -> String -> r)
  -> r
  -> (GoError -> r)
  -> Context
  -> Connection
  -> Boolean
  -> Bytes
  -> Effect r

sendText :: Connection -> String -> IO (Either Ended Unit)
sendText connection text = send connection (Text text)

sendBinary :: Connection -> Bytes -> IO (Either Ended Unit)
sendBinary connection bytes = send connection (Binary bytes)

-- | Pings the other side and blocks this thread until its pong comes. The pong arrives through
-- | the connection's reader, so another thread must be in `receive` meanwhile.
ping :: Connection -> IO (Either Ended Unit)
ping = pingWith background

pingWith :: Context -> Connection -> IO (Either Ended Unit)
pingWith context connection = Internal.IO
  (pingImpl (Right unit) closed (Left Cancelled) (Left <<< Broken) context connection)

foreign import pingImpl
  :: forall r. r -> (Int -> String -> r) -> r -> (GoError -> r) -> Context -> Connection -> Effect r

-- | Sends a close with the code and reason, and blocks this thread until the other side answers
-- | it, for at most ten seconds. A thread waiting in `receive` gets `Closed` with the same code.
-- | Closing a connection that is closed already does nothing.
close :: StatusCode -> CloseReason -> Connection -> IO (Either GoError Unit)
close (StatusCode code) (CloseReason reason) connection = Internal.IO
  (closeImpl Left (Right unit) code reason connection)

foreign import closeImpl :: forall r. (GoError -> r) -> r -> Int -> String -> Connection -> Effect r

-- | The subprotocol the server agreed to.
subprotocol :: Connection -> Maybe Subprotocol
subprotocol connection = subprotocolImpl Nothing (Just <<< Subprotocol) connection

foreign import subprotocolImpl :: forall r. r -> (String -> r) -> Connection -> r

-- | The largest message `receive` takes, in bytes, 32768 unless you change it. A larger one closes
-- | the connection with `messageTooBig`.
setReadLimit :: Int -> Connection -> Effect Unit
setReadLimit = setReadLimitImpl

foreign import setReadLimitImpl :: Int -> Connection -> Effect Unit

-- | Done once the connection is closed: by `close`, by the other side as a `receive` or `send`
-- | notices, or by the server shutting down. Wait on it with `Go.IO.Select` or `threadDelayWith`.
connectionContext :: Connection -> Context
connectionContext = connectionContextImpl

foreign import connectionContextImpl :: Connection -> Context

closed :: forall a. Int -> String -> Either Ended a
closed code reason = Left (Closed (StatusCode code) (CloseReason reason))
