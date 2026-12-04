module Test.Go.Ticker (ticksWhile) where

import Prelude

import Control.Monad.Rec.Class (forever)
import Data.Tuple.Nested (type (/\), (/\))
import Effect.Aff (Aff, Milliseconds(..), delay, forkAff, killFiber)
import Effect.Class (liftEffect)
import Effect.Exception (error)
import Effect.Ref (Ref)
import Effect.Ref as Ref

-- | Runs the action while another fiber ticks every 50 ms, and says how often it ticked: a call
-- | that holds up every fiber while it waits leaves the count near zero.
ticksWhile :: forall a. Aff a -> Aff (a /\ Int)
ticksWhile action = do
  ticks <- Ref.new 0 # liftEffect
  ticker <- forkAff (forever (tickInto ticks))
  result <- action
  killFiber (error "done ticking") ticker
  counted <- Ref.read ticks # liftEffect
  pure (result /\ counted)
  where
  tickInto :: Ref Int -> Aff Unit
  tickInto ticks = do
    delay (Milliseconds 50.0)
    Ref.modify_ (_ + 1) ticks # liftEffect
