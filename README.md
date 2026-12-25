# xl-postgres

An asynchronous PostgreSQL driver with a connection pool for [xlang](https://github.com/hasirciogluhq/xlang), on the fibers of
[xl-fiber](https://github.com/hasirciogluhq/xl-fiber). It plays the role tokio-postgres and sqlx play for Rust.

It speaks the PostgreSQL protocol itself. There is no libpq, no OpenSSL and no other C library behind it: TLS, SCRAM and the rest are
xlang code from the standard library.

A query waits like any other call, and only its fiber waits: there is no `async` or `await`.

## Install

```sh
xl pkg install github.com/hasirciogluhq/xl-postgres
```

It needs an xl-std newer than v1.8.0.

## Example

```xl
from "std" import println, String, Option, Result
from "github.com/hasirciogluhq/xl-fiber" import FiberContext
from "github.com/hasirciogluhq/xl-postgres" import openPool, params, fromRow, Pool, Transaction, PgError

@fromRow
class User {
    id: i64
    name: String
    @rename("invited_by") invitedBy: Option<i64>
}

fn work(db: *Pool) -> Result<bool, PgError> {
    local ada := db.one<User>("insert into users (name) values ($1) returning *", params("ada"))?
    for user in db.all<User>("select * from users order by id", params())? { println("{} {}", user.id, &user.name) }

    // committed when the closure returns Ok, rolled back when it returns an error
    return db.transaction(|tx: *Transaction| -> Result<bool, PgError> {
        tx.exec("update accounts set amount = amount - $1 where owner = $2", params(100, 1))?
        tx.exec("update accounts set amount = amount + $1 where owner = $2", params(100, 2))?
        return Result.Ok(true)
    })
}

@entry fn main() -> i32 {
    local ctx := FiberContext()
    ctx.spawn(|| {
        local db := openPool(&ctx, "postgres://user:password@localhost/shop?sslmode=require").unwrap()
        local r := work(&db)
        if r.isErr() { println("{}", r.unwrapErr().text()) }
    })
    ctx.run()
    return 0
}
```

[`examples/hello.xl`](examples/hello.xl) is the smallest program, [`examples/tour.xl`](examples/tour.xl) shows every main piece. Both
read `DATABASE_URL`.

## Versions of PostgreSQL

CI runs all tests against each of these, with the TLS and password settings the version has by default:

| PostgreSQL | |
|---|---|
| 19, 18, 17, 16, 15 | supported by the PostgreSQL project |
| 14, 13, 12, 11, 10 | no longer supported there, tested all the same |

## What it has

`Connection` (from `openConnection`), `PooledConnection` (from `pool.acquire()`) and `Transaction` have the same methods. `Pool` has
those marked with a star and borrows a connection for each call.

| Method | What it does |
|---|---|
| `query(sql, params(..))` * | The rows of one statement, as `Rows` |
| `exec(sql, params(..))` * | Runs one statement; how many rows it changed |
| `all<T>`, `find<T>`, `one<T>` * | The rows as objects of a `@fromRow` type: all, the first if any, the first or `NoRows` |
| `scalar<T>` * | The first column of the first row |
| `script(sql)`, `scriptRows(sql)` * | Several statements separated by `;`, such as a migration |
| `batch(&b)` * | Many statements in one round trip, all of them or none |
| `transaction(f)` * | Runs a closure in a transaction |
| `begin()`, `begin(options)` | A `Transaction` to `commit()` or `rollback()`; inside another one, a savepoint. Dropped, it rolls back |
| `stream(sql, params(..), n)` | The rows of a big result, `n` at a time |
| `copyIn(sql)`, `copyOut(sql)` | `COPY`, the fastest way to move many rows |
| `notify(channel, payload)` * | Sends a notification |
| `cancelToken()` | Cancels the running statement from another task |
| `takeNotices()`, `parameter(name)` | What the server said on the side |

`Connection` also has `listen(channel)`, `unlisten(channel)` and `notification(ms)`.

**Statements** are prepared the first time and reused, up to 256 for each connection. When a table changes under one, it is prepared
again without the program noticing. A query costs one round trip, the first time too.

**Cancellation and timeouts** are those of xl-fiber: `ctx.timeout(500, || { r = db.query(..) })`. A statement that is interrupted is
also cancelled on the server, and its connection is closed; a pool opens a new one.

**Errors** are `PgError` values. `kind` says what failed; for an error of the server `code` is the SQLSTATE and `detail`, `hint`,
`constraint`, `position` and the others are filled in. `isUniqueViolation()`, `isRetryable()` and their kin name the common ones.

## Types

| xlang | PostgreSQL |
|---|---|
| `bool` | `boolean` |
| `i16`, `i32`, `i64` and the other integers | `smallint`, `integer`, `bigint` |
| `f32`, `f64` | `real`, `double precision` |
| `String` | every type, as its text: `text`, `varchar`, `numeric`, `json`, `jsonb`, `inet`, enums, ... |
| `Bytes` | `bytea` |
| `Timestamp`, `Date`, `TimeOfDay` | `timestamptz` and `timestamp` (as UTC), `date`, `time` |
| `Uuid` | `uuid` |
| `Option<T>` | `NULL` or a `T` |
| `Vec<T>` | one-dimensional arrays |

A parameter takes the type the statement gives it. Types of your own implement `ToSql` and `FromSql`.

## Connection URL

`postgres://user:password@host:port/database?name=value&...`, with `%XX` for special characters.

| Option | |
|---|---|
| `sslmode` | `prefer` (default): TLS when the server has a certificate that verifies, else plain text. `require`: TLS with a verified certificate or no connection. `disable`: plain text |
| `connect_timeout` | Seconds, 10 by default |
| `application_name` | `xl-postgres` by default |
| `statement_cache` | Prepared statements a connection keeps; `0` for a pooler that cannot hold them |
| `search_path`, `options` | Settings the session starts with |

`require` always verifies the certificate and the name, unlike the mode of that name in libpq. A certificate authority of your own is
added for the whole program with `trustSetBundle` of the standard library.

## Limits

- No Unix sockets, client certificates, GSSAPI, SCRAM channel binding or several hosts in one URL.
- A password with characters outside ASCII is sent as it is written, without the normalization of SASLprep.
- With xlc 1.0.0-rc.19, do not throw away the result of `batch`, `query` or `scriptRows` in a statement that is only `db.batch(&b)?`: the
  compiler frees it twice. Give it a name: `local done := db.batch(&b)?`. `exec`, `script` and the others are not concerned.

## Development

```sh
test/run.sh xlc ../xl-std/src ../xl-fiber ../xl-color                          # with an installed PostgreSQL
PGIMAGE=postgres:19 test/run.sh xlc ../xl-std/src ../xl-fiber ../xl-color      # with a container
```

See [CONTRIBUTING.md](CONTRIBUTING.md). Licensed under the [Apache License 2.0](LICENSE).
