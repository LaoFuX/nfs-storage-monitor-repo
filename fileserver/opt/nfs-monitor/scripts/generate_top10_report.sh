#!/bin/bash
set -euo pipefail

MODULE="generate_top10_report"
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

nfs_monitor_require_commands "$MODULE" du find sort head awk basename mktemp date

if ! "${PROJECT_ROOT}/scripts/check_nfs_mount.sh"; then
  log_error "$MODULE" "skip Top10 report because NFS mount check failed"
  exit 2
fi

nfs_monitor_require_directory "$MODULE" "$USER_HOME_BASE"
mkdir -p "$TOP10_REPORT_DIR" "$LOG_DIR"

report_date="$(date '+%Y-%m-%d')"
report_timestamp="$(date '+%Y%m%d-%H%M%S')"
report_file="${TOP10_REPORT_DIR}/top10-${report_timestamp}.txt"
latest_report_file="${TOP10_REPORT_DIR}/top10-latest.txt"
tmp_usage="$(mktemp)"
tmp_report="$(mktemp)"

cleanup() {
  rm -f "$tmp_usage" "$tmp_report"
}
trap cleanup EXIT

while IFS= read -r -d '' user_dir; do
  user_name="$(basename "$user_dir")"
  usage_mb="$(du -sm -- "$user_dir" | awk '{ print $1 }')"

  if [[ ! "$usage_mb" =~ ^[0-9]+$ ]]; then
    send_alarm "ERROR" "TOP10_USAGE_PARSE_FAILED" "failed to parse usage for ${user_name} at ${user_dir}"
    exit 2
  fi

  usage_human="$(nfs_monitor_mb_to_human "$usage_mb")"
  printf '%s\t%s\t%s\n' "$usage_mb" "$user_name" "$usage_human" >> "$tmp_usage"
done < <(find "$USER_HOME_BASE" -mindepth 1 -maxdepth 1 -type d -print0)

if [[ ! -s "$tmp_usage" ]]; then
  send_alarm "ERROR" "TOP10_NO_DATA" "no user usage data found under ${USER_HOME_BASE}"
  exit 2
fi

{
  printf '%s\n' "$report_date"
  printf 'Top10 Users\n'
  printf 'Rank User UsageMB Usage\n'

  rank=1
  while IFS=$'\t' read -r usage_mb user_name usage_human; do
    printf '%s %s %s %s\n' "$rank" "$user_name" "$usage_mb" "$usage_human"
    rank=$((rank + 1))
  done < <(sort -k1,1nr "$tmp_usage" | head -n 10)
} > "$tmp_report"

install -m 0644 "$tmp_report" "$report_file"
install -m 0644 "$tmp_report" "$latest_report_file"
{
  printf '%s [INFO] [%s] report_file=%s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$MODULE" "$report_file"
  cat "$tmp_report"
  printf '\n'
} >> "${LOG_DIR}/top10.log"

log_info "$MODULE" "Top10 report generated: ${report_file}; latest=${latest_report_file}"
