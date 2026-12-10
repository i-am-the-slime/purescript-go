module Test.Go.ConfigSpec (spec) where

import Prelude

import Data.Either (Either(..), either)
import Data.Maybe (Maybe(..))
import Effect.Aff (Aff)
import Effect.Class (liftEffect)
import Go.Error (ErrorMessage(..))
import Go.Config (Column(..), ConfigError(..), Line(..))
import Go.Config.DotEnv as DotEnv
import Go.Config.TOML as TOML
import Go.Config.YAML as YAML
import Go.FilePath (FilePath(..))
import Go.OS (EnvName(..), EnvValue(..), FSError(..))
import Go.OS as OS
import Go.Path.Filepath as Filepath
import Test.Go.OSSpec (expectRight, scratch)
import Test.Spec (Spec, describe, it)
import Test.Spec.Assertions (fail, shouldEqual)
import Yoga.JSON as JSON

spec :: Spec Unit
spec = do
  yamlSpec
  tomlSpec
  dotEnvSpec

yamlSpec :: Spec Unit
yamlSpec = describe "Go.Config.YAML" do
  it "reads a document into a record" do
    YAML.decode @{ name :: String, port :: Int, debug :: Boolean, ratio :: Number, tags :: Array String, nothing :: Maybe Int }
      "name: app\nport: 8080\ndebug: yes-not-a-bool\n"
      # either (const (pure unit)) (const (fail "yes-not-a-bool is a string, not a Boolean"))
    YAML.decode @{ name :: String, port :: Int, debug :: Boolean, ratio :: Number, tags :: Array String, nothing :: Maybe Int }
      "name: app\nport: 8080\ndebug: true\nratio: 0.5\ntags: [a, b]\nnothing: ~\n"
      `shouldDecodeTo` { name: "app", port: 8080, debug: true, ratio: 0.5, tags: [ "a", "b" ], nothing: Nothing }

  it "keeps keys in order and resolves anchors, aliases and merge keys" do
    yamlText
      """
      defaults: &defaults
        adapter: sqlite
        pool: 5
      development:
        <<: *defaults
        pool: 10
        database: dev.db
      list: &items [1, 2]
      again: *items
      """
      `shouldDecodeTo` """{"defaults":{"adapter":"sqlite","pool":5},"development":{"pool":10,"database":"dev.db","adapter":"sqlite"},"list":[1,2],"again":[1,2]}"""

  it "merges a sequence of mappings, the earlier ones first" do
    yamlText "a: &a {x: 1, y: 1}\nb: &b {y: 2, z: 2}\nc:\n  <<: [*a, *b]\n  z: 3\n"
      `shouldDecodeTo` """{"a":{"x":1,"y":1},"b":{"y":2,"z":2},"c":{"z":3,"x":1,"y":1}}"""

  it "reads every document of a stream" do
    YAML.decodeDocuments @{ name :: String } "name: first\n---\nname: second\n...\n---\nname: third\n"
      `shouldDecodeTo` [ { name: "first" }, { name: "second" }, { name: "third" } ]
    map (map JSON.unsafeStringify) (YAML.parseDocuments "") `shouldDecodeTo` []
    map JSON.unsafeStringify (YAML.parse "") `shouldDecodeTo` "null"

  it "writes dates and timestamps as RFC 3339 text, and those yaml.v3 can't read as written" do
    yamlText "date: 2026-12-10\nstamp: 2001-12-14t21:59:43.10-05:00\nspaced: 2001-12-14 21:59:43.10\nzoned: 2001-12-14 21:59:43.10 -5\nquoted: '2026-12-10'\n"
      `shouldDecodeTo` """{"date":"2026-12-10","stamp":"2001-12-14T21:59:43.1-05:00","spaced":"2001-12-14T21:59:43.1Z","zoned":"2001-12-14 21:59:43.10 -5","quoted":"2026-12-10"}"""

  it "keeps 64-bit integers exact, makes larger ones the nearest Number, and decodes Ints through Number" do
    yamlText "big: 9007199254740993\nmax: 9223372036854775807\nhuge: 18446744073709551616\nhex: 0xff\noctal: 0o17\nunderscored: 1_000_000\n"
      `shouldDecodeTo` """{"big":9007199254740993,"max":9223372036854775807,"huge":18446744073709552000,"hex":255,"octal":15,"underscored":1000000}"""
    YAML.decode @{ safe :: Int, big :: Int } "safe: 9007199254740991\nbig: 9007199254740993\n"
      `shouldDecodeTo` { safe: 9007199254740991, big: 9007199254740992 }
    yamlText "floats: [.inf, -.inf, 1e3]\n" `shouldDecodeTo` """{"floats":[null,null,1000]}"""

  it "says on which line the syntax is wrong" do
    YAML.parse "a: 1\nb: [1, 2\nc: 3\n" `shouldFailWith` syntaxAt 2 "did not find expected ',' or ']'"
    YAML.parse "a: 1\n- x\n" `shouldFailWith` syntaxAt 2 "did not find expected key"
    YAML.parse "a: 1\nb: c: d\n" `shouldFailWith` syntaxAt 2 "mapping values are not allowed in this context"
    YAML.parse "a: 1\n\tb: 2\n" `shouldFailWith` syntaxAt 2 "found a tab character that violates indentation"
    YAML.parse "a: 1\nb:\n  c: 1\n  c: 2\n" `shouldFailWith` syntaxAt 4 "mapping key \"c\" already defined at line 3"
    YAML.parse "a: *nowhere\n" `shouldFailWith` SyntaxError { line: Nothing, column: Nothing, message: ErrorMessage "unknown anchor 'nowhere' referenced" }

  it "reports what doesn't decode, and a missing file" do
    case YAML.decode @{ port :: Int } "port: eighty\n" of
      Left (DecodeError _) -> pure unit
      other -> fail ("expected a DecodeError, got " <> either show show other)
    directory <- scratch
    YAML.readFile @{ port :: Int } (Filepath.join [ directory, FilePath "missing.yaml" ]) # liftEffect >>= case _ of
      Left (FileError (NotExist _)) -> pure unit
      other -> fail ("expected NotExist, got " <> either show show other)
  where
  yamlText text = map JSON.unsafeStringify (YAML.parse text)
  syntaxAt line message = SyntaxError { line: Just (Line line), column: Nothing, message: ErrorMessage message }

