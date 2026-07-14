#!/bin/bash
set -eEuo pipefail
PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
export PATH

MODULE="auto_extend_share_lvm"
PROJECT_ROOT="${PROJECT_ROOT:-/opt/nfs-monitor}"
CONFIG_FILE="${CONFIG_FILE:-${PROJECT_ROOT}/config/storage.conf}"

# shellcheck source=/opt/nfs-monitor/lib/storage.sh
source "${PROJECT_ROOT}/lib/storage.sh"
storage_load_config "$CONFIG_FILE"

if [[ -f "${PROJECT_ROOT}/config/config.conf" && -f "${PROJECT_ROOT}/lib/alarm.sh" ]]; then
  # shellcheck source=/opt/nfs-monitor/config/config.conf
  source "${PROJECT_ROOT}/config/config.conf"
  # shellcheck source=/opt/nfs-monitor/lib/alarm.sh
  source "${PROJECT_ROOT}/lib/alarm.sh"
fi

storage_require_root "$MODULE"
storage_require_commands "$MODULE" date df awk vgs lvs pvs pvcreate vgextend lvextend findmnt lsblk tr udevadm find readlink hostname

autoextend_failure_alarm_sent=0
autoextend_step="initialization"
lv_path=""

autoextend_send_failure_alarm() {
  local message="$1"

  if [[ "$autoextend_failure_alarm_sent" -eq 1 ]]; then
    return 0
  fi

  autoextend_failure_alarm_sent=1
  storage_send_alarm "ERROR" "STORAGE_AUTO_EXTEND_FAILED" "$message" || true
}

autoextend_die() {
  local message="$1"

  autoextend_send_failure_alarm "$message"
  storage_die "$MODULE" "$message"
}

autoextend_on_error() {
  local exit_code="$1"
  local line_no="$2"
  local detail

  trap - ERR
  set +e

  detail="unexpected error during ${autoextend_step}; exit_code=${exit_code}, line=${line_no}, mount=${SHARE_MOUNT:-unknown}, lv=${lv_path:-unknown}"
  autoextend_send_failure_alarm "$detail"
  storage_log "ERROR" "$MODULE" "$detail"
  exit "$exit_code"
}

trap 'autoextend_on_error "$?" "$LINENO"' ERR

autoextend_step="resolve logical volume path"
lv_path="$(storage_lv_path)"
autoextend_step="verify share mount"
if ! findmnt -rn --mountpoint "$SHARE_MOUNT" --source "$lv_path" >/dev/null 2>&1; then
  message="${SHARE_MOUNT} is not mounted from ${lv_path}; auto extension stopped before any change"
  autoextend_die "$message"
fi

started_at="$(date +%s)"
autoextend_step="read filesystem usage"
usage_percent="$(df -P "$SHARE_MOUNT" | awk 'NR == 2 { gsub(/%/, "", $5); print $5 }')"
if [[ ! "$usage_percent" =~ ^[0-9]+$ ]]; then
  message="failed to parse df usage for ${SHARE_MOUNT}; auto extension stopped before any change"
  autoextend_die "$message"
fi

autoextend_step="collect capacity baseline"
before_df="$(df -hP "$SHARE_MOUNT" | awk 'NR == 2 { print "total=" $2 ", used=" $3 ", avail=" $4 ", usage=" $5 }')"
before_vg_free="$(vgs --noheadings --units m --nosuffix -o vg_free "$VG_NAME" | awk '{ printf "%d", $1 }')"
storage_log "INFO" "$MODULE" "start: ${SHARE_MOUNT} ${before_df}, vg_free=${before_vg_free}MB, threshold=${LVM_AUTOEXTEND_THRESHOLD_PERCENT}%"

if [[ "$usage_percent" -lt "$LVM_AUTOEXTEND_THRESHOLD_PERCENT" ]]; then
  elapsed="$(( $(date +%s) - started_at ))"
  storage_log "INFO" "$MODULE" "usage ${usage_percent}% below threshold ${LVM_AUTOEXTEND_THRESHOLD_PERCENT}%; no extension needed, elapsed=${elapsed}s"
  exit 0
