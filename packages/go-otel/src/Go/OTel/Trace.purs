-- | Spans, scoped to the code they measure. DRAFT: the user-facing API is still being designed.
-- |
-- | ```purescript
-- | createUser user = withSpan "create user" { plan: user.plan } do
-- |   addEvent "validated" {}
-- |   insertUser user @~ "insert" /\ { table: users }
-- | ```
-- |
-- | The current span lives in a Go `Context` that the monad knows, as `MonadTrace` says:
-- |
-- | - in yoga-om's `Om` (and yoga-go-http-om's `OmIO`), a `goContext :: Ref Context` field of the
-- |   context, which `withSpan` sets to the child's context for the block and restores afterwards,
-- |   and which yoga-go-http-om's middleware seeds from the request;
-- | - in a `ReaderT Context` over `IO` or `Aff`, the reader's `Context`.
-- |
-- | `withSpanIn` is the same thing with the `Context` passed by hand.
module Go.OTel.Trace
  ( class MonadTrace
  , traceContext
  , localTraceContext
  , onFailure
  , class HasGoContext
  , goContextRef
  , Failure
  , errorFailure
  , variantFailure
  , Span
  , SpanName(..)
  , SpanStatus(..)
  , withSpan
  , class SpanLabel
  , spanLabel
  , spanned
  , (@~)
  , withSpanIn
  , currentSpan
  , spanOf
  , addEvent
  , setAttributes
  , setStatus
  , recordError
  , addEventOn
  , setAttributesOn
  , setStatusOn
  , setNameOn
  , traceId
  , spanId
  , spanName
  , isRecording
  ) where

import Prelude

import Control.Monad.Error.Class (catchError, throwError)
import Control.Monad.Reader (ReaderT(..), ask, asks, local, runReaderT)
import Data.Either (Either(..))
import Data.Maybe (Maybe(..))
import Data.Newtype (class Newtype)
import Data.Symbol (reflectSymbol)
import Data.Tuple.Nested (type (/\), (/\))
import Data.Variant (Unvariant(..), Variant, on, unvariant)
import Effect (Effect)
import Effect.Aff (Aff)
import Effect.Class (class MonadEffect, liftEffect)
import Effect.Exception (Error, message, name)
import Effect.Ref (Ref)
import Effect.Ref as Ref
import Go.Error (GoError)
import Go.IO (IO, throwIO, try)
import Go.IO.Context (Context)
import Go.OTel (class Attributes, Attribute, attributes)
import Prim.Row as Row
import Record as Record
import Type.Proxy (Proxy(..))
import Yoga.Om (Om)

-- | OpenTelemetry's `trace.Span`.
foreign import data Span :: Type

-- | The name a span was started with.
newtype SpanName = SpanName String

derive instance Newtype SpanName _
derive newtype instance Eq SpanName
derive newtype instance Show SpanName

data SpanStatus
  = Ok
  | Failed String

-- | What failed, as a span records it: `kind` becomes `error.type`, and `message` the exception's
-- | message.
type Failure = { kind :: String, message :: String }

-- | A monad that knows the `Context` of the span it runs in, can run code in another one, and
-- | sees failures go by, so that `withSpan` can mark its span failed.
class MonadEffect m <= MonadTrace m where
  traceContext :: m Context
  localTraceContext :: forall a. Context -> m a -> m a
  -- | Runs the handler on what failed when the action fails, then fails the same way, with the
  -- | same error: an `Error`, or in yoga-om a variant of the error row.
  onFailure :: forall a. m a -> (Failure -> Effect Unit) -> m a

instance MonadTrace (ReaderT Context IO) where
  traceContext = ask
  localTraceContext context = local (const context)
  onFailure action handler = ReaderT \context ->
    catchError (runReaderT action context) \failure -> liftEffect (handler (errorFailure failure)) *> throwError failure

instance MonadTrace (ReaderT Context Aff) where
  traceContext = ask
  localTraceContext context = local (const context)
  onFailure action handler = ReaderT \context ->
    catchError (runReaderT action context) \failure -> liftEffect (handler (errorFailure failure)) *> throwError failure

instance HasGoContext context => MonadTrace (Om context errors) where
  traceContext = asks goContextRef >>= \reference -> Ref.read reference # liftEffect
  localTraceContext traced action = do
    reference <- asks goContextRef
    previous <- Ref.read reference # liftEffect
    Ref.write traced reference # liftEffect
    result <- onFailure action \_ -> Ref.write previous reference
    Ref.write previous reference # liftEffect
    pure result
  onFailure action handler = catchError action \failure -> liftEffect (handler (variantFailure failure)) *> throwError failure

-- | An Om context that carries the span the code runs in: a record with a `goContext` field.
class HasGoContext context where
  goContextRef :: context -> Ref Context

instance Row.Cons "goContext" (Ref Context) others fields => HasGoContext (Record fields) where
  goContextRef = Record.get (Proxy :: Proxy "goContext")

-- | An `Error`, by its name and message.
errorFailure :: Error -> Failure
errorFailure failure = { kind: name failure, message: message failure }

-- | A yoga-om error: an exception by its name and message, another error by its label, which also
-- | stands for its message, as its value has no `Show` to go by.
variantFailure :: forall errors. Variant (exception :: Error | errors) -> Failure
variantFailure = on (Proxy :: Proxy "exception") errorFailure \other -> labelled (variantLabel other)
  where
  labelled kind = { kind, message: kind }

variantLabel :: forall row. Variant row -> String
variantLabel variant = case unvariant variant of
  Unvariant withLabel -> withLabel \label _ -> reflectSymbol label

