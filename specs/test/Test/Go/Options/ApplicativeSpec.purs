module Test.Go.Options.ApplicativeSpec
  ( spec
  , child
  ) where

import Prelude

import Data.Either (either)
import Data.Maybe (Maybe(..))
import Data.Newtype (un)
import Effect (Effect)
import Effect.Aff (Aff)
import Effect.Class (liftEffect)
import Effect.Exception (throw)
import Go.FilePath (FilePath(..))
import Go.OS (Arg(..), EnvName(..), EnvValue(..), ExitCode(..))
import Go.OS as OS
import Go.OS.Exec (Environment(..), Program(..), command)
import Go.OS.Exec as Exec
import Go.OS.Stdio (writeStdout)
import ExitCodes as ExitCodes
import Go.Options.Applicative (InfoMod, Parser, ParserInfo, customExecParser, execParser, failureCode, fullDesc, header, help, helper, info, infoOption, int, long, metavar, option, prefs, progDesc, progName, short, showDefault, showHelpOnEmpty, strArgument, switch, value, (<**>))
import Test.Spec (Spec, describe, it)
import Test.Spec.Assertions (shouldEqual)

spec :: Spec Unit
spec = describe "Go.Options.Applicative" do
  it "parses the program's arguments" do
    output <- greet [ "Ada", "--times", "3", "--loud" ]
    output `shouldEqual` { stdout: "{ loud: true, name: \"Ada\", times: 3 }", stderr: "", exitCode: ExitCode 0 }

  it "prints the help to standard output and exits with 0" do
    output <- greet [ "--help" ]
    output `shouldEqual` { stdout: helpText, stderr: "", exitCode: ExitCode 0 }

  it "prints an info option, such as the version, and exits with 0" do
    output <- greet [ "--version" ]
    output `shouldEqual` { stdout: "greet 1.0\n", stderr: "", exitCode: ExitCode 0 }

  it "prints what's missing and the usage to standard error and exits with 1" do
    output <- greet []
    output `shouldEqual` { stdout: "", stderr: missingName, exitCode: ExitCode 1 }

  it "says which option it doesn't know" do
    output <- greet [ "Ada", "--lound" ]
    output `shouldEqual` { stdout: "", stderr: unknownOption, exitCode: ExitCode 1 }

  it "says which value it can't read" do
    output <- greet [ "Ada", "-n", "often" ]
    output `shouldEqual` { stdout: "", stderr: unreadableTimes, exitCode: ExitCode 1 }

  it "takes preferences and a failure code of its own" do
    output <- asChild "optparse custom" []
    output `shouldEqual` { stdout: "", stderr: helpText, exitCode: ExitCode 64 }

greet :: Array String -> Aff Output
greet = asChild "optparse"

-- | The help, as JavaScript's optparse prints it for a program of this name.
helpText :: String
helpText = "greet - a greeting\n\n" <> usage <> """
Available options:
  NAME                     Who to greet
  -n,--times N             How often (default: 1)
  --loud                   Shout it
  -h,--help                Show this help text
  --version                Print the version
"""

missingName :: String
missingName = "Missing: NAME\n\n" <> usage

unknownOption :: String
unknownOption = "Invalid option `--lound'\n\n" <> usage

unreadableTimes :: String
unreadableTimes = "option -n: Can't parse as Int: `\"often\"`\n\n" <> usage

usage :: String
usage = "Usage: " <> progName <> " NAME [-n|--times N] [--loud] [--version]\n  Greets someone\n"

type Output = { stdout :: String, stderr :: String, exitCode :: ExitCode }

type Greeting = { name :: String, times :: Int, loud :: Boolean }

greeting :: Parser Greeting
greeting = ado
  name <- strArgument (metavar "NAME" <> help "Who to greet")
  times <- option int (long "times" <> short 'n' <> metavar "N" <> value 1 <> showDefault <> help "How often")
  loud <- switch (long "loud" <> help "Shout it")
  in { name, times, loud }

greetingInfo :: ParserInfo Greeting
greetingInfo = greetingInfoWith mempty

greetingInfoWith :: InfoMod Greeting -> ParserInfo Greeting
greetingInfoWith extra = info (greeting <**> helper <**> version) (fullDesc <> header "greet - a greeting" <> progDesc "Greets someone" <> extra)
  where
  version = infoOption "greet 1.0" (long "version" <> help "Print the version")

childMode :: EnvName
childMode = EnvName "GO_SPEC_CHILD"

asChild :: String -> Array String -> Aff Output
asChild mode arguments = liftEffect do
  binary <- OS.executable >>= either (throw <<< show) pure
  let runChild = (command (Program (un FilePath binary)) (map Arg arguments)) { environment = Inherited [ { name: childMode, value: EnvValue mode } ] }
  output <- Exec.run runChild >>= either (throw <<< show) pure
  pure { stdout: output.stdout, stderr: output.stderr, exitCode: output.exitCode }

child :: Effect Boolean
child = OS.lookupEnv childMode >>= case _ of
  Just (EnvValue "optparse") -> do
    parsed <- execParser greetingInfo
    void (writeStdout (show parsed))
    pure true
  Just (EnvValue "optparse custom") -> do
    parsed <- customExecParser (prefs showHelpOnEmpty) (greetingInfoWith (failureCode ExitCodes.CLIUsageError))
    void (writeStdout (show parsed))
    pure true
  _ -> pure false
