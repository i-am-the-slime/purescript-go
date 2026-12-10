module Test.Go.IO.ContextAffSpec
  ( spec
  ) where

import Prelude

import Data.Either (Either(..))
import Data.Maybe (Maybe(..))
import Data.Time.Duration (Milliseconds(..))
import Data.Tuple.Nested ((/\))
import Effect.Aff (delay, forkAff, joinFiber, killFiber, never)
import Effect.Aff.AVar as AVar
import Effect.Class (liftEffect)
import Effect.Exception (error)
import Go.IO (threadDelayWith, toAff)
import Go.IO.Context (Cancellation(..), background, cancel, err, isCancelled, withCancel)
import Go.IO.Context.Aff (awaitDone, untilDone, withCancelAff, withTimeoutAff)
import Test.Spec (Spec, describe, it)
import Test.Spec.Assertions (shouldEqual)

spec :: Spec Unit
spec = describe "Go.IO.Context.Aff" do
  it "cancels the context once the Aff is done" do
    context <- withCancelAff background pure
    toAff (err context) >>= shouldEqual (Just Cancelled)

  it "leaves the context running while the Aff runs" do
    running <- withCancelAff background \context -> toAff (isCancelled context)
    running `shouldEqual` false

  it "cancels the context once the fiber is killed, which stops a Go wait on it" do
    handedOut <- AVar.empty
    working <- forkAff (withCancelAff background \context -> AVar.put context handedOut *> never)
    context <- AVar.take handedOut
    waiting <- forkAff (toAff (threadDelayWith context (Milliseconds 10_000.0)))
    killFiber (error "no longer needed") working
    slept <- joinFiber waiting
    slept `shouldEqual` false
    toAff (err context) >>= shouldEqual (Just Cancelled)

  it "ends the context by itself once the timeout passed" do
    reason <- withTimeoutAff (Milliseconds 20.0) background awaitDone
    reason `shouldEqual` DeadlineExceeded

  it "says the context was cancelled" do
    context /\ stop <- toAff (withCancel background)
    _ <- forkAff (delay (Milliseconds 10.0) *> toAff (cancel stop))
    reason <- awaitDone context
    reason `shouldEqual` Cancelled

  it "kills the Aff once the context is done first" do
    outcome <- withTimeoutAff (Milliseconds 20.0) background \context ->
      untilDone context (delay (Milliseconds 5000.0) $> "finished")
    outcome `shouldEqual` Left DeadlineExceeded

  it "returns what the Aff gave when it is done first, and stops waiting for the context" do
    outcome <- untilDone background (delay (Milliseconds 10.0) $> "finished")
    outcome `shouldEqual` Right "finished"
