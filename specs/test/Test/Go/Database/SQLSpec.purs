module Test.Go.Database.SQLSpec (spec) where

import Prelude

import Data.Either (Either(..), either)
import Data.Maybe (Maybe(..))
import Data.Time.Duration (Milliseconds(..))
import Data.Tuple.Nested ((/\))
import Effect.Aff (Aff, attempt, delay, forkAff, joinFiber, killFiber)
import Effect.Class (liftEffect)
import Effect.Exception (error, throw)
import Effect.Ref as Ref
import Foreign (Foreign)
import Go.Bytes as Bytes
import Go.Database.SQL (Connection, Constraint(..), SQL(..), SQLError(..), bytesParameter, param, readBytes)
import Go.Database.SQL as SQL
import Go.Database.SQL.SQLite as SQLite
import Go.Database.SQL.Typed (QueryError(..), executeMutation, executeSql, executeSqlOne)
import Go.FilePath (FilePath(..))
import Go.IO (IO, throwIO, toAff)
import Go.IO.Context as Context
import Go.IO.Context.Aff (withCancelAff)
import Go.Path.Filepath as Filepath
import Test.Go.OSSpec (scratch)
import Test.Spec (Spec, describe, it)
import Test.Spec.Assertions (fail, shouldEqual)
import Yoga.JSON as JSON
import Yoga.SQL.Types (arg, int, nonArg, num, sql, str, (^))

type Person = { name :: String, age :: Int, height :: Number, admin :: Boolean, nickname :: Maybe String }

