module Test.Go.OS.SignalSpec
  ( spec
  , child
  ) where

import Prelude

import Data.Either (either)
import Data.Maybe (Maybe(..))
import Data.Newtype (un)
import Data.Time.Duration (Milliseconds(..))
import Data.Tuple.Nested ((/\))
import Effect (Effect)
import Effect.Aff (Aff, delay, forkAff, joinFiber, killFiber, launchAff_)
import Effect.Class (liftEffect)
import Effect.Exception (error, throw)
import Effect.Ref as Ref
import Go.FilePath (FilePath(..))
import Go.IO (threadDelay, toAff)
import Go.IO.Context (Cancellation(..), background, cancel, withCancel)
import Go.IO.Context.Aff (awaitDone)
import Go.IO.IORef (modifyIORef, newIORef, readIORef)
import Go.IO.MVar (newEmptyMVar, putMVar, takeMVar)
import Go.OS (EnvName(..), EnvValue(..), ExitCode(..))
import Go.OS as OS
import Go.OS.Exec (Environment(..), Program(..), command)
import Go.OS.Exec as Exec
import Go.OS.Signal (Shutdown(..), Signal(..), awaitSignal, awaitSignalAff, awaitSignalWith, notifyContext, onSignal, raise, shutdownGracefully, shutdownGracefullyAff, stopGracefully, stopGracefullyAff, stopListening)
import Go.OS.Stdio (writeStdout)
import Test.Spec (Spec, describe, it)
import Test.Spec.Assertions (shouldEqual, shouldNotEqual)

spec :: Spec Unit
spec = describe "Go.OS.Signal" do
  it "resumes a fiber with the signal that arrived, of the ones it waits for" do
    waiting <- forkAff (awaitSignalAff [ User2, User1 ])
    raise User1 # liftEffect
    received <- joinFiber waiting
    received `shouldEqual` User1

  it "blocks a thread until the signal arrives" do
    caught <- surviving do
      waiting <- forkAff (toAff (awaitSignal [ Hangup ]))
      raiseEvery Hangup (joinFiber waiting)
    caught `shouldEqual` Hangup

  it "gives up waiting once the context is done" do
    stopped <- toAff do
      context /\ stop <- withCancel background
      cancel stop
      awaitSignalWith context [ User1 ]
    stopped `shouldEqual` Nothing

  it "runs the handler for every signal, one after the other, until it stops listening" do
    seen <- toAff (newIORef [])
    handled <- toAff newEmptyMVar
    listening <- onSignal [ User1, User2 ] (\signal -> modifyIORef seen (_ <> [ signal ]) *> putMVar handled unit) # liftEffect
    raise User1 # liftEffect
    toAff (takeMVar handled)
    raise User2 # liftEffect
    toAff (takeMVar handled)
    stopListening listening # liftEffect
    toAff (readIORef seen) >>= shouldEqual [ User1, User2 ]

  it "ends a context once the signal arrives, as signal.NotifyContext" do
    context /\ _ <- toAff (notifyContext [ User2 ] background)
    raise User2 # liftEffect
    reason <- awaitDone context
    reason `shouldEqual` Cancelled

  it "stops listening once the waiting fiber is killed, so the signal ends the program again" do
    output <- asChild "killed listener"
    output.stdout `shouldEqual` "killed;"
    output.exitCode `shouldNotEqual` ExitCode 0

  it "shuts down gracefully once Ctrl-C comes, and runs the stop action to its end" do
    stopped <- Ref.new false # liftEffect
    outcome <- surviving do
      shutting <- forkAff (toAff (shutdownGracefully (Milliseconds 5000.0) (Ref.write true stopped # liftEffect)))
      raiseEvery Interrupt (joinFiber shutting)
    outcome `shouldEqual` Stopped Interrupt
    Ref.read stopped # liftEffect >>= shouldEqual true

  it "stops waiting for the stop action once the grace period ran out" do
    outcome <- toAff (stopGracefully (Milliseconds 50.0) (threadDelay (Milliseconds 5000.0)) Terminate)
    outcome `shouldEqual` GraceExpired Terminate

  it "stops waiting for the stop action once a second signal comes" do
    outcome <- surviving do
      stopping <- forkAff (toAff (stopGracefully (Milliseconds 5000.0) (threadDelay (Milliseconds 5000.0)) Interrupt))
      raiseEvery Terminate (joinFiber stopping)
    outcome `shouldEqual` Forced Interrupt Terminate

  it "shuts down gracefully in Aff once Ctrl-C comes" do
    outcome <- surviving do
      shutting <- forkAff (shutdownGracefullyAff (Milliseconds 5000.0) (pure unit))
      raiseEvery Interrupt (joinFiber shutting)
    outcome `shouldEqual` Stopped Interrupt

  it "kills a stop action in Aff that outlasts the grace period" do
    stopActionEnded <- Ref.new false # liftEffect
    outcome <- stopGracefullyAff (Milliseconds 50.0) (delay (Milliseconds 300.0) *> (Ref.write true stopActionEnded # liftEffect)) Terminate
    delay (Milliseconds 400.0)
    outcome `shouldEqual` GraceExpired Terminate
    Ref.read stopActionEnded # liftEffect >>= shouldEqual false

-- | Runs the test with a listener of its own for every signal these specs send, so one that
-- | arrives while nothing else waits for it doesn't end the specs. It keeps listening a moment
-- | longer, for a signal still on its way.
surviving :: forall a. Aff a -> Aff a
surviving test = do
  listening <- onSignal [ Interrupt, Terminate, Hangup ] (\_ -> pure unit) # liftEffect
  result <- test
  delay (Milliseconds 50.0)
  stopListening listening # liftEffect
  pure result

-- | Sends the signal every 10 ms until the `Aff` is done, for code that starts waiting for it at
-- | some point.
raiseEvery :: forall a. Signal -> Aff a -> Aff a
raiseEvery signal waiting = do
  raising <- forkAff raiseForever
  result <- waiting
  killFiber (error "done") raising
  pure result
  where
  raiseForever = (raise signal # liftEffect) *> delay (Milliseconds 10.0) *> raiseForever

childMode :: EnvName
childMode = EnvName "GO_SPEC_CHILD"

asChild :: String -> Aff Exec.Output
asChild mode = liftEffect do
  binary <- OS.executable >>= either (throw <<< show) pure
  let runChild = (command (Program (un FilePath binary)) []) { environment = Inherited [ { name: childMode, value: EnvValue mode } ] }
  Exec.run runChild >>= either (throw <<< show) pure

child :: Effect Boolean
child = OS.lookupEnv childMode >>= case _ of
  Just (EnvValue "killed listener") -> launchAff_ killedListener $> true
  _ -> pure false
  where
  killedListener = do
    waiting <- forkAff (awaitSignalAff [ Hangup ])
    killFiber (error "no longer") waiting
    void (writeStdout "killed;" # liftEffect)
    raise Hangup # liftEffect
    delay (Milliseconds 500.0)
    void (writeStdout "survived" # liftEffect)
