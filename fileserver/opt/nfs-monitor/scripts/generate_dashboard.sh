#!/bin/bash
set -euo pipefail

MODULE="generate_dashboard"
PROJECT_ROOT="${PROJECT_ROOT:-/opt/nfs-monitor}"
CONFIG_FILE="${CONFIG_FILE:-${PROJECT_ROOT}/config/config.conf}"

# shellcheck source=/opt/nfs-monitor/lib/config.sh
source "${PROJECT_ROOT}/lib/config.sh"
nfs_monitor_load_config "$CONFIG_FILE"

# shellcheck source=/opt/nfs-monitor/lib/logger.sh
source "${PROJECT_ROOT}/lib/logger.sh"

WEB_DIR="${WEB_DIR:-${PROJECT_ROOT}/web}"
WEB_FILE="${WEB_DIR}/index.html"
DASHBOARD_SCRIPT="${PROJECT_ROOT}/scripts/generate_dashboard.sh"
TMP_DIR="$(mktemp -d)"
TMP_HTML="${TMP_DIR}/index.html"
TMP_USAGE="${TMP_DIR}/user-usage.tsv"

cleanup() {
  rm -rf "$TMP_DIR"
}
trap cleanup EXIT

html_escape() {
  sed -e 's/&/\&amp;/g' \
      -e 's/</\&lt;/g' \
      -e 's/>/\&gt;/g' \
      -e 's/"/\&quot;/g' \
      -e "s/'/\&#39;/g"
}

escape_text() {
  printf '%s' "$1" | html_escape
}

mb_to_human() {
  local mb="$1"
  if [[ "$mb" -ge 1024 ]]; then
    awk -v value="$mb" 'BEGIN { printf "%.1fG", value / 1024 }'
  else
    printf '%sM' "$mb"
  fi
}

read_kv_value() {
  local file="$1"
  local key="$2"

  if [[ ! -r "$file" ]]; then
    return 1
  fi

  awk -F= -v key="$key" '$1 == key { sub(/^[^=]*=/, ""); print; exit }' "$file"
}

status_class() {
  local status="$1"
  case "$status" in
    OK|正常|已启用) printf 'ok' ;;
    WARN|警告) printf 'warn' ;;
    *) printf 'bad' ;;
  esac
}

render_log() {
  local title="$1"
  local file="$2"
  local lines="${3:-8}"

  {
    printf '<section class="section">\n'
    printf '<div class="section-head"><h2>%s</h2><span>%s</span></div>\n' "$(escape_text "$title")" "$(escape_text "$file")"
    printf '<pre class="log-block">'
    if [[ -s "$file" ]]; then
      tail -n "$lines" "$file" | html_escape
    else
      printf '暂无日志'
    fi
    printf '</pre>\n'
    printf '</section>\n'
  } >> "$TMP_HTML"
}

collect_user_usage() {
  local user_dir user_name usage_mb

  : > "$TMP_USAGE"
  if [[ ! -d "$USER_HOME_BASE" ]]; then
    return 0
  fi

  while IFS= read -r -d '' user_dir; do
    user_name="$(basename "$user_dir")"
    usage_mb="$(du -sm -- "$user_dir" 2>/dev/null | awk '{ print $1 }')"
    if [[ "$usage_mb" =~ ^[0-9]+$ ]]; then
      printf '%s\t%s\t%s\n' "$usage_mb" "$user_name" "$(mb_to_human "$usage_mb")" >> "$TMP_USAGE"
    fi
  done < <(find "$USER_HOME_BASE" -mindepth 1 -maxdepth 1 -type d -print0 2>/dev/null)
}

mkdir -p "$WEB_DIR"

updated_at="$(date '+%Y-%m-%d %H:%M:%S')"
host_name="$(hostname)"

nfs_status="异常"
nfs_detail="挂载未通过检查"
current_source="$(findmnt -rn --target "$MOUNT_POINT" -o SOURCE 2>/dev/null | tail -n 1 || true)"
current_fstype="$(findmnt -rn --target "$MOUNT_POINT" -o FSTYPE 2>/dev/null | tail -n 1 || true)"
if ping -c 1 -W 2 "$NFS_SERVER" >/dev/null 2>&1 \
  && findmnt -rn --target "$MOUNT_POINT" --source "$NFS_SOURCE" >/dev/null 2>&1 \
  && timeout 8 stat "$MOUNT_POINT" >/dev/null 2>&1; then
  nfs_status="正常"
  nfs_detail="${NFS_SOURCE} 已挂载到 ${MOUNT_POINT}"
