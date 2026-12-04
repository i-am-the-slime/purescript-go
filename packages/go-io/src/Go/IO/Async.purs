-- | Haskell's `Control.Concurrent.Async`: run `IO` actions at the same time and wait for their
-- | results.
-- |
-- | One difference: Go can't stop a goroutine from outside, so nothing here cancels a thread.
-- | When `race` has a winner, or `concurrently` a failure, the other threads keep running until
-- | they finish on their own; their results are dropped.
-- |
-- | The work of `f x` happens on the thread. `mapConcurrently (\n -> pure (sum (1 .. n))) xs`
-- | works out every sum at the same time, though PureScript is strict and `pure` gets its
-- | argument computed: `mapConcurrently`, `forConcurrently` and their `_` versions apply `f` to
-- | each element on that element's thread, not while they build the actions. `concurrently`,
-- | `race` and `replicateConcurrently` take actions their caller has already built, so
-- | `concurrently (pure (sum xs)) (pure (sum ys))` adds up both before any thread starts. For pure
-- | work, hand the inputs to `mapConcurrently` or `forConcurrently` instead.
module Go.IO.Async
  ( Async
  , async
  , wait
  , waitCatch
  , poll
  , concurrently
  , concurrently_
  , race
  , race_
  , mapConcurrently
  , mapConcurrently_
  , forConcurrently
  , forConcurrently_
  , pooledMapConcurrently
  , pooledMapConcurrently_
  , pooledForConcurrently
  , pooledForConcurrently_
  , pooledMapConcurrentlyN
  , pooledMapConcurrentlyN_
  , pooledForConcurrentlyN
  , pooledForConcurrentlyN_
  , replicateConcurrently
  , replicateConcurrently_
  ) where

import Prelude

