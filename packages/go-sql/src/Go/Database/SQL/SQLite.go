package ffi

import (
	// The pure Go SQLite, without cgo. It registers itself with database/sql as "sqlite".
	_ "modernc.org/sqlite"
)

var DriverNameImpl = "sqlite"
