#!/bin/bash
# Alarm abstraction for nfs-monitor.

nfs_monitor_alarm_has_function() {
  local function_name="$1"
  declare -F "$function_name" >/dev/null 2>&1
}

nfs_monitor_alarm_log() {
  local level="$1"
  local message="$2"
  local alarm_log="${LOG_DIR:-/opt/nfs-monitor/logs}/alarm.log"

  if nfs_monitor_alarm_has_function "log_write"; then
    log_write "$level" "alarm" "$message" "$alarm_log"
  else
    mkdir -p "$(dirname "$alarm_log")"
    printf '%s [%s] [alarm] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$level" "$message" >> "$alarm_log"
    printf '%s [%s] [alarm] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$level" "$message" >&2
  fi
}

nfs_monitor_json_escape() {
  local value="$1"

  value="${value//\\/\\\\}"
  value="${value//\"/\\\"}"
  value="${value//$'\n'/\\n}"
  value="${value//$'\r'/}"
  printf '%s' "$value"
}

send_mail_alarm() {
  local level="$1"
  local title="$2"
  local message="$3"

  if [[ "${MAIL_ENABLED:-false}" != "true" ]]; then
    return 0
  fi

  # Future implementation point:
  # printf '%s\n' "$message" | "$MAIL_CMD" -s "${MAIL_SUBJECT_PREFIX} ${level}: ${title}" "$ALARM_TO"
  nfs_monitor_alarm_log "WARN" "mail interface prepared but not enabled for real sending: level=${level}, title=${title}, to=${ALARM_TO:-unset}, cmd=${MAIL_CMD:-unset}, message=${message}"
}

send_wechat_alarm() {
  local level="$1"
  local title="$2"
  local message="$3"
  local content
  local escaped_content
  local payload
  local response

  if [[ "${WECHAT_ENABLED:-false}" != "true" ]]; then
    return 0
  fi

  if ! command -v curl >/dev/null 2>&1; then
    nfs_monitor_alarm_log "ERROR" "WeCom alarm failed: curl command not found"
    return 1
  fi

  content="${WECHAT_KEYWORD:-NFS-MONITOR} ${level}: ${title}
Time: $(date '+%Y-%m-%d %H:%M:%S')
Host: $(hostname)
Message: ${message}"
  escaped_content="$(nfs_monitor_json_escape "$content")"
  payload="{\"msgtype\":\"text\",\"text\":{\"content\":\"${escaped_content}\"}}"

  if ! response="$(curl -sS --connect-timeout "${WECHAT_CURL_TIMEOUT:-10}" --max-time "${WECHAT_CURL_TIMEOUT:-10}" \
    -H 'Content-Type: application/json' \
    -d "$payload" \
    "${WECHAT_WEBHOOK_URL}" 2>&1)"; then
    nfs_monitor_alarm_log "ERROR" "WeCom alarm request failed: ${response}"
    return 1
  fi

  if [[ "$response" == *'"errcode":0'* ]]; then
    nfs_monitor_alarm_log "INFO" "WeCom alarm sent: level=${level}, title=${title}"
    return 0
  fi

  nfs_monitor_alarm_log "ERROR" "WeCom alarm rejected: ${response}"
  return 1
}

send_alarm() {
  local level="$1"
  local title="$2"
  local message="$3"
  local normalized_level
  local notify_failed=0

  case "$level" in
    INFO|WARN|ERROR) normalized_level="$level" ;;
    *) normalized_level="ERROR" ;;
  esac

  nfs_monitor_alarm_log "$normalized_level" "${title}: ${message}"
  send_mail_alarm "$normalized_level" "$title" "$message" || notify_failed=1
  send_wechat_alarm "$normalized_level" "$title" "$message" || notify_failed=1

  return "$notify_failed"
}
