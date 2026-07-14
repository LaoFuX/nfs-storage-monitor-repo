#!/bin/bash
# Shared storage helpers for NFS Monitor stage 3.

storage_timestamp() {
  date '+%Y-%m-%d %H:%M:%S'
}

storage_log() {
  local level="$1"
  local module="$2"
  local message="$3"
  local log_file="${STORAGE_LOG_FILE:-/opt/nfs-monitor/logs/storage.log}"
  local log_dir
  local line

  log_dir="$(dirname "$log_file")"
  line="$(storage_timestamp) [${level}] [${module}] ${message}"
  mkdir -p "$log_dir"
  printf '%s\n' "$line" >> "$log_file"
  printf '%s\n' "$line"
}

storage_die() {
  local module="$1"
  local message="$2"
  local code="${3:-1}"

  storage_log "ERROR" "$module" "$message" >&2
  exit "$code"
}

storage_has_function() {
  local function_name="$1"

  declare -F "$function_name" >/dev/null 2>&1
}

storage_send_alarm() {
  local level="$1"
  local title="$2"
  local message="$3"

  if ! storage_has_function "send_alarm"; then
    storage_log "WARN" "storage" "alarm interface not loaded: level=${level}, title=${title}, message=${message}"
    return 0
  fi

  send_alarm "$level" "$title" "$message"
}

storage_load_config() {
  local config_file="${1:-/opt/nfs-monitor/config/storage.conf}"

  if [[ ! -f "$config_file" ]]; then
    printf '%s [ERROR] [storage] config file not found: %s\n' "$(storage_timestamp)" "$config_file" >&2
    return 1
  fi

  # shellcheck source=/opt/nfs-monitor/config/storage.conf
  source "$config_file"

  : "${PROJECT_ROOT:?missing PROJECT_ROOT}"
  : "${STORAGE_LOG_FILE:?missing STORAGE_LOG_FILE}"
  : "${STORAGE_SERVER_IP:?missing STORAGE_SERVER_IP}"
  : "${NFS_SERVER_IP:?missing NFS_SERVER_IP}"
  : "${FILE_SERVER_IP:?missing FILE_SERVER_IP}"
  : "${ISCSI_TARGET_IQN:?missing ISCSI_TARGET_IQN}"
  : "${ISCSI_INITIATOR_IQN:?missing ISCSI_INITIATOR_IQN}"
  : "${ISCSI_PORTAL:?missing ISCSI_PORTAL}"
  : "${VG_NAME:?missing VG_NAME}"
  : "${LV_NAME:?missing LV_NAME}"
  : "${SHARE_MOUNT:?missing SHARE_MOUNT}"
}

storage_require_root() {
  local module="$1"

  if [[ "$(id -u)" -ne 0 ]]; then
    storage_die "$module" "this script must run as root"
  fi
}

storage_require_commands() {
  local module="$1"
  shift

  local command_name
  for command_name in "$@"; do
    if ! command -v "$command_name" >/dev/null 2>&1; then
      storage_die "$module" "required command not found: ${command_name}"
    fi
  done
}

storage_backup_file() {
  local file="$1"
  local backup_dir="${2:-/opt/nfs-monitor/backup}"
  local ts

  if [[ -e "$file" ]]; then
    ts="$(date +%Y%m%d%H%M%S)"
    mkdir -p "$backup_dir"
    cp -a "$file" "${backup_dir}/$(basename "$file").${ts}.bak"
    storage_log "INFO" "storage" "backup created: ${backup_dir}/$(basename "$file").${ts}.bak"
  fi
}

storage_lv_path() {
  printf '/dev/%s/%s\n' "$VG_NAME" "$LV_NAME"
}

storage_get_iscsi_device() {
  local lun_id="${1:-${ISCSI_LUN_ID:-0}}"
  local by_path

  by_path="$(find /dev/disk/by-path -maxdepth 1 -type l -name "*iscsi-${ISCSI_TARGET_IQN}-lun-${lun_id}" 2>/dev/null | sort | head -n 1 || true)"
  if [[ -z "$by_path" ]]; then
    return 1
  fi

  readlink -f "$by_path"
}

