-- | [optparse](https://pursuit.purescript.org/packages/purescript-optparse) for Go: everything
-- | `Options.Applicative` has, with `execParser`, `customExecParser` and `handleParseResult`
-- | reading the arguments, writing and exiting with Go's `os` instead of Node's `process`. Import
-- | this module in place of `Options.Applicative` and nothing else changes.
module Go.Options.Applicative
  ( module Options.Applicative
  , execParser
  , customExecParser
  , handleParseResult
  , progName
  ) where

import Prelude

import Data.Enum (fromEnum)
import Data.Newtype (un)
import Data.Tuple.Nested ((/\))
import Effect (Effect)
import ExitCodes as ExitCode
import Go.OS (Arg(..), ExitCode(..))
import Go.OS as OS
import Go.OS.Stdio (writeStderr, writeStdout)
import Options.Applicative hiding (execParser, customExecParser, handleParseResult)
import Options.Applicative (CompletionResult(..), ParserInfo, ParserPrefs, ParserResult(..), defaultPrefs, execParserPure, renderFailure)

-- | Parses the program's arguments. On `--help` it prints the help and exits with 0, on a mistake
-- | it prints what's wrong to standard error and exits with the parser's failure code, 1 unless
-- | `failureCode` says otherwise.
execParser :: forall a. ParserInfo a -> Effect a
execParser = customExecParser defaultPrefs

-- | `execParser` with preferences, such as `showHelpOnEmpty`.
customExecParser :: forall a. ParserPrefs -> ParserInfo a -> Effect a
customExecParser preferences description = do
  arguments <- OS.args
  handleParseResult (execParserPure preferences description (map (un Arg) arguments))

-- | What `execParser` does with the result of `execParserPure`: the parsed value, or the help, an
-- | error or a completion printed and the program ended.
handleParseResult :: forall a. ParserResult a -> Effect a
handleParseResult = case _ of
  Success parsed -> pure parsed
  Failure failure -> do
    let message /\ exitCode = renderFailure failure progName
    void (if exitCode == ExitCode.Success then writeStdout (message <> "\n") else writeStderr (message <> "\n"))
    OS.exit (ExitCode (fromEnum exitCode))
  CompletionInvoked (CompletionResult completion) -> do
    script <- completion.execCompletion progName
    void (writeStdout script)
    OS.exit (ExitCode 0)

-- | The name the program was started by, without its directory, as help and errors show it.
foreign import progName :: String
