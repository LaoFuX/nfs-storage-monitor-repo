#!/bin/bash
set -euo pipefail

MODULE="check_nfs_mount"
PROJECT_ROOT="${PROJECT_ROOT:-/opt/nfs-monitor}"
CONFIG_FILE="${CONFIG_FILE:-${PROJECT_ROOT}/config/config.conf}"

# shellcheck source=/opt/nfs-monitor/lib/config.sh
source "${PROJECT_ROOT}/lib/config.sh"
nfs_monitor_load_config "$CONFIG_FILE"

# shellcheck source=/opt/nfs-monitor/lib/logger.sh
source "${PROJECT_ROOT}/lib/logger.sh"
# shellcheck source=/opt/nfs-monitor/lib/common.sh
source "${PROJECT_ROOT}/lib/common.sh"
# shellcheck source=/opt/nfs-monitor/lib/alarm.sh
source "${PROJECT_ROOT}/lib/alarm.sh"

nfs_monitor_require_commands "$MODULE" findmnt ping timeout stat awk
nfs_monitor_require_directory "$MODULE" "$MOUNT_POINT"

if ! ping -c 1 -W 2 "$NFS_SERVER" >/dev/null 2>&1; then
  send_alarm "ERROR" "NFS_SERVER_UNREACHABLE" "server ${NFS_SERVER} is unreachable"
  exit 2
fi

if ! findmnt -rn --target "$MOUNT_POINT" >/dev/null 2>&1; then
  send_alarm "ERROR" "NFS_NOT_MOUNTED" "mount point ${MOUNT_POINT} is not mounted"
  exit 2
fi

if ! findmnt -rn --target "$MOUNT_POINT" --source "$NFS_SOURCE" -o SOURCE,FSTYPE >/dev/null 2>&1; then
  current_mount="$(findmnt -rn --target "$MOUNT_POINT" -o SOURCE,FSTYPE | tr '\n' ';')"
  send_alarm "ERROR" "NFS_SOURCE_MISMATCH" "expected ${NFS_SOURCE} on ${MOUNT_POINT}, current=${current_mount}"
  exit 2
fi

fstype="$(findmnt -rn --target "$MOUNT_POINT" --source "$NFS_SOURCE" -o FSTYPE | tail -n 1)"
case "$fstype" in
  nfs|nfs4) ;;
  *)
    send_alarm "ERROR" "NFS_FSTYPE_INVALID" "expected nfs/nfs4 on ${MOUNT_POINT}, got ${fstype}"
    exit 2
    ;;
esac

if ! timeout 10 stat "$MOUNT_POINT" >/dev/null 2>&1; then
  send_alarm "ERROR" "NFS_MOUNT_STALE" "stat timed out or failed for ${MOUNT_POINT}"
  exit 2
fi

log_info "$MODULE" "NFS mount healthy: ${NFS_SOURCE} mounted on ${MOUNT_POINT} with fstype=${fstype}"
