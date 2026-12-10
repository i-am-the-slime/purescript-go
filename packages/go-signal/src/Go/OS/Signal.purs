-- | Go's `os/signal`: wait for Ctrl-C or `kill`, and shut down gracefully when one comes.
-- |
-- | `Interrupt`, `Terminate` and `Hangup` end a Go program, and `Quit` ends it with a dump of its
-- | goroutines; Go ignores `User1` and `User2`. While something waits for or listens to a signal,
-- | Go hands it over instead. Once nothing does any more, the signal does what it did before, so a
-- | second Ctrl-C still gets through.
module Go.OS.Signal
  ( Signal(..)
  , Listening
  , Shutdown(..)
  , terminationSignals
  , awaitSignal
  , awaitSignalWith
  , awaitSignalAff
  , onSignal
  , stopListening
  , raise
  , notifyContext
  , shutdownGracefully
  , stopGracefully
  , shutdownGracefullyAff
  , stopGracefullyAff
  ) where

import Prelude

import Control.Alt ((<|>))
import Control.Parallel (parallel, sequential)
import Data.Either (Either(..))
import Data.Maybe (Maybe(..), maybe)
import Data.Time.Duration (Milliseconds)
import Data.Tuple.Nested (type (/\), (/\))
import Effect (Effect)
import Effect.Aff (Aff, delay, effectCanceler, makeAff)
import Go.IO (threadDelayWith)
import Go.IO.Context (CancelContext, Context, background, cancel, withCancel)
import Go.IO.Internal (IO(..))

-- | The signals a program usually handles.
data Signal
  = Interrupt
  | Terminate
  | Hangup
  | Quit
  | User1
  | User2

derive instance Eq Signal

instance Show Signal where
  show = case _ of
    Interrupt -> "Interrupt"
    Terminate -> "Terminate"
    Hangup -> "Hangup"
    Quit -> "Quit"
    User1 -> "User1"
    User2 -> "User2"

-- | What `onSignal` returns, to stop it with `stopListening`.
foreign import data Listening :: Type

-- | How `shutdownGracefully` went, starting with the signal that started it.
data Shutdown
  = Stopped Signal
  | GraceExpired Signal
  | Forced Signal Signal

derive instance Eq Shutdown

instance Show Shutdown where
  show = case _ of
    Stopped signal -> "(Stopped " <> show signal <> ")"
    GraceExpired signal -> "(GraceExpired " <> show signal <> ")"
    Forced first second -> "(Forced " <> show first <> " " <> show second <> ")"

-- | Ctrl-C and `kill`'s default: what asks a service to stop.
terminationSignals :: Array Signal
terminationSignals = [ Interrupt, Terminate ]

-- | Blocks the thread until one of the signals arrives, and returns it, as receiving from
-- | `signal.Notify`'s channel does.
awaitSignal :: Array Signal -> IO Signal
awaitSignal signals = IO (awaitImpl signals toOSSignal)

foreign import awaitImpl :: Array Signal -> (Signal -> OSSignal) -> Effect Signal

-- | `awaitSignal` that gives up with `Nothing` once the context is done.
awaitSignalWith :: Context -> Array Signal -> IO (Maybe Signal)
awaitSignalWith context signals = IO (awaitWithImpl context signals toOSSignal Nothing Just)

foreign import awaitWithImpl
  :: forall r. Context -> Array Signal -> (Signal -> OSSignal) -> r -> (Signal -> r) -> Effect r

-- | Waits in the fiber until one of the signals arrives. Other fibers run meanwhile, and the
-- | program keeps running for it. Killing the fiber stops listening.
awaitSignalAff :: Array Signal -> Aff Signal
awaitSignalAff signals = makeAff \resolve -> do
  listening <- awaitAffImpl signals toOSSignal (received resolve)
  pure (effectCanceler (stopListening listening))
  where
  received resolve signal = IO (resolve (Right signal))

foreign import awaitAffImpl :: Array Signal -> (Signal -> OSSignal) -> (Signal -> IO Unit) -> Effect Listening

-- | Runs the handler for each of the signals that arrives, one after the other, on a thread of
-- | its own, until `stopListening`. Listening alone doesn't keep the program running, as in Node.
-- | An exception the handler throws ends the program.
onSignal :: Array Signal -> (Signal -> IO Unit) -> Effect Listening
onSignal signals handler = onSignalImpl signals toOSSignal handler

