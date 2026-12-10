module Main where

import Prelude

import Data.Either (Either(..))
import Data.Int (toNumber)
import Data.Newtype (un)
import Data.Time.Duration (Milliseconds(..))
import Effect (Effect)
import Effect.Class (liftEffect)
import Go.IO (IO, launchIO_, threadDelay)
import Go.Log.Slog (Format(..), Level(..), Logger, defaultOptions)
import Go.Log.Slog as Log
import Go.Net.HTTP (Address(..), Path(..), Request, Response)
import Go.Net.HTTP as HTTP
import Go.OS (ExitCode(..))
import Go.OS as OS
import Go.OS.Signal (Shutdown(..), shutdownGracefully)
import Go.Options.Applicative (Parser, ParserInfo, execParser, flag, fullDesc, header, help, helper, info, int, long, metavar, option, progDesc, short, showDefault, showDefaultWith, strOption, switch, value, (<**>))

type Settings = { address :: Address, format :: Format, verbose :: Boolean, grace :: Milliseconds }

main :: Effect Unit
main = do
  settings <- execParser commandLine
  logger <- Log.newLogger (defaultOptions { format = settings.format, level = if settings.verbose then Debug else Info })
  launchIO_ (serve logger settings)

-- | Serves until Ctrl-C or `kill`, then answers the requests in flight before it exits.
serve :: Logger -> Settings -> IO Unit
serve logger settings = HTTP.start settings.address (answer logger) # liftEffect >>= case _ of
  Left failure -> do
    Log.error logger "could not listen" { address: un Address settings.address, error: failure }
    OS.exit (ExitCode 1) # liftEffect
  Right server -> do
    Log.info logger "listening" { address: un Address (HTTP.serverAddress server) }
    outcome <- shutdownGracefully settings.grace (HTTP.shutdown server)
    reportAndExit logger outcome

reportAndExit :: Logger -> Shutdown -> IO Unit
reportAndExit logger = case _ of
  Stopped signal -> Log.info logger "stopped" { signal: show signal }
  GraceExpired signal -> do
    Log.warn logger "requests still running after the grace period" { signal: show signal }
    OS.exit (ExitCode 1) # liftEffect
  Forced first second -> do
    Log.warn logger "stopped without waiting for the requests" { first: show first, second: show second }
    OS.exit (ExitCode 130) # liftEffect

-- | `/slow` takes two seconds, long enough to press Ctrl-C while it runs.
answer :: Logger -> Request -> IO Response
answer logger request = do
  Log.debug logger "request" { method: un HTTP.Method (HTTP.method request), path: un Path (HTTP.path request) }
  case HTTP.path request of
    Path "/slow" -> threadDelay (Milliseconds 2000.0) $> HTTP.ok "slept well\n"
    Path "/" -> pure (HTTP.ok "moin\n")
    _ -> pure HTTP.notFound

commandLine :: ParserInfo Settings
commandLine = info (flags <**> helper) (fullDesc <> header "tiny-service - says moin over HTTP" <> progDesc "Serves until Ctrl-C, then finishes the requests in flight.")

flags :: Parser Settings
flags = ado
  address <- strOption (long "address" <> short 'a' <> metavar "HOST:PORT" <> value ":8080" <> showDefaultWith identity <> help "Where to listen")
  format <- flag Text JSON (long "json" <> help "Log JSON instead of text")
  verbose <- switch (long "verbose" <> short 'v' <> help "Log every request")
  grace <- option int (long "grace" <> metavar "MS" <> value 5000 <> showDefault <> help "How long to wait for requests in flight")
  in { address: Address address, format, verbose, grace: Milliseconds (toNumber grace) }
