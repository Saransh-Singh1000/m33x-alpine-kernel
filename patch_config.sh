#!/usr/bin/env bash
set -e

CFG_PATH=$(find . -maxdepth 4 -name ".config" 2>/dev/null | head -n 1)
echo "Found .config: ${CFG_PATH:-none}"

if [ -z "$CFG_PATH" ]; then
  exit 0
fi

KERNEL_DIR=$(dirname "$CFG_PATH")
cp "$CFG_PATH" "$KERNEL_DIR/.config.bak"

OPTS=(
  CONFIG_DEVTMPFS
  CONFIG_DEVTMPFS_MOUNT
  CONFIG_FB
  CONFIG_DRM_FBDEV_EMULATION
  CONFIG_USB_ETH
  CONFIG_USB_ETH_RNDIS
  CONFIG_USB_ETH_EEM
  CONFIG_CGROUPS
  CONFIG_NAMESPACES
  CONFIG_NET_NS
  CONFIG_PID_NS
  CONFIG_IPC_NS
  CONFIG_UTS_NS
  CONFIG_SYSVIPC
  CONFIG_POSIX_MQUEUE
  CONFIG_INOTIFY_USER
  CONFIG_SIGNALFD
  CONFIG_TIMERFD
  CONFIG_EPOLL
  CONFIG_UNIX
  CONFIG_INET
  CONFIG_IPV6
  CONFIG_NETFILTER
  CONFIG_NF_CONNTRACK
  CONFIG_NF_NAT
  CONFIG_NF_TABLES
)

for opt in "${OPTS[@]}"; do
  if grep -q "^# ${opt} is not set" "$CFG_PATH"; then
    sed -i "s/^# ${opt} is not set/${opt}=y/" "$CFG_PATH"
  elif ! grep -q "^${opt}=" "$CFG_PATH"; then
    echo "${opt}=y" >> "$CFG_PATH"
  fi
done

sed -i "s/^CONFIG_WERROR=y/# CONFIG_WERROR is not set/" "$CFG_PATH"
grep -E "^CONFIG_(DEVTMPFS|DEVTMPFS_MOUNT|FB|DRM_FBDEV_EMULATION|USB_ETH|CGROUPS)=" "$CFG_PATH" || true
