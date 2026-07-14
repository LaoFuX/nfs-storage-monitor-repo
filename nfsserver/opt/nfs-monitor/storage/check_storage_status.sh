#!/bin/bash
set -euo pipefail
PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
export PATH

MODULE="check_storage_status"
PROJECT_ROOT="${PROJECT_ROOT:-/opt/nfs-monitor}"
CONFIG_FILE="${CONFIG_FILE:-${PROJECT_ROOT}/config/storage.conf}"

# shellcheck source=/opt/nfs-monitor/lib/storage.sh
source "${PROJECT_ROOT}/lib/storage.sh"
storage_load_config "$CONFIG_FILE"
storage_require_commands "$MODULE" dirname readlink iscsiadm grep findmnt df awk vgs lvs install mktemp chmod mv pvs lsblk wc tail

storage_log "INFO" "$MODULE" "collecting storage status on $(hostname)"

status_file="${STORAGE_STATUS_FILE:-${SHARE_MOUNT}/.nfs-monitor/storage-status.env}"
status_dir="$(dirname "$status_file")"
lv_path="$(storage_lv_path)"

session_status="DISCONNECTED"
if iscsiadm -m session 2>/dev/null | grep -q "$ISCSI_TARGET_IQN"; then
  session_status="CONNECTED"
fi

mount_status="NOT_MOUNTED"
mount_source="$(findmnt -rn --mountpoint "$SHARE_MOUNT" -o SOURCE 2>/dev/null | tail -n 1 || true)"
mount_fstype="$(findmnt -rn --mountpoint "$SHARE_MOUNT" -o FSTYPE 2>/dev/null | tail -n 1 || true)"
mount_source_real="$(readlink -f "$mount_source" 2>/dev/null || printf '%s' "$mount_source")"
lv_path_real="$(readlink -f "$lv_path" 2>/dev/null || printf '%s' "$lv_path")"
if [[ "$mount_source_real" == "$lv_path_real" ]]; then
  mount_status="MOUNTED"
fi

df_line="$(df -hP "$SHARE_MOUNT" 2>/dev/null | awk 'NR == 2 { print $2 "\t" $3 "\t" $4 "\t" $5 }' || true)"
share_total="-"
share_used="-"
share_avail="-"
share_percent="-"
if [[ -n "$df_line" ]]; then
  share_total="$(awk -F'\t' '{ print $1 }' <<< "$df_line")"
  share_used="$(awk -F'\t' '{ print $2 }' <<< "$df_line")"
  share_avail="$(awk -F'\t' '{ print $3 }' <<< "$df_line")"
  share_percent="$(awk -F'\t' '{ print $4 }' <<< "$df_line")"
fi

vg_size="$(vgs --noheadings --units g -o vg_size "$VG_NAME" 2>/dev/null | awk '{$1=$1; print}' || true)"
vg_free="$(vgs --noheadings --units g -o vg_free "$VG_NAME" 2>/dev/null | awk '{$1=$1; print}' || true)"
lv_size="$(lvs --noheadings --units g -o lv_size "$VG_NAME/$LV_NAME" 2>/dev/null | awk '{$1=$1; print}' || true)"
lun_count="$(find /dev/disk/by-path -maxdepth 1 -type l -name "*iscsi-${ISCSI_TARGET_IQN}-lun-*" 2>/dev/null | wc -l | awk '{ print $1 }')"
last_extend_line="$(grep 'extension completed for' "$STORAGE_LOG_FILE" 2>/dev/null | tail -n 1 || true)"
last_extend_time="none"
last_extend_detail="none"
if [[ -n "$last_extend_line" ]]; then
  last_extend_time="${last_extend_line:0:19}"
  last_extend_detail="$(awk -F'] ' '{ print $NF }' <<< "$last_extend_line")"
fi

overall_status="OK"
if [[ "$session_status" != "CONNECTED" || "$mount_status" != "MOUNTED" ]]; then
  overall_status="ERROR"
fi

install -d -o root -g root -m 0755 "$status_dir"
tmp_status="$(mktemp "${status_dir}/storage-status.XXXXXX")"
{
  printf 'STATUS=%s\n' "$overall_status"
  printf 'UPDATED_AT=%s\n' "$(date '+%Y-%m-%d %H:%M:%S')"
  printf 'HOSTNAME=%s\n' "$(hostname)"
  printf 'STORAGE_SERVER=%s\n' "$STORAGE_SERVER_IP"
  printf 'ISCSI_PORTAL=%s\n' "$ISCSI_PORTAL"
  printf 'ISCSI_TARGET=%s\n' "$ISCSI_TARGET_IQN"
  printf 'ISCSI_SESSION=%s\n' "$session_status"
  printf 'LUN_COUNT=%s\n' "${lun_count:-0}"
  printf 'EXPANSION_LUN_IDS=%s\n' "${ISCSI_EXPAND_LUN_IDS:-none}"
  printf 'VG_NAME=%s\n' "$VG_NAME"
  printf 'VG_SIZE=%s\n' "${vg_size:-unknown}"
  printf 'VG_FREE=%s\n' "${vg_free:-unknown}"
  printf 'LV_PATH=%s\n' "$lv_path"
  printf 'LV_SIZE=%s\n' "${lv_size:-unknown}"
  printf 'SHARE_MOUNT=%s\n' "$SHARE_MOUNT"
  printf 'SHARE_SOURCE=%s\n' "${mount_source:-unknown}"
  printf 'SHARE_FSTYPE=%s\n' "${mount_fstype:-unknown}"
  printf 'SHARE_TOTAL=%s\n' "$share_total"
  printf 'SHARE_USED=%s\n' "$share_used"
  printf 'SHARE_AVAIL=%s\n' "$share_avail"
  printf 'SHARE_PERCENT=%s\n' "$share_percent"
  printf 'AUTOEXTEND_THRESHOLD=%s%%\n' "$LVM_AUTOEXTEND_THRESHOLD_PERCENT"
  printf 'AUTOEXTEND_STEP=%s\n' "$LVM_EXTEND_SIZE"
  printf 'LAST_EXTEND_TIME=%s\n' "$last_extend_time"
  printf 'LAST_EXTEND_DETAIL=%s\n' "$last_extend_detail"
} > "$tmp_status"
chmod 0644 "$tmp_status"
mv "$tmp_status" "$status_file"
storage_log "INFO" "$MODULE" "storage status exported: ${status_file}"

printf '\n### iSCSI sessions\n'
iscsiadm -m session 2>/dev/null || true

printf '\n### LVM\n'
pvs 2>/dev/null || true
vgs 2>/dev/null || true
lvs 2>/dev/null || true

printf '\n### Share mount\n'
findmnt --mountpoint "$SHARE_MOUNT" 2>/dev/null || true
df -hT "$SHARE_MOUNT" 2>/dev/null || true

printf '\n### Block devices\n'
lsblk -o NAME,SIZE,TYPE,FSTYPE,MOUNTPOINTS
