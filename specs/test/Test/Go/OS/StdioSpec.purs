module Test.Go.OS.StdioSpec
  ( spec
  , child
  ) where

import Prelude

import Control.Parallel (parSequence)
import Data.Array as Array
import Data.Either (Either(..), either)
import Data.Foldable (sum)
import Data.String as String
import Data.String.CodeUnits (fromCharArray)
import Data.Maybe (Maybe(..))
import Data.Newtype (un)
import Effect (Effect)
import Effect.Aff (Aff, launchAff_)
import Effect.Class (liftEffect)
import Effect.Console (log)
import Effect.Exception (throw)
import Effect.Exception as Exception
import Go.Bytes as Bytes
import Data.Tuple.Nested ((/\))
import Go.Encoding.CSV (defaultReadOptions)
import Go.Encoding.CSV as CSV
import Go.FilePath (FilePath(..))
import Go.IO (launchIO_, throwIO)
import Go.IO.Async (concurrently)
import Go.OS (Arg(..), EnvName(..), EnvValue(..), ExitCode(..))
import Go.OS as OS
import Go.OS.Exec (Environment(..), Output, Program(..), Stdin(..), command)
import Go.OS.Exec as Exec
import Go.OS.Stdio as Stdio
import Test.Go.Ticker (ticksWhile)
import Test.Spec (Spec, describe, it)
import Test.Spec.Assertions (shouldEqual)

-- | The variable that makes the spec binary run as the child these specs pipe into.
childMode :: EnvName
childMode = EnvName "GO_SPEC_CHILD"

spec :: Spec Unit
spec = describe "Go.OS.Stdio" do
  it "reads standard input line by line, with or without a last line ending" do
    output <- asChild "lines" "one\r\ntwo\n\nthree"
    output.stdout `shouldEqual` "[one][two][][three]"

  it "reads all of standard input as bytes and writes them unchanged" do
    output <- asChild "bytes" "h\xFFFDi\n"
    output.stdout `shouldEqual` "h\xFFFDi\n"

  it "reads all of standard input as text and writes to standard error" do
    output <- asChild "text" "to stderr"
    output.stderr `shouldEqual` "to stderr"
    output.stdout `shouldEqual` ""

  it "reads standard input a piece at a time, whole characters only, until it ends" do
    output <- asChild "chunks" "größe ✓"
    output.stdout `shouldEqual` "größe ✓|end"

  it "hands each piece of standard input to one of two threads reading at once" do
    output <- asChild "two readers" manyCharacters
    output.stdout `shouldEqual` show (String.length manyCharacters)

  it "still reads a piece at a time in Aff with the deprecated readChunkAff, fibers sharing the input" do
    output <- asChild "two fibers" manyCharacters
    output.stdout `shouldEqual` show (String.length manyCharacters)

  it "lets other fibers run while forEachLine waits for the next line" do
    output <- asChildOfSlowInput "ticking lines"
    output.stdout `shouldEqual` "[one][two] ticked enough: true"

  it "lets other fibers run while readAll waits for the end of standard input" do
    output <- asChildOfSlowInput "ticking text"
    output.stdout `shouldEqual` "one\ntwo\n ticked enough: true"

  it "lets other fibers run while CSV.forEachStdinRecord waits for the next record" do
    output <- asChildOfSlowInput "ticking records"
    output.stdout `shouldEqual` "[\"one\"][\"two\"] ticked enough: true"

  it "sees a pipe, not a terminal" do
    output <- asChild "terminal" ""
    output.stdout `shouldEqual` "stdin false, stdout false"

  it "keeps writes in program order" do
    output <- asChild "order" ""
    output.stdout `shouldEqual` "a\nb\nc"

-- | Runs the spec binary itself as a child in the mode, with the input piped to it.
asChild :: String -> String -> Aff Output
asChild mode input = liftEffect do
  binary <- OS.executable >>= either (throw <<< show) pure
  let
    runChild = (command (Program (un FilePath binary)) [])
      { environment = Inherited [ { name: childMode, value: EnvValue mode } ], stdin = Text input }
  output <- Exec.run runChild >>= either (throw <<< show) pure
  unless (output.exitCode == ExitCode 0) (throw ("child failed: " <> output.stderr))
  pure output

