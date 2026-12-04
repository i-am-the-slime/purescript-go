module Test.Go.OS.ExecSpec where

import Prelude

import Data.Array as Array
import Data.DateTime.Instant (diff)
import Data.Either (Either(..), either)
import Data.Maybe (Maybe(..))
import Control.Monad.Rec.Class (forever)
import Effect.Aff (Aff, Milliseconds(..), delay, forkAff, killFiber)
import Effect.Class (liftEffect)
import Effect.Exception (error, throw)
import Effect.Now (now)
import Effect.Ref as Ref
import Go.FilePath (FilePath(..))
import Go.IO (IO, throwIO, toAff)
import Go.IO.Async (mapConcurrently, replicateConcurrently)
import Go.OS (Arg(..), EnvName(..), EnvValue(..), ExitCode(..))
import Go.OS.Exec (Environment(..), ExecError(..), Output, Program(..), Sink(..), Stdin(..), command)
import Go.OS.Exec as Exec
import Data.Tuple.Nested ((/\))
import Test.Go.Ticker (ticksWhile)
import Test.Spec (Spec, describe, it)
import Test.Spec.Assertions (fail, shouldEqual, shouldSatisfy)

spec :: Spec Unit
spec = describe "Go.OS.Exec" do
  it "collects standard output" do
    output <- ran (command (Program "echo") [ Arg "hello", Arg "go" ])
    output.stdout `shouldEqual` "hello go\n"
    output.exitCode `shouldEqual` ExitCode 0
    output.signal `shouldEqual` ""

  it "feeds standard input" do
    output <- ran ((command (Program "tr") [ Arg "a-z", Arg "A-Z" ]) { stdin = Text "shout\n" })
    output.stdout `shouldEqual` "SHOUT\n"

  it "runs in the given directory" do
    output <- ran ((command (Program "pwd") []) { dir = Just (FilePath "/") })
    output.stdout `shouldEqual` "/\n"

  it "returns a non-zero exit code and standard error as output" do
    output <- ran (command (Program "sh") [ Arg "-c", Arg "echo oops >&2; exit 3" ])
    output.stderr `shouldEqual` "oops\n"
    output.exitCode `shouldEqual` ExitCode 3

  it "adds variables to the inherited environment" do
    let variable = { name: EnvName "GO_EXEC_SPEC", value: EnvValue "added" }
    output <- ran ((command (Program "sh") [ Arg "-c", Arg "echo $GO_EXEC_SPEC ${PATH:+has-path}" ]) { environment = Inherited [ variable ] })
    output.stdout `shouldEqual` "added has-path\n"

  it "runs with only the given environment" do
    let variable = { name: EnvName "GO_EXEC_SPEC", value: EnvValue "alone" }
    output <- ran ((command (Program "sh") [ Arg "-c", Arg "echo $GO_EXEC_SPEC ${HOME:-no-home}" ]) { environment = Only [ variable ] })
    output.stdout `shouldEqual` "alone no-home\n"

  it "runs an interactive program and returns its exit code" do
    liftEffect (Exec.runInteractive (command (Program "sh") [ Arg "-c", Arg "exit 4" ])) >>= case _ of
      Right code -> code `shouldEqual` ExitCode 4
      Left error -> fail (show error)

  it "lets other fibers run while run waits for the program" do
    output /\ ticks <- ticksWhile (ran (command (Program "sleep") [ Arg "0.5" ]))
    output.exitCode `shouldEqual` ExitCode 0
    ticks `shouldSatisfy` (_ >= 5)

  it "lets other fibers run while runInteractive waits for the program" do
    code /\ ticks <- ticksWhile (Exec.runInteractive (command (Program "sleep") [ Arg "0.5" ]) # liftEffect)
    either show show code `shouldEqual` show (ExitCode 0)
    ticks `shouldSatisfy` (_ >= 5)

  it "lets other fibers run while the deprecated runAff waits" do
    ticks <- Ref.new 0 # liftEffect
    ticker <- forkAff $ forever do
      delay (Milliseconds 10.0)
      Ref.modify_ (_ + 1) ticks # liftEffect
    output <- ranAff (command (Program "sleep") [ Arg "0.2" ])
    killFiber (error "done") ticker
    counted <- Ref.read ticks # liftEffect
    output.exitCode `shouldEqual` ExitCode 0
    (counted > 5) `shouldEqual` true

  it "sends standard error to this program's own when asked" do
    output <- ranAff ((command (Program "sh") [ Arg "-c", Arg "echo out; echo err >&2" ]) { stderr = Parent })
    output.stdout `shouldEqual` "out\n"
    output.stderr `shouldEqual` ""

  it "starts a program, kills it, and waits for it" do
    output <- toAff do
      process <- Exec.start (command (Program "sleep") [ Arg "10" ]) # liftEffect >>= orThrow
      killed <- Exec.kill process # liftEffect
      either show (const "killed") killed `shouldEqual` "killed"
      Exec.wait process >>= orThrow
    output.exitCode `shouldEqual` ExitCode (-1)
    output.signal `shouldEqual` "SIGKILL"

  it "blocks only the waiting thread, so programs waited for on two threads overlap" do
    started <- now # liftEffect
    outputs <- toAff (mapConcurrently sleptFor [ "0.3", "0.3" ])
    finished <- now # liftEffect
    map _.exitCode outputs `shouldEqual` [ ExitCode 0, ExitCode 0 ]
    (diff finished started :: Milliseconds) `shouldSatisfy` (_ < Milliseconds 550.0)

  it "gives every thread that waits for the same program the same output" do
    outputs <- toAff do
      process <- Exec.start (command (Program "echo") [ Arg "once" ]) # liftEffect >>= orThrow
      replicateConcurrently 4 (Exec.wait process >>= orThrow)
    map _.stdout outputs `shouldEqual` Array.replicate 4 "once\n"

  it "still waits in Aff with the deprecated waitAff" do
    process <- Exec.start (command (Program "echo") [ Arg "compat" ]) # liftEffect >>= either (liftEffect <<< throw <<< show) pure
    output <- Exec.waitAff process >>= either (liftEffect <<< throw <<< show) pure
    output.stdout `shouldEqual` "compat\n"

  it "reports a program that is not on the PATH from runAff" do
    Exec.runAff (command (Program "no-such-program-anywhere") []) >>= case _ of
      Left (ProgramNotFound program) -> program `shouldEqual` Program "no-such-program-anywhere"
      other -> fail ("expected ProgramNotFound, got " <> either show (_.stdout) other)

  it "reports a program that is not on the PATH" do
    liftEffect (Exec.run (command (Program "no-such-program-anywhere") [])) >>= case _ of
      Left (ProgramNotFound program) -> program `shouldEqual` Program "no-such-program-anywhere"
      other -> fail ("expected ProgramNotFound, got " <> either show (_.stdout) other)

ranAff :: Exec.Command -> Aff Output
ranAff cmd = Exec.runAff cmd >>= either (liftEffect <<< throw <<< show) pure

ran :: Exec.Command -> Aff Output
ran cmd = liftEffect (Exec.run cmd) >>= either (liftEffect <<< throw <<< show) pure

sleptFor :: String -> IO Output
sleptFor seconds = do
  process <- Exec.start (command (Program "sleep") [ Arg seconds ]) # liftEffect >>= orThrow
  Exec.wait process >>= orThrow

orThrow :: forall error a. Show error => Either error a -> IO a
orThrow = either (throwIO <<< error <<< show) pure
