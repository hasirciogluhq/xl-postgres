# xl-postgres

An asynchronous PostgreSQL driver with a connection pool for xlang, on xl-fiber.

## Rules

- Repo content is English. User chat is Turkish.
- No libpq, no OpenSSL, no other external library, neither linked nor loaded. TLS and cryptography come from the standard library, and
  only `channel.xl` touches TLS.
- Works with every PostgreSQL version of the README table, in its default configuration.
- Modern, compact xlang. File edits use the built-in Read/Edit/Write tools.
- Never add `Co-Authored-By` trailers or any AI attribution to commits, pull requests or files.
- release-please makes the releases from Conventional Commits; never edit `version.xl`, `CHANGELOG.md` or
  `.release-please-manifest.json`, or push a version tag, by hand.

## Layout

| File in `src/` | |
|---|---|
| `wire.xl` | The messages of the protocol, both directions |
| `scram.xl` | SCRAM-SHA-256 and the MD5 login |
| `channel.xl` | The byte stream to the server, plain or TLS |
| `session.xl` | One logged-in connection: queries, the statement cache, cancelling |
| `executor.xl` | The methods connections and transactions share; batches, streams, COPY |
| `connection.xl`, `pool.xl` | What a program opens |
| `params.xl`, `values.xl`, `rows.xl`, `derive.xl` | Values to and from the server, `@fromRow` |
| `config.xl`, `error.xl` | The connection URL; `PgError` |

## Traps of xlc 1.0.0-rc.19

- `f()?` alone in a statement frees a droppable Ok value twice: internal functions called that way return `bool`.
- `x = f(|| ...)` as the last statement of a nested `else` is dropped without a word.
- A generic method belongs into the class body. In an `impl` block it is not inherited, and its parameter types are looked up in the
  module of the caller.
- `switch` on a droppable enum moves the payload out; look at it with `switch *pointer`.
- A program imports the package by its full name, never as `../index`: `@fromRow` does, and two names make two modules.

## Test

`test/run.sh <xlc> <xl-std/src> <xl-fiber> <xl-color>`; `PGIMAGE=postgres:14` picks a version. A running server from
`test/server.sh start <dir>` serves single tests: export the `XLPG_*` lines it prints.