import Control.Alt ((<|>))
import Control.Monad.Rec.Class (Step(..), tailRecM)
import Control.Parallel (parallel, sequential)
import Data.Array as Array
import Data.Either (Either(..), either)
import Data.Maybe (Maybe, maybe)
import Data.Traversable (for)
import Data.Tuple (snd)
import Data.Tuple.Nested (type (/\), (/\))
import Effect.Exception (Error)
import Go.IO (IO, forkFinally, getNumCapabilities, onException, throwIO)
import Go.IO.IORef (IORef, atomicModifyIORef', newIORef, writeIORef)
import Go.IO.Internal (both_, forArrayConcurrently_, mapArrayConcurrently)
import Go.IO.MVar (MVar, newEmptyMVar, putMVar, readMVar, tryReadMVar)

-- | An action running on a thread of its own, and its result once it has one.
newtype Async a = Async (MVar (Either Error a))

-- | Starts the action on a new thread.
async :: forall a. IO a -> IO (Async a)
async action = do
  outcome <- newEmptyMVar
  _ <- forkFinally action (putMVar outcome)
  pure (Async outcome)

-- | The result, waiting for it. If the action threw, this throws the same.
wait :: forall a. Async a -> IO a
wait running = waitCatch running >>= either throwIO pure

waitCatch :: forall a. Async a -> IO (Either Error a)
waitCatch (Async outcome) = readMVar outcome

-- | The outcome, if the action has finished.
poll :: forall a. Async a -> IO (Maybe (Either Error a))
poll (Async outcome) = tryReadMVar outcome

-- | Runs both at the same time and returns both results. If either throws, this throws the
-- | first exception as soon as it happens.
concurrently :: forall a b. IO a -> IO b -> IO (a /\ b)
concurrently left right = sequential ((/\) <$> parallel left <*> parallel right)

concurrently_ :: forall a b. IO a -> IO b -> IO Unit
concurrently_ left right = both_ (void left) (void right)

-- | Runs both at the same time and returns the result of the first to finish. If that one threw,
-- | this throws the same.
race :: forall a b. IO a -> IO b -> IO (Either a b)
race left right = sequential (parallel (Left <$> left) <|> parallel (Right <$> right))

race_ :: forall a b. IO a -> IO b -> IO Unit
race_ left right = void (race left right)

-- | Runs `f` on every element at the same time, each on a thread of its own, and returns the
-- | results in order. If any throws, this throws the first exception as soon as it happens.
-- |
-- | Every element gets its thread right away, however many there are, so the calls of `f` can
-- | wait for each other, through an `MVar` say. For CPU-bound work over many elements, that
-- | means thousands of half-done calls holding their memory while Go takes turns between them:
-- | `pooledMapConcurrently` runs only as many at once as there are cores.
mapConcurrently :: forall a b. (a -> IO b) -> Array a -> IO (Array b)
mapConcurrently = mapArrayConcurrently

mapConcurrently_ :: forall a b. (a -> IO b) -> Array a -> IO Unit
mapConcurrently_ f elements = forArrayConcurrently_ elements (void <<< f)

forConcurrently :: forall a b. Array a -> (a -> IO b) -> IO (Array b)
forConcurrently = flip mapConcurrently

forConcurrently_ :: forall a b. Array a -> (a -> IO b) -> IO Unit
forConcurrently_ = flip mapConcurrently_

-- | `mapConcurrently` with as many threads as Go runs at once (`getNumCapabilities`, the number
-- | of cores by default), for CPU-bound work: each thread takes the next element as soon as it is
-- | done with one, so a slow element holds up only its own thread. The results come back in
-- | order.
-- |
-- | If `f` throws, this throws the first exception as soon as it happens. The other threads
-- | finish the element they are on, as `mapConcurrently`'s do, and take no more.
-- |
-- | Calls of `f` that wait for each other can wait forever here: the one they wait for may not
-- | have a thread yet. Use `mapConcurrently` for those.
pooledMapConcurrently :: forall a b. (a -> IO b) -> Array a -> IO (Array b)
pooledMapConcurrently f elements = do
  cores <- getNumCapabilities
  pooledMapConcurrentlyN cores f elements

pooledMapConcurrently_ :: forall a b. (a -> IO b) -> Array a -> IO Unit
pooledMapConcurrently_ f elements = do
  cores <- getNumCapabilities
  pooledMapConcurrentlyN_ cores f elements

pooledForConcurrently :: forall a b. Array a -> (a -> IO b) -> IO (Array b)
pooledForConcurrently = flip pooledMapConcurrently

pooledForConcurrently_ :: forall a b. Array a -> (a -> IO b) -> IO Unit
pooledForConcurrently_ = flip pooledMapConcurrently_

-- | `pooledMapConcurrently` with at most `threads` threads; fewer than one counts as one.
pooledMapConcurrentlyN :: forall a b. Int -> (a -> IO b) -> Array a -> IO (Array b)
pooledMapConcurrentlyN threads f elements = do
  jobs <- for elements \element -> (element /\ _) <$> newEmptyMVar
  pooledMapConcurrentlyN_ threads doJob jobs
  for jobs (readMVar <<< snd)
  where
  doJob (element /\ result) = f element >>= putMVar result

pooledMapConcurrentlyN_ :: forall a b. Int -> (a -> IO b) -> Array a -> IO Unit
pooledMapConcurrentlyN_ threads f elements = do
  queue <- queueUp elements
  replicateConcurrently_ threadCount (workThrough queue)
  where
  threadCount = min (Array.length elements) (max 1 threads)
  workThrough queue = tailRecM (\_ -> takeNext queue >>= maybe allDone (doNext queue)) unit
  allDone = pure (Done unit)
  doNext queue element = (f element `onException` closeQueue queue) $> Loop unit

pooledForConcurrentlyN :: forall a b. Int -> Array a -> (a -> IO b) -> IO (Array b)
pooledForConcurrentlyN threads = flip (pooledMapConcurrentlyN threads)

pooledForConcurrentlyN_ :: forall a b. Int -> Array a -> (a -> IO b) -> IO Unit
pooledForConcurrentlyN_ threads = flip (pooledMapConcurrentlyN_ threads)

-- | The elements a pool works through, and the position of the next one to hand out.
type Queue a = { elements :: Array a, next :: IORef Int }

queueUp :: forall a. Array a -> IO (Queue a)
queueUp elements = newIORef 0 <#> { elements, next: _ }

-- | The next element, for one thread only. `Nothing` once all are handed out.
takeNext :: forall a. Queue a -> IO (Maybe a)
takeNext queue = atomicModifyIORef' queue.next (\position -> (position + 1) /\ position) <#> Array.index queue.elements

-- | Hands out no more elements, once one has thrown.
closeQueue :: forall a. Queue a -> IO Unit
closeQueue queue = writeIORef queue.next (Array.length queue.elements)

-- | Runs the action that many times at the same time.
replicateConcurrently :: forall a. Int -> IO a -> IO (Array a)
replicateConcurrently count action = mapConcurrently (const action) (Array.replicate count unit)

replicateConcurrently_ :: forall a. Int -> IO a -> IO Unit
replicateConcurrently_ count action = mapConcurrently_ (const action) (Array.replicate count unit)