fi

disk_status="异常"
disk_percent="0"
disk_used="-"
disk_total="-"
disk_avail="-"
if df_line="$(df -hP "$MOUNT_POINT" 2>/dev/null | awk 'NR == 2 { print $2 "\t" $3 "\t" $4 "\t" $5 }')"; then
  if [[ -n "$df_line" ]]; then
    disk_total="$(awk -F'\t' '{ print $1 }' <<< "$df_line")"
    disk_used="$(awk -F'\t' '{ print $2 }' <<< "$df_line")"
    disk_avail="$(awk -F'\t' '{ print $3 }' <<< "$df_line")"
    disk_percent="$(awk -F'\t' '{ gsub(/%/, "", $4); print $4 }' <<< "$df_line")"
    if [[ "$disk_percent" =~ ^[0-9]+$ && "$disk_percent" -lt "$DISK_LIMIT_PERCENT" ]]; then
      disk_status="正常"
    else
      disk_status="警告"
    fi
  fi
fi

collect_user_usage
user_count="0"
exceeded_count="0"
max_usage="1"
if [[ -s "$TMP_USAGE" ]]; then
  user_count="$(wc -l < "$TMP_USAGE" | awk '{ print $1 }')"
  exceeded_count="$(awk -v limit="$USER_LIMIT_MB" '$1 > limit { count++ } END { print count + 0 }' "$TMP_USAGE")"
  max_usage="$(awk 'BEGIN { max=1 } $1 > max { max=$1 } END { print max }' "$TMP_USAGE")"
fi
user_status="正常"
if [[ "$exceeded_count" -gt 0 ]]; then
  user_status="警告"
fi

wechat_status="未启用"
if [[ "${WECHAT_ENABLED:-false}" == "true" ]]; then
  wechat_status="已启用"
fi

cron_status="异常"
if systemctl is-active crond >/dev/null 2>&1 && crontab -l 2>/dev/null | grep -q 'NFS Monitor managed cron'; then
  cron_status="正常"
fi

storage_status_file="${STORAGE_STATUS_FILE:-${MOUNT_POINT}/.nfs-monitor/storage-status.env}"
storage_status="未知"
storage_updated_at="暂无数据"
storage_host="NFS Server"
storage_server="172.23.18.30"
storage_portal="172.23.18.30:3260"
storage_target="iqn.2026-07.local.nfs-monitor:share"
storage_session="未知"
storage_lun_count="0"
storage_expand_luns="-"
storage_vg="vg_nfs_share"
storage_vg_size="-"
storage_vg_free="-"
storage_lv="/dev/vg_nfs_share/lv_share"
storage_lv_size="-"
storage_share_source="-"
storage_share_fstype="-"
storage_share_total="-"
storage_share_used="-"
storage_share_avail="-"
storage_share_percent="-"
storage_auto_threshold="80%"
storage_auto_step="1G"
storage_last_extend_time="none"
storage_last_extend_detail="none"

