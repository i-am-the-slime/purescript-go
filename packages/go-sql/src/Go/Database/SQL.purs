-- | Go's `database/sql`: a pool of connections to a database, statements with parameters, rows as
-- | `Foreign` objects for yoga-json to read, transactions and prepared statements.
-- |
-- | Statements are `IO` actions that block their thread until the database answers, as
-- | `database/sql`'s calls do, so threads query in parallel. From `Aff`, run one with `toAff`, and
-- | to have a killed fiber cancel its statement, run it on `withContext` of a context from
-- | `Go.IO.Context.Aff.withCancelAff`.
-- |
-- | The names and argument orders are yoga-postgres's, so code moves between the two by changing
-- | its imports. Things that can fail return an `Either` with an `SQLError`, instead of throwing.
module Go.Database.SQL
  ( Connection
  , Statement
  , SQL(..)
  , DriverName(..)
  , DataSourceName(..)
  , Row
  , QueryResult
  , SQLError(..)
  , Constraint(..)
  , TransactionError(..)
  , PoolSettings
  , defaultPoolSettings
  , open
  , close
  , setPoolSettings
  , withTimeout
  , withContext
  , ping
  , query
  , queryOne
  , execute
  , prepare
  , queryPrepared
  , executePrepared
  , closeStatement
  , withTransaction
  , begin
  , commit
  , rollback
  , isTransaction
  , param
  , readBytes
  , bytesParameter
  , classify
  , module SQLTypes
  ) where

import Prelude

import Data.Array as Array
import Data.Bifunctor (bimap)
import Data.Either (Either(..))
import Data.Maybe (Maybe(..), maybe)
import Data.Newtype (class Newtype, un)
import Data.Time.Duration (Milliseconds(..))
import Effect (Effect)
import Foreign (Foreign)
import Go.Bytes (Bytes)
import Go.Error (ErrorMessage(..), GoError)
import Go.IO (onException)
import Go.IO.Context (Context)
import Go.IO.Internal (IO(..))
import Yoga.SQL.Types (SQLParameter, toSQLParam)
import Yoga.SQL.Types (SQLParameter, class ToSQLParam, toSQLParam) as SQLTypes

-- | A database's pool of connections, or a transaction on it. Every statement run on a
-- | transaction's `Connection` runs in the transaction.
foreign import data Connection :: Type

-- | A statement the database prepared once, to run many times.
foreign import data Statement :: Type

-- | A statement's text, with a `?` for each parameter.
newtype SQL = SQL String

derive instance Newtype SQL _
derive newtype instance Eq SQL
derive newtype instance Show SQL

-- | The name a driver registered with `database/sql`, such as `"sqlite"`.
newtype DriverName = DriverName String

derive instance Newtype DriverName _
derive newtype instance Eq DriverName
derive newtype instance Show DriverName

-- | Where the database is, in the driver's words: a file name, a URL.
newtype DataSourceName = DataSourceName String

derive instance Newtype DataSourceName _
derive newtype instance Eq DataSourceName
derive newtype instance Show DataSourceName