spec :: Spec Unit
spec = describe "Go.Database.SQL" do
  it "stores typed rows in an in-memory SQLite and reads them back as records" do
    connection <- peopleDatabase
    inserted <- executeMutation insertPerson ada connection # toAff >>= expectRight
    inserted `shouldEqual` 1
    _ <- executeMutation insertPerson bob connection # toAff >>= expectRight
    people <- executeSql @_ @Person (sql (nonArg "SELECT * FROM people ORDER BY age")) {} connection # toAff >>= expectRight
    people `shouldEqual` [ bob, ada ]
    older <- executeSqlOne @_ @Person olderThan { age: 40 } connection # toAff >>= expectRight
    older `shouldEqual` Just ada
    nobody <- executeSqlOne @_ @Person olderThan { age: 99 } connection # toAff >>= expectRight
    nobody `shouldEqual` Nothing

  it "returns rows as objects of their columns, with NULL as null" do
    connection <- peopleDatabase
    _ <- executeMutation insertPerson bob connection # toAff >>= expectRight
    { rows, count } <- SQL.query (SQL "SELECT name, nickname, 1 + 1 AS two FROM people") [] connection # toAff >>= expectRight
    count `shouldEqual` 1
    map JSON.unsafeStringify rows `shouldEqual` [ """{"name":"Bob","nickname":null,"two":2}""" ]

  it "names the row it can't read" do
    connection <- peopleDatabase
    _ <- executeMutation insertPerson ada connection # toAff >>= expectRight
    executeSql @_ @{ name :: Int } (sql (nonArg "SELECT name FROM people")) {} connection # toAff >>= case _ of
      Left (UnreadableRow { index: 0 }) -> pure unit
      other -> fail ("expected UnreadableRow 0, got " <> either show (const "rows") other)

  it "says which constraint a statement broke" do
    connection <- peopleDatabase
    _ <- executeMutation insertPerson ada connection # toAff >>= expectRight
    executeMutation insertPerson ada connection # toAff >>= case _ of
      Left (ConstraintViolation PrimaryKey _) -> pure unit
      other -> fail ("expected a PrimaryKey violation, got " <> show other)
    SQL.execute (SQL "INSERT INTO people (name, age, height, admin) VALUES (?, NULL, 1.0, 0)") [ param "Cy" ] connection # toAff >>= case _ of
      Left (ConstraintViolation NotNull _) -> pure unit
      other -> fail ("expected a NotNull violation, got " <> show other)

  it "commits a transaction that returns Right, and rolls back one that returns Left or throws" do
    connection <- peopleDatabase
    committed <- SQL.withTransaction (executeMutation insertPerson ada) connection # toAff
    show committed `shouldEqual` "(Right 1)"
    rolledBack <- SQL.withTransaction changeMyMind connection # toAff
    show rolledBack `shouldEqual` "(Left (RolledBack \"changed my mind\"))"
    thrown <- SQL.withTransaction blowUp connection # toAff # attempt
    either (show >>> (_ `shouldEqual` "Error: boom")) (const (fail "expected the exception")) thrown
    names <- executeSql @_ @{ name :: String } (sql (nonArg "SELECT name FROM people")) {} connection # toAff >>= expectRight
    names `shouldEqual` [ { name: "Ada" } ]

  it "runs a prepared statement many times, in a transaction too" do
    connection <- peopleDatabase
    insert <- SQL.prepare (SQL "INSERT INTO people (name, age, height, admin) VALUES (?, ?, 1.5, 0)") connection # toAff >>= expectRight
    _ <- SQL.executePrepared insert [ param "A", param 1 ] connection # toAff >>= expectRight
    outcome <- SQL.withTransaction (insertTwo insert) connection # toAff
    show (map (const unit) outcome) `shouldEqual` "(Right unit)"
    count <- SQL.query (SQL "SELECT count(*) AS n FROM people") [] connection # toAff >>= expectRight
    map JSON.unsafeStringify count.rows `shouldEqual` [ """{"n":3}""" ]
    SQL.closeStatement insert # toAff >>= expectRight

  it "cancels a statement that takes longer than the connection's timeout" do
    connection <- peopleDatabase
    result <- SQL.query countForever [] (SQL.withTimeout (Milliseconds 50.0) connection) # toAff
    show (map _.count result) `shouldEqual` "(Left TimedOut)"

  it "cancels statements once their Go.IO.Context is done" do
    connection <- peopleDatabase
    cancelled /\ stop <- Context.withCancel Context.background # toAff
    Context.cancel stop # toAff
    refused <- SQL.query (SQL "SELECT 1") [] (SQL.withContext cancelled connection) # toAff
    show (map _.count refused) `shouldEqual` "(Left Canceled)"
    shortLived /\ _ <- Context.withTimeout (Milliseconds 30.0) Context.background # toAff
    timedOut <- SQL.query countForever [] (SQL.withContext shortLived connection) # toAff
    show (map _.count timedOut) `shouldEqual` "(Left TimedOut)"

  it "lets fibers run while a statement runs on its thread" do
    connection <- peopleDatabase
    ticks <- Ref.new 0 # liftEffect
    ticker <- forkAff (tick ticks 100000)
    _ <- SQL.query countToThreeHundredThousand [] connection # toAff >>= expectRight
    counted <- Ref.read ticks # liftEffect
    killFiber (error "enough") ticker
    (counted > 3) `shouldEqual` true

  it "cancels the statement of a killed fiber, through withCancelAff's context" do
    connection <- peopleDatabase
    slow <- forkAff (withCancelAff Context.background \context -> SQL.query countForever [] (SQL.withContext context connection) # toAff)
    delay (Milliseconds 20.0)
    killFiber (error "enough") slow
    pinged <- SQL.ping (SQL.withTimeout (Milliseconds 1000.0) connection) # toAff
    show pinged `shouldEqual` "(Right unit)"
    finished <- joinFiber slow # attempt
    either (show >>> (_ `shouldEqual` "Error: enough")) (const (fail "expected the fiber killed")) finished

  it "stores blobs as Bytes" do
    connection <- SQLite.openInMemory # liftEffect >>= expectRight
    _ <- SQL.execute (SQL "CREATE TABLE files (content BLOB)") [] connection # toAff >>= expectRight
    _ <- SQL.execute (SQL "INSERT INTO files VALUES (?)") [ bytesParameter (Bytes.fromArray [ 0, 255, 7 ]) ] connection # toAff >>= expectRight
    row <- SQL.queryOne (SQL "SELECT content FROM files") [] connection # toAff >>= expectRight
    case row >>= readContent of
      Just bytes -> Bytes.toArray bytes `shouldEqual` [ 0, 255, 7 ]
      Nothing -> fail "expected the blob's bytes"

  it "keeps a file database between connections" do
    directory <- scratch
    let path = Filepath.join [ directory, FilePath "people.db" ]
    first <- SQLite.open path # liftEffect >>= expectRight
    createPeople first
    _ <- executeMutation insertPerson ada first # toAff >>= expectRight
    SQL.close first # toAff >>= expectRight
    second <- SQLite.open path # liftEffect >>= expectRight
    people <- executeSql @_ @Person (sql (nonArg "SELECT * FROM people")) {} second # toAff >>= expectRight
    people `shouldEqual` [ ada ]
    closed <- SQL.query (SQL "SELECT 1") [] first # toAff
    show (map _.count closed) `shouldEqual` "(Left AlreadyDone)"
  where
  ada = { name: "Ada", age: 46, height: 1.65, admin: true, nickname: Just "Countess" }
  bob = { name: "Bob", age: 31, height: 1.8, admin: false, nickname: Nothing }
  insertPerson = sql
    ( "INSERT INTO people (name, age, height, admin, nickname) VALUES ("
        ^ str @"name"
        ^ ", "
        ^ int @"age"
        ^ ", "
        ^ num @"height"
        ^ ", "
        ^ arg @Boolean @"admin"
        ^ ", "
        ^ arg @(Maybe String) @"nickname"
        ^ ")"
    )
  olderThan = sql ("SELECT * FROM people WHERE age > " ^ int @"age")
  countForever = SQL "WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n) SELECT count(*) FROM n"
  countToThreeHundredThousand = SQL "WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n WHERE i < 300000) SELECT count(*) AS n FROM n"
  readContent row = JSON.read_ row >>= \({ content } :: { content :: Foreign }) -> readBytes content

  changeMyMind :: Connection -> IO (Either String Unit)
  changeMyMind transaction = do
    _ <- executeMutation insertPerson bob transaction
    pure (Left "changed my mind")

  blowUp :: Connection -> IO (Either String Unit)
  blowUp transaction = do
    _ <- executeMutation insertPerson bob transaction
    throwIO (error "boom")

  insertTwo insert transaction = do
    _ <- SQL.executePrepared insert [ param "B", param 2 ] transaction
    SQL.executePrepared insert [ param "C", param 3 ] transaction

peopleDatabase :: Aff Connection
peopleDatabase = do
  connection <- SQLite.openInMemory # liftEffect >>= expectRight
  createPeople connection
  pure connection

createPeople :: Connection -> Aff Unit
createPeople connection = void $ SQL.execute createTable [] connection # toAff >>= expectRight
  where
  createTable = SQL "CREATE TABLE people (name TEXT PRIMARY KEY, age INTEGER NOT NULL, height REAL NOT NULL, admin BOOLEAN NOT NULL, nickname TEXT)"

tick :: Ref.Ref Int -> Int -> Aff Unit
tick ticks remaining = when (remaining > 0) do
  delay (Milliseconds 1.0)
  Ref.modify_ (_ + 1) ticks # liftEffect
  tick ticks (remaining - 1)

expectRight :: forall e a. Show e => Either e a -> Aff a
expectRight = either (liftEffect <<< throw <<< show) pure
