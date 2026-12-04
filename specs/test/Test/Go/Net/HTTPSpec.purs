module Test.Go.Net.HTTPSpec where

import Prelude

import Control.Parallel (parTraverse)
import Data.Array as Array
import Data.DateTime.Instant (diff)
import Data.Either (Either(..), either, isLeft)
import Data.Maybe (Maybe(..), fromMaybe, maybe)
import Data.Newtype (un)
import Data.String as String
import Data.Time.Duration (Milliseconds(..))
import Data.Tuple.Nested ((/\))
import Effect.Aff (Aff, bracket, delay)
import Effect.Class (liftEffect)
import Effect.Exception (error, throw)
import Effect.Now (now)
import Effect.Ref as Ref
import Go.Bytes (ByteCount(..))
import Go.Bytes as Bytes
import Go.Error (GoError)
import Go.IO (IO, threadDelay, throwIO, toAff)
import Go.IO as IO
import Go.IO.Async (concurrently, forConcurrently, race)
import Go.IO.IORef (atomicModifyIORef', newIORef, readIORef)
import Go.IO.MVar (MVar, newEmptyMVar, putMVar, takeMVar)
import Go.Net.HTTP (Address(..), AffHandler, Handler, HeaderName(..), HeaderValue(..), Method(..), Path(..), QueryName(..), Request, Response, Status(..), URL(..))
import Go.Net.HTTP as HTTP
import Test.Spec (Spec, describe, it)
import Test.Spec.Assertions (shouldEqual, shouldSatisfy)

spec :: Spec Unit
spec = describe "Go.Net.HTTP" do
  it "serves a handler and answers a GET" do
    toAff $ withServer (pure <<< greet) \url -> do
      answer <- fetched (HTTP.get (url "/hello?name=gopher"))
      HTTP.status answer `shouldEqual` Status 200
      HTTP.responseBody answer `shouldEqual` "hello gopher"
      HTTP.responseHeader (HeaderName "content-type") answer `shouldEqual` Just (HeaderValue "text/plain")

  it "passes the method, headers and body" do
    toAff $ withServer echo \url -> do
      let
        request = (HTTP.clientRequest (Method "POST") (url "/echo"))
          { headers = [ { name: HeaderName "X-Token", value: HeaderValue "secret" } ]
          , body = "payload"
          }
      answer <- fetched (HTTP.send request)
      HTTP.responseBody answer `shouldEqual` "POST /echo secret payload"

  it "lists every response header and the URL after redirects" do
    toAff $ withServer redirecting \url -> do
      answer <- fetched (HTTP.get (url "/old"))
      HTTP.responseBody answer `shouldEqual` "new"
      un URL (HTTP.responseURL answer) `shouldEqual` un URL (url "/new")
      Array.filter (\{ name } -> name == HeaderName "X-Two") (HTTP.responseHeaders answer)
        `shouldEqual` [ { name: HeaderName "X-Two", value: HeaderValue "a" }, { name: HeaderName "X-Two", value: HeaderValue "b" } ]

  it "serves and fetches bytes that are not UTF-8" do
    let binary = Bytes.fromArray [ 104, 255, 105 ]
    toAff $ withServer (\_ -> pure (HTTP.responseBytes (Status 200) binary)) \url -> do
      answer <- fetched (HTTP.get (url "/"))
      HTTP.responseBodyBytes answer `shouldEqual` binary
      HTTP.responseBody answer `shouldEqual` "h\xFFFDi"

  it "reads a request body as bytes" do
    toAff $ withServer firstTwoBytes \url -> do
      answer <- fetched (HTTP.send ((HTTP.clientRequest (Method "POST") (url "/")) { body = "abc" }))
      HTTP.responseBody answer `shouldEqual` "ab"

  it "answers an error status as a response" do
    toAff $ withServer (pure <<< greet) \url -> do
      answer <- fetched (HTTP.get (url "/missing"))
      HTTP.status answer `shouldEqual` Status 404

  it "answers 500 when a handler throws" do
    toAff $ withServer (\_ -> throwIO (error "boom")) \url -> do
      answer <- fetched (HTTP.get (url "/"))
      HTTP.status answer `shouldEqual` Status 500

  it "fails to reach a server that is not there" do
    unreachable <- toAff (HTTP.get (URL "http://127.0.0.1:1/"))
    isLeft unreachable `shouldEqual` true

  it "runs each handler on a thread of its own, so twenty that wait overlap" do
    toAff do
      count <- newIORef 0
      let
        counting _ = do
          threadDelay (Milliseconds 50.0)
          seen <- atomicModifyIORef' count \before -> (before + 1) /\ before
          pure (HTTP.ok (show seen))
      withServer counting \url -> do
        started <- now # liftEffect
        answers <- forConcurrently (Array.range 1 20) \_ -> fetched (HTTP.get (url "/"))
        finished <- now # liftEffect
        map HTTP.status answers `shouldEqual` Array.replicate 20 (Status 200)
        Array.sort (map HTTP.responseBody answers) `shouldEqual` Array.sort (map show (Array.range 0 19))
        readIORef count >>= (_ `shouldEqual` 20)
        (diff finished started :: Milliseconds) `shouldSatisfy` (_ < Milliseconds 500.0)

  it "calls another server from inside a handler in the same program" do
    toAff $ withServer (pure <<< greet) \inner -> do
      let
        proxy _ = do
          answer <- fetched (HTTP.get (inner "/hello?name=proxy"))
          pure (HTTP.ok ("via " <> HTTP.responseBody answer))
      withServer proxy \outer -> do
        answer <- fetched (HTTP.get (outer "/"))
        HTTP.responseBody answer `shouldEqual` "via hello proxy"

  it "blocks the thread in listenAndServe while it serves" do
    toAff do
      answer <- servedOnAFreeAddress greet "/hello?name=blocking" 3
      HTTP.responseBody answer `shouldEqual` "hello blocking"

  it "returns from listenAndServe with the reason it could not serve" do
    toAff $ withServer (pure <<< greet) \url -> do
      failure <- HTTP.listenAndServe (Address (addressOf (url ""))) (pure <<< greet)
      show failure `shouldSatisfy` (_ /= "")

  it "lets shutdown wait for the request in flight, and refuses new ones after" do
    toAff do
      handlerStarted <- newEmptyMVar
      server <- HTTP.start (Address "127.0.0.1:0") (slowHandler handlerStarted) # liftEffect >>= orThrow
      let url = URL ("http://" <> un Address (HTTP.serverAddress server) <> "/")
      inFlight /\ shutdownTook <- concurrently
        (HTTP.get url)
        (takeMVar handlerStarted *> timed (HTTP.shutdown server))
      afterwards <- HTTP.get url
      either show HTTP.responseBody inFlight `shouldEqual` "slow but answered"
      shutdownTook `shouldSatisfy` (_ > Milliseconds 100.0)
      isLeft afterwards `shouldEqual` true

  describe "deprecated Aff wrappers" do
    it "serve an Aff handler, and let handlers that wait share a Ref and overlap" do
      count <- Ref.new 0 # liftEffect
      let
        counting _ = do
          before <- Ref.read count # liftEffect
          delay (Milliseconds 50.0)
          Ref.modify_ (_ + 1) count # liftEffect
          pure (HTTP.ok (show before))
      withAffServer counting \url -> do
        started <- now # liftEffect
        answers <- parTraverse (\_ -> fetchedAff (HTTP.getAff (url "/"))) (Array.range 1 20)
        finished <- now # liftEffect
        map HTTP.status answers `shouldEqual` Array.replicate 20 (Status 200)
        Ref.read count # liftEffect >>= (_ `shouldEqual` 20)
        (diff finished started :: Milliseconds) `shouldSatisfy` (_ < Milliseconds 500.0)

    it "send from Aff, and answer 500 when an Aff handler fails" do
      withAffServer (\_ -> throw "boom" # liftEffect) \url -> do
        answer <- fetchedAff (HTTP.sendAff (HTTP.clientRequest (Method "GET") (url "/")))
        HTTP.status answer `shouldEqual` Status 500

greet :: Request -> Response
greet request = case HTTP.path request of
  Path "/hello" ->
    HTTP.withHeader (HeaderName "Content-Type") (HeaderValue "text/plain")
      (HTTP.ok ("hello " <> fromMaybe "stranger" (HTTP.query (QueryName "name") request)))
  _ -> HTTP.notFound

echo :: Handler
echo request = do
  text <- HTTP.body request >>= orThrow
  pure (HTTP.ok (words [ un Method (HTTP.method request), un Path (HTTP.path request), token, text ]))
  where
  token = maybe "" (un HeaderValue) (HTTP.header (HeaderName "x-token") request)
  words = case _ of
    [ a, b, c, d ] -> a <> " " <> b <> " " <> c <> " " <> d
    _ -> ""

firstTwoBytes :: Handler
firstTwoBytes request = HTTP.bodyBytes request <#> either (const HTTP.notFound) answered
  where
  answered = HTTP.responseBytes (Status 200) <<< Bytes.slice (ByteCount 0.0) (ByteCount 2.0)

redirecting :: Handler
redirecting request = pure case HTTP.path request of
  Path "/old" -> HTTP.response (Status 302) "" # HTTP.withHeader (HeaderName "Location") (HeaderValue "/new")
  _ -> HTTP.ok "new" # HTTP.withHeader (HeaderName "X-Two") (HeaderValue "a") # HTTP.withHeader (HeaderName "X-Two") (HeaderValue "b")

-- | Tells the test it has the request, then takes its time to answer.
slowHandler :: MVar Unit -> Handler
slowHandler handlerStarted _ = do
  putMVar handlerStarted unit
  threadDelay (Milliseconds 200.0)
  pure (HTTP.ok "slow but answered")

-- | Runs the test against a server on a free port, given a way to build its URLs.
withServer :: Handler -> ((String -> URL) -> IO Unit) -> IO Unit
withServer handler test = IO.bracket started HTTP.shutdown \server ->
  test \route -> URL ("http://" <> un Address (HTTP.serverAddress server) <> route)
  where
  started = HTTP.start (Address "127.0.0.1:0") handler # liftEffect >>= orThrow

withAffServer :: AffHandler -> ((String -> URL) -> Aff Unit) -> Aff Unit
withAffServer handler test = bracket started HTTP.shutdownAff \server ->
  test \route -> URL ("http://" <> un Address (HTTP.serverAddress server) <> route)
  where
  started = HTTP.start (Address "127.0.0.1:0") (HTTP.fromAffHandler handler) # liftEffect >>= either (liftEffect <<< throw <<< show) pure

-- | An address no server listens on right now: one a server was given and gave back.
freeAddress :: IO Address
freeAddress = do
  server <- HTTP.start (Address "127.0.0.1:0") (pure <<< greet) # liftEffect >>= orThrow
  HTTP.shutdown server
  pure (HTTP.serverAddress server)

-- | Serves on a thread blocked in `listenAndServe` and fetches the route from it. Should another
-- | program take the free address first, `listenAndServe` returns, and this tries another one.
servedOnAFreeAddress :: (Request -> Response) -> String -> Int -> IO HTTP.ClientResponse
servedOnAFreeAddress handler route triesLeft = do
  address <- freeAddress
  outcome <- race (HTTP.listenAndServe address (pure <<< handler)) (firstAnswer (URL ("http://" <> un Address address <> route)) 300)
  case outcome of
    Right answer -> pure answer
    Left failure
      | triesLeft > 1 -> servedOnAFreeAddress handler route (triesLeft - 1)
      | otherwise -> throwIO (error ("listenAndServe stopped: " <> show failure))

-- | The first answer from the URL, trying again every 10 ms while nothing listens there yet.
firstAnswer :: URL -> Int -> IO HTTP.ClientResponse
firstAnswer url triesLeft = HTTP.get url >>= either tryAgain pure
  where
  tryAgain failure
    | triesLeft <= 0 = throwIO (error (show failure))
    | otherwise = threadDelay (Milliseconds 10.0) *> firstAnswer url (triesLeft - 1)

addressOf :: URL -> String
addressOf (URL url) = fromMaybe url (String.stripPrefix (String.Pattern "http://") url)

timed :: forall a. IO a -> IO Milliseconds
timed action = do
  started <- now # liftEffect
  _ <- action
  finished <- now # liftEffect
  pure (diff finished started)

fetched :: forall a. IO (Either GoError a) -> IO a
fetched request = request >>= orThrow

fetchedAff :: forall a. Aff (Either GoError a) -> Aff a
fetchedAff request = request >>= either (liftEffect <<< throw <<< show) pure

orThrow :: forall error a. Show error => Either error a -> IO a
orThrow = either (throwIO <<< error <<< show) pure
