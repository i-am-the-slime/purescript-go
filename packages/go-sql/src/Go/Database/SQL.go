package ffi

import (
	"context"
	"database/sql"
	"errors"
	"fmt"
	"strings"
	"time"

	"github.com/i-am-the-slime/iris-go/eventloop"
	"github.com/i-am-the-slime/iris-go/foreignvalue"
	"github.com/i-am-the-slime/iris-go/object"
)

// Connection is a database's pool of connections, or one transaction on it, with the context
// every statement run on it starts from.
type Connection = *connection

type connection struct {
	pool        *sql.DB
	transaction *sql.Tx
	base        context.Context
	timeout     time.Duration
}

// Statement is a statement prepared on a pool. Run on a transaction's Connection, it runs in the
// transaction.
type Statement = *sql.Stmt

// SQLParameter is a parameter as yoga-sql-types made it.
type SQLParameter = any

type QueryResult struct {
	Rows  []any
	Count int
}

type PoolSettingsImpl struct {
	MaxOpen     int
	MaxIdle     int
	MaxLifetime float64
	MaxIdleTime float64
}

type statements interface {
	QueryContext(context.Context, string, ...any) (*sql.Rows, error)
	ExecContext(context.Context, string, ...any) (sql.Result, error)
}

func (conn Connection) statements() statements {
	if conn.transaction != nil {
		return conn.transaction
	}
	return conn.pool
}

// prepared is the statement, in the connection's transaction if it has one.
func (conn Connection) prepared(ctx context.Context, statement Statement) *sql.Stmt {
	if conn.transaction != nil {
		return conn.transaction.StmtContext(ctx, statement)
	}
	return statement
}

// context is what one statement runs under: the connection's context, its deadline if it has a
// timeout, and a cancel for the fiber that waits for it.
func (conn Connection) context() (context.Context, context.CancelFunc) {
	if conn.timeout > 0 {
		return context.WithTimeout(conn.base, conn.timeout)
	}
	return context.WithCancel(conn.base)
}

// Opening

func OpenImpl[R any](failed func(error) R, opened func(Connection) R, driver string, source string) R {
	pool, err := sql.Open(driver, source)
	if err != nil {
		return failed(err)
	}
	return opened(&connection{pool: pool, base: context.Background()})
}

func SetPoolSettingsImpl(settings PoolSettingsImpl, conn Connection) {
	conn.pool.SetMaxOpenConns(settings.MaxOpen)
	conn.pool.SetMaxIdleConns(settings.MaxIdle)
	conn.pool.SetConnMaxLifetime(milliseconds(settings.MaxLifetime))
	conn.pool.SetConnMaxIdleTime(milliseconds(settings.MaxIdleTime))
}

func WithTimeoutImpl(timeout float64, conn Connection) Connection {
	copied := *conn
	copied.timeout = milliseconds(timeout)
	return &copied
}

func WithContextImpl(ctx context.Context, conn Connection) Connection {
	copied := *conn
	copied.base = ctx
	return &copied
}

func milliseconds(amount float64) time.Duration {
	return time.Duration(amount * float64(time.Millisecond))
}

// Statements block the thread that runs them, as database/sql's calls do, until the database
// answers or the statement's context is done. They let go of the event loop while they wait, so
// fibers keep running even when one is run from Effect.

func blocking[A, R any](conn Connection, work func(context.Context) (A, error), failed func(error) R, succeeded func(A) R) R {
	ctx, cancel := conn.context()
	defer cancel()
	var value A
	var err error
	eventloop.Unlocked(func() { value, err = attempt(ctx, work) })
	if err != nil {
		return failed(err)
	}
	return succeeded(value)
}

// attempt turns a panic in the driver into an error, and names the context's end as the cause of
// a statement it interrupted, which a driver may report as an interruption of its own.
func attempt[A any](ctx context.Context, work func(context.Context) (A, error)) (value A, err error) {
	defer func() {
		if recovered := recover(); recovered != nil {
			err = fmt.Errorf("%v", recovered)
		}
		if err != nil && ctx.Err() != nil && !errors.Is(err, ctx.Err()) {
			err = errors.Join(ctx.Err(), err)
		}
	}()
	return work(ctx)
}

