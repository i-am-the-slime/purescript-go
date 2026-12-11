module Test.Go.IO.SemaphoreSpec (spec) where

import Prelude

import Data.Maybe (Maybe(..))
import Data.Time.Duration (Milliseconds(..))
import Data.Tuple.Nested ((/\))
import Go.IO (forkIO, threadDelay, toAff)
import Go.IO.Context (background, cancel, withCancel)
import Go.IO.MVar (newEmptyMVar, putMVar, takeMVar, tryReadMVar)
import Go.IO.Semaphore (acquire, newSemaphore, release, size, tryAcquire)
import Test.Spec (Spec, describe, it)
import Test.Spec.Assertions (shouldEqual)

spec :: Spec Unit
spec = describe "Go.IO.Semaphore" do
  it "gives out as many units as it has, several at a time" do
    taken <- toAff do
      semaphore <- newSemaphore 5
      three <- tryAcquire semaphore 3
      twoMore <- tryAcquire semaphore 2
      oneTooMany <- tryAcquire semaphore 1
      pure { taken: [ three, twoMore, oneTooMany ], size: size semaphore }
    taken `shouldEqual` { taken: [ true, true, false ], size: 5 }

  it "has units again once they're released" do
    takenAgain <- toAff do
      semaphore <- newSemaphore 2
      _ <- tryAcquire semaphore 2
      release semaphore 1
      one <- tryAcquire semaphore 1
      another <- tryAcquire semaphore 1
      pure [ one, another ]
    takenAgain `shouldEqual` [ true, false ]

  it "lets a waiter for several units go once all of them are free" do
    progress <- toAff do
      semaphore <- newSemaphore 4
      _ <- tryAcquire semaphore 4
      acquired <- newEmptyMVar
      _ <- forkIO (acquire background semaphore 3 >>= putMVar acquired)
      release semaphore 2
      threadDelay (Milliseconds 20.0)
      afterTwo <- tryReadMVar acquired
      release semaphore 1
      afterThree <- takeMVar acquired
      pure { afterTwo, afterThree }
    progress `shouldEqual` { afterTwo: Nothing, afterThree: true }

  it "stops waiting, having taken nothing, once its context is done" do
    leftOver <- toAff do
      semaphore <- newSemaphore 1
      _ <- tryAcquire semaphore 1
      context /\ stop <- withCancel background
      acquired <- newEmptyMVar
      _ <- forkIO (acquire context semaphore 1 >>= putMVar acquired)
      cancel stop
      gaveUp <- takeMVar acquired
      release semaphore 1
      stillFree <- tryAcquire semaphore 1
      pure { acquired: gaveUp, stillFree }
    leftOver `shouldEqual` { acquired: false, stillFree: true }
