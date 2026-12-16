#!/usr/bin/env bash
set -euo pipefail
digest=$(printf 'sha256:%064d' 1)
manifest=$(scripts/render.sh "$digest")
grep -Fq "ghcr.io/feminofsky/payments-service@$digest" <<< "$manifest"
[[ "$manifest" != *__DIGEST__* ]]
for invalid in latest sha256:bad "$digest/extra" "$digest"$'\nkind: Pod'; do
  if scripts/render.sh "$invalid" 2>/dev/null; then
    echo 'Renderer accepted an invalid digest' >&2
    exit 1
  fi
done
