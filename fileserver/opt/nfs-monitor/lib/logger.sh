#!/bin/bash
# Common logging functions for nfs-monitor.

nfs_monitor_timestamp() {
  date '+%Y-%m-%d %H:%M:%S'
}

nfs_monitor_color() {
  local level="$1"

  if [[ "${COLOR_OUTPUT:-true}" != "true" || ! -t 1 ]]; then
    return 0
  fi

  case "$level" in
    INFO) printf '\033[32m' ;;
    WARN) printf '\033[33m' ;;
    ERROR) printf '\033[31m' ;;
    *) printf '\033[0m' ;;
  esac
}

nfs_monitor_color_reset() {
  if [[ "${COLOR_OUTPUT:-true}" == "true" && -t 1 ]]; then
    printf '\033[0m'
  fi
}

log_write() {
  local level="$1"
  local module="$2"
  local message="$3"
  local log_file="${4:-${LOG_DIR:-/opt/nfs-monitor/logs}/monitor.log}"
  local log_dir
  local line

  log_dir="$(dirname "$log_file")"
  line="$(nfs_monitor_timestamp) [${level}] [${module}] ${message}"

  if ! mkdir -p "$log_dir"; then
    printf '%s [ERROR] [logger] failed to create log directory: %s\n' "$(nfs_monitor_timestamp)" "$log_dir" >&2
    return 1
  fi

  if ! printf '%s\n' "$line" >> "$log_file"; then
    printf '%s [ERROR] [logger] failed to write log file: %s\n' "$(nfs_monitor_timestamp)" "$log_file" >&2
    return 1
  fi

  if [[ "$level" == "ERROR" || "$level" == "WARN" ]]; then
    nfs_monitor_color "$level" >&2
    printf '%s\n' "$line" >&2
    nfs_monitor_color_reset >&2
  else
    nfs_monitor_color "$level"
    printf '%s\n' "$line"
    nfs_monitor_color_reset
  fi
}

log_info() {
  local module="$1"
  local message="$2"
  log_write "INFO" "$module" "$message"
}

log_warn() {
  local module="$1"
  local message="$2"
  log_write "WARN" "$module" "$message"
}

log_error() {
  local module="$1"
  local message="$2"
  log_write "ERROR" "$module" "$message"
}