func QueryImpl[R any](failed func(error) R, succeeded func(QueryResult) R, conn Connection, statement string, parameters []any) R {
	return blocking(conn, func(ctx context.Context) (QueryResult, error) {
		return readRows(conn.statements().QueryContext(ctx, statement, arguments(parameters)...))
	}, failed, succeeded)
}

func ExecuteImpl[R any](failed func(error) R, succeeded func(int) R, conn Connection, statement string, parameters []any) R {
	return blocking(conn, func(ctx context.Context) (int, error) {
		return rowsAffected(conn.statements().ExecContext(ctx, statement, arguments(parameters)...))
	}, failed, succeeded)
}

func PrepareImpl[R any](failed func(error) R, succeeded func(Statement) R, conn Connection, statement string) R {
	return blocking(conn, func(ctx context.Context) (Statement, error) {
		return conn.pool.PrepareContext(ctx, statement)
	}, failed, succeeded)
}

func QueryPreparedImpl[R any](failed func(error) R, succeeded func(QueryResult) R, statement Statement, parameters []any, conn Connection) R {
	return blocking(conn, func(ctx context.Context) (QueryResult, error) {
		return readRows(conn.prepared(ctx, statement).QueryContext(ctx, arguments(parameters)...))
	}, failed, succeeded)
}

func ExecutePreparedImpl[R any](failed func(error) R, succeeded func(int) R, statement Statement, parameters []any, conn Connection) R {
	return blocking(conn, func(ctx context.Context) (int, error) {
		return rowsAffected(conn.prepared(ctx, statement).ExecContext(ctx, arguments(parameters)...))
	}, failed, succeeded)
}

func CloseStatementImpl[R any](failed func(error) R, done R, statement Statement) R {
	var err error
	eventloop.Unlocked(func() { err = statement.Close() })
	return outcome(failed, done, err)
}

// BeginImpl starts a transaction. It runs under the connection's context, not the statement's,
// since database/sql rolls a transaction back once its context is done.
func BeginImpl[R any](failed func(error) R, succeeded func(Connection) R, conn Connection) R {
	return blocking(conn, func(context.Context) (Connection, error) {
		if conn.transaction != nil {
			return nil, errors.New("sql: a transaction is already running on this connection")
		}
		transaction, err := conn.pool.BeginTx(conn.base, nil)
		if err != nil {
			return nil, err
		}
		return &connection{pool: conn.pool, transaction: transaction, base: conn.base, timeout: conn.timeout}, nil
	}, failed, succeeded)
}

func CommitImpl[R any](failed func(error) R, done R, conn Connection) R {
	return blocking(conn, func(context.Context) (struct{}, error) {
		return struct{}{}, conn.transaction.Commit()
	}, failed, func(struct{}) R { return done })
}

func RollbackImpl[R any](failed func(error) R, done R, conn Connection) R {
	return blocking(conn, func(context.Context) (struct{}, error) {
		return struct{}{}, conn.transaction.Rollback()
	}, failed, func(struct{}) R { return done })
}

func IsTransactionImpl(conn Connection) bool { return conn.transaction != nil }

func PingImpl[R any](failed func(error) R, done R, conn Connection) R {
	return blocking(conn, func(ctx context.Context) (struct{}, error) {
		return struct{}{}, conn.pool.PingContext(ctx)
	}, failed, func(struct{}) R { return done })
}

// CloseImpl closes the pool, once the statements that run finished.
func CloseImpl[R any](failed func(error) R, done R, conn Connection) R {
	var err error
	eventloop.Unlocked(func() { err = conn.pool.Close() })
	return outcome(failed, done, err)
}

func outcome[R any](failed func(error) R, done R, err error) R {
	if err != nil {
		return failed(err)
	}
	return done
}

func rowsAffected(result sql.Result, err error) (int, error) {
	if err != nil {
		return 0, err
	}
	count, err := result.RowsAffected()
	return int(count), err
}

// Parameters

// arguments turns yoga-sql-types' parameters into values database/sql binds: a Maybe's pointer
// becomes its value or NULL, and a Foreign object or array, a JSON value, its JSON text.
func arguments(parameters []any) []any {
	values := make([]any, len(parameters))
	for i, parameter := range parameters {
		values[i] = argument(parameter)
	}
	return values
}

