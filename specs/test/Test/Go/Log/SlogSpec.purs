module Test.Go.Log.SlogSpec
  ( spec
  , child
  ) where

import Prelude

import Data.Array as Array
import Data.DateTime.Instant (instant)
import Data.Either (either)
import Data.Maybe (Maybe(..), isJust)
import Data.Newtype (un)
import Data.String (Pattern(..), split)
import Data.String as String
import Data.Time.Duration (Milliseconds(..))
import Effect (Effect)
import Effect.Aff (Aff, launchAff_)
import Effect.Class (liftEffect)
import Effect.Exception (throw)
import Go.FilePath (FilePath(..))
import Go.IO (launchIO_)
import Go.Log.Slog (Format(..), Level(..), Output(..), defaultOptions, enabled, newLogger, with, withGroup)
import Go.Log.Slog as Slog
import Go.OS (EnvName(..), EnvValue(..), ExitCode(..))
import Go.OS as OS
import Go.OS.Exec (Environment(..), Program(..), command)
import Go.OS.Exec as Exec
import Test.Spec (Spec, describe, it)
import Test.Spec.Assertions (shouldEqual)

spec :: Spec Unit
spec = describe "Go.Log.Slog" do
  it "writes a record's fields as key=value pairs, sorted by label" do
    lines <- loggedBy "slog text"
    lines `shouldEqual`
      [ "level=INFO msg=listening address=:8080 port=8080 secure=false"
      , "level=WARN msg=slow took=1.5s"
      , "level=ERROR msg=\"failed hard\" reason=\"disk full\""
      , "level=INFO msg=grouped status=200 request.method=GET request.path=/"
      , "level=INFO msg=optional present=yes"
      , "level=INFO msg=many ids=\"[1 2 3]\""
      , "level=INFO msg=at when=2026-12-10T08:00:00.000Z"
      , "level=INFO msg=\"Debug off\" debugEnabled=false warnEnabled=true"
      , "level=INFO msg=aff fiber=true"
      , "level=INFO msg=io thread=true"
      ]

  it "writes one JSON object per record" do
    lines <- loggedBy "slog json"
    lines `shouldEqual`
      [ "{\"level\":\"INFO\",\"msg\":\"listening\",\"port\":8080,\"ratio\":0.5,\"tags\":[\"a\",\"b\"]}"
      , "{\"level\":\"DEBUG\",\"msg\":\"details\",\"service\":\"api\",\"request\":{\"user\":{\"id\":7,\"name\":\"Ada\"}}}"
      ]

  it "keeps the record's time unless told not to" do
    lines <- loggedBy "slog timestamps"
    map (startsWith "time=") lines `shouldEqual` [ true ]

loggedBy :: String -> Aff (Array String)
loggedBy mode = do
  output <- asChild mode
  output.exitCode `shouldEqual` ExitCode 0
  pure (Array.filter (not <<< String.null) (split (Pattern "\n") output.stdout))

startsWith :: String -> String -> Boolean
startsWith prefix text = isJust (String.stripPrefix (Pattern prefix) text)

childMode :: EnvName
childMode = EnvName "GO_SPEC_CHILD"

asChild :: String -> Aff Exec.Output
asChild mode = liftEffect do
  binary <- OS.executable >>= either (throw <<< show) pure
  let runChild = (command (Program (un FilePath binary)) []) { environment = Inherited [ { name: childMode, value: EnvValue mode } ] }
  Exec.run runChild >>= either (throw <<< show) pure

child :: Effect Boolean
child = OS.lookupEnv childMode >>= case _ of
  Just (EnvValue "slog text") -> textRecords $> true
  Just (EnvValue "slog json") -> jsonRecords $> true
  Just (EnvValue "slog timestamps") -> do
    logger <- newLogger (defaultOptions { output = Stdout })
    Slog.info logger "now" {}
    pure true
  _ -> pure false
  where
  textRecords = do
    logger <- newLogger (defaultOptions { output = Stdout, timestamps = false })
    Slog.info logger "listening" { port: 8080, secure: false, address: ":8080" }
    Slog.debug logger "not written" { below: "Info" }
    Slog.warn logger "slow" { took: Milliseconds 1500.0 }
    Slog.error logger "failed hard" { reason: "disk full" }
    Slog.info (withGroup "request" (with { status: 200 } logger)) "grouped" { method: "GET", path: "/" }
    Slog.info logger "optional" { present: Just "yes", absent: (Nothing :: Maybe String) }
    Slog.info logger "many" { ids: [ 1, 2, 3 ] }
    Slog.info logger "at" { when: instant (Milliseconds 1_796_889_600_000.0) }
    Slog.info logger "Debug off" { debugEnabled: enabled Debug logger, warnEnabled: enabled Warn logger }
    launchAff_ (Slog.info logger "aff" { fiber: true })
    launchIO_ (Slog.info logger "io" { thread: true })
  jsonRecords = do
    logger <- newLogger { format: JSON, level: Debug, output: Stdout, timestamps: false }
    Slog.info logger "listening" { port: 8080, ratio: 0.5, tags: [ "a", "b" ] }
    Slog.debug (with { service: "api" } logger) "details" { request: { user: { name: "Ada", id: 7 } } }