foreign import onSignalImpl :: Array Signal -> (Signal -> OSSignal) -> (Signal -> IO Unit) -> Effect Listening

stopListening :: Listening -> Effect Unit
stopListening = stopListeningImpl

foreign import stopListeningImpl :: Listening -> Effect Unit

-- | Sends the signal to this program, as `kill -s` with its own process id would. It arrives
-- | soon after, not before this returns. Unless something waits for or listens to it, it does
-- | what it does to a Go program, which for Ctrl-C is to end it.
raise :: Signal -> Effect Unit
raise signal = raiseImpl (toOSSignal signal)

foreign import raiseImpl :: OSSignal -> Effect Unit

-- | Go's `signal.NotifyContext`: a child of the context that is done once one of the signals
-- | arrives. `cancel` it to stop listening.
notifyContext :: Array Signal -> Context -> IO (Context /\ CancelContext)
notifyContext signals parent = IO (notifyContextImpl (/\) parent signals toOSSignal)

foreign import notifyContextImpl
  :: (Context -> CancelContext -> Context /\ CancelContext)
  -> Context
  -> Array Signal
  -> (Signal -> OSSignal)
  -> Effect (Context /\ CancelContext)

-- | Blocks the thread until Ctrl-C or `kill`, then runs `stop`, such as `Go.Net.HTTP.shutdown`
-- | of your server. It returns once `stop` is done, the grace period ran out, or a second signal
-- | came, whichever is first. Go can't stop a thread, so in the last two cases `stop` keeps going;
-- | `exit` if you'd rather not wait for it.
shutdownGracefully :: Milliseconds -> IO Unit -> IO Shutdown
shutdownGracefully grace stop = awaitSignal terminationSignals >>= stopGracefully grace stop

-- | The second half of `shutdownGracefully`, for when the first signal came some other way:
-- | runs `stop`, and returns once it's done, the grace period ran out, or Ctrl-C or `kill` came.
stopGracefully :: Milliseconds -> IO Unit -> Signal -> IO Shutdown
stopGracefully grace stop first = do
  race /\ endRace <- withCancel background
  outcome <- sequential (stopping <|> graceRunningOut race <|> secondSignal race)
  cancel endRace
  pure outcome
  where
  stopping = parallel (stop $> Stopped first)
  -- Once the race is over, its context is done, and the two losers give up; their results are
  -- dropped.
  graceRunningOut race = parallel (threadDelayWith race grace $> GraceExpired first)
  secondSignal race = parallel (awaitSignalWith race terminationSignals <#> maybe (Stopped first) (Forced first))

-- | `shutdownGracefully` for `Aff`: waits for Ctrl-C or `kill`, then runs `stop`, such as
-- | yoga-go-http-om's `closeAff`. Should the grace period run out or a second signal come first,
-- | it kills `stop`.
shutdownGracefullyAff :: Milliseconds -> Aff Unit -> Aff Shutdown
shutdownGracefullyAff grace stop = awaitSignalAff terminationSignals >>= stopGracefullyAff grace stop

-- | `stopGracefully` for `Aff`, which kills `stop` should the grace period run out or a signal
-- | come first.
stopGracefullyAff :: Milliseconds -> Aff Unit -> Signal -> Aff Shutdown
stopGracefullyAff grace stop first = sequential (stopping <|> graceRunningOut <|> secondSignal)
  where
  stopping = parallel (stop $> Stopped first)
  graceRunningOut = parallel (delay grace $> GraceExpired first)
  secondSignal = parallel (Forced first <$> awaitSignalAff terminationSignals)

-- | Go's `os.Signal`.
foreign import data OSSignal :: Type

toOSSignal :: Signal -> OSSignal
toOSSignal = case _ of
  Interrupt -> interruptSignal
  Terminate -> terminateSignal
  Hangup -> hangupSignal
  Quit -> quitSignal
  User1 -> user1Signal
  User2 -> user2Signal

foreign import interruptSignal :: OSSignal
foreign import terminateSignal :: OSSignal
foreign import hangupSignal :: OSSignal
foreign import quitSignal :: OSSignal
foreign import user1Signal :: OSSignal
foreign import user2Signal :: OSSignal
