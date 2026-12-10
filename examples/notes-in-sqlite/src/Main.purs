module Main where

import Prelude

import Data.Array as Array
import Data.Either (Either(..))
import Data.Foldable (for_, sum)
import Data.Maybe (Maybe(..), maybe)
import Data.Newtype (un)
import Data.String (joinWith)
import Data.Time.Duration (Milliseconds(..))
import Data.Traversable (sequence, traverse)
import Effect (Effect)
import Effect.Class (liftEffect)
import Go.Config (ConfigError(..))
import Go.Config.DotEnv as DotEnv
import Go.Config.YAML as YAML
import Go.Database.SQL (Connection, SQL(..), defaultPoolSettings, setPoolSettings, withTimeout, withTransaction)
import Go.Database.SQL as SQL
import Go.Database.SQL.SQLite as SQLite
import Go.Database.SQL.Typed (executeMutation, executeSql)
import Go.FilePath (FilePath(..))
import Go.IO (IO, launchIO_)
import Go.IO.Console (log)
import Go.OS (EnvName(..), EnvValue(..), ExitCode(..))
import Go.OS as OS
import Yoga.SQL.Types (nonArg, sql, str, (^))

type Config =
  { database :: { path :: String, timeoutMs :: Number, maxOpenConnections :: Int }
  , notes :: Array Note
  }

type Note = { title :: String, tags :: Array String }

type StoredNote = { id :: Int, title :: String, tags :: String, author :: String, created :: String }

-- | Reads config.yaml, with .env's variables in the environment, adds the notes it lists to the
-- | ones SQLite has from earlier runs, and prints them all.
main :: Effect Unit
main = launchIO_ do
  loadDotEnv
  config <- YAML.readFile @Config (FilePath "config.yaml") # liftEffect >>= orExit
  path <- OS.lookupEnv (EnvName "NOTES_DATABASE") # liftEffect <#> maybe config.database.path (un EnvValue)
  author <- OS.lookupEnv (EnvName "NOTES_AUTHOR") # liftEffect <#> maybe "someone" (un EnvValue)
  connection <- openDatabase config path >>= orExit
  void (SQL.execute createNotes [] connection >>= orExit)
  stored <- withTransaction (storeAll author config.notes) connection >>= orExit
  notes <- executeSql @_ @StoredNote (sql (nonArg "SELECT id, title, tags, author, created FROM notes ORDER BY id")) {} connection >>= orExit
  log ("stored " <> show stored <> " more notes in " <> path <> ", which now has " <> show (Array.length notes) <> ":")
  for_ notes \note -> log ("  " <> show note.id <> ". " <> note.title <> " [" <> note.tags <> "] by " <> note.author <> " at " <> note.created)
  where
  createNotes = SQL
    "CREATE TABLE IF NOT EXISTS notes (id INTEGER PRIMARY KEY, title TEXT NOT NULL, tags TEXT NOT NULL, author TEXT NOT NULL, created DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP)"

-- | .env is optional: without one, the environment is as the shell set it.
loadDotEnv :: IO Unit
loadDotEnv = DotEnv.load (FilePath ".env") # liftEffect >>= case _ of
  Left (FileError _) -> pure unit
  other -> void (orExit other)

openDatabase :: Config -> String -> IO (Either SQL.SQLError Connection)
openDatabase config path = liftEffect do
  opened <- SQLite.open (FilePath path)
  for_ opened (setPoolSettings (defaultPoolSettings { maxOpenConnections = Just config.database.maxOpenConnections }))
  pure (opened <#> withTimeout (Milliseconds config.database.timeoutMs))

-- | Stores every note in one transaction: all of them, or none.
storeAll :: String -> Array Note -> Connection -> IO (Either SQL.SQLError Int)
storeAll author notes transaction = traverse store notes <#> sequence >>> map sum
  where
  store note = executeMutation insertNote { title: note.title, tags: joinWith ", " note.tags, author } transaction
  insertNote = sql ("INSERT INTO notes (title, tags, author) VALUES (" ^ str @"title" ^ ", " ^ str @"tags" ^ ", " ^ str @"author" ^ ")")

orExit :: forall e a. Show e => Either e a -> IO a
orExit = case _ of
  Right value -> pure value
  Left error -> do
    log (show error)
    OS.exit (ExitCode 1) # liftEffect