if [[ -r "$storage_status_file" ]]; then
  storage_status="$(read_kv_value "$storage_status_file" STATUS || printf '未知')"
  storage_updated_at="$(read_kv_value "$storage_status_file" UPDATED_AT || printf '暂无数据')"
  storage_host="$(read_kv_value "$storage_status_file" HOSTNAME || printf 'NFS Server')"
  storage_server="$(read_kv_value "$storage_status_file" STORAGE_SERVER || printf '172.23.18.30')"
  storage_portal="$(read_kv_value "$storage_status_file" ISCSI_PORTAL || printf '172.23.18.30:3260')"
  storage_target="$(read_kv_value "$storage_status_file" ISCSI_TARGET || printf 'iqn.2026-07.local.nfs-monitor:share')"
  storage_session="$(read_kv_value "$storage_status_file" ISCSI_SESSION || printf '未知')"
  storage_lun_count="$(read_kv_value "$storage_status_file" LUN_COUNT || printf '0')"
  storage_expand_luns="$(read_kv_value "$storage_status_file" EXPANSION_LUN_IDS || printf '-')"
  storage_vg="$(read_kv_value "$storage_status_file" VG_NAME || printf 'vg_nfs_share')"
  storage_vg_size="$(read_kv_value "$storage_status_file" VG_SIZE || printf '-')"
  storage_vg_free="$(read_kv_value "$storage_status_file" VG_FREE || printf '-')"
  storage_lv="$(read_kv_value "$storage_status_file" LV_PATH || printf '/dev/vg_nfs_share/lv_share')"
  storage_lv_size="$(read_kv_value "$storage_status_file" LV_SIZE || printf '-')"
  storage_share_source="$(read_kv_value "$storage_status_file" SHARE_SOURCE || printf '-')"
  storage_share_fstype="$(read_kv_value "$storage_status_file" SHARE_FSTYPE || printf '-')"
  storage_share_total="$(read_kv_value "$storage_status_file" SHARE_TOTAL || printf '-')"
  storage_share_used="$(read_kv_value "$storage_status_file" SHARE_USED || printf '-')"
  storage_share_avail="$(read_kv_value "$storage_status_file" SHARE_AVAIL || printf '-')"
  storage_share_percent="$(read_kv_value "$storage_status_file" SHARE_PERCENT || printf '-')"
  storage_auto_threshold="$(read_kv_value "$storage_status_file" AUTOEXTEND_THRESHOLD || printf '80%%')"
  storage_auto_step="$(read_kv_value "$storage_status_file" AUTOEXTEND_STEP || printf '1G')"
  storage_last_extend_time="$(read_kv_value "$storage_status_file" LAST_EXTEND_TIME || printf 'none')"
  storage_last_extend_detail="$(read_kv_value "$storage_status_file" LAST_EXTEND_DETAIL || printf 'none')"
fi

storage_status_text="未知"
case "$storage_status" in
  OK|正常) storage_status_text="正常" ;;
  ERROR|异常) storage_status_text="异常" ;;
esac

storage_session_text="未知"
case "$storage_session" in
  CONNECTED|已连接) storage_session_text="已连接" ;;
  DISCONNECTED|未连接) storage_session_text="未连接" ;;
esac

if [[ "$storage_last_extend_time" == "none" ]]; then
  storage_last_extend_time="暂无记录"
  storage_last_extend_detail="还没有发生过自动扩容"
fi

