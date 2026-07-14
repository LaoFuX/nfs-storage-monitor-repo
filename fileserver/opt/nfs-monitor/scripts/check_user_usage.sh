#!/bin/bash
set -euo pipefail

MODULE="check_user_usage"
PROJECT_ROOT="${PROJECT_ROOT:-/opt/nfs-monitor}"
CONFIG_FILE="${CONFIG_FILE:-${PROJECT_ROOT}/config/config.conf}"

# shellcheck source=/opt/nfs-monitor/lib/config.sh
source "${PROJECT_ROOT}/lib/config.sh"
nfs_monitor_load_config "$CONFIG_FILE"

# shellcheck source=/opt/nfs-monitor/lib/logger.sh
source "${PROJECT_ROOT}/lib/logger.sh"
# shellcheck source=/opt/nfs-monitor/lib/common.sh
source "${PROJECT_ROOT}/lib/common.sh"
# shellcheck source=/opt/nfs-monitor/lib/unit.sh
source "${PROJECT_ROOT}/lib/unit.sh"
# shellcheck source=/opt/nfs-monitor/lib/alarm.sh
source "${PROJECT_ROOT}/lib/alarm.sh"

nfs_monitor_require_commands "$MODULE" du find sort basename

if ! "${PROJECT_ROOT}/scripts/check_nfs_mount.sh"; then
  log_error "$MODULE" "skip user usage check because NFS mount check failed"
  exit 2
fi

nfs_monitor_require_directory "$MODULE" "$USER_HOME_BASE"

user_count=0
exceeded_count=0

while IFS= read -r -d '' user_dir; do
  user_name="$(basename "$user_dir")"
  usage_mb="$(du -sm -- "$user_dir" | awk '{ print $1 }')"

  if [[ ! "$usage_mb" =~ ^[0-9]+$ ]]; then
    send_alarm "ERROR" "USER_USAGE_PARSE_FAILED" "failed to parse usage for ${user_name} at ${user_dir}"
    exit 2
  fi

  usage_human="$(nfs_monitor_mb_to_human "$usage_mb")"
  limit_human="$(nfs_monitor_mb_to_human "$USER_LIMIT_MB")"
  user_count=$((user_count + 1))

  if nfs_monitor_usage_exceeds_limit_mb "$usage_mb" "$USER_LIMIT_MB"; then
    exceeded_count=$((exceeded_count + 1))
    send_alarm "WARN" "USER_USAGE_LIMIT_EXCEEDED" "${user_name} usage ${usage_human} (${usage_mb}MB) exceeds limit ${limit_human} (${USER_LIMIT_MB}MB)"
  else
    log_info "$MODULE" "user=${user_name} usage=${usage_mb}MB (${usage_human}) limit=${USER_LIMIT_MB}MB status=ok"
  fi
done < <(find "$USER_HOME_BASE" -mindepth 1 -maxdepth 1 -type d -print0 | sort -z)

if [[ "$user_count" -eq 0 ]]; then
  send_alarm "ERROR" "NO_USER_DIRECTORIES" "no user directories found under ${USER_HOME_BASE}"
  exit 2
fi

log_info "$MODULE" "user usage check finished: users=${user_count}, exceeded=${exceeded_count}, limit=${USER_LIMIT_MB}MB"

if [[ "$exceeded_count" -gt 0 ]]; then
  exit 1
fi