storage_device_is_safe_for_vgextend() {
  local device="$1"

  [[ -b "$device" ]] || return 1

  if [[ -n "$(lsblk -nr -o MOUNTPOINTS "$device" 2>/dev/null | tr -d '[:space:]')" ]]; then
    return 1
  fi

  if [[ -n "$(lsblk -nr -o FSTYPE "$device" 2>/dev/null | tr -d '[:space:]')" ]]; then
    return 1
  fi

  if [[ -n "$(pvs --noheadings -o vg_name "$device" 2>/dev/null | awk '{$1=$1; print}' || true)" ]]; then
    return 1
  fi

  return 0
}

storage_find_available_expand_lun() {
  local module="$1"
  local lun_id
  local device

  for lun_id in ${ISCSI_EXPAND_LUN_IDS:-}; do
    if ! device="$(storage_get_iscsi_device "$lun_id")"; then
      storage_log "INFO" "$module" "configured expansion LUN ${lun_id} is not visible yet"
      continue
    fi

    if storage_device_is_safe_for_vgextend "$device"; then
      printf '%s:%s\n' "$lun_id" "$device"
      return 0
    fi

    storage_log "INFO" "$module" "configured expansion LUN ${lun_id} device ${device} is not available for vgextend"
  done

  return 1
}

storage_rescan_iscsi_sessions() {
  local module="$1"

  if ! command -v iscsiadm >/dev/null 2>&1; then
    storage_die "$module" "required command not found: iscsiadm"
  fi

  iscsiadm -m session --rescan >/dev/null 2>&1 || storage_die "$module" "failed to rescan iSCSI sessions"
  udevadm settle 2>/dev/null || true
}

storage_wait_for_iscsi_device() {
  local module="$1"
  local lun_id="${2:-${ISCSI_LUN_ID:-0}}"
  local timeout="${3:-30}"
  local elapsed=0
  local device

  while [[ "$elapsed" -lt "$timeout" ]]; do
    if device="$(storage_get_iscsi_device "$lun_id")"; then
      printf '%s\n' "$device"
      return 0
    fi
    sleep 1
    elapsed=$((elapsed + 1))
  done

  storage_die "$module" "iSCSI device for target ${ISCSI_TARGET_IQN} lun ${lun_id} not found after ${timeout}s"
}

storage_size_to_mb() {
  local size="$1"
  case "$size" in
    *G|*g) awk -v value="${size%[Gg]}" 'BEGIN { printf "%d", value * 1024 }' ;;
    *M|*m) awk -v value="${size%[Mm]}" 'BEGIN { printf "%d", value }' ;;
    *) awk -v value="$size" 'BEGIN { printf "%d", value }' ;;
  esac
}

storage_write_fstab_block() {
  local mount_source="$1"
  local mount_point="$2"
  local fs_type="$3"
  local options="$4"
  local marker="${FSTAB_MARKER_NAME:-NFS Monitor stage3}"
  local fstab="/etc/fstab"
  local tmp_file

  tmp_file="$(mktemp)"
  awk -v begin="# BEGIN ${marker}" -v end="# END ${marker}" '
    $0 == begin { skip=1; next }
    $0 == end { skip=0; next }
    skip != 1 { print }
  ' "$fstab" > "$tmp_file"

  {
    printf '# BEGIN %s\n' "$marker"
    printf '%s %s %s %s 0 0\n' "$mount_source" "$mount_point" "$fs_type" "$options"
    printf '# END %s\n' "$marker"
  } >> "$tmp_file"

  if ! cmp -s "$fstab" "$tmp_file"; then
    storage_backup_file "$fstab"
    cat "$tmp_file" > "$fstab"
  fi
  rm -f "$tmp_file"
}