-- | Runs the spec binary as a child in the mode, its standard input a line every 300 ms: `one`,
-- | then `two`.
asChildOfSlowInput :: String -> Aff Output
asChildOfSlowInput mode = liftEffect do
  binary <- OS.executable >>= either (throw <<< show) pure
  output <- Exec.run (slowlyPipedInto binary) >>= either (throw <<< show) pure
  unless (output.exitCode == ExitCode 0) (throw ("child failed: " <> output.stderr))
  pure output
  where
  slowlyPipedInto binary = (command (Program "sh") [ Arg "-c", Arg slowPipeline, Arg (un FilePath binary) ])
    { environment = Inherited [ { name: childMode, value: EnvValue mode } ] }
  slowPipeline = "(sleep 0.3; echo one; sleep 0.3; echo two) | \"$0\""

-- | What the child does in each mode, if this binary runs as one.
child :: Effect Boolean
child = OS.lookupEnv childMode >>= case _ of
  Just (EnvValue "lines") -> ran (Stdio.forEachLine \line -> void (Stdio.writeStdout ("[" <> line <> "]")))
  Just (EnvValue "bytes") -> ran (Stdio.readAllBytes >>= either (pure <<< Left) Stdio.writeStdoutBytes)
  Just (EnvValue "text") -> ran (Stdio.readAll >>= either (pure <<< Left) Stdio.writeStderr)
  Just (EnvValue "terminal") -> do
    stdin <- Stdio.stdinIsTerminal
    stdout <- Stdio.stdoutIsTerminal
    ran (Stdio.writeStdout ("stdin " <> show stdin <> ", stdout " <> show stdout))
  Just (EnvValue "ticking lines") -> launchAff_ (reportTicks (eachLine # liftEffect)) $> true
  Just (EnvValue "ticking text") -> launchAff_ (reportTicks (allText # liftEffect)) $> true
  Just (EnvValue "ticking records") -> launchAff_ (reportTicks (eachRecord # liftEffect)) $> true
  Just (EnvValue "chunks") -> launchIO_ echoChunks $> true
  Just (EnvValue "two readers") -> launchIO_ readTogether $> true
  Just (EnvValue "two fibers") -> launchAff_ readTogetherInAff $> true
  Just (EnvValue "order") -> do
    log "a"
    _ <- Stdio.writeStdout "b\n"
    ran (Stdio.writeStdoutBytes (Bytes.fromString "c"))
  _ -> pure false
  where
  ran action = action >>= either (throw <<< show) (const (pure true))
  eachLine = Stdio.forEachLine \line -> void (Stdio.writeStdout ("[" <> line <> "]"))
  allText = Stdio.readAll >>= either (pure <<< Left) Stdio.writeStdout
  eachRecord = CSV.forEachStdinRecord defaultReadOptions \record -> void (Stdio.writeStdout (show record))
  reportTicks :: forall error. Show error => Aff (Either error Unit) -> Aff Unit
  reportTicks reading = do
    read /\ ticks <- ticksWhile reading
    either (throw <<< show) pure read # liftEffect
    void (Stdio.writeStdout (" ticked enough: " <> show (ticks >= 5)) # liftEffect)
  echoChunks = Stdio.readChunk >>= case _ of
    Right (Just text) -> (Stdio.writeStdout text # liftEffect) *> echoChunks
    Right Nothing -> void (Stdio.writeStdout "|end" # liftEffect)
    Left error -> throwIO (Exception.error (show error))
  readTogether = do
    first /\ second <- concurrently (drain "") (drain "")
    void (Stdio.writeStdout (show (String.length first + String.length second)) # liftEffect)
  drain seen = Stdio.readChunk >>= case _ of
    Right (Just text) -> drain (seen <> text)
    Right Nothing -> pure seen
    Left error -> throwIO (Exception.error (show error))
  readTogetherInAff = do
    texts <- parSequence [ drainInAff "", drainInAff "" ]
    void (Stdio.writeStdout (show (sum (map String.length texts))) # liftEffect)
  drainInAff seen = Stdio.readChunkAff >>= case _ of
    Right (Just text) -> drainInAff (seen <> text)
    Right Nothing -> pure seen
    Left error -> throw (show error) # liftEffect

manyCharacters :: String
manyCharacters = fromCharArray (Array.replicate 50_000 'x')
