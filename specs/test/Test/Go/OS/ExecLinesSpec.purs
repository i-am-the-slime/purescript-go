module Test.Go.OS.ExecLinesSpec where

import Prelude

import Data.Array as Array
import Data.Either (Either(..), either)
import Data.Maybe (Maybe(..))
import Data.Tuple.Nested ((/\))
import Data.Traversable (sequence)
import Effect.Aff (Aff, Milliseconds(..))
import Effect.Class (liftEffect)
import Effect.Exception (throw)
import Go.FilePath (FilePath(..))
import Go.IO (forkIO, threadDelay, toAff)
import Go.OS (Arg(..))
import Go.OS.Exec (Program(..))
import Go.OS.Exec.Lines (Line(..), LineProcess, SpawnError(..))
import Go.OS.Exec.Lines as Lines
import Test.Go.Ticker (ticksWhile)
import Test.Spec (Spec, describe, it)
import Test.Spec.Assertions (fail, shouldEqual, shouldSatisfy)

spec :: Spec Unit
spec = describe "Go.OS.Exec.Lines" do
  it "answers each line sent with the line the program writes back" do
    process <- spawned (Program "sh") [ Arg "-c", Arg "while read line; do echo \"got $line\"; done" ] root
    sentFirst <- Lines.send process (Line "one") # liftEffect
    first <- receive process
    sentSecond <- Lines.send process (Line "zwei ü") # liftEffect
    second <- receive process
    Lines.stop process # liftEffect
    [ sentFirst, sentSecond ] `shouldEqual` [ true, true ]
    [ first, second ] `shouldEqual` [ Just (Line "got one"), Just (Line "got zwei ü") ]

  it "receives the lines the program writes, then Nothing once it exits" do
    process <- spawned (Program "printf") [ Arg "a\nb\r\nlast without a break" ] root
    lines <- sequence (Array.replicate 4 (receive process))
    lines `shouldEqual` [ Just (Line "a"), Just (Line "b"), Just (Line "last without a break"), Nothing ]

  it "runs the program in the directory" do
    process <- spawned (Program "pwd") [] root
    receive process >>= shouldEqual (Just (Line "/"))

  it "ends a waiting receive with Nothing when stopped" do
    process <- spawned (Program "sleep") [ Arg "10" ] root
    received <- toAff do
      _ <- forkIO (threadDelay (Milliseconds 100.0) *> (Lines.stop process # liftEffect))
      Lines.receive process
    received `shouldEqual` Nothing

  it "answers false to a send once the program is gone" do
    process <- spawned (Program "true") [] root
    _ <- receive process
    Lines.stop process # liftEffect
    sent <- Lines.send process (Line "anyone?") # liftEffect
    sent `shouldEqual` false

  it "lets other fibers run while receive waits for a line" do
    process <- spawned (Program "sh") [ Arg "-c", Arg "sleep 0.5; echo late" ] root
    received /\ ticks <- ticksWhile (receive process)
    received `shouldEqual` Just (Line "late")
    ticks `shouldSatisfy` (_ >= 5)

  it "reports a program that is not on the PATH" do
    Lines.spawn (Program "no-such-program-anywhere") [] root # liftEffect >>= case _ of
      Left (ProgramNotFound program) -> program `shouldEqual` Program "no-such-program-anywhere"
      other -> fail ("expected ProgramNotFound, got " <> either show (const "a process") other)

  it "reports a directory that does not exist" do
    Lines.spawn (Program "cat") [] missing # liftEffect >>= case _ of
      Left (DirectoryNotFound directory) -> directory `shouldEqual` missing
      other -> fail ("expected DirectoryNotFound, got " <> either show (const "a process") other)

  it "reports a program it may not run as a start failure" do
    Lines.spawn (Program "/") [] root # liftEffect >>= case _ of
      Left (StartFailed _) -> pure unit
      other -> fail ("expected StartFailed, got " <> either show (const "a process") other)
  where
  root = FilePath "/"
  missing = FilePath "/no/such/directory/anywhere"

spawned :: Program -> Array Arg -> FilePath -> Aff LineProcess
spawned program arguments directory =
  Lines.spawn program arguments directory # liftEffect >>= either (liftEffect <<< throw <<< show) pure

receive :: LineProcess -> Aff (Maybe Line)
receive process = toAff (Lines.receive process)
