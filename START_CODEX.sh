#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")"
command -v codex >/dev/null || { echo "Codex CLI nao encontrado. Instale e autentique primeiro." >&2; exit 1; }
[[ -f RUN_PROJECT.md ]] || { echo "RUN_PROJECT.md nao encontrado." >&2; exit 1; }
exec codex exec --sandbox workspace-write - < RUN_PROJECT.md