tomlSpec :: Spec Unit
tomlSpec = describe "Go.Config.TOML" do
  it "reads tables and arrays of tables into records, keys in order" do
    tomlText "title = \"app\"\n[server]\nport = 8080\nhost = \"localhost\"\n[[users]]\nname = \"ada\"\nadmin = true\n[[users]]\nname = \"bob\"\nadmin = false\n"
      `shouldDecodeTo` """{"title":"app","server":{"port":8080,"host":"localhost"},"users":[{"name":"ada","admin":true},{"name":"bob","admin":false}]}"""
    TOML.decode @{ server :: { port :: Int }, users :: Array { name :: String } } "[server]\nport = 1\n[[users]]\nname = \"ada\"\n"
      `shouldDecodeTo` { server: { port: 1 }, users: [ { name: "ada" } ] }

  it "writes dates and times as RFC 3339 text" do
    tomlText "offset = 1979-05-27T07:32:00.5-07:00\nutc = 1979-05-27T07:32:00Z\nlocal = 1979-05-27T07:32:00\ndate = 1979-05-27\ntime = 07:32:00.25\n"
      `shouldDecodeTo` """{"offset":"1979-05-27T07:32:00.5-07:00","utc":"1979-05-27T07:32:00Z","local":"1979-05-27T07:32:00","date":"1979-05-27","time":"07:32:00.25"}"""

  it "keeps 64-bit integers exact, and refuses larger ones" do
    tomlText "max = 9223372036854775807\nmin = -9223372036854775808\nhex = 0xdead_beef\n"
      `shouldDecodeTo` """{"max":9223372036854775807,"min":-9223372036854775808,"hex":3735928559}"""
    TOML.parse "a = 1\nb = 9223372036854775808\n" `shouldFailWith` syntax 2 5 "9223372036854775808 is out of range for int64"

  it "says on which line and column the syntax is wrong" do
    TOML.parse "a = 1\n[table\nb = 2\n" `shouldFailWith` syntax 2 7 "expected '.' or ']' to end table name, but got '\\n' instead"
    TOML.parse "a = 1\na = 2\n" `shouldFailWith` syntax 2 1 "Key 'a' has already been defined."
  where
  tomlText text = map JSON.unsafeStringify (TOML.parse text)
  syntax line column message = SyntaxError { line: Just (Line line), column: Just (Column column), message: ErrorMessage message }

