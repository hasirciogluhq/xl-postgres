#!/usr/bin/env bash
# Builds every test/*.test.xl at -O0 and -O2 and runs it, then builds and runs the examples, all against a real PostgreSQL server.
#   test/run.sh <xlc> <xl-std src dir> <xl-fiber dir> <xl-color dir>
# The server is the one test/server.sh starts (PGBIN or PGIMAGE say which), or a running one when XLPG_PORT and XLPG_CA are set.
set -u
root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
# Git Bash on Windows: xlc is a Windows program and needs `D:/a/...`, not `/d/a/...`.
command -v cygpath >/dev/null 2>&1 && root=$(cygpath -m "$root")
usage="usage: test/run.sh <xlc> <xl-std src dir> <xl-fiber dir> <xl-color dir>"
xlc=${1:?$usage}; std=${2:?$usage}; fiber=${3:?$usage}; color=${4:?$usage}
exe=; case "$(uname -s)" in MINGW* | MSYS* | CYGWIN*) exe=.exe ;; esac
server=
finish() {
  [ -n "$server" ] && "$root/test/server.sh" stop "$server"
  rm -rf "$work"
}
trap finish EXIT

if [ -z "${XLPG_PORT:-}" ]; then
  chmod 755 "$work"
  server=$work/server
  "$root/test/server.sh" start "$server" >"$work/env" || exit 1
  export XLPG_PORT XLPG_CA
  XLPG_PORT=$(sed -n 's/^XLPG_PORT=//p' "$work/env")
  XLPG_CA=$(sed -n 's/^XLPG_CA=//p' "$work/env")
fi
export DATABASE_URL="postgres://trusted@localhost:$XLPG_PORT/test?sslmode=disable"

pass=0; fail=0
build() {  # source output flags...
  local src=$1 out=$2; shift 2
  "$xlc" "$src" -M "std=$std" --import std -M "github.com/hasirciogluhq/xl-postgres=$root/src" \
    -M "github.com/hasirciogluhq/xl-fiber=$fiber/src" -M "github.com/hasirciogluhq/xl-color=$color" \
    -DfeatureDefaultAllocator=true "$@" -o "$out" >"$work/log" 2>&1
}
report() {  # name ok
  if [ "$2" = 0 ]; then echo "ok   [$1]"; pass=$((pass + 1)); else echo "FAIL [$1]"; cat "$work/log"; fail=$((fail + 1)); fi
}

for src in "$root"/test/*.test.xl; do
  for opt in -O0 -O2; do
    name=$(basename "$src" .test.xl)
    build "$src" "$work/$name$exe" "$opt" && timeout 120 "$work/$name$exe" >"$work/log" 2>&1
    report "$name $opt" $?
  done
done
for src in "$root"/examples/*.xl; do
  name=$(basename "$src" .xl)
  build "$src" "$work/ex$name$exe" && timeout 60 "$work/ex$name$exe" >"$work/log" 2>&1
  report "examples/$name" $?
done

echo "$pass passed, $fail failed"
[ "$fail" = 0 ]
