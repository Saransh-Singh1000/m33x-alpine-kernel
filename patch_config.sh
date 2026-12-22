#!/usr/bin/env bash
set -euo pipefail

# Usage:
#   ./patch_config.sh [path/to/.config] [--keep-modules]
# By default, disables the broken modules AND turns off CONFIG_MODULES
# so MODPOST cannot fail on broken vendor .ko drivers in headless builds.

CONFIG_FILE=""
KEEP_MODULES=0

for arg in "$@"; do
  case "$arg" in
    --keep-modules)
      KEEP_MODULES=1
      ;;
    *)
      if [[ -z "$CONFIG_FILE" ]]; then
        CONFIG_FILE="$arg"
      fi
      ;;
  esac
done

SEARCH_PATHS=()
if [[ -n "$CONFIG_FILE" ]]; then
  SEARCH_PATHS+=("$CONFIG_FILE")
fi
SEARCH_PATHS+=(
  ".config"
  "out/.config"
  "kernel/kernel/out/.config"
  "kernel/out/.config"
  "build/.config"
)
if [[ -n "${OUT_DIR:-}" ]]; then
  SEARCH_PATHS+=("${OUT_DIR}/.config")
fi

FOUND_CONFIG=""
for p in "${SEARCH_PATHS[@]}"; do
  if [[ -f "$p" ]]; then
    FOUND_CONFIG="$p"
    break
  fi
done

if [[ -z "$FOUND_CONFIG" ]]; then
  echo "ERROR: Could not find .config in expected locations" >&2
  exit 1
fi

KDIR="$(cd "$(dirname "$FOUND_CONFIG")" && pwd)"
CFG_TOOL=""
SEARCH_ROOT="$KDIR"
while [[ "$SEARCH_ROOT" != "/" ]]; do
  if [[ -x "${SEARCH_ROOT}/scripts/config" ]]; then
    CFG_TOOL="${SEARCH_ROOT}/scripts/config"
    break
  fi
  SEARCH_ROOT="$(dirname "$SEARCH_ROOT")"
done

# If a defconfig was supplied, run scripts/config against it directly.

set_val() {
  local sym="$1"
  local val="$2" # y, m, or n

  if [[ -n "$CFG_TOOL" ]]; then
    if [[ "$val" == "n" ]]; then
      "$CFG_TOOL" --file "$FOUND_CONFIG" -d "$sym" >/dev/null 2>&1 || true
    elif [[ "$val" == "y" ]]; then
      "$CFG_TOOL" --file "$FOUND_CONFIG" -e "$sym" >/dev/null 2>&1 || true
    elif [[ "$val" == "m" ]]; then
      "$CFG_TOOL" --file "$FOUND_CONFIG" -m "$sym" >/dev/null 2>&1 || true
    fi
  fi

  if [[ "$val" == "n" ]]; then
    sed -i -E "s|^CONFIG_${sym}=.*|# CONFIG_${sym} is not set|" "$FOUND_CONFIG"
    if ! grep -qFx "# CONFIG_${sym} is not set" "$FOUND_CONFIG"; then
      echo "# CONFIG_${sym} is not set" >> "$FOUND_CONFIG"
    fi
  else
    if grep -qE "^(# )?CONFIG_${sym}=" "$FOUND_CONFIG"; then
      sed -i -E "s|^(# )?CONFIG_${sym}=.*|CONFIG_${sym}=${val}|g" "$FOUND_CONFIG"
    elif grep -qE "^# CONFIG_${sym} is not set$" "$FOUND_CONFIG"; then
      sed -i -E "s|^# CONFIG_${sym} is not set$|CONFIG_${sym}=${val}|g" "$FOUND_CONFIG"
    else
      echo "CONFIG_${sym}=${val}" >> "$FOUND_CONFIG"
    fi
  fi
}

# 1. Disable drivers that failed MODPOST: fingerprint, fimc-is camera, and panel helper
FAILING_SYMS=(
  FINGERPRINT
  SENSORS_FINGERPRINT
  SENSORS_FINGERPRINT_MODULE
  FINGERPRINT_SECURE
  SEC_FINGERPRINT
  FINGERPRINT_SYSFS
  VIDEO_EXYNOS_FIMC_IS
  VIDEO_EXYNOS4_FIMC_IS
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
  if [[ "$line" =~ ^#\ CONFIG_([A-Za-z0-9_]+)\ is\ not\ set$ ]]; then
    sym="${BASH_REMATCH[1]}"
  elif [[ "$line" =~ ^CONFIG_([A-Za-z0-9_]+)= ]]; then
    sym="${BASH_REMATCH[1]}"
  else
    continue
  fi
  if [[ "$sym" == *FINGERPRINT* || "$sym" == *FIMC_IS* || "$sym" == *MCD_PANEL* ]]; then
    set_val "$sym" "n"
  fi
done < <(grep -E '^(# )?CONFIG_.*(FINGERPRINT|FIMC_IS|MCD_PANEL)' "$FOUND_CONFIG" || true)

# 2. Keep WERROR off and enable useful console / filesystem / USB options when present
set_val "WERROR" "n"

for sym in DEVTMPFS DEVTMPFS_MOUNT TMPFS VT VT_CONSOLE FRAMEBUFFER_CONSOLE; do
  if grep -qE "(^|[= ])CONFIG_${sym}(=|[[:space:]]| is not set)" "$FOUND_CONFIG"; then
    set_val "$sym" "y"
  fi
done

# 3. Disable loadable modules unless --keep-modules is explicitly passed
if [[ "$KEEP_MODULES" -eq 0 ]]; then
  set_val "MODULES" "n"
fi

touch "${KDIR}/.alpine_config_patched"
echo "Patched $FOUND_CONFIG (KEEP_MODULES=$KEEP_MODULES)"
