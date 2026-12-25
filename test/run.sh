#!/usr/bin/env bash
# Runs the tests at -O0 and -O2, one file at a time because they share the server, then the examples, all against a real PostgreSQL
# server: the one test/server.sh starts (PGBIN or PGIMAGE say which), or a running one when XLPG_PORT and XLPG_CA are set.
set -u
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root" || exit 1
work=$(mktemp -d)
server=
finish() {
  [ -n "$server" ] && "$root/test/server.sh" stop "$server"
  rm -rf "$work"
}
trap finish EXIT

xl pkg install || exit 1
if [ -z "${XLPG_PORT:-}" ]; then
  chmod 755 "$work"
  server=$work/server
  "$root/test/server.sh" start "$server" >"$work/env" || exit 1
  export XLPG_PORT XLPG_CA
  XLPG_PORT=$(sed -n 's/^XLPG_PORT=//p' "$work/env")
  XLPG_CA=$(sed -n 's/^XLPG_CA=//p' "$work/env")
fi
export DATABASE_URL="postgres://trusted@localhost:$XLPG_PORT/test?sslmode=disable"

fail=0
for opt in -O0 -O2; do
  echo "== xl test $opt"
  timeout 300 xl test -j 1 "$opt" || fail=1
done
for src in examples/*.xl; do
  if xl build "$src" -o "$work/example.exe" && timeout 60 "$work/example.exe" >"$work/log" 2>&1; then
    echo "ok   [$src]"
  else
    echo "FAIL [$src]"; [ -f "$work/log" ] && cat "$work/log"; fail=1
  fi
done
exit $fail
