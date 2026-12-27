#!/usr/bin/env bash
# Run on the existing Linux server. Authenticate gh with a read-only repo Actions token.
set -euo pipefail
: "${REPO:?Set REPO=owner/private-repository}"
: "${DEST:?Set DEST=/path/to/private/ipa-directory}"
mkdir -p "$DEST"
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
run="$(gh run list -R "$REPO" --workflow build-ios.yml --branch main --status success --limit 1 --json databaseId --jq '.[0].databaseId // empty')"
test -n "$run"
gh run download "$run" -R "$REPO" -n WaneFinance-ipa -D "$stage"
test -s "$stage/WaneFinance.ipa"
expected="$(awk 'NR==1{print $1}' "$stage/WaneFinance.ipa.sha256")"
actual="$(sha256sum "$stage/WaneFinance.ipa" | awk '{print $1}')"
[[ "$expected" == "$actual" ]]
install -m 0644 "$stage/WaneFinance.ipa" "$DEST/.WaneFinance.ipa.tmp"
mv "$DEST/.WaneFinance.ipa.tmp" "$DEST/WaneFinance.ipa"
printf '%s  WaneFinance.ipa\n' "$actual" > "$DEST/WaneFinance.ipa.sha256"
printf 'Downloaded verified artifact from Actions run %s\n' "$run"
