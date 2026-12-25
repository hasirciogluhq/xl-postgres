#!/usr/bin/env bash
# A throwaway PostgreSQL server for the tests, with its data in <dir> (an absolute path).
#   test/server.sh start <dir> [port]     prints the environment the tests need, as NAME=value lines
#   test/server.sh stop <dir>
# With PGIMAGE set (`postgres:19`) the server runs in a container of that image, which needs Docker on Linux. Otherwise its programs
# come from $PGBIN, else from PATH, else from the usual places.
# Logins: `scram`, `md5` and `plain` with the password "pässword %1", each named after how the server asks for it; `stock`, whose
# password is stored the way the version does by itself; `trusted` without a password. All of them may use TLS, `tlsonly` has to.
set -eu
command=${1:?usage: test/server.sh start|stop <dir> [port]}
dir=${2:?the data directory}
port=${3:-54329}
image=${PGIMAGE:-}
[ -f "$dir/image" ] && image=$(cat "$dir/image")
container=xl-postgres-$(basename "$dir")

if [ -n "$image" ]; then
  root() { docker exec -i "$container" "$@"; }
  as() { docker exec -i -u postgres -e PGCLIENTENCODING=UTF8 "$container" "$@"; }
  if [ "$command" = stop ]; then
    root rm -rf "$dir/data"                             # it belongs to a user of the container
    docker rm -f "$container" >/dev/null
    exit
  fi
  mkdir -p "$dir"
  echo "$image" >"$dir/image"
  docker run -d --name "$container" --network host -v "$dir:$dir" --entrypoint sleep "$image" infinity >/dev/null
  bin=$(root sh -c 'dirname "$(command -v pg_ctl)"')
else
  root() { "$@"; }
  # The server refuses to run as root.
  as() {
    if [ "$(id -u)" = 0 ]; then (cd / && su postgres -s /bin/sh -c "PGCLIENTENCODING=UTF8 $(printf '%q ' "$@")")
    else PGCLIENTENCODING=UTF8 "$@"; fi
  }
  bin=${PGBIN:-}
  if [ -z "$bin" ]; then
    if command -v pg_ctl >/dev/null 2>&1; then bin=$(dirname "$(command -v pg_ctl)")
    else for d in /usr/lib/postgresql/*/bin /opt/homebrew/opt/postgresql*/bin; do [ -x "$d/pg_ctl" ] && bin=$d; done; fi
  fi
  command -v cygpath >/dev/null 2>&1 && [ -n "$bin" ] && bin=$(cygpath -u "$bin")
  [ -n "$bin" ] || { echo "no PostgreSQL server found: set PGBIN or PGIMAGE" >&2; exit 1; }
  if [ "$command" = stop ]; then
    as "$bin/pg_ctl" -D "$dir/data" -m immediate stop >/dev/null
    exit
  fi
  mkdir -p "$dir"
fi

# A certificate authority and a certificate for localhost.
subject=/CN; case "$(uname -s)" in MINGW* | MSYS*) subject=//CN ;; esac     # Git Bash takes /CN for a path
openssl req -x509 -newkey rsa:2048 -nodes -days 30 -subj "$subject=xl-postgres test CA" \
  -addext "keyUsage=critical,keyCertSign" -keyout "$dir/ca.key" -out "$dir/ca.crt" 2>/dev/null
openssl req -newkey rsa:2048 -nodes -subj "$subject=localhost" -keyout "$dir/server.key" -out "$dir/server.csr" 2>/dev/null
printf 'subjectAltName=DNS:localhost\nbasicConstraints=CA:FALSE\nextendedKeyUsage=serverAuth\n' >"$dir/server.ext"
openssl x509 -req -in "$dir/server.csr" -CA "$dir/ca.crt" -CAkey "$dir/ca.key" -CAcreateserial -days 30 \
  -extfile "$dir/server.ext" -out "$dir/server.crt" 2>/dev/null

root mkdir -p "$dir/data"
owned() { if [ -n "$image" ] || [ "$(id -u)" = 0 ]; then root chown postgres "$@"; fi; }
owned "$dir/data"
as "$bin/initdb" -D "$dir/data" -U postgres -A trust -E UTF8 --locale=C >"$dir/initdb.log"
root cp "$dir/server.crt" "$dir/server.key" "$dir/data/"
root chmod 600 "$dir/data/server.key"
owned "$dir/data/server.crt" "$dir/data/server.key"

# TLS and the storage of passwords stay as the version sets them by itself.
as tee -a "$dir/data/postgresql.conf" >/dev/null <<EOF
port = $port
listen_addresses = 'localhost'
unix_socket_directories = ''
ssl = on
fsync = off
max_connections = 50
EOF
as tee "$dir/data/pg_hba.conf" >/dev/null <<EOF
hostssl   all tlsonly  all scram-sha-256
host      all scram    all scram-sha-256
host      all md5      all md5
host      all stock    all md5
host      all plain    all password
host      all trusted  all trust
host      all postgres all trust
EOF
as "$bin/pg_ctl" -D "$dir/data" -l "$dir/data/server.log" -w start >/dev/null || { root cat "$dir/data/server.log" >&2; exit 1; }
as "$bin/psql" -q -h localhost -p "$port" -U postgres -v ON_ERROR_STOP=1 postgres <<'EOF'
create role stock login password 'pässword %1';
create role plain login password 'pässword %1';
create role trusted login superuser;
set password_encryption = 'scram-sha-256';
create role scram login password 'pässword %1';
create role tlsonly login password 'pässword %1';
set password_encryption = 'md5';
create role md5 login password 'pässword %1';
create database test owner trusted;
EOF

ca=$dir/ca.crt
command -v cygpath >/dev/null 2>&1 && ca=$(cygpath -m "$ca")
echo "XLPG_PORT=$port"
echo "XLPG_CA=$ca"
