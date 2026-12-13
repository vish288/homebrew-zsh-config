#!/usr/bin/env bash
# Offline test for scripts/update-formula.sh.
#
# Serves a fake registry (python3 http.server on a free local port) from a temp
# directory and checks, against a temp copy of the formula: rewrite when out of
# date, no change when current, clean exit on 404, failure on a bad tarball URL
# and on bad metadata. The real formula is never touched.
#
# Usage: scripts/test-update-formula.sh [tarball]
#   tarball  package tarball to serve as version 1.8.7 (default: a tiny one
#            built on the fly); its sha256 is computed independently here.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tarball_in="${1:-}"
tmp="$(mktemp -d)"
server_pid=""
cleanup() {
  [[ -n "$server_pid" ]] && kill "$server_pid" 2>/dev/null || true
  rm -rf "$tmp"
}
trap cleanup EXIT
trap 'cleanup; exit 130' INT
trap 'cleanup; exit 143' TERM

fail() { echo "FAIL: $*" >&2; exit 1; }
ok() { echo "ok: $*"; }

# Fixture tarball and its independent checksum.
if [[ -z "$tarball_in" ]]; then
  mkdir -p "$tmp/pkg/package"
  echo test > "$tmp/pkg/package/zshrc"
  tar -czf "$tmp/fixture.tgz" -C "$tmp/pkg" package
  tarball_in="$tmp/fixture.tgz"
fi
want="$(shasum -a 256 "$tarball_in" | cut -d' ' -f1)"

# Fake registry: <root>/<case>/@vish288/zsh-config/latest (+ the tarball).
root="$tmp/root"
mkdir -p "$root"
python3 -u -m http.server 0 --bind 127.0.0.1 --directory "$root" > "$tmp/server.log" 2>&1 &
server_pid=$!
port=""
for _ in $(seq 50); do
  port="$(sed -n 's/.*port \([0-9][0-9]*\).*/\1/p' "$tmp/server.log" | head -n1)"
  [[ -n "$port" ]] && break
  sleep 0.1
done
[[ -n "$port" ]] || fail "fake registry did not start"
base="http://127.0.0.1:$port"

mkcase() { # <case> <tarball-file-or-empty> <latest-json>
  mkdir -p "$root/$1/@vish288/zsh-config/-"
  [[ -z "$2" ]] || cp "$2" "$root/$1/@vish288/zsh-config/-/zsh-config-1.8.7.tgz"
  [[ -z "$3" ]] || printf '%s' "$3" > "$root/$1/@vish288/zsh-config/latest"
}
meta() { printf '{"name":"@vish288/zsh-config","version":"1.8.7","dist":{"tarball":"%s/%s/@vish288/zsh-config/-/zsh-config-1.8.7.tgz"}}' "$base" "$1"; }

mkcase good "$tarball_in" "$(meta good)"
mkcase notfound "" ""
mkcase notarball "" "$(meta notarball)"
mkcase badjson "" "not json"

# Out-of-date formula: current one with the 1.6.0 archive url and checksum.
formula="$tmp/zsh-config.rb"
sed -E -e 's|^  url ".*"$|  url "https://registry.npmjs.org/@vish288/zsh-config/-/zsh-config-1.6.0.tgz"|' \
       -e 's|^  sha256 ".*"$|  sha256 "0000000000000000000000000000000000000000000000000000000000000000"|' \
  "$here/Formula/zsh-config.rb" > "$formula"
cp "$formula" "$tmp/original.rb"

run() { REGISTRY_URL="$base/$1" GITHUB_OUTPUT="$tmp/out" "$here/scripts/update-formula.sh" "$formula" 2>&1; }

# 1. Out of date -> rewritten.
: > "$tmp/out"
run good > "$tmp/log" || fail "out-of-date run exited non-zero: $(cat "$tmp/log")"
grep -qFx "  url \"$base/good/@vish288/zsh-config/-/zsh-config-1.8.7.tgz\"" "$formula" || fail "url not rewritten"
grep -qFx "  sha256 \"$want\"" "$formula" || fail "sha256 not rewritten to $want"
[[ "$(diff "$tmp/original.rb" "$formula" | grep -c '^>')" == 2 ]] || fail "more than url and sha256 changed"
[[ "$(cat "$tmp/out")" == $'changed=true\nversion=1.8.7' ]] || fail "GITHUB_OUTPUT not written"
ok "out of date: url and sha256 rewritten (sha256 $want), nothing else changed"

# 2. Current -> untouched.
before="$(shasum -a 256 "$formula")"
: > "$tmp/out"
run good > "$tmp/log" || fail "current run exited non-zero"
grep -q 'already current' "$tmp/log" || fail "no 'already current' message"
[[ "$before" == "$(shasum -a 256 "$formula")" ]] || fail "formula changed when current"
[[ ! -s "$tmp/out" ]] || fail "GITHUB_OUTPUT written when current"
ok "current: no change"

# 3. Registry 404 -> exit 0, untouched.
cp "$tmp/original.rb" "$formula"
run notfound > "$tmp/log" || fail "404 run exited non-zero"
grep -q 'not on the registry yet' "$tmp/log" || fail "no 404 message"
cmp -s "$tmp/original.rb" "$formula" || fail "formula changed on 404"
ok "404: clean exit 0, no change"

# 4. Errors -> non-zero, untouched.
if run notarball > "$tmp/log"; then fail "missing tarball did not fail"; fi
cmp -s "$tmp/original.rb" "$formula" || fail "formula changed on download error"
ok "download error: non-zero ($(tail -n1 "$tmp/log"))"
if run badjson > "$tmp/log"; then fail "bad metadata did not fail"; fi
cmp -s "$tmp/original.rb" "$formula" || fail "formula changed on parse error"
ok "parse error: non-zero ($(tail -n1 "$tmp/log"))"

echo "all checks passed"
