#!/usr/bin/env bash
set -euo pipefail

# Usage:
#   ./patch_config.sh [path/to/.config] [--no-modules]

CONFIG_FILE=""
DISABLE_MODULES=0

for arg in "$@"; do
  case "$arg" in
    --no-modules)
      DISABLE_MODULES=1
      ;;
    *)
      if [[ -z "$CONFIG_FILE" ]]; then
        CONFIG_FILE="$arg"
      fi
      ;;
  esac
done

if [[ -z "$CONFIG_FILE" ]]; then
  if [[ -f ".config" ]]; then
    CONFIG_FILE=".config"
  elif [[ -n "${OUT_DIR:-}" && -f "${OUT_DIR}/.config" ]]; then
    CONFIG_FILE="${OUT_DIR}/.config"
  elif [[ -f "out/.config" ]]; then
    CONFIG_FILE="out/.config"
  elif [[ -f "kernel/kernel/out/.config" ]]; then
    CONFIG_FILE="kernel/kernel/out/.config"
  else
    echo "ERROR: Could not find .config" >&2
    exit 1
  fi
fi

KDIR="$(cd "$(dirname "$CONFIG_FILE")" && pwd)"
CFG_TOOL=""
for candidate in "${KDIR}/../scripts/config" "scripts/config" "kernel/kernel/scripts/config"; do
  if [[ -x "$candidate" ]]; then
    CFG_TOOL="$candidate"
    break
  fi
done

set_val() {
  local sym="$1"
  local val="$2" # y, m, or n
  if [[ -n "$CFG_TOOL" ]]; then
    if [[ "$val" == "n" ]]; then
      "$CFG_TOOL" --file "$CONFIG_FILE" -d "$sym" >/dev/null 2>&1 || true
    elif [[ "$val" == "y" ]]; then
      "$CFG_TOOL" --file "$CONFIG_FILE" -e "$sym" >/dev/null 2>&1 || true
    elif [[ "$val" == "m" ]]; then
      "$CFG_TOOL" --file "$CONFIG_FILE" -m "$sym" >/dev/null 2>&1 || true
    fi
  fi

  if [[ "$val" == "n" ]]; then
    sed -i -E "s|^CONFIG_${sym}[= ].*|# CONFIG_${sym} is not set|g" "$CONFIG_FILE"
    if ! grep -qE "^(# )?CONFIG_${sym} is not set$" "$CONFIG_FILE"; then
      echo "# CONFIG_${sym} is not set" >> "$CONFIG_FILE"
    fi
  else
    if grep -qE "^(# )?CONFIG_${sym}=" "$CONFIG_FILE"; then
      sed -i -E "s|^(# )?CONFIG_${sym}=.*|CONFIG_${sym}=${val}|g" "$CONFIG_FILE"
    elif grep -qE "^# CONFIG_${sym} is not set$" "$CONFIG_FILE"; then
      sed -i -E "s|^# CONFIG_${sym} is not set$|CONFIG_${sym}=${val}|g" "$CONFIG_FILE"
    else
      echo "CONFIG_${sym}=${val}" >> "$CONFIG_FILE"
    fi
  fi
}

# 1. Disable drivers tied to the MODPOST failure (fingerprint, fimc-is, mcd-panel-helper)
FAILING_SYMS=(
  FINGERPRINT
  SENSORS_FINGERPRINT
  SEC_FINGERPRINT
  FINGERPRINT_SYSFS
  VIDEO_EXYNOS_FIMC_IS
  EXYNOS_FIMC_IS
  FIMC_IS
  MCD_PANEL
  MCD_PANEL_SAMSUNG
  MCD_PANEL_HELPER
  USE_VSCAN
)

for sym in "${FAILING_SYMS[@]}"; do
  set_val "$sym" "n"
done

while IFS= read -r line; do
  sym="${line%%=*}"
  sym="${sym#\# }"
  sym="${sym#CONFIG_}"
  [[ -n "$sym" ]] && set_val "$sym" "n"
done < <(grep -E '^(# )?CONFIG_.*(FINGERPRINT|FIMC_IS|MCD_PANEL)' "$CONFIG_FILE" || true)

# 2. Keep WERROR off and core Alpine / console / USB options available if present in .config
set_val "WERROR" "n"

for sym in DEVTMPFS DEVTMPFS_MOUNT TMPFS VT VT_CONSOLE FRAMEBUFFER_CONSOLE; do
  if grep -qE "(^|[= ])CONFIG_${sym}(=|[[:space:]]| is not set)" "$CONFIG_FILE"; then
    set_val "$sym" "y"
  fi
done

# 3. Optional: disable loadable modules completely if you only want built-in kernel Image
if [[ "$DISABLE_MODULES" -eq 1 ]]; then
  set_val "MODULES" "n"
fi

echo "Patched $CONFIG_FILE (DISABLE_MODULES=$DISABLE_MODULES)"