-- | A row: an object of its column names, for `Yoga.JSON.read`. Integers are `Int`s, and those of
-- | a `BOOLEAN` column `Boolean`s, times are their RFC 3339 text (a `DATE` column's just the date),
-- | `NULL` is `null`, and blobs are `Bytes` that `readBytes` reads.
type Row = Foreign

-- | The rows a query returned, and how many.
type QueryResult = { rows :: Array Row, count :: Int }

data SQLError
  = ConstraintViolation Constraint ErrorMessage
  | Busy ErrorMessage
  | TimedOut
  | Canceled
  | AlreadyDone
  | OtherSQLError GoError

-- | Which constraint a statement broke.
data Constraint
  = Unique
  | PrimaryKey
  | NotNull
  | ForeignKey
  | Check
  | OtherConstraint

derive instance Eq Constraint

instance Show Constraint where
  show = case _ of
    Unique -> "Unique"
    PrimaryKey -> "PrimaryKey"
    NotNull -> "NotNull"
    ForeignKey -> "ForeignKey"
    Check -> "Check"
    OtherConstraint -> "OtherConstraint"

instance Show SQLError where
  show = case _ of
    ConstraintViolation constraint message -> "(ConstraintViolation " <> show constraint <> " " <> show message <> ")"
    Busy message -> "(Busy " <> show message <> ")"
    TimedOut -> "TimedOut"
    Canceled -> "Canceled"
    AlreadyDone -> "AlreadyDone"
    OtherSQLError error -> "(OtherSQLError " <> show error <> ")"

-- | Why `withTransaction` rolled back: the operation said so, or the database failed.
data TransactionError e
  = RolledBack e
  | TransactionFailed SQLError

instance Show e => Show (TransactionError e) where
  show = case _ of
    RolledBack reason -> "(RolledBack " <> show reason <> ")"
    TransactionFailed error -> "(TransactionFailed " <> show error <> ")"

-- | Opens a pool for the driver. It connects only once a statement needs a connection, so a
-- | wrong address shows on the first statement, or on `ping`.
open :: DriverName -> DataSourceName -> Effect (Either SQLError Connection)
open (DriverName driver) (DataSourceName source) = openImpl (Left <<< classify) Right driver source

foreign import openImpl :: forall r. (GoError -> r) -> (Connection -> r) -> String -> String -> Effect r

-- | Closes the pool, once the statements that run finished.
close :: Connection -> IO (Either SQLError Unit)
close connection = IO (closeImpl (Left <<< classify) (Right unit) connection)

foreign import closeImpl :: forall r. (GoError -> r) -> r -> Connection -> Effect r

-- | How many connections the pool keeps, and for how long.
type PoolSettings =
  { maxOpenConnections :: Maybe Int
  , maxIdleConnections :: Int
  , connectionMaxLifetime :: Maybe Milliseconds
  , connectionMaxIdleTime :: Maybe Milliseconds
  }

-- | Go's: as many open connections as statements need, two of them kept when idle, for ever.
defaultPoolSettings :: PoolSettings
defaultPoolSettings =
  { maxOpenConnections: Nothing
  , maxIdleConnections: 2
  , connectionMaxLifetime: Nothing
  , connectionMaxIdleTime: Nothing
  }

setPoolSettings :: PoolSettings -> Connection -> Effect Unit
setPoolSettings settings = setPoolSettingsImpl
  { maxOpen: maybe 0 identity settings.maxOpenConnections
  , maxIdle: settings.maxIdleConnections
  , maxLifetime: forever settings.connectionMaxLifetime
  , maxIdleTime: forever settings.connectionMaxIdleTime
  }
  where
  forever = maybe 0.0 (un Milliseconds)

-- | `PoolSettings` the way Go's `sql.DB` takes them: 0 for no limit.
type PoolSettingsImpl = { maxOpen :: Int, maxIdle :: Int, maxLifetime :: Number, maxIdleTime :: Number }

foreign import setPoolSettingsImpl :: PoolSettingsImpl -> Connection -> Effect Unit

-- | The connection, with a deadline for each statement run on it: one that takes longer is
-- | cancelled and fails with `TimedOut`.
withTimeout :: Milliseconds -> Connection -> Connection
withTimeout (Milliseconds timeout) connection = withTimeoutImpl timeout connection

foreign import withTimeoutImpl :: Number -> Connection -> Connection

-- | The connection, with its statements run under a `Go.IO.Context`: once that is done, they
-- | are cancelled, with `Canceled` or `TimedOut`. From `Aff`, `Go.IO.Context.Aff.withCancelAff`
-- | makes a context that ends with the fiber, so a killed fiber cancels its statement.
withContext :: Context -> Connection -> Connection
withContext context connection = withContextImpl context connection

foreign import withContextImpl :: Context -> Connection -> Connection

-- | Connects, if no connection is open yet, and checks that the database answers.
ping :: Connection -> IO (Either SQLError Unit)
ping connection = IO (pingImpl (Left <<< classify) (Right unit) connection)

foreign import pingImpl :: forall r. (GoError -> r) -> r -> Connection -> Effect r

-- | Runs a statement and returns its rows.
query :: SQL -> Array SQLParameter -> Connection -> IO (Either SQLError QueryResult)
query (SQL statement) parameters connection = IO (queryImpl (Left <<< classify) Right connection statement parameters)

foreign import queryImpl
  :: forall r. (GoError -> r) -> (QueryResult -> r) -> Connection -> String -> Array SQLParameter -> Effect r

-- | The first row a statement returns, if it returns any.
queryOne :: SQL -> Array SQLParameter -> Connection -> IO (Either SQLError (Maybe Row))
queryOne statement parameters connection = query statement parameters connection <#> map (_.rows >>> Array.head)

-- | Runs a statement that returns no rows, such as an `INSERT`, and returns how many rows it
-- | changed. Without parameters, it runs every statement in the text.
execute :: SQL -> Array SQLParameter -> Connection -> IO (Either SQLError Int)
execute (SQL statement) parameters connection = IO (executeImpl (Left <<< classify) Right connection statement parameters)

foreign import executeImpl
  :: forall r. (GoError -> r) -> (Int -> r) -> Connection -> String -> Array SQLParameter -> Effect r

-- | Prepares a statement on the pool. Run on a transaction's `Connection`, it runs in the
-- | transaction.
prepare :: SQL -> Connection -> IO (Either SQLError Statement)
prepare (SQL statement) connection = IO (prepareImpl (Left <<< classify) Right connection statement)

foreign import prepareImpl :: forall r. (GoError -> r) -> (Statement -> r) -> Connection -> String -> Effect r

queryPrepared :: Statement -> Array SQLParameter -> Connection -> IO (Either SQLError QueryResult)
queryPrepared statement parameters connection =
  IO (queryPreparedImpl (Left <<< classify) Right statement parameters connection)

foreign import queryPreparedImpl
  :: forall r. (GoError -> r) -> (QueryResult -> r) -> Statement -> Array SQLParameter -> Connection -> Effect r

executePrepared :: Statement -> Array SQLParameter -> Connection -> IO (Either SQLError Int)
executePrepared statement parameters connection =
  IO (executePreparedImpl (Left <<< classify) Right statement parameters connection)

foreign import executePreparedImpl
  :: forall r. (GoError -> r) -> (Int -> r) -> Statement -> Array SQLParameter -> Connection -> Effect r

closeStatement :: Statement -> IO (Either SQLError Unit)
closeStatement statement = IO (closeStatementImpl (Left <<< classify) (Right unit) statement)

foreign import closeStatementImpl :: forall r. (GoError -> r) -> r -> Statement -> Effect r

-- | Runs the action in a transaction, on a connection of its own. A `Right` commits, a `Left`
-- | rolls back. An exception rolls back too, and goes on as it was.
withTransaction
  :: forall e a. (Connection -> IO (Either e a)) -> Connection -> IO (Either (TransactionError e) a)
withTransaction action connection = begin connection >>= case _ of
  Left failure -> pure (Left (TransactionFailed failure))
  Right transaction -> do
    outcome <- action transaction `onException` rollback transaction
    finish transaction outcome
  where
  finish transaction = case _ of
    Right value -> commit transaction <#> bimap TransactionFailed (const value)
    Left reason -> rollback transaction <#> case _ of
      Right _ -> Left (RolledBack reason)
      Left failure -> Left (TransactionFailed failure)

-- | Starts a transaction and returns it as a `Connection`. `withTransaction` ends it for you.
begin :: Connection -> IO (Either SQLError Connection)
begin connection = IO (beginImpl (Left <<< classify) Right connection)

foreign import beginImpl :: forall r. (GoError -> r) -> (Connection -> r) -> Connection -> Effect r

commit :: Connection -> IO (Either SQLError Unit)
commit transaction = IO (commitImpl (Left <<< classify) (Right unit) transaction)

foreign import commitImpl :: forall r. (GoError -> r) -> r -> Connection -> Effect r

rollback :: Connection -> IO (Either SQLError Unit)
rollback transaction = IO (rollbackImpl (Left <<< classify) (Right unit) transaction)

foreign import rollbackImpl :: forall r. (GoError -> r) -> r -> Connection -> Effect r

-- | Whether the connection is a transaction's.
isTransaction :: Connection -> Boolean
isTransaction = isTransactionImpl

foreign import isTransactionImpl :: Connection -> Boolean

-- | A value as a parameter, as yoga-postgres's `param` makes one, but alone.
param :: forall a. SQLTypes.ToSQLParam a => a -> SQLParameter
param = toSQLParam

-- | A blob column's bytes.
readBytes :: Foreign -> Maybe Bytes
readBytes value = bytesImpl Nothing Just value

foreign import bytesImpl :: forall r. r -> (Bytes -> r) -> Foreign -> r

-- | Bytes as a parameter, for a blob.
bytesParameter :: Bytes -> SQLParameter
bytesParameter = bytesParameterImpl

foreign import bytesParameterImpl :: Bytes -> SQLParameter

-- | Sorts a driver's error. SQLite's errors say which constraint broke, and whether the database
-- | was busy.
classify :: GoError -> SQLError
classify = classifyImpl
  TimedOut
  Canceled
  (Busy <<< ErrorMessage)
  (\constraint message -> ConstraintViolation constraint (ErrorMessage message))
  AlreadyDone
  OtherSQLError
  Unique
  PrimaryKey
  NotNull
  ForeignKey
  Check
  OtherConstraint

foreign import classifyImpl
  :: forall r c
   . r
  -> r
  -> (String -> r)
  -> (c -> String -> r)
  -> r
  -> (GoError -> r)
  -> c
  -> c
  -> c
  -> c
  -> c
  -> c
  -> GoError
  -> r

