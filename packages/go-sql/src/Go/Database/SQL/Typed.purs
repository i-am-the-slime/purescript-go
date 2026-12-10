-- | yoga-sql-types' typed queries on `Go.Database.SQL`, with rows read by yoga-json: the same
-- | `executeSql`, `executeSqlOne` and `executeMutation` as yoga-postgres's `TypedQuery`.
-- |
-- | ```purescript
-- | olderThan = sql ("SELECT name, age FROM people WHERE age > " ^ int @"age")
-- | people <- executeSql @_ @Person olderThan { age: 30 } connection
-- | ```
-- |
-- | Build queries with `Yoga.SQL.Types`, whose parameters are `?`, as SQLite takes them.
module Go.Database.SQL.Typed
  ( QueryError(..)
  , executeSql
  , executeSqlOne
  , executeMutation
  , readRows
  ) where

import Prelude

import Data.Array as Array
import Data.Bifunctor (lmap)
import Data.Either (Either(..))
import Data.FunctorWithIndex (mapWithIndex)
import Data.Map (Map)
import Data.Maybe (Maybe)
import Data.Traversable (sequence)
import Go.IO (IO)
import Foreign (MultipleErrors)
import Go.Database.SQL (Connection, Row, SQL(..), SQLError)
import Go.Database.SQL as SQL
import Heterogeneous.Folding (class HFoldlWithIndex)
import Yoga.JSON (class ReadForeign)
import Yoga.JSON as JSON
import Yoga.SQL.Types (SQLParameter, SQLQuery, TurnIntoSQLParam, argsFor, sqlQueryToString)

data QueryError
  = StatementFailed SQLError
  | UnreadableRow { index :: Int, errors :: MultipleErrors }

instance Show QueryError where
  show = case _ of
    StatementFailed error -> "(StatementFailed " <> show error <> ")"
    UnreadableRow { index, errors } -> "(UnreadableRow { index: " <> show index <> ", errors: " <> show errors <> " })"

-- | Runs the query with the record's fields as its parameters, and reads every row it returns.
executeSql
  :: forall @params @result
   . HFoldlWithIndex TurnIntoSQLParam (Map String SQLParameter) { | params } (Map String SQLParameter)
  => ReadForeign result
  => SQLQuery params
  -> { | params }
  -> Connection
  -> IO (Either QueryError (Array result))
executeSql query parameters connection = do
  result <- SQL.query (statementOf query) (argsFor query parameters) connection
  pure case result of
    Left failure -> Left (StatementFailed failure)
    Right { rows } -> readRows rows

-- | `executeSql` for a query that returns at most one row.
executeSqlOne
  :: forall @params @result
   . HFoldlWithIndex TurnIntoSQLParam (Map String SQLParameter) { | params } (Map String SQLParameter)
  => ReadForeign result
  => SQLQuery params
  -> { | params }
  -> Connection
  -> IO (Either QueryError (Maybe result))
executeSqlOne query parameters connection = executeSql @params @result query parameters connection <#> map Array.head

-- | Runs an `INSERT`, `UPDATE` or `DELETE` and returns how many rows it changed.
executeMutation
  :: forall @params
   . HFoldlWithIndex TurnIntoSQLParam (Map String SQLParameter) { | params } (Map String SQLParameter)
  => SQLQuery params
  -> { | params }
  -> Connection
  -> IO (Either SQLError Int)
executeMutation query parameters connection = SQL.execute (statementOf query) (argsFor query parameters) connection

-- | Reads each row with yoga-json, and names the first one it can't read.
readRows :: forall @result. ReadForeign result => Array Row -> Either QueryError (Array result)
readRows rows = sequence (mapWithIndex readRow rows)
  where
  readRow index row = JSON.read row # lmap \errors -> UnreadableRow { index, errors }

statementOf :: forall params. SQLQuery params -> SQL
statementOf query = SQL (sqlQueryToString query)
