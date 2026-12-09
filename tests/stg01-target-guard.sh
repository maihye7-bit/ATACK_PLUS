#!/usr/bin/env bash
set -euo pipefail

STAGING_REF="nrplwdgokhwftysjwzdh"
PRODUCTION_REF="nstfwjvvdpzppkpnatfj"
MODE="${1:-static}"

fail() { echo "STOP: $*" >&2; exit 2; }

# 1) Never permit an implicit Production target in config.toml.
if [[ -f supabase/config.toml ]]; then
  if grep -Fq "$PRODUCTION_REF" supabase/config.toml; then
    fail "config.toml contains the Production project ref."
  fi
  CFG="$(sed -nE 's/^[[:space:]]*project_id[[:space:]]*=[[:space:]]*"([^"]+)".*/\1/p' supabase/config.toml | head -n1)"
  echo "config.toml project_id = ${CFG:-(removed)}"
  if [[ -n "$CFG" && "$CFG" =~ ^[a-z]{20}$ && "$CFG" != "$STAGING_REF" ]]; then
    fail "project_id='$CFG' looks like a hosted project ref and is not Staging."
  fi
fi

# 2) A linked project file is acceptable only when it explicitly targets Staging.
for f in supabase/.temp/project-ref .supabase/project-ref; do
  if [[ -f "$f" ]]; then
    LINKED="$(tr -d '[:space:]' < "$f")"
    echo "$f = $LINKED"
    if [[ "$LINKED" == "$PRODUCTION_REF" ]]; then
      fail "$f points to Production."
    fi
    if [[ "$LINKED" != "$STAGING_REF" ]]; then
      fail "$f is not the approved Staging ref."
    fi
  fi
done

# 3) Keep local Supabase link metadata out of Git.
if ! grep -qE '^/?supabase/\.temp/?$' .gitignore 2>/dev/null; then
  echo "WARNING: supabase/.temp/ is not ignored by .gitignore" >&2
fi

if [[ "$MODE" == "static" ]]; then
  echo "PASS (static): no implicit Production target detected."
  exit 0
fi

if [[ "$MODE" != "$STAGING_REF" ]]; then
  fail "Pass the approved Staging ref explicitly: bash tests/stg01-target-guard.sh $STAGING_REF"
fi

echo "PASS: explicit destination is Staging only ($STAGING_REF)."
