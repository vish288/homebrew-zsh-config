#!/usr/bin/env bash
# Point Formula/zsh-config.rb at the latest @vish288/zsh-config release on npm.
#
# Reads <registry>/@vish288/zsh-config/latest, downloads the tarball it names,
# computes its sha256 and rewrites the formula's `url` and `sha256` lines when
# either differs. Does nothing (exit 0) when the package is not on the registry
# yet (404) or the formula is already current.
#
# Usage: scripts/update-formula.sh [formula-path]
# Env:   REGISTRY_URL      registry base URL (default https://registry.npmjs.org)
#        GITHUB_OUTPUT     when set and the formula changed, receives
#                          `changed=true` and `version=<x.y.z>`
# Exit:  0 updated / already current / not published; 1 error; 130 INT; 143 TERM
set -euo pipefail

PKG="@vish288/zsh-config"
REGISTRY_URL="${REGISTRY_URL:-https://registry.npmjs.org}"
FORMULA="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/Formula/zsh-config.rb}"

TMP=""
cleanup() { [[ -n "$TMP" ]] && rm -rf "$TMP"; return 0; }
trap cleanup EXIT
trap 'cleanup; echo "update-formula: interrupted (SIGINT), nothing written" >&2; exit 130' INT
trap 'cleanup; echo "update-formula: terminated (SIGTERM), nothing written" >&2; exit 143' TERM

die() { echo "update-formula: $*" >&2; exit 1; }

[[ -f "$FORMULA" ]] || die "formula not found: $FORMULA"
TMP="$(mktemp -d)"

# 1. Latest metadata.
meta_url="${REGISTRY_URL%/}/${PKG}/latest"
code="$(curl -sS --retry 3 -o "$TMP/meta.json" -w '%{http_code}' "$meta_url")" \
  || die "could not reach $meta_url"
if [[ "$code" == "404" ]]; then
  echo "update-formula: $PKG is not on the registry yet (404); nothing to do"
  exit 0
fi
[[ "$code" == "200" ]] || die "$meta_url answered HTTP $code"

version="$(jq -er '.version' "$TMP/meta.json")" || die "no version in registry metadata"
tarball="$(jq -er '.dist.tarball' "$TMP/meta.json")" || die "no dist.tarball in registry metadata"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "unexpected version: $version"
[[ "$tarball" =~ ^https?://[A-Za-z0-9@._:/-]+$ ]] || die "unexpected tarball URL: $tarball"
# Homebrew derives the formula version from the URL's file name.
[[ "$tarball" == *"/zsh-config-${version}.tgz" ]] || die "tarball URL does not end in zsh-config-${version}.tgz: $tarball"

# 2. Checksum of what the URL really serves.
curl -fsSL --retry 3 -o "$TMP/pkg.tgz" "$tarball" || die "could not download $tarball"
sha="$(shasum -a 256 "$TMP/pkg.tgz" | cut -d' ' -f1)"
[[ "$sha" =~ ^[0-9a-f]{64}$ ]] || die "could not compute sha256"

# 3. Rewrite only if something differs.
[[ "$(grep -c '^  url "' "$FORMULA")" == 1 ]] || die "formula must have exactly one top-level url line"
[[ "$(grep -c '^  sha256 "' "$FORMULA")" == 1 ]] || die "formula must have exactly one top-level sha256 line"
if grep -qFx "  url \"$tarball\"" "$FORMULA" && grep -qFx "  sha256 \"$sha\"" "$FORMULA"; then
  echo "update-formula: already current at $version ($sha)"
  exit 0
fi

sed -E -e "s|^  url \".*\"$|  url \"$tarball\"|" -e "s|^  sha256 \".*\"$|  sha256 \"$sha\"|" \
  "$FORMULA" > "$TMP/formula.rb"
if ! { grep -qFx "  url \"$tarball\"" "$TMP/formula.rb" && grep -qFx "  sha256 \"$sha\"" "$TMP/formula.rb"; }; then
  die "rewrite did not produce the expected lines; formula left untouched"
fi
cat "$TMP/formula.rb" > "$FORMULA"

echo "update-formula: updated to $version ($sha)"
if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
  { echo "changed=true"; echo "version=$version"; } >> "$GITHUB_OUTPUT"
fi
