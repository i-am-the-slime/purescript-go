module Test.Fibers.Main where

import Prelude

import Data.Array as Array
import Data.Foldable (for_)
import Data.Time.Duration (Milliseconds(..))
import Effect (Effect)
import Effect.Aff (Aff, delay, forkAff, killFiber, launchAff_)
import Effect.Class (liftEffect)
import Effect.Exception (error, throw)
import Effect.Ref (Ref)
import Effect.Ref as Ref
import Go.IO (IO, toAff)
import Go.IO.Async (forConcurrently_, pooledMapConcurrently)
import Go.IO.Console (log)
import Go.IO.Internal (IO(..))

-- | Built with the race detector: IO threads run `liftEffect` and launch fibers while a fiber
-- | ticks, and the program ends once every fiber it launched is done.
main :: Effect Unit
main = launchAff_ do
  ticks <- Ref.new 0 # liftEffect
  ticker <- forkAff (tickEveryMillisecond ticks)
  liftedOnThreads <- toAff liftEffectOnThreadsWhileAFiberTicks
  toAff (log ("8 threads ran liftEffect " <> show liftedOnThreads <> " times while a fiber ticked"))
  launched <- Ref.new 0 # liftEffect
  toAff (launchFibersFromThreads launched)
  waitUntil 400 launched
  toAff (log "8 threads launched 400 fibers, and each changed a Ref the fibers share")
  checked <- toAff (pooledMapConcurrently (IO <<< checkFile) (Array.range 1 100))
  unless (checked == map (_ * 2) (Array.range 1 100)) (throw "the pool lost a check" # liftEffect)
  toAff (log "the pool checked 100 files with IO <<< check")
  ticked <- Ref.read ticks # liftEffect
  unless (ticked > 0) (throw "the fiber never ticked" # liftEffect)
  killFiber (error "done") ticker
  launchAfterTheEnd

-- | Each thread keeps a `Ref` of its own, so no other thread or fiber touches it.
liftEffectOnThreadsWhileAFiberTicks :: IO Int
liftEffectOnThreadsWhileAFiberTicks = do
  forConcurrently_ (Array.range 1 8) \_ -> do
    own <- Ref.new 0 # liftEffect
    for_ (Array.range 1 1_000) \_ -> Ref.modify_ (_ + 1) own # liftEffect
    counted <- Ref.read own # liftEffect
    when (counted /= 1_000) (throw "a thread lost its own count" # liftEffect)
  pure 8_000

-- | The fibers share the `Ref`: they never run at the same time, wherever they were launched.
launchFibersFromThreads :: Ref Int -> IO Unit
launchFibersFromThreads launched =
  forConcurrently_ (Array.range 1 8) \_ ->
    for_ (Array.range 1 50) \index ->
      launchAff_ (countAfter index) # liftEffect
  where
  countAfter index = do
    when (index `mod` 2 == 0) (delay (Milliseconds 1.0))
    Ref.modify_ (_ + 1) launched # liftEffect

-- | A check as purslint writes one: an `Effect` that the pool runs on its threads.
checkFile :: Int -> Effect Int
checkFile file = do
  findings <- Ref.new file
  Ref.modify_ (_ * 2) findings
  Ref.read findings

-- | A fiber launched from a thread after `main`'s fiber ended keeps the program running.
launchAfterTheEnd :: Aff Unit
launchAfterTheEnd = toAff (launchAff_ (delay (Milliseconds 20.0) *> lastWords) # liftEffect)
  where
  lastWords = toAff (log "a fiber launched from a thread finished after main's")

tickEveryMillisecond :: Ref Int -> Aff Unit
tickEveryMillisecond ticks = do
  delay (Milliseconds 1.0)
  Ref.modify_ (_ + 1) ticks # liftEffect
  tickEveryMillisecond ticks

waitUntil :: Int -> Ref Int -> Aff Unit
waitUntil target counter = do
  current <- Ref.read counter # liftEffect
  when (current < target) (delay (Milliseconds 1.0) *> waitUntil target counter)