cat > "$TMP_HTML" <<HTML_HEAD
<!doctype html>
<html lang="zh-CN">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <meta http-equiv="refresh" content="60">
  <title>NFS Monitor Dashboard</title>
  <style>
    :root {
      color-scheme: light;
      --bg: #f6f8fb;
      --panel: #ffffff;
      --text: #172033;
      --muted: #5f6b7a;
      --border: #d9e0ea;
      --ok: #16794c;
      --ok-bg: #e8f6ef;
      --warn: #9a5b00;
      --warn-bg: #fff4d8;
      --bad: #b42318;
      --bad-bg: #fde9e7;
      --accent: #2563eb;
      --accent-soft: #dbeafe;
    }
    * { box-sizing: border-box; }
    body {
      margin: 0;
      background: var(--bg);
      color: var(--text);
      font-family: Arial, "Microsoft YaHei", sans-serif;
      line-height: 1.5;
    }
    header {
      padding: 24px 28px 14px;
      border-bottom: 1px solid var(--border);
      background: var(--panel);
    }
    h1, h2, h3, p { margin: 0; }
    h1 { font-size: 24px; font-weight: 700; }
    h2 { font-size: 18px; font-weight: 700; }
    h3 { font-size: 15px; font-weight: 700; }
    .sub { margin-top: 6px; color: var(--muted); font-size: 14px; }
    main { padding: 20px 28px 32px; max-width: 1280px; margin: 0 auto; }
    .grid { display: grid; gap: 16px; }
    .metrics { grid-template-columns: repeat(auto-fit, minmax(210px, 1fr)); }
    .two-col { grid-template-columns: 1.1fr 0.9fr; align-items: start; }
    .card, .section {
      background: var(--panel);
      border: 1px solid var(--border);
      border-radius: 8px;
      padding: 16px;
    }
    .metric-label { color: var(--muted); font-size: 13px; }
    .metric-value { margin-top: 8px; font-size: 26px; font-weight: 700; }
    .metric-detail { margin-top: 6px; color: var(--muted); font-size: 13px; word-break: break-word; }
    .status {
      display: inline-flex;
      align-items: center;
      padding: 4px 9px;
      border-radius: 999px;
      font-size: 13px;
      font-weight: 700;
    }
    .status.ok { color: var(--ok); background: var(--ok-bg); }
    .status.warn { color: var(--warn); background: var(--warn-bg); }
    .status.bad { color: var(--bad); background: var(--bad-bg); }
    .section { margin-top: 16px; }
    .section-head {
      display: flex;
      align-items: baseline;
      justify-content: space-between;
      gap: 12px;
      margin-bottom: 12px;
    }
    .section-head span { color: var(--muted); font-size: 13px; text-align: right; }
    .kv { display: grid; grid-template-columns: 150px 1fr; gap: 8px 12px; font-size: 14px; }
    .kv .k { color: var(--muted); }
    .bar-row {
      display: grid;
      grid-template-columns: 74px 1fr 88px;
      gap: 12px;
      align-items: center;
      padding: 9px 0;
      border-bottom: 1px solid var(--border);
      font-size: 14px;
    }
    .bar-row:last-child { border-bottom: 0; }
    .bar-wrap {
      height: 12px;
      border-radius: 999px;
      background: var(--accent-soft);
      overflow: hidden;
    }
    .bar {
      height: 100%;
      min-width: 3px;
      border-radius: 999px;
      background: var(--accent);
    }
    .flow {
      display: grid;
      grid-template-columns: repeat(5, minmax(0, 1fr));
      gap: 10px;
      margin: 12px 0 16px;
    }
    .flow-step {
      border: 1px solid var(--border);
      border-radius: 8px;
      padding: 12px;
      background: #f9fbff;
      min-height: 92px;
    }
    .flow-step strong { display: block; font-size: 14px; margin-bottom: 4px; }
    .flow-step span { display: block; color: var(--muted); font-size: 12px; }
    .plain-note {
      margin: 0 0 12px;
      color: var(--muted);
      font-size: 14px;
    }
    .storage-summary {
      display: grid;
      grid-template-columns: repeat(4, minmax(0, 1fr));
      gap: 12px;
      margin-bottom: 14px;
    }
    .summary-item {
      border: 1px solid var(--border);
      border-radius: 8px;
      padding: 12px;
      background: #ffffff;
    }
    .summary-item .label { color: var(--muted); font-size: 12px; }
    .summary-item .value { margin-top: 4px; font-size: 20px; font-weight: 700; }
    table { width: 100%; border-collapse: collapse; font-size: 14px; }
    th, td { text-align: left; padding: 10px 8px; border-bottom: 1px solid var(--border); vertical-align: top; }
    th { color: var(--muted); font-weight: 700; }
    code { font-family: Consolas, "Liberation Mono", monospace; font-size: 13px; }
    .log-block {
      margin: 0;
      max-height: 260px;
      overflow: auto;
      white-space: pre-wrap;
      word-break: break-word;
      font-size: 13px;
      background: #101827;
      color: #e5e7eb;
      border-radius: 6px;
      padding: 12px;
    }
    footer { color: var(--muted); font-size: 13px; padding: 4px 28px 28px; max-width: 1280px; margin: 0 auto; }
    @media (max-width: 960px) {
      .metrics, .two-col { grid-template-columns: 1fr 1fr; }
      .flow, .storage-summary { grid-template-columns: 1fr 1fr; }
    }
    @media (max-width: 640px) {
      header, main, footer { padding-left: 16px; padding-right: 16px; }
      .metrics, .two-col { grid-template-columns: 1fr; }
      .kv { grid-template-columns: 1fr; }
      .bar-row { grid-template-columns: 64px 1fr; }
      .flow, .storage-summary { grid-template-columns: 1fr; }
      .bar-row .usage { grid-column: 2; }
      .section-head { display: block; }
      .section-head span { display: block; margin-top: 4px; text-align: left; }
    }
  </style>