func argument(value any) any {
	switch v := value.(type) {
	case *any:
		if v == nil {
			return nil
		}
		return argument(*v)
	case []any, foreignObject:
		return foreignvalue.UnsafeStringify(v)
	}
	return value
}

// foreignObject is a Foreign object: a table of its keys and values.
type foreignObject = *struct {
	Index object.Index
	Ints  int
	Keys  []string
	Vals  []any
}

// Rows

// readRows makes each row a Foreign object of its column names, for yoga-json to read.
func readRows(rows *sql.Rows, err error) (QueryResult, error) {
	if err != nil {
		return QueryResult{}, err
	}
	defer rows.Close()
	names, err := rows.Columns()
	if err != nil {
		return QueryResult{}, err
	}
	types, err := rows.ColumnTypes()
	if err != nil {
		return QueryResult{}, err
	}
	declared := make([]string, len(types))
	for i, column := range types {
		declared[i] = strings.ToUpper(column.DatabaseTypeName())
	}
	scanned := make([]any, len(names))
	targets := make([]any, len(names))
	for i := range scanned {
		targets[i] = &scanned[i]
	}
	result := []any{}
	for rows.Next() {
		if err := rows.Scan(targets...); err != nil {
			return QueryResult{}, err
		}
		values := make([]any, len(names))
		for i, value := range scanned {
			values[i] = columnValue(declared[i], value)
		}
		result = append(result, object.FromEntries(names, values))
	}
	if err := rows.Err(); err != nil {
		return QueryResult{}, err
	}
	return QueryResult{Rows: result, Count: len(result)}, nil
}

// columnValue is a column's value as a Foreign: integers are Ints, those of a BOOLEAN column
// Booleans, times their RFC 3339 text (a DATE column's just the date), and blobs Bytes.
func columnValue(declared string, value any) any {
	switch v := value.(type) {
	case int64:
		if declared == "BOOLEAN" || declared == "BOOL" {
			return v != 0
		}
		return int(v)
	case time.Time:
		if declared == "DATE" {
			return v.Format(time.DateOnly)
		}
		return v.Format(time.RFC3339Nano)
	}
	return value
}

func BytesImpl[R any](absent R, present func([]byte) R, value any) R {
	if bytes, ok := value.([]byte); ok {
		return present(bytes)
	}
	return absent
}

func BytesParameterImpl(bytes []byte) any { return bytes }

// Errors

// databaseClosed is the text of the error database/sql returns for a closed pool, which it
// doesn't export.
const databaseClosed = "sql: database is closed"

// sqliteError is the error modernc.org/sqlite returns, recognised by its method so that this
// package works with any driver.
type sqliteError interface {
	error
	Code() int
}

func ClassifyImpl[R, C any](
	timedOut R,
	canceled R,
	busy func(string) R,
	constraint func(C) func(string) R,
	done R,
	other func(error) R,
	unique, primaryKey, notNull, foreignKey, check, otherConstraint C,
	err error,
) R {
	switch {
	case errors.Is(err, context.DeadlineExceeded):
		return timedOut
	case errors.Is(err, context.Canceled):
		return canceled
	case errors.Is(err, sql.ErrTxDone), errors.Is(err, sql.ErrConnDone), err.Error() == databaseClosed:
		return done
	}
	var coded sqliteError
	if !errors.As(err, &coded) {
		return other(err)
	}
	const (
		sqliteBusy       = 5
		sqliteLocked     = 6
		sqliteConstraint = 19
		sqliteInterrupt  = 9
	)
	switch coded.Code() & 0xff {
	case sqliteBusy, sqliteLocked:
		return busy(coded.Error())
	case sqliteInterrupt:
		return canceled
	case sqliteConstraint:
		kind := otherConstraint
		switch coded.Code() {
		case 2067:
			kind = unique
		case 1555:
			kind = primaryKey
		case 1299:
			kind = notNull
		case 787:
			kind = foreignKey
		case 275:
			kind = check
		}
		return constraint(kind)(coded.Error())
	}
	return other(err)
}
