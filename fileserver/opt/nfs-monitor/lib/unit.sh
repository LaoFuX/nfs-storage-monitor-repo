#!/bin/bash
# Unit conversion helpers for nfs-monitor.

nfs_monitor_is_non_negative_int() {
  local value="$1"
  [[ "$value" =~ ^[0-9]+$ ]]
}

nfs_monitor_mb_to_human() {
  local mb="$1"

  if ! nfs_monitor_is_non_negative_int "$mb"; then
    printf 'invalid'
    return 1
  fi

  if [[ "$mb" -ge 1024 ]]; then
    awk -v value="$mb" 'BEGIN { printf "%.1fG", value / 1024 }'
  else
    printf '%sM' "$mb"
  fi
}

nfs_monitor_bytes_to_mb_ceil() {
  local bytes="$1"

  if ! nfs_monitor_is_non_negative_int "$bytes"; then
    printf 'invalid'
    return 1
  fi

  awk -v value="$bytes" 'BEGIN { printf "%d", int((value + 1048575) / 1048576) }'
}

nfs_monitor_usage_exceeds_limit_mb() {
  local usage_mb="$1"
  local limit_mb="$2"

  if ! nfs_monitor_is_non_negative_int "$usage_mb" || ! nfs_monitor_is_non_negative_int "$limit_mb"; then
    return 2
  fi

  [[ "$usage_mb" -gt "$limit_mb" ]]
}
