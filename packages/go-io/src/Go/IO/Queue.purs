-- | A queue of values that each weigh something, bounded by their total weight rather than by how
-- | many there are: a producer handing over chunks of elements can weigh each chunk by its length,
-- | so the queue holds at most so many elements however they're chunked. One lock guards it all:
-- | putting a value that fits and taking one that's there cost a lock and no allocation, and only a
-- | goroutine that has to wait sleeps, until the one that lets it go on wakes it.
-- |
-- | Puts that wait are served first come, first served. Both waits give up once their `Context` is
-- | done. A queue with capacity 0 holds nothing: each `put` waits until a `take` takes its value.
module Go.IO.Queue
  ( Queue
  , newQueue
  , put
  , take
  , tryTake
  , weight
  , capacity
  ) where

import Prelude

import Data.Maybe (Maybe(..))
import Effect (Effect)
import Go.IO.Context (Context)
import Go.IO.Internal (IO(..))

foreign import data Queue :: Type -> Type

-- | An empty queue that holds values weighing `capacity` in all. A single value heavier than that
-- | still goes in once the queue is empty, so nothing waits forever.
newQueue :: forall a. Int -> IO (Queue a)
newQueue room = IO (newQueueImpl room)

foreign import newQueueImpl :: forall a. Int -> Effect (Queue a)

-- | Puts the value in, weighing `weight`, waiting while it doesn't fit or earlier puts are still
-- | waiting. `false`, having put nothing in, once the context is done.
put :: forall a. Context -> Queue a -> Int -> a -> IO Boolean
put context queue valueWeight value = IO (putImpl context queue valueWeight value)

foreign import putImpl :: forall a. Context -> Queue a -> Int -> a -> Effect Boolean

-- | The first value, waiting until there is one. `Nothing` once the context is done.
take :: forall a. Context -> Queue a -> IO (Maybe a)
take context queue = IO (takeImpl Nothing Just context queue)

foreign import takeImpl :: forall a r. r -> (a -> r) -> Context -> Queue a -> Effect r

-- | The first value if there is one right now.
tryTake :: forall a. Queue a -> IO (Maybe a)
tryTake queue = IO (tryTakeImpl Nothing Just queue)

foreign import tryTakeImpl :: forall a r. r -> (a -> r) -> Queue a -> Effect r

-- | What the values in the queue weigh together now.
weight :: forall a. Queue a -> IO Int
weight queue = IO (weightImpl queue)

foreign import weightImpl :: forall a. Queue a -> Effect Int

-- | What the queue holds at most.
capacity :: forall a. Queue a -> Int
capacity queue = capacityImpl queue

foreign import capacityImpl :: forall a. Queue a -> Int
