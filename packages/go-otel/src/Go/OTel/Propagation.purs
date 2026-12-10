-- | W3C trace context and baggage across HTTP: the spans of a server continue its caller's trace,
-- | and the requests it sends carry its own on.
-- |
-- | ```purescript
-- | handler request = runReaderT (serve request) (requestContext request)
-- |
-- | callInventory = do
-- |   outgoing <- injectHeaders (HTTP.clientRequest (Method "GET") inventoryURL)
-- |   HTTP.send outgoing # liftIO
-- | ```
module Go.OTel.Propagation
  ( requestContext
  , injectHeaders
  , injectHeadersIn
  , traceHeaders
  , extract
  ) where

import Prelude

import Go.IO.Context (Context)
import Go.Net.HTTP (ClientRequest, Header, HeaderName(..), HeaderValue(..), Request)
import Go.OTel.Trace (class MonadTrace, traceContext)

-- | The request's context, carrying the caller's span from its `traceparent` header, if any.
requestContext :: Request -> Context
requestContext = requestContextImpl

-- | The request with the headers that carry the current span to the service it goes to.
injectHeaders :: forall m. MonadTrace m => ClientRequest -> m ClientRequest
injectHeaders outgoing = traceContext <#> \context -> injectHeadersIn context outgoing

injectHeadersIn :: Context -> ClientRequest -> ClientRequest
injectHeadersIn context outgoing = outgoing { headers = outgoing.headers <> traceHeaders context }

-- | `traceparent`, `tracestate` and `baggage`, as far as the context has them.
traceHeaders :: Context -> Array Header
traceHeaders = injectImpl \name value -> { name: HeaderName name, value: HeaderValue value }

-- | The context with the caller's span from headers, given as names and values, for servers
-- | other than `Go.Net.HTTP`'s.
extract :: Context -> Array { name :: String, value :: String } -> Context
extract parent headers = extractImpl parent (map _.name headers) (map _.value headers)

foreign import requestContextImpl :: Request -> Context
foreign import injectImpl :: forall r. (String -> String -> r) -> Context -> Array r
foreign import extractImpl :: Context -> Array String -> Array String -> Context
