#!/bin/bash
# Configuration loader and validator for nfs-monitor.

nfs_monitor_config_error() {
  local message="$1"
  printf '%s [ERROR] [config] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$message" >&2
}

nfs_monitor_require_var() {
  local name="$1"
  local value

  value="${!name-}"
  if [[ -z "$value" ]]; then
    nfs_monitor_config_error "missing required config: ${name}"
    return 1
  fi
}

nfs_monitor_require_positive_int() {
  local name="$1"
  local value

  value="${!name-}"
  if [[ ! "$value" =~ ^[0-9]+$ || "$value" -le 0 ]]; then
    nfs_monitor_config_error "config ${name} must be a positive integer, got: ${value:-unset}"
    return 1
  fi
}

nfs_monitor_require_percent() {
  local name="$1"
  local value

  value="${!name-}"
  if [[ ! "$value" =~ ^[0-9]+$ || "$value" -lt 1 || "$value" -gt 100 ]]; then
    nfs_monitor_config_error "config ${name} must be an integer from 1 to 100, got: ${value:-unset}"
    return 1
  fi
}

nfs_monitor_require_boolean() {
  local name="$1"
  local value

  value="${!name-}"
  case "$value" in
    true|false) return 0 ;;
    *)
      nfs_monitor_config_error "config ${name} must be true or false, got: ${value:-unset}"
      return 1
      ;;
  esac
}

nfs_monitor_validate_config() {
  local required_vars=(
    PROJECT_ROOT
    NFS_SERVER
    NFS_EXPORT
    NFS_SOURCE
    MOUNT_POINT
    USER_HOME_BASE
    USER_LIMIT_MB
    DISK_LIMIT_PERCENT
    LOG_DIR
    REPORT_DIR
    TOP10_REPORT_DIR
    ADMIN
    ALARM_TO
    MAIL_ENABLED
    MAIL_CMD
    MAIL_SUBJECT_PREFIX
    COLOR_OUTPUT
  )
  local var_name

  for var_name in "${required_vars[@]}"; do
    nfs_monitor_require_var "$var_name" || return 1
  done

  nfs_monitor_require_positive_int "USER_LIMIT_MB" || return 1
  nfs_monitor_require_percent "DISK_LIMIT_PERCENT" || return 1
  nfs_monitor_require_boolean "MAIL_ENABLED" || return 1
  nfs_monitor_require_boolean "COLOR_OUTPUT" || return 1

  WECHAT_ENABLED="${WECHAT_ENABLED:-false}"
  WECHAT_WEBHOOK_URL="${WECHAT_WEBHOOK_URL:-}"
  WECHAT_KEYWORD="${WECHAT_KEYWORD:-NFS-MONITOR}"
  WECHAT_CURL_TIMEOUT="${WECHAT_CURL_TIMEOUT:-10}"

  nfs_monitor_require_boolean "WECHAT_ENABLED" || return 1
  nfs_monitor_require_positive_int "WECHAT_CURL_TIMEOUT" || return 1
  if [[ "$WECHAT_ENABLED" == "true" ]]; then
    nfs_monitor_require_var "WECHAT_WEBHOOK_URL" || return 1
    nfs_monitor_require_var "WECHAT_KEYWORD" || return 1
  fi
}

nfs_monitor_load_config() {
  local config_file="${1:-/opt/nfs-monitor/config/config.conf}"

  if [[ ! -f "$config_file" ]]; then
    nfs_monitor_config_error "config file not found: ${config_file}"
    return 1
  fi

  # shellcheck source=/opt/nfs-monitor/config/config.conf
  source "$config_file"
  nfs_monitor_validate_config
}
