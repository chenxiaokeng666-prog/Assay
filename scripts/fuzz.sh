#!/usr/bin/env bash
# Discover and run every Go fuzz target in the module for FUZZTIME.
# Shared by `make fuzz` and the GitHub Actions CI fuzz job so new Fuzz*
# targets are picked up automatically without editing Makefile or workflows.
set -uo pipefail

FUZZTIME="${1:-${FUZZTIME:-5m}}"
failed=0
found=0

while IFS= read -r pkg; do
  [ -n "$pkg" ] || continue
  targets="$(go test "$pkg" -list '^Fuzz' 2>/dev/null | grep -E '^Fuzz' || true)"
  [ -n "$targets" ] || continue
  while IFS= read -r target; do
    [ -n "$target" ] || continue
    found=$((found + 1))
    if [ "${GITHUB_ACTIONS:-}" = "true" ]; then
      echo "::group::fuzz $target ($pkg)"
    else
      echo "==> fuzz $target ($pkg) for $FUZZTIME"
    fi
    if ! go test "$pkg" -run '^$' -fuzz "^${target}$" -fuzztime "$FUZZTIME"; then
      failed=1
    fi
    if [ "${GITHUB_ACTIONS:-}" = "true" ]; then
      echo "::endgroup::"
    fi
  done <<< "$targets"
done < <(go list ./...)

if [ "$found" -eq 0 ]; then
  if [ "${GITHUB_ACTIONS:-}" = "true" ]; then
    echo "::warning title=Fuzz::No fuzz targets found in the module; add a Fuzz* test to make this job meaningful."
  else
    echo "warning: no fuzz targets found in the module" >&2
  fi
else
  echo "Ran $found fuzz target(s) for $FUZZTIME each."
fi

if [ "$failed" -ne 0 ]; then
  exit 1
fi