</head>
<body>
  <header>
    <h1>NFS 存储监控与报警 Dashboard</h1>
    <p class="sub">File Server：$(escape_text "$host_name") · 更新时间：$(escape_text "$updated_at") · 页面每 60 秒自动刷新</p>
    <button class="refresh-btn" id="manual-refresh" type="button">立即刷新页面</button>
  </header>
  <main>
    <section class="grid metrics">
      <div class="card">
        <div class="metric-label">NFS 挂载状态</div>
        <div class="metric-value"><span class="status $(status_class "$nfs_status")">$(escape_text "$nfs_status")</span></div>
        <div class="metric-detail">$(escape_text "$nfs_detail")</div>
      </div>
      <div class="card">
        <div class="metric-label">底层存储状态</div>
        <div class="metric-value"><span class="status $(status_class "$storage_status")">$(escape_text "$storage_status_text")</span></div>
        <div class="metric-detail">后端存储连接：$(escape_text "$storage_session_text")；共享容量：$(escape_text "$storage_share_total")</div>
      </div>
      <div class="card">
        <div class="metric-label">共享磁盘使用率</div>
        <div class="metric-value">$(escape_text "$disk_percent")%</div>
        <div class="metric-detail">已用 $(escape_text "$disk_used") / 总量 $(escape_text "$disk_total")，阈值 ${DISK_LIMIT_PERCENT}%</div>
      </div>
      <div class="card">
        <div class="metric-label">用户目录超限</div>
        <div class="metric-value"><span class="status $(status_class "$user_status")">$(escape_text "$exceeded_count") / $(escape_text "$user_count")</span></div>
        <div class="metric-detail">用户阈值：$(escape_text "$USER_LIMIT_MB")MB</div>
      </div>
      <div class="card">
        <div class="metric-label">企业微信报警</div>
        <div class="metric-value"><span class="status $(status_class "$wechat_status")">$(escape_text "$wechat_status")</span></div>
        <div class="metric-detail">Webhook 地址已隐藏；异常通过 send_alarm() 统一发送</div>
      </div>
    </section>

    <section class="grid two-col">
      <div class="section">
        <div class="section-head"><h2>当前 NFS 与磁盘信息</h2><span>脚本：check_nfs_mount.sh / check_disk_usage.sh</span></div>
        <div class="kv">
          <div class="k">期望挂载源</div><div><code>$(escape_text "$NFS_SOURCE")</code></div>
          <div class="k">当前挂载源</div><div><code>$(escape_text "${current_source:-未挂载}")</code></div>
          <div class="k">挂载点</div><div><code>$(escape_text "$MOUNT_POINT")</code></div>
          <div class="k">文件系统类型</div><div><code>$(escape_text "${current_fstype:-未知}")</code></div>
          <div class="k">磁盘可用空间</div><div>$(escape_text "$disk_avail")</div>
          <div class="k">Cron 状态</div><div><span class="status $(status_class "$cron_status")">$(escape_text "$cron_status")</span></div>
        </div>
      </div>

      <div class="section">
        <div class="section-head"><h2>Top10 用户占用</h2><span>脚本：generate_top10_report.sh</span></div>
HTML_HEAD

if [[ -s "$TMP_USAGE" ]]; then
  sort -k1,1nr "$TMP_USAGE" | head -n 10 | while IFS=$'\t' read -r usage_mb user_name usage_human; do
    width="$(awk -v value="$usage_mb" -v max="$max_usage" 'BEGIN { if (max <= 0) max=1; pct=value*100/max; if (pct < 2) pct=2; printf "%.0f", pct }')"
    {
      printf '<div class="bar-row">'
      printf '<strong>%s</strong>' "$(escape_text "$user_name")"
      printf '<div class="bar-wrap" aria-label="%s 使用 %s"><div class="bar" style="width:%s%%"></div></div>' "$(escape_text "$user_name")" "$(escape_text "$usage_human")" "$width"
      printf '<div class="usage">%s</div>' "$(escape_text "$usage_human")"
      printf '</div>\n'
    } >> "$TMP_HTML"
  done
