#!/usr/bin/env bash
set -euo pipefail

# Locate .config (supports out-of-tree or in-tree builds)
CONFIG_FILE="${1:-}"
if [[ -z "$CONFIG_FILE" ]]; then
  if [[ -f ".config" ]]; then
    CONFIG_FILE=".config"
  elif [[ -n "${OUT_DIR:-}" && -f "${OUT_DIR}/.config" ]]; then
    CONFIG_FILE="${OUT_DIR}/.config"
  elif [[ -f "out/.config" ]]; then
    CONFIG_FILE="out/.config"
  else
    echo "ERROR: Could not find .config" >&2
    exit 1
  fi
fi

KDIR="$(cd "$(dirname "$CONFIG_FILE")" && pwd)"
if [[ -f "${KDIR}/../scripts/config" ]]; then
  CFG_TOOL="${KDIR}/../scripts/config"
elif [[ -f "scripts/config" ]]; then
  CFG_TOOL="scripts/config"
else
  CFG_TOOL=""
fi

disable_sym() {
  local sym="$1"
  if [[ -n "$CFG_TOOL" ]]; then
    "$CFG_TOOL" --file "$CONFIG_FILE" -d "$sym" >/dev/null 2>&1 || true
  fi
  # Ensure both CONFIG_FOO=... and # CONFIG_FOO is not set are cleanly set to unset
  sed -i -E "s|^CONFIG_${sym}[= ].*|# CONFIG_${sym} is not set|g" "$CONFIG_FILE"
  if ! grep -qE "^(# )?CONFIG_${sym} is not set$" "$CONFIG_FILE"; then
    echo "# CONFIG_${sym} is not set" >> "$CONFIG_FILE"
  fi
}

enable_sym() {
  local sym="$1"
  if [[ -n "$CFG_TOOL" ]]; then
    "$CFG_TOOL" --file "$CONFIG_FILE" -e "$sym" >/dev/null 2>&1 || true
  fi
  if grep -qE "^(# )?CONFIG_${sym}=" "$CONFIG_FILE"; then
    sed -i -E "s|^(# )?CONFIG_${sym}=.*|CONFIG_${sym}=y|g" "$CONFIG_FILE"
  elif grep -qE "^# CONFIG_${sym} is not set$" "$CONFIG_FILE"; then
    sed -i -E "s|^# CONFIG_${sym} is not set$|CONFIG_${sym}=y|g" "$CONFIG_FILE"
  else
    echo "CONFIG_${sym}=y" >> "$CONFIG_FILE"
  fi
}

# 1. Disable drivers that caused MODPOST errors in headless Alpine builds
EXACT_DISABLE_SYMS=(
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

for sym in "${EXACT_DISABLE_SYMS[@]}"; do
  disable_sym "$sym"
done

# Match any remaining fingerprint / fimc-is / panel helper symbols in .config
while IFS= read -r line; do
  sym="${line%%=*}"
  sym="${sym#\# }"
  sym="${sym#CONFIG_}"
  [[ -n "$sym" ]] && disable_sym "$sym"
done < <(grep -E '^(# )?CONFIG_.*(FINGERPRINT|FIMC_IS|MCD_PANEL)' "$CONFIG_FILE" || true)

# 2. Keep WERROR disabled and core Alpine / USB / console options enabled if present
disable_sym "WERROR"

ALPINE_ENABLE_SYMS=(
  DEVTMPFS
  DEVTMPFS_MOUNT
  TMPFS
  CGROUPS
  NAMESPACES
  NET_NS
  PID_NS
  IPC_NS
  UTS_NS
  USER_NS
  USB_GADGET
  USB_CONFIGFS
  USB_CONFIGFS_NCM
  USB_CONFIGFS_RNDIS
  VT
  VT_CONSOLE
  FRAMEBUFFER_CONSOLE
)

for sym in "${ALPINE_ENABLE_SYMS[@]}"; do
  if grep -qE "(^|[= ])CONFIG_${sym}(=|[[:space:]]| is not set)" "$CONFIG_FILE"; then
    enable_sym "$sym"
  fi
done

echo "Updated $CONFIG_FILE successfully."
