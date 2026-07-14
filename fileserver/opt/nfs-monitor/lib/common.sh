#!/bin/bash
# Shared helper functions for nfs-monitor.

nfs_monitor_has_function() {
  local function_name="$1"
  declare -F "$function_name" >/dev/null 2>&1
}

nfs_monitor_die() {
  local module="$1"
  local message="$2"
  local exit_code="${3:-1}"

  if nfs_monitor_has_function "log_error"; then
    log_error "$module" "$message"
  else
    printf '%s [ERROR] [%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$module" "$message" >&2
  fi

  exit "$exit_code"
}

nfs_monitor_require_command() {
  local module="$1"
  local command_name="$2"

  if ! command -v "$command_name" >/dev/null 2>&1; then
    nfs_monitor_die "$module" "required command not found: ${command_name}"
  fi
}

nfs_monitor_require_commands() {
  local module="$1"
  shift

  local command_name
  for command_name in "$@"; do
    nfs_monitor_require_command "$module" "$command_name"
  done
}

nfs_monitor_require_directory() {
  local module="$1"
  local directory="$2"

  if [[ ! -d "$directory" ]]; then
    nfs_monitor_die "$module" "required directory not found: ${directory}"
  fi
}

nfs_monitor_require_mount_point() {
  local module="$1"
  local mount_point="$2"

  nfs_monitor_require_command "$module" "findmnt"
  if ! findmnt -rn --target "$mount_point" >/dev/null 2>&1; then
    nfs_monitor_die "$module" "mount point not active: ${mount_point}"
  fi
}

nfs_monitor_is_root() {
  [[ "$(id -u)" -eq 0 ]]
}

nfs_monitor_require_root() {
  local module="$1"

  if ! nfs_monitor_is_root; then
    nfs_monitor_die "$module" "this script must run as root"
  fi
}
