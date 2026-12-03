#!/usr/bin/env bash
# Checks that the web apps' copies of the family contract are byte-identical to the source of truth,
# apps/family/contract/tlt-family.ts (docs/family-app/03-plan.md §3.6). Exits 1 on any difference.
#
# Usage: apps/family/tool/check_contract_copies.sh [repo-root]
# The repo root defaults to three levels above this script.
set -euo pipefail

root="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)}"
source_file="apps/family/contract/tlt-family.ts"
copies=(
  "apps/cheder-flashcards/src/family/contract.ts"
  "apps/baalpeh/src/family/contract.ts"
)

if [ ! -f "$root/$source_file" ]; then
  echo "::error::Missing $source_file under $root"
  exit 1
fi

status=0
for copy in "${copies[@]}"; do
  if [ ! -f "$root/$copy" ]; then
    echo "::error file=$copy::Missing copy of $source_file"
    status=1
  elif ! cmp -s "$root/$source_file" "$root/$copy"; then
    echo "::error file=$copy::Differs from $source_file. Edit the source, then copy it: cp $source_file $copy"
    diff -u "$root/$source_file" "$root/$copy" || true
    status=1
  else
    echo "ok: $copy"
  fi
done
exit "$status"