else
  printf '<p class="sub">暂无用户目录数据。</p>\n' >> "$TMP_HTML"
fi

cat >> "$TMP_HTML" <<'HTML_MID'
      </div>
    </section>
HTML_MID

cat >> "$TMP_HTML" <<HTML_STORAGE

    <section class="section">
      <div class="section-head"><h2>底层存储状态</h2><span>这部分说明 /share 背后的真实存储来源</span></div>
      <p class="plain-note">员工仍然访问 File Server 的 <code>/mnt/share</code>，File Server 仍然挂载 NFS Server 的 <code>/share</code>。第三阶段改变的是更底层的存储：数据先放在 Storage Server 的 iSCSI 磁盘上，再由 NFS Server 通过 LVM 管理后共享出来。</p>
      <div class="flow">
        <div class="flow-step"><strong>1. Storage Server</strong><span>提供远程磁盘</span><span><code>$(escape_text "$storage_server")</code></span></div>
        <div class="flow-step"><strong>2. iSCSI LUN</strong><span>像网线连接的硬盘</span><span>当前 LUN：$(escape_text "$storage_lun_count") 个</span></div>
        <div class="flow-step"><strong>3. NFS Server</strong><span>接收远程磁盘并管理数据</span><span>主机：$(escape_text "$storage_host")</span></div>
        <div class="flow-step"><strong>4. LVM + XFS</strong><span>把磁盘做成可在线扩容的卷</span><span>LV：$(escape_text "$storage_lv_size")</span></div>
        <div class="flow-step"><strong>5. /share</strong><span>继续作为 NFS 共享目录</span><span>File Server 无需改挂载</span></div>
      </div>
      <div class="storage-summary">
        <div class="summary-item"><div class="label">当前共享总容量</div><div class="value">$(escape_text "$storage_share_total")</div></div>
        <div class="summary-item"><div class="label">已使用</div><div class="value">$(escape_text "$storage_share_used")</div></div>
        <div class="summary-item"><div class="label">剩余可用</div><div class="value">$(escape_text "$storage_share_avail")</div></div>
        <div class="summary-item"><div class="label">使用率</div><div class="value">$(escape_text "$storage_share_percent")</div></div>
      </div>
      <div class="kv">
        <div class="k">一句话状态</div><div><span class="status $(status_class "$storage_status")">$(escape_text "$storage_status_text")</span>：后端远程磁盘连接状态为 $(escape_text "$storage_session_text")，NFS Server 正在从 LVM 卷提供 <code>/share</code>。</div>
        <div class="k">更新时间</div><div>$(escape_text "$storage_updated_at")</div>
        <div class="k">远程磁盘连接</div><div>iSCSI 会话：$(escape_text "$storage_session_text")；Target：<code>$(escape_text "$storage_target")</code>；Portal：<code>$(escape_text "$storage_portal")</code></div>
        <div class="k">LUN 数量</div><div>当前可见 $(escape_text "$storage_lun_count") 个 LUN；预留扩容 LUN ID：$(escape_text "$storage_expand_luns")。</div>
        <div class="k">LVM 池子</div><div>卷组 <code>$(escape_text "$storage_vg")</code> 像一个“磁盘池”，总量 $(escape_text "$storage_vg_size")，还剩 $(escape_text "$storage_vg_free") 可继续分配。</div>
        <div class="k">共享卷</div><div>逻辑卷 <code>$(escape_text "$storage_lv")</code> 是真正挂到 <code>/share</code> 的数据卷，当前大小 $(escape_text "$storage_lv_size")，文件系统 $(escape_text "$storage_share_fstype")。</div>
        <div class="k">/share 来源</div><div><code>$(escape_text "$storage_share_source")</code>。这说明 /share 已经不是系统盘目录，而是 iSCSI 后端的 LVM 卷。</div>
        <div class="k">自动扩容</div><div>当使用率达到 $(escape_text "$storage_auto_threshold")，每次扩容 $(escape_text "$storage_auto_step")。如果 VG 空间不够，会尝试加入预留 iSCSI LUN 后继续在线扩容。</div>
        <div class="k">最近一次扩容</div><div>$(escape_text "$storage_last_extend_time")；$(escape_text "$storage_last_extend_detail")</div>
      </div>
    </section>