dotEnvSpec :: Spec Unit
dotEnvSpec = describe "Go.Config.DotEnv" do
  it "reads names and values, quoted, exported, commented and referring to each other" do
    DotEnv.parse
      ( "# settings\n\nexport HOST=localhost\nPORT = 5432 # the default\nURL=postgres://${HOST}:$PORT/db\n"
          <> "GREETING=\"moin\\n\\\"you\\\"\" # quoted\nRAW='${HOST} \\n'\nEMPTY=\nKEY=\"first\nsecond\"\nPRICE=5$\r\n"
      )
      `shouldDecodeTo`
        [ variable "HOST" "localhost"
        , variable "PORT" "5432"
        , variable "URL" "postgres://localhost:5432/db"
        , variable "GREETING" "moin\n\"you\""
        , variable "RAW" "${HOST} \\n"
        , variable "EMPTY" ""
        , variable "KEY" "first\nsecond"
        , variable "PRICE" "5$"
        ]

  it "says on which line and column a variable is wrong" do
    DotEnv.parse "A=1\nB 2\n" `shouldFailWith` syntax 2 3 "expected = after B"
    DotEnv.parse "A=1\n\n1A=2\n" `shouldFailWith` syntax 3 1 "expected a variable name"
    DotEnv.parse "A=\"open\nB=2\n" `shouldFailWith` syntax 1 3 "unterminated double-quoted value"
    DotEnv.parse "A='x' y\n" `shouldFailWith` syntax 1 7 "unexpected text after the closing quote"

  it "loads a file into the environment, keeping what's set unless told to override" do
    directory <- scratch
    let file = Filepath.join [ directory, FilePath ".env" ]
    void $ expectRight =<< liftEffect (OS.writeFile file "GODATA_KEPT=from-file\nGODATA_NEW=new-${GODATA_KEPT}\n")
    void $ liftEffect (OS.setenv (EnvName "GODATA_KEPT") (EnvValue "from-env"))
    void $ liftEffect (DotEnv.load file)
    kept <- liftEffect (OS.lookupEnv (EnvName "GODATA_KEPT"))
    new <- liftEffect (OS.lookupEnv (EnvName "GODATA_NEW"))
    [ kept, new ] `shouldEqual` [ Just (EnvValue "from-env"), Just (EnvValue "new-from-env") ]
    void $ liftEffect (DotEnv.loadOverriding file)
    overridden <- liftEffect (OS.lookupEnv (EnvName "GODATA_NEW"))
    overridden `shouldEqual` Just (EnvValue "new-from-file")
    missing <- liftEffect (DotEnv.load (Filepath.join [ directory, FilePath "missing.env" ]))
    case missing of
      Left (FileError (NotExist _)) -> pure unit
      other -> fail ("expected NotExist, got " <> show other)
  where
  variable name value = { name: EnvName name, value: EnvValue value }
  syntax line column message = SyntaxError { line: Just (Line line), column: Just (Column column), message: ErrorMessage message }

shouldDecodeTo :: forall a. Eq a => Show a => Either ConfigError a -> a -> Aff Unit
shouldDecodeTo result expected = case result of
  Right value -> value `shouldEqual` expected
  Left error -> fail ("expected " <> show expected <> ", got " <> show error)

shouldFailWith :: forall a. Either ConfigError a -> ConfigError -> Aff Unit
shouldFailWith result expected = case result of
  Left error -> show error `shouldEqual` show expected
  Right _ -> fail ("expected " <> show expected <> ", got a value")
