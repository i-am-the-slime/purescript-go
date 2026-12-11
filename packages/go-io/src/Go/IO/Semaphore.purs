-- | A counting semaphore with room for some number of units: `acquire` takes several units at once
-- | and waits, without waking, until all of them are free, so taking a whole chunk's worth costs
-- | one wait instead of one per unit. Taking free units costs a lock; a release wakes every waiter
-- | to try again, so waiters aren't served first come, first served.
module Go.IO.Semaphore
  ( Semaphore
  , newSemaphore
  , acquire
  , tryAcquire
  , release
  , size
  ) where

import Prelude

import Effect (Effect)
import Go.IO.Context (Context)
import Go.IO.Internal (IO(..))

foreign import data Semaphore :: Type

-- | A semaphore with `units` units, all free.
newSemaphore :: Int -> IO Semaphore
newSemaphore units = IO (newSemaphoreImpl units)

foreign import newSemaphoreImpl :: Int -> Effect Semaphore

-- | Takes `units` units, waiting until they're all free. `false`, having taken none, once the
-- | context is done.
acquire :: Context -> Semaphore -> Int -> IO Boolean
acquire context semaphore units = IO (acquireImpl context semaphore units)

foreign import acquireImpl :: Context -> Semaphore -> Int -> Effect Boolean

-- | Takes `units` units if they're free right now, and says whether it did.
tryAcquire :: Semaphore -> Int -> IO Boolean
tryAcquire semaphore units = IO (tryAcquireImpl semaphore units)

foreign import tryAcquireImpl :: Semaphore -> Int -> Effect Boolean

-- | Gives back `units` units.
release :: Semaphore -> Int -> IO Unit
release semaphore units = IO (releaseImpl semaphore units)

foreign import releaseImpl :: Semaphore -> Int -> Effect Unit

-- | How many units it has in all.
size :: Semaphore -> Int
size semaphore = sizeImpl semaphore

foreign import sizeImpl :: Semaphore -> Int