HTML_STORAGE

cat >> "$TMP_HTML" <<'HTML_MID'

    <section class="section">
      <div class="section-head"><h2>脚本作用说明</h2><span>让没看过代码的人也能知道每个脚本负责什么</span></div>
      <table>
        <thead>
          <tr><th>脚本</th><th>作用</th><th>主要数据来源</th><th>输出结果</th><th>定时频率</th></tr>
        </thead>
        <tbody>
          <tr>
            <td><code>check_nfs_mount.sh</code></td>
            <td>确认 NFS Server 可达，且 /mnt/share 确实来自 172.23.18.10:/share。</td>
            <td><code>ping</code>、<code>findmnt</code>、<code>stat</code></td>
            <td>正常写 monitor.log；异常写 alarm.log 并推送企业微信。</td>
            <td>每 5 分钟</td>
          </tr>
          <tr>
            <td><code>check_disk_usage.sh</code></td>
            <td>检查共享磁盘使用率是否达到 80% 阈值。</td>
            <td><code>df -P /mnt/share</code></td>
            <td>正常写 monitor.log；超过阈值时报警。</td>
            <td>每小时</td>
          </tr>
          <tr>
            <td><code>check_user_usage.sh</code></td>
            <td>统计每个用户目录实际占用，判断是否超过配置阈值。</td>
            <td><code>du -sm /mnt/share/home/user*</code></td>
            <td>正常写 monitor.log；用户超限时报警。</td>
            <td>每小时第 10 分钟</td>
          </tr>
          <tr>
            <td><code>generate_top10_report.sh</code></td>
            <td>生成用户占用 Top10 排名报告。</td>
            <td><code>du</code> 统计结果</td>
            <td>写入 top10.log 和 report/top10/top10-YYYYMMDD-HHMMSS.txt；同时更新 top10-latest.txt。</td>
            <td>每天 02:00</td>
          </tr>
          <tr>
            <td><code>generate_dashboard.sh</code></td>
            <td>把当前状态、Top10、日志和脚本说明汇总成这个网页。</td>
            <td>配置文件、日志、df、du、findmnt</td>
            <td>生成 /opt/nfs-monitor/web/index.html。</td>
            <td>每 1 分钟</td>
          </tr>
          <tr>
            <td><code>check_storage_status.sh</code></td>
            <td>在 NFS Server 上检查 iSCSI、LVM 和 /share 挂载状态，并导出给 Dashboard 使用。</td>
            <td><code>iscsiadm</code>、<code>pvs/vgs/lvs</code>、<code>findmnt</code>、<code>df</code></td>
            <td>写入 logs/storage.log，并更新 /share/.nfs-monitor/storage-status.env。</td>
            <td>每 1 分钟</td>
          </tr>
          <tr>
            <td><code>auto_extend_share_lvm.sh</code></td>
            <td>当 /share 使用率达到阈值时，从卷组空闲空间中给逻辑卷自动扩容。</td>
            <td><code>df</code>、<code>vgs</code>、<code>lvextend -r</code></td>
            <td>扩容动作写入 logs/storage.log；空间不足时记录错误。</td>
            <td>每 5 分钟</td>
          </tr>
        </tbody>
      </table>
    </section>
HTML_MID

render_log "最近报警日志" "${LOG_DIR}/alarm.log" 8
render_log "最近运行日志" "${LOG_DIR}/monitor.log" 10
render_log "Cron 执行输出" "${LOG_DIR}/cron.log" 8

cat >> "$TMP_HTML" <<HTML_TAIL
  </main>
  <footer>
    页面由 <code>$(escape_text "$DASHBOARD_SCRIPT")</code> 生成。业务监控脚本运行在 File Server；第三阶段存储状态脚本运行在 NFS Server。
  </footer>
  <script>
    const refreshButton = document.getElementById("manual-refresh");
    if (refreshButton) {
      refreshButton.addEventListener("click", () => window.location.reload());
    }
  </script>
</body>
</html>
HTML_TAIL

install -m 0644 "$TMP_HTML" "$WEB_FILE"
log_info "$MODULE" "dashboard generated: ${WEB_FILE}"