fi

extend_mb="$(storage_size_to_mb "$LVM_EXTEND_SIZE")"
free_mb="$(vgs --noheadings --units m --nosuffix -o vg_free "$VG_NAME" | awk '{ printf "%d", $1 }')"
expand_lun="none"
expand_device="none"
lun_action="not needed; VG had enough free space"

if [[ "$free_mb" -lt "$extend_mb" ]]; then
  storage_log "WARN" "$MODULE" "VG ${VG_NAME} free space ${free_mb}MB is less than extend size ${extend_mb}MB; scanning configured iSCSI expansion LUNs"
  autoextend_step="rescan iSCSI sessions"
  storage_rescan_iscsi_sessions "$MODULE"

  autoextend_step="find available expansion LUN"
  if ! expand_entry="$(storage_find_available_expand_lun "$MODULE")"; then
    message="${SHARE_MOUNT} usage ${usage_percent}% reached threshold ${LVM_AUTOEXTEND_THRESHOLD_PERCENT}%, but VG ${VG_NAME} free space ${free_mb}MB is less than required ${extend_mb}MB and no configured expansion LUN is available; publish LUN from Storage Server first"
    autoextend_die "$message"
  fi

  expand_lun="${expand_entry%%:*}"
  expand_device="${expand_entry#*:}"
  lun_action="added iSCSI LUN ${expand_lun} device ${expand_device} into VG ${VG_NAME}"
  storage_log "WARN" "$MODULE" "using expansion LUN ${expand_lun}: ${expand_device}"
  autoextend_step="create PV on ${expand_device}"
  pvcreate -y "$expand_device"
  autoextend_step="extend VG ${VG_NAME} with ${expand_device}"
  vgextend "$VG_NAME" "$expand_device"
  free_mb="$(vgs --noheadings --units m --nosuffix -o vg_free "$VG_NAME" | awk '{ printf "%d", $1 }')"

  if [[ "$free_mb" -lt "$extend_mb" ]]; then
    message="${SHARE_MOUNT} usage ${usage_percent}% reached threshold ${LVM_AUTOEXTEND_THRESHOLD_PERCENT}%; ${lun_action}, but VG free space is still ${free_mb}MB, less than required ${extend_mb}MB"
    autoextend_die "$message"
  fi
fi

storage_log "WARN" "$MODULE" "usage ${usage_percent}% reached threshold ${LVM_AUTOEXTEND_THRESHOLD_PERCENT}%; extending ${lv_path} by ${LVM_EXTEND_SIZE}"
autoextend_step="extend LV ${lv_path} and grow filesystem"
lvextend -r -L "+${LVM_EXTEND_SIZE}" "$lv_path"
autoextend_step="collect capacity after extension"
after_df="$(df -hP "$SHARE_MOUNT" | awk 'NR == 2 { print "total=" $2 ", used=" $3 ", avail=" $4 ", usage=" $5 }')"
after_vg_free="$(vgs --noheadings --units m --nosuffix -o vg_free "$VG_NAME" | awk '{ printf "%d", $1 }')"
elapsed="$(( $(date +%s) - started_at ))"
storage_log "INFO" "$MODULE" "extension completed for ${lv_path}; before: ${before_df}, after: ${after_df}, vg_free_after=${after_vg_free}MB, elapsed=${elapsed}s"
storage_send_alarm "WARN" "STORAGE_AUTO_EXTEND_COMPLETED" "${SHARE_MOUNT} usage ${usage_percent}% reached threshold ${LVM_AUTOEXTEND_THRESHOLD_PERCENT}%; auto extension completed. Host=$(hostname), LV=${lv_path}, extend_size=${LVM_EXTEND_SIZE}, before=(${before_df}), after=(${after_df}), vg_free_before=${before_vg_free}MB, vg_free_after=${after_vg_free}MB, LUN_action=${lun_action}, elapsed=${elapsed}s. NFS export path stayed ${SHARE_MOUNT}; File Server does not need remount." || true
df -hT "$SHARE_MOUNT"
