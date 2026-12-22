#!/usr/bin/env bash
set -euo pipefail

# Usage:
#   ./patch_config.sh [path/to/.config_or_defconfig] [--keep-modules]

TARGET_FILE=""
KEEP_MODULES=0

for arg in "$@"; do
  case "$arg" in
    --keep-modules)
      KEEP_MODULES=1
      ;;
    *)
      if [[ -z "$TARGET_FILE" ]]; then
        TARGET_FILE="$arg"
      fi
      ;;
  esac
done

SEARCH_PATHS=()
if [[ -n "$TARGET_FILE" ]]; then
  SEARCH_PATHS+=("$TARGET_FILE")
fi
SEARCH_PATHS+=(
  ".config"
  "out/.config"
  "kernel/kernel/out/.config"
  "kernel/out/.config"
  "build/.config"
  "kernel/arch/arm64/configs/s5e8825_defconfig"
)
if [[ -n "${OUT_DIR:-}" ]]; then
  SEARCH_PATHS+=("${OUT_DIR}/.config")
fi

FOUND_FILE=""
for p in "${SEARCH_PATHS[@]}"; do
  if [[ -f "$p" ]]; then
    FOUND_FILE="$p"
    break
  fi
done

if [[ -z "$FOUND_FILE" ]]; then
  echo "ERROR: Could not find target .config or defconfig file" >&2
  exit 1
fi

KDIR="$(cd "$(dirname "$FOUND_FILE")" && pwd)"
CFG_TOOL=""
SEARCH_ROOT="$KDIR"
while [[ "$SEARCH_ROOT" != "/" ]]; do
  if [[ -x "${SEARCH_ROOT}/scripts/config" ]]; then
    CFG_TOOL="${SEARCH_ROOT}/scripts/config"
    break
  fi
  SEARCH_ROOT="$(dirname "$SEARCH_ROOT")"
done

set_val() {
  local sym="$1"
  local val="$2" # y, m, or n

  if [[ -n "$CFG_TOOL" ]]; then
    if [[ "$val" == "n" ]]; then
      "$CFG_TOOL" --file "$FOUND_FILE" -d "$sym" >/dev/null 2>&1 || true
    elif [[ "$val" == "y" ]]; then
      "$CFG_TOOL" --file "$FOUND_FILE" -e "$sym" >/dev/null 2>&1 || true
    elif [[ "$val" == "m" ]]; then
      "$CFG_TOOL" --file "$FOUND_FILE" -m "$sym" >/dev/null 2>&1 || true
    fi
  fi

  if [[ "$val" == "n" ]]; then
    sed -i -E "s|^CONFIG_${sym}=.*|# CONFIG_${sym} is not set|" "$FOUND_FILE"
    if ! grep -qFx "# CONFIG_${sym} is not set" "$FOUND_FILE"; then
      echo "# CONFIG_${sym} is not set" >> "$FOUND_FILE"
    fi
  else
    if grep -qE "^(# )?CONFIG_${sym}=" "$FOUND_FILE"; then
      sed -i -E "s|^(# )?CONFIG_${sym}=.*|CONFIG_${sym}=${val}|g" "$FOUND_FILE"
    elif grep -qE "^# CONFIG_${sym} is not set$" "$FOUND_FILE"; then
      sed -i -E "s|^# CONFIG_${sym} is not set$|CONFIG_${sym}=${val}|g" "$FOUND_FILE"
    else
      echo "CONFIG_${sym}=${val}" >> "$FOUND_FILE"
    fi
  fi
}

# 1. Disable drivers that caused MODPOST errors in headless Alpine builds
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
  SERIAL_SAMSUNG_EXYNOS_PM_QOS
  EXYNOS_PM_QOS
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
done < <(grep -E '^(# )?CONFIG_.*(FINGERPRINT|FIMC_IS|MCD_PANEL)' "$FOUND_FILE" || true)

# 2. Disable WERROR and keep useful console / filesystem options available when present
set_val "WERROR" "n"

for sym in DEVTMPFS DEVTMPFS_MOUNT TMPFS VT VT_CONSOLE FRAMEBUFFER_CONSOLE; do
  if grep -qE "(^|[= ])CONFIG_${sym}(=|[[:space:]]| is not set)" "$FOUND_FILE"; then
    set_val "$sym" "y"
  fi
done

# 3. Disable loadable modules by default unless --keep-modules is passed
if [[ "$KEEP_MODULES" -eq 0 ]]; then
  set_val "MODULES" "n"
fi

touch "${KDIR}/.alpine_config_patched"
echo "Patched $FOUND_FILE (KEEP_MODULES=$KEEP_MODULES)"