-- | Runs the action in a span of the name, a child of the current one. The span ends with the
-- | action; if the action fails, it records the failure and marks the span failed first.
withSpan :: forall m fields a. MonadTrace m => Attributes fields => String -> Record fields -> m a -> m a
withSpan name fields action = inSpan name (attributes fields) action

-- | What `@~` takes: a span's name, or its name and its attributes.
class SpanLabel label where
  spanLabel :: label -> { name :: String, fields :: Array Attribute }

instance SpanLabel String where
  spanLabel name = { name, fields: [] }

instance Attributes fields => SpanLabel (String /\ Record fields) where
  spanLabel (name /\ fields) = { name, fields: attributes fields }

-- | `withSpan` the other way round, for one action: `save user @~ "save"`, or
-- | `save user @~ "save" /\ { table: users }`.
spanned :: forall m label a. MonadTrace m => SpanLabel label => m a -> label -> m a
spanned action label = inSpan labelled.name labelled.fields action
  where
  labelled = spanLabel label

inSpan :: forall m a. MonadTrace m => String -> Array Attribute -> m a -> m a
inSpan name fields action = do
  parent <- traceContext
  child /\ span <- startSpanImpl (\context started -> context /\ started) parent name fields # liftEffect
  result <- localTraceContext child (onFailure action \failure -> failSpanImpl span failure.kind failure.message *> endSpanImpl span)
  endSpanImpl span # liftEffect
  pure result

infixl 1 spanned as @~

-- | `withSpan` with the parent's `Context` passed by hand, and the span's given to the action.
withSpanIn :: forall fields a. Attributes fields => Context -> String -> Record fields -> (Context -> IO a) -> IO a
withSpanIn parent spanTitle fields action = do
  child /\ span <- startSpanImpl (\context started -> context /\ started) parent spanTitle (attributes fields) # liftEffect
  result <- try (action child)
  case result of
    Left failure -> do
      let failed = errorFailure failure
      failSpanImpl span failed.kind failed.message *> endSpanImpl span # liftEffect
      throwIO failure
    Right value -> do
      endSpanImpl span # liftEffect
      pure value

-- | The span the code runs in. Outside any span it is one that records nothing.
currentSpan :: forall m. MonadTrace m => m Span
currentSpan = traceContext <#> spanOf

-- | The span a `Context` carries.
spanOf :: Context -> Span
spanOf = spanFromContextImpl

addEvent :: forall m fields. MonadTrace m => Attributes fields => String -> Record fields -> m Unit
addEvent name fields = currentSpan >>= \span -> addEventImpl span name (attributes fields) # liftEffect

setAttributes :: forall m fields. MonadTrace m => Attributes fields => Record fields -> m Unit
setAttributes fields = currentSpan >>= \span -> setAttributesImpl span (attributes fields) # liftEffect

setStatus :: forall m. MonadTrace m => SpanStatus -> m Unit
setStatus status = currentSpan >>= \span -> liftEffect case status of
  Ok -> setOkImpl span
  Failed description -> setErrorImpl span description

-- | Records the error as an exception event and marks the current span failed.
recordError :: forall m. MonadTrace m => GoError -> m Unit
recordError failure = currentSpan >>= \span -> recordErrorImpl span failure # liftEffect

-- | `addEvent` on a span in hand, as code that passes `Context`s by hand has.
addEventOn :: forall fields. Attributes fields => Span -> String -> Record fields -> Effect Unit
addEventOn span eventName fields = addEventImpl span eventName (attributes fields)

setAttributesOn :: forall fields. Attributes fields => Span -> Record fields -> Effect Unit
setAttributesOn span fields = setAttributesImpl span (attributes fields)

-- | Renames the span, as a server does once it knows the route that served the request.
setNameOn :: Span -> SpanName -> Effect Unit
setNameOn span (SpanName spanTitle) = setNameImpl span spanTitle

setStatusOn :: Span -> SpanStatus -> Effect Unit
setStatusOn span = case _ of
  Ok -> setOkImpl span
  Failed description -> setErrorImpl span description

-- | The span's trace id, 32 hex digits, if it has one.
traceId :: Span -> Maybe String
traceId = traceIdImpl Nothing Just

-- | The span's id, 16 hex digits, if it has one.
spanId :: Span -> Maybe String
spanId = spanIdImpl Nothing Just

-- | The name the span was started with, for spans the SDK records.
spanName :: Span -> Maybe SpanName
spanName = spanNameImpl Nothing (Just <<< SpanName)

-- | Whether a provider records the span: false outside any span and for sampled-out traces.
isRecording :: Span -> Boolean
isRecording = isRecordingImpl

foreign import startSpanImpl :: forall r. (Context -> Span -> r) -> Context -> String -> Array Attribute -> Effect r
foreign import endSpanImpl :: Span -> Effect Unit
foreign import failSpanImpl :: Span -> String -> String -> Effect Unit
foreign import spanFromContextImpl :: Context -> Span
foreign import isRecordingImpl :: Span -> Boolean
foreign import setAttributesImpl :: Span -> Array Attribute -> Effect Unit
foreign import addEventImpl :: Span -> String -> Array Attribute -> Effect Unit
foreign import setNameImpl :: Span -> String -> Effect Unit
foreign import setOkImpl :: Span -> Effect Unit
foreign import setErrorImpl :: Span -> String -> Effect Unit
foreign import recordErrorImpl :: Span -> GoError -> Effect Unit
foreign import traceIdImpl :: forall r. r -> (String -> r) -> Span -> r
foreign import spanIdImpl :: forall r. r -> (String -> r) -> Span -> r
foreign import spanNameImpl :: forall r. r -> (String -> r) -> Span -> r
