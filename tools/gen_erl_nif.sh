#!/usr/bin/env bash
set -euo pipefail

# Maintainer tool: generates src/erl/otp_<major>.zig from Erlang's erl_nif.h
# and diffs it against the latest existing otp_*.zig binding.
#
# Usage:
#   ./tools/gen_erl_nif.sh 27
#   ./tools/gen_erl_nif.sh 28
#   ./tools/gen_erl_nif.sh 29 --header /path/to/erts-X/include/erl_nif.h

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TOOL_DIR="$REPO_ROOT/tools/gen_erl_nif"

if [[ $# -lt 1 ]]; then
  echo "Usage: $0 <otp_major> [--header /path/to/erl_nif.h]" >&2
  exit 1
fi

OTP_MAJOR="$1"
shift

HEADER=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --header)
      HEADER="$2"
      shift 2
      ;;
    *)
      echo "Unknown option: $1" >&2
      exit 1
      ;;
  esac
done

if [[ -z "$HEADER" ]]; then
  if command -v nix >/dev/null 2>&1; then
    echo "Resolving Erlang/OTP $OTP_MAJOR via Nix (nixpkgs#beam${OTP_MAJOR}Packages.erlang)..."
    ERL_OUT="$(nix build --no-link --print-out-paths "nixpkgs#beam${OTP_MAJOR}Packages.erlang")"
    ERTS_INCLUDE="$(echo "$ERL_OUT"/lib/erlang/erts-*/include)"
    HEADER="$ERTS_INCLUDE/erl_nif.h"
  else
    ERTS_INCLUDE="$(erl -eval 'io:format("~s/erts-~s/include", [code:root_dir(), erlang:system_info(version)])' -s init stop -noshell)"
    HEADER="$ERTS_INCLUDE/erl_nif.h"
  fi
else
  ERTS_INCLUDE="$(dirname "$HEADER")"
fi

if [[ ! -f "$HEADER" ]]; then
  echo "Error: erl_nif.h not found at $HEADER" >&2
  exit 1
fi

OUT_FILE="$REPO_ROOT/src/erl/otp_${OTP_MAJOR}.zig"
PREV_FILE="$(ls "$REPO_ROOT"/src/erl/otp_*.zig 2>/dev/null | grep -v "otp_${OTP_MAJOR}.zig" | sort -V | tail -n 1 || true)"

echo "Translating $HEADER -> $OUT_FILE"
(
  cd "$TOOL_DIR"
  zig build -Derts_include="$ERTS_INCLUDE" -Dheader="$HEADER" -Dout_name="otp_${OTP_MAJOR}.zig"
)

cp "$TOOL_DIR/zig-out/otp_${OTP_MAJOR}.zig" "$OUT_FILE"
zig fmt "$OUT_FILE"

echo "Wrote $OUT_FILE ($(wc -l < "$OUT_FILE") lines)"

if [[ -n "$PREV_FILE" && -f "$PREV_FILE" ]]; then
  echo ""
  echo "=== Diff against $(basename "$PREV_FILE") (summary of enif_/ERL_NIF_ changes) ==="
  (diff -u "$PREV_FILE" "$OUT_FILE" || true) | grep -E '^[+-](pub (extern )?(fn|const) (enif_|ERL_NIF_|ErlNif))' | head -n 60 || echo "(no enif_/ERL_NIF_ symbol diffs)"
fi
