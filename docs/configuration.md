# 配置说明

本项目的配置分为两类：

- 项目配置：放在 `/opt/nfs-monitor/config/`。
- 系统配置：放在 `/etc/fstab`、`/etc/exports`、`/etc/httpd/conf.d/`、root crontab、iSCSI Target 等位置。

仓库中的配置均以 `.example` 形式保存，部署时复制为正式配置文件。

## File Server 项目配置

文件：

```text
fileserver/opt/nfs-monitor/config/config.conf.example
```

部署位置：

```text
/opt/nfs-monitor/config/config.conf
```

主要配置项：

```bash
NFS_SERVER="172.23.18.10"
NFS_EXPORT="/share"
NFS_SOURCE="172.23.18.10:/share"
MOUNT_POINT="/mnt/share"
USER_HOME_BASE="/mnt/share/home"

USER_LIMIT_MB="1024"
DISK_LIMIT_PERCENT="80"

LOG_DIR="/opt/nfs-monitor/logs"
REPORT_DIR="/opt/nfs-monitor/report"
TOP10_REPORT_DIR="/opt/nfs-monitor/report/top10"

WECHAT_ENABLED="true"
WECHAT_WEBHOOK_URL="https://qyapi.weixin.qq.com/cgi-bin/webhook/send?key=your-key-here"
```

作用：

- 定义 NFS 来源和本地挂载点。
- 定义用户超限阈值。
- 定义共享磁盘报警阈值。
- 定义日志和报告目录。
- 定义企业微信报警接口。

## NFS Server 存储配置

文件：

```text
nfsserver/opt/nfs-monitor/config/storage.conf.example
```

部署位置：

```text
/opt/nfs-monitor/config/storage.conf
```

主要配置项：

```bash
STORAGE_SERVER_IP="172.23.18.30"
NFS_SERVER_IP="172.23.18.10"
FILE_SERVER_IP="172.23.18.20"

ISCSI_TARGET_IQN="iqn.2026-07.local.nfs-monitor:share"
ISCSI_INITIATOR_IQN="iqn.2026-07.local.nfs-monitor:318nfs-server"
ISCSI_PORTAL="172.23.18.30:3260"

VG_NAME="vg_nfs_share"
LV_NAME="lv_share"
SHARE_MOUNT="/share"

LVM_EXTEND_SIZE="1G"
LVM_AUTOEXTEND_THRESHOLD_PERCENT="80"
STORAGE_STATUS_FILE="/share/.nfs-monitor/storage-status.env"
```

作用：

- 定义 Storage Server、NFS Server、File Server 的地址。
- 定义 iSCSI Target、Initiator、Portal。
- 定义 LVM 的 VG、LV、挂载点。
- 定义自动扩容阈值和每次扩容大小。
- 定义底层存储状态文件输出位置。

## NFS Server 报警配置

文件：

```text
nfsserver/opt/nfs-monitor/config/config.conf.example
```

部署位置：

```text
/opt/nfs-monitor/config/config.conf
```

作用：

- 让 NFS Server 上的自动扩容脚本也可以发送企业微信报警。
- 该文件只保留报警相关配置，不包含 File Server 的 NFS 挂载配置。

## File Server 系统配置

### `/etc/fstab`

样例文件：

```text
fileserver/system-config/fstab-nfs-client.example
```

作用：

```text
让 File Server 重启后自动挂载 172.23.18.10:/share 到 /mnt/share。
```

示例：

```fstab
172.23.18.10:/share /mnt/share nfs vers=4.2,defaults,_netdev,nofail,x-systemd.automount 0 0
```

### Apache 配置

样例文件：

```text
fileserver/system-config/httpd-nfs-monitor.conf.example
```

部署位置：

```text
/etc/httpd/conf.d/nfs-monitor.conf
```

作用：

```text
通过 Apache 发布 /opt/nfs-monitor/web 下的 Dashboard 页面。
```

### Cron 配置

样例文件：

```text
fileserver/system-config/root-crontab.example
fileserver/opt/nfs-monitor/cron/nfs-monitor.cron.example
```

作用：

- 定时检查 NFS 挂载。
- 定时检查磁盘使用率。
- 定时检查用户目录占用。
- 定时生成 Top10 报告。
- 定时刷新 Dashboard。

## NFS Server 系统配置

### `/etc/fstab`

样例文件：

```text
nfsserver/system-config/fstab-share-lvm.example
```

作用：

```text
让 NFS Server 重启后自动把 /dev/vg_nfs_share/lv_share 挂载到 /share。
```

### `/etc/exports`

样例文件：

```text
nfsserver/system-config/exports.example
```

作用：

```text
把 /share 通过 NFS 导出给 File Server。
```

### iSCSI Initiator

样例文件：

```text
nfsserver/system-config/initiatorname.iscsi.example
```

作用：

```text
定义 NFS Server 作为 iSCSI Initiator 的身份。
Storage Server 的 ACL 会允许这个 IQN 登录。
```

### Cron 配置

样例文件：

```text
nfsserver/system-config/root-crontab.example
nfsserver/opt/nfs-monitor/cron/storage-stage3.cron.example
```

作用：

- 定时采集底层存储状态。
- 定时检查是否需要自动扩容。

## Storage Server 系统配置

样例文件：

```text
storage-server/system-config/targetcli-ls.txt
storage-server/system-config/target-saveconfig.json.example
storage-server/system-config/firewalld-list-all.txt
storage-server/system-config/disk-layout.txt
```

作用：

- 记录 iSCSI Target、Backstore、LUN、ACL、Portal。
- 记录 TCP 3260 防火墙开放情况。
- 记录后端磁盘 `/dev/sdb`、`/dev/sdc`、`/dev/sdd`。

## 为什么不能只上传 `/opt/nfs-monitor`

因为这个项目不是单纯的 Shell 程序，它依赖 Linux 系统配置：

- 没有 File Server 的 `/etc/fstab`，`/mnt/share` 重启后不会自动挂载。
- 没有 NFS Server 的 `/etc/exports`，File Server 无法访问 NFS。
- 没有 NFS Server 的 `/etc/fstab`，`/share` 重启后不会挂到 LVM。
- 没有 Storage Server 的 iSCSI Target 配置，NFS Server 找不到远程 LUN。
- 没有 Apache 配置，Dashboard 无法通过浏览器访问。
- 没有 Cron，监控不会周期性运行。

所以仓库里必须同时记录项目代码和系统配置样例。
