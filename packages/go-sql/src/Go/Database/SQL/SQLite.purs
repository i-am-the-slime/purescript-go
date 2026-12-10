-- | SQLite through `Go.Database.SQL`, with modernc.org/sqlite: SQLite translated to Go, so a
-- | program that uses it still builds without cgo, for any platform Go builds for.
module Go.Database.SQL.SQLite
  ( driverName
  , open
  , openInMemory
  , openDataSource
  ) where

import Prelude

import Data.Either (Either)
import Data.Foldable (for_)
import Data.Maybe (Maybe(..))
import Data.Newtype (un)
import Effect (Effect)
import Go.Database.SQL (Connection, DataSourceName(..), DriverName(..), SQLError, defaultPoolSettings, setPoolSettings)
import Go.Database.SQL as SQL
import Go.FilePath (FilePath(..))

driverName :: DriverName
driverName = DriverName driverNameImpl

foreign import driverNameImpl :: String

-- | Opens the database in the file, and creates it if there is none. Foreign keys are enforced,
-- | and a statement waits up to five seconds for another connection's write to finish before it
-- | fails with `Busy`.
open :: FilePath -> Effect (Either SQLError Connection)
open path = openDataSource (DataSourceName (un FilePath path <> "?_pragma=foreign_keys(1)&_pragma=busy_timeout(5000)"))

-- | Opens a new, empty database in memory, which lives as long as the `Connection`. Every
-- | connection to `:memory:` is a database of its own, so the pool keeps exactly one: a statement
-- | waits while a transaction runs, so run a transaction's statements on its own `Connection`.
openInMemory :: Effect (Either SQLError Connection)
openInMemory = do
  opened <- openDataSource (DataSourceName ":memory:?_pragma=foreign_keys(1)")
  for_ opened (setPoolSettings oneForever)
  pure opened
  where
  oneForever = defaultPoolSettings { maxOpenConnections = Just 1, maxIdleConnections = 1 }

-- | Opens a database as modernc.org/sqlite reads the name: a file name, `:memory:`, or a
-- | `file:` URI, each with `_pragma=…` parameters that every new connection runs.
openDataSource :: DataSourceName -> Effect (Either SQLError Connection)
openDataSource = SQL.open driverName
