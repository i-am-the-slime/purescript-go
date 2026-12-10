-- | `Go.IO.Context` for fibers: a context that ends with the fiber, and a fiber that ends with a
-- | context. Kill a fiber, and the Go calls it handed its context stop waiting.
module Go.IO.Context.Aff
  ( withCancelAff
  , withTimeoutAff
  , awaitDone
  , untilDone
  ) where

import Prelude

import Control.Alt ((<|>))
import Control.Parallel (parallel, sequential)
import Data.Either (Either(..))
import Data.Newtype (un)
import Data.Time.Duration (Milliseconds)
import Data.Tuple.Nested (type (/\), (/\))
import Effect (Effect)
import Effect.Aff (Aff, bracket, effectCanceler, makeAff)
import Effect.Class (liftEffect)
import Go.IO.Context (CancelContext, Cancellation(..), Context, cancel, withCancel, withTimeout)
import Go.IO.Internal (IO(..))

-- | Runs the `Aff` with a child of the context, which is cancelled once the `Aff` is done, has
-- | thrown, or its fiber was killed.
withCancelAff :: forall a. Context -> (Context -> Aff a) -> Aff a
withCancelAff parent = cancelledAfterwards (withCancel parent)

-- | `withCancelAff`, and the child is also done once the duration has passed.
withTimeoutAff :: forall a. Milliseconds -> Context -> (Context -> Aff a) -> Aff a
withTimeoutAff duration parent = cancelledAfterwards (withTimeout duration parent)

cancelledAfterwards :: forall a. IO (Context /\ CancelContext) -> (Context -> Aff a) -> Aff a
cancelledAfterwards making use = bracket made cancelChild useChild
  where
  made = un IO making # liftEffect
  cancelChild (_ /\ cancelling) = un IO (cancel cancelling) # liftEffect
  useChild (child /\ _) = use child

-- | Waits in the fiber until the context is done, and says why. Killing the fiber stops waiting.
awaitDone :: Context -> Aff Cancellation
awaitDone context = makeAff \resolve -> do
  stopWaiting <- awaitDoneImpl context Cancelled DeadlineExceeded (resuming resolve)
  pure (effectCanceler stopWaiting)
  where
  resuming resolve reason = IO (resolve (Right reason))

foreign import awaitDoneImpl
  :: forall r. Context -> r -> r -> (r -> IO Unit) -> Effect (Effect Unit)

-- | Runs the `Aff` until it's done or the context is, whichever is first, and kills it in the
-- | second case.
untilDone :: forall a. Context -> Aff a -> Aff (Either Cancellation a)
untilDone context action = sequential (parallel (Right <$> action) <|> parallel (Left <$> awaitDone context))
