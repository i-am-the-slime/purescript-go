module Test.Go.IO.QueueSpec (spec) where

import Prelude

import Data.Maybe (Maybe(..))
import Data.Time.Duration (Milliseconds(..))
import Data.Tuple.Nested ((/\))
import Go.IO (forkIO, threadDelay, toAff)
import Go.IO.Context (background, cancel, withCancel)
import Go.IO.MVar (newEmptyMVar, putMVar, takeMVar, tryReadMVar)
import Go.IO.Queue (capacity, newQueue, put, take, tryTake, weight)
import Test.Spec (Spec, describe, it)
import Test.Spec.Assertions (shouldEqual)

spec :: Spec Unit
spec = describe "Go.IO.Queue" do
  it "hands values over in the order they were put in" do
    taken <- toAff do
      queue <- newQueue 10
      _ <- put background queue 1 "a"
      _ <- put background queue 1 "b"
      first <- take background queue
      second <- take background queue
      nothingLeft <- tryTake queue
      pure [ first, second, nothingLeft ]
    taken `shouldEqual` [ Just "a", Just "b", Nothing ]

  it "counts what its values weigh, not how many there are" do
    weights <- toAff do
      queue <- newQueue 16
      _ <- put background queue 10 "ten"
      _ <- put background queue 6 "six"
      full <- weight queue
      _ <- take background queue
      afterOne <- weight queue
      pure { full, afterOne, capacity: capacity queue }
    weights `shouldEqual` { full: 16, afterOne: 6, capacity: 16 }

  it "lets a put wait until its value fits" do
    progress <- toAff do
      queue <- newQueue 16
      _ <- put background queue 10 "ten"
      putDone <- newEmptyMVar
      _ <- forkIO (put background queue 8 "eight" >>= putMVar putDone)
      threadDelay (Milliseconds 20.0)
      whileFull <- tryReadMVar putDone
      first <- take background queue
      admitted <- takeMVar putDone
      second <- take background queue
      pure { whileFull, first, admitted, second }
    progress `shouldEqual` { whileFull: Nothing, first: Just "ten", admitted: true, second: Just "eight" }

  it "takes a value heavier than its capacity once it's empty" do
    taken <- toAff do
      queue <- newQueue 4
      _ <- put background queue 9 "heavy"
      take background queue
    taken `shouldEqual` Just "heavy"

  it "lets a take wait until a value is put in" do
    taken <- toAff do
      queue <- newQueue 1
      result <- newEmptyMVar
      _ <- forkIO (take background queue >>= putMVar result)
      threadDelay (Milliseconds 20.0)
      _ <- put background queue 1 42
      takeMVar result
    taken `shouldEqual` Just 42

  it "with capacity 0, lets each put wait until its value is taken" do
    progress <- toAff do
      queue <- newQueue 0
      putDone <- newEmptyMVar
      _ <- forkIO (put background queue 1 "handed" >>= putMVar putDone)
      threadDelay (Milliseconds 20.0)
      beforeTake <- tryReadMVar putDone
      taken <- take background queue
      afterTake <- takeMVar putDone
      pure { beforeTake, taken, afterTake }
    progress `shouldEqual` { beforeTake: Nothing, taken: Just "handed", afterTake: true }

  it "stops a waiting put, having put nothing in, once its context is done" do
    outcome <- toAff do
      queue <- newQueue 1
      _ <- put background queue 1 "first"
      context /\ stop <- withCancel background
      putDone <- newEmptyMVar
      _ <- forkIO (put context queue 1 "second" >>= putMVar putDone)
      threadDelay (Milliseconds 10.0)
      cancel stop
      gaveUp <- takeMVar putDone
      first <- take background queue
      nothingElse <- tryTake queue
      pure { gaveUp, first, nothingElse }
    outcome `shouldEqual` { gaveUp: false, first: Just "first", nothingElse: Nothing }

  it "stops a waiting take once its context is done, and a later take still gets the next value" do
    outcome <- toAff do
      queue <- newQueue 1
      context /\ stop <- withCancel background
      result <- newEmptyMVar
      _ <- forkIO (take context queue >>= putMVar result)
      threadDelay (Milliseconds 10.0)
      cancel stop
      gaveUp <- takeMVar result
      _ <- put background queue 1 "later"
      next <- take background queue
      pure { gaveUp, next }
    outcome `shouldEqual` { gaveUp: Nothing, next: Just "later" }

  it "with capacity 0, hands a put's value straight to a take that waits" do
    taken <- toAff do
      queue <- newQueue 0
      result <- newEmptyMVar
      _ <- forkIO (take background queue >>= putMVar result)
      threadDelay (Milliseconds 20.0)
      handed <- put background queue 1 "straight"
      received <- takeMVar result
      pure { handed, received }
    taken `shouldEqual` { handed: true, received: Just "straight" }
