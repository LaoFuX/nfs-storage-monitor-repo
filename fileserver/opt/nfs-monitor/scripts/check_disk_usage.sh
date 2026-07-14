#!/bin/bash
set -euo pipefail

MODULE="check_disk_usage"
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

nfs_monitor_require_commands "$MODULE" df awk

if ! "${PROJECT_ROOT}/scripts/check_nfs_mount.sh"; then
  log_error "$MODULE" "skip disk usage check because NFS mount check failed"
  exit 2
fi

usage_percent="$(df -P "$MOUNT_POINT" | awk 'NR == 2 { gsub(/%/, "", $5); print $5 }')"
if [[ ! "$usage_percent" =~ ^[0-9]+$ ]]; then
  send_alarm "ERROR" "DISK_USAGE_PARSE_FAILED" "failed to parse df usage for ${MOUNT_POINT}: ${usage_percent:-empty}"
  exit 2
fi

if [[ "$usage_percent" -ge "$DISK_LIMIT_PERCENT" ]]; then
  storage_context=""
  if [[ -n "${STORAGE_STATUS_FILE:-}" && -r "$STORAGE_STATUS_FILE" ]]; then
    storage_context="$(awk -F= '
      $1 == "STATUS" { status=$2 }
      $1 == "LUN_COUNT" { lun_count=$2 }
      $1 == "LV_SIZE" { lv_size=$2 }
      $1 == "VG_FREE" { vg_free=$2 }
      $1 == "LAST_EXTEND_TIME" { last_extend=$2 }
      END {
        if (status != "" || lun_count != "" || lv_size != "" || vg_free != "" || last_extend != "") {
          printf "storage_status=%s, lun_count=%s, lv_size=%s, vg_free=%s, last_extend=%s", status, lun_count, lv_size, vg_free, last_extend
        }
      }
    ' "$STORAGE_STATUS_FILE" 2>/dev/null || true)"
  fi

  alarm_message="${MOUNT_POINT} usage ${usage_percent}% exceeds or equals limit ${DISK_LIMIT_PERCENT}%. Backend auto-extension is handled on the NFS Server; STORAGE_AUTO_EXTEND_COMPLETED or STORAGE_AUTO_EXTEND_FAILED will report the real expansion result and details."
  if [[ -n "$storage_context" ]]; then
    alarm_message="${alarm_message} Current backend status: ${storage_context}."
  fi

  send_alarm "WARN" "DISK_USAGE_HIGH" "$alarm_message"
  exit 1
fi

log_info "$MODULE" "disk usage healthy: ${MOUNT_POINT} usage=${usage_percent}%, limit=${DISK_LIMIT_PERCENT}%"
