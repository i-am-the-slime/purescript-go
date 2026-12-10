# notes-in-sqlite

Reads its settings from `config.yaml` and `.env`, and adds the notes `config.yaml` lists to
the ones SQLite has from earlier runs, all of them in one transaction, and prints them all. It runs
in `IO`, from `launchIO_`.

What it uses:

- `DotEnv.load` from `go-config`, which puts `.env`'s variables into the environment, unless your
  shell set them already. `NOTES_AUTHOR` shows `$USER` and `${NOTES_DATABASE}` being filled in.
- `YAML.readFile @Config`, which reads `config.yaml` straight into a record. The `database`
  section takes its timeout and pool size from `defaults` with a merge key (`<<: *defaults`).
- `SQLite.open`, `setPoolSettings` and `withTimeout` from `go-sql`, so no statement takes longer
  than `timeoutMs`.
- `withTransaction` with `executeMutation`, which commits once every note is in, and
  `executeSql @_ @StoredNote`, which reads the rows back into records. `created` is a `DATETIME`,
  so it comes back as RFC 3339 text.

## Running it

```bash
cd examples/notes-in-sqlite
googoo run
```

```
stored 2 more notes in notes.db, which now has 2:
  1. Buy milk [errand] by mark, via notes.db at 2026-12-10T09:33:06Z
  2. Try go-sql [work, go] by mark, via notes.db at 2026-12-10T09:33:06Z
```

Run it again and the same two notes go in once more, next to the first two:

```
stored 2 more notes in notes.db, which now has 4:
  1. Buy milk [errand] by mark, via notes.db at 2026-12-10T09:33:06Z
  2. Try go-sql [work, go] by mark, via notes.db at 2026-12-10T09:33:06Z
  3. Buy milk [errand] by mark, via notes.db at 2026-12-10T09:33:06Z
  4. Try go-sql [work, go] by mark, via notes.db at 2026-12-10T09:33:06Z
```

`NOTES_DATABASE=other.db googoo run` stores them somewhere else, since the shell beats `.env`.
A mistake in `config.yaml` stops it with the line it's on:

```
(SyntaxError { line: (Just 2), column: Nothing, message: "did not find expected ',' or '}'" })
```
