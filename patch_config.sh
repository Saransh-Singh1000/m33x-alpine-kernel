#!/usr/bin/env bash
set -euo pipefail

CFG="${1:-out/.config}"
if [[ ! -f "$CFG" ]]; then
  echo "Config not found: $CFG" >&2
  exit 1
fi

set_n() {
  local sym="$1"
  sed -i -E "s|^CONFIG_${sym}=.*|# CONFIG_${sym} is not set|g" "$CFG"
  if ! grep -qE "^(# )?CONFIG_${sym} is not set$" "$CFG"; then
    echo "# CONFIG_${sym} is not set" >> "$CFG"
  fi
}

# Avoid -Werror turning warnings into hard build stops
set_n "WERROR"

# Disable the specific vendor modules that failed MODPOST earlier
for sym in \
  FINGERPRINT \
  SENSORS_FINGERPRINT \
  SEC_FINGERPRINT \
  VIDEO_EXYNOS_FIMC_IS \
  EXYNOS_FIMC_IS \
  MCD_PANEL \
  MCD_PANEL_SAMSUNG
do
  set_n "$sym"
done

echo "Patched $CFG"
