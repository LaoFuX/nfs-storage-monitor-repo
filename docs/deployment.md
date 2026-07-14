# 部署说明

本文档说明如何把本项目部署到三台 Rocky Linux 9 服务器上。部署内容不仅包括 `/opt/nfs-monitor`，也包括 `/etc/fstab`、`/etc/exports`、Apache、Cron、iSCSI Target、iSCSI Initiator、LVM 等系统层配置。

## 服务器规划

| 角色 | 主机名 | IP | 作用 |
|---|---|---|---|
| Storage Server | `318storage-server` | `172.23.18.30` | 提供 iSCSI LUN |
| NFS Server | `318nfs-server` | `172.23.18.10` | 接入 iSCSI，管理 LVM，导出 `/share` |
| File Server | `318file-server` | `172.23.18.20` | 员工入口，运行监控、Dashboard、报警 |

## 部署顺序

必须按下面顺序部署：

```text
1. Storage Server：配置 iSCSI Target
2. NFS Server：连接 iSCSI，创建 LVM，挂载 /share，导出 NFS
3. File Server：挂载 NFS，部署监控脚本和 Dashboard
4. 配置 Cron 定时任务
5. 配置企业微信报警
6. 执行验证
```

## 一、Storage Server 部署

Storage Server 只负责提供块存储，不运行监控脚本。

### 1. 安装软件

```bash
dnf install -y targetcli firewalld
systemctl enable --now target
systemctl enable --now firewalld
```

### 2. 磁盘规划

```text
/dev/sdb -> LUN1 初始共享数据卷
/dev/sdc -> LUN2 扩容预留
/dev/sdd -> LUN3 扩容预留
```

### 3. 配置 iSCSI Target

Target IQN：

```text
iqn.2026-07.local.nfs-monitor:share
```

Initiator ACL：

```text
iqn.2026-07.local.nfs-monitor:318nfs-server
```

仓库中保存了当前配置参考：

```text
storage-server/system-config/targetcli-ls.txt
storage-server/system-config/target-saveconfig.json.example
```

### 4. 开放防火墙

```bash
firewall-cmd --permanent --add-port=3260/tcp
firewall-cmd --reload
```

参考文件：

```text
storage-server/system-config/firewalld-list-all.txt
```

### 5. 验证

```bash
targetcli ls
systemctl status target
ss -lntp | grep 3260
lsblk
```

## 二、NFS Server 部署

NFS Server 是 iSCSI Initiator，同时负责 LVM、XFS、`/share` 和 NFS Export。

### 1. 安装软件

```bash
dnf install -y iscsi-initiator-utils lvm2 xfsprogs nfs-utils
systemctl enable --now iscsid
systemctl enable --now nfs-server
```

### 2. 配置 Initiator IQN

参考文件：

```text
nfsserver/system-config/initiatorname.iscsi.example
```

示例：

```text
InitiatorName=iqn.2026-07.local.nfs-monitor:318nfs-server
```

### 3. 发现并登录 iSCSI Target

```bash
iscsiadm -m discovery -t sendtargets -p 172.23.18.30
iscsiadm -m node -T iqn.2026-07.local.nfs-monitor:share -p 172.23.18.30:3260 --login
iscsiadm -m node -T iqn.2026-07.local.nfs-monitor:share -p 172.23.18.30:3260 --op update -n node.startup -v automatic
```

验证：

```bash
iscsiadm -m session
ls /dev/disk/by-path/*iscsi*
lsblk
```

### 4. 创建 LVM 和 XFS

示例命令：

```bash
pvcreate /dev/sdb
vgcreate vg_nfs_share /dev/sdb
lvcreate -L 6G -n lv_share vg_nfs_share
mkfs.xfs /dev/vg_nfs_share/lv_share
```

当前项目约定：

```text
VG：vg_nfs_share
LV：lv_share
文件系统：XFS
挂载点：/share
```

### 5. 配置 `/etc/fstab`

仓库中保存了当前样例：

```text
nfsserver/system-config/fstab-share-lvm.example
```

示例内容：

```fstab
/dev/vg_nfs_share/lv_share /share xfs defaults,_netdev,nofail,x-systemd.requires=iscsi.service,x-systemd.after=iscsi.service 0 0
```

这里必须写入 `/etc/fstab`，否则服务器重启后 `/share` 不会自动挂载到 LVM 逻辑卷。

### 6. 配置 NFS Export

仓库中保存了当前样例：

```text
nfsserver/system-config/exports.example
```

示例内容：

```exports
/share 172.23.18.20(rw,sync,root_squash,no_subtree_check)
```

生效：

```bash
exportfs -rav
systemctl restart nfs-server
```

### 7. 部署 storage 模块

复制仓库中的内容到 NFS Server：

```text
nfsserver/opt/nfs-monitor/ -> /opt/nfs-monitor/
```

生成正式配置：

```bash
cd /opt/nfs-monitor/config
cp storage.conf.example storage.conf
cp config.conf.example config.conf
```

`storage.conf` 管理 iSCSI、LVM、自动扩容等参数。

`config.conf` 在 NFS Server 上只保存报警相关参数。

### 8. 配置 NFS Server Cron

参考文件：

```text
nfsserver/system-config/root-crontab.example
nfsserver/opt/nfs-monitor/cron/storage-stage3.cron.example
```

当前定时任务：

```cron
* * * * * /opt/nfs-monitor/storage/check_storage_status.sh >> /opt/nfs-monitor/logs/storage-cron.log 2>&1
*/5 * * * * /opt/nfs-monitor/storage/auto_extend_share_lvm.sh >> /opt/nfs-monitor/logs/storage-cron.log 2>&1
```

### 9. 验证

```bash
findmnt --mountpoint /share
df -hT /share
iscsiadm -m session
pvs
vgs
lvs
exportfs -v
/opt/nfs-monitor/storage/check_storage_status.sh
/opt/nfs-monitor/storage/auto_extend_share_lvm.sh
```

参考文件：

```text
nfsserver/system-config/iscsi-lvm-verification.txt
```

## 三、File Server 部署

File Server 是员工入口，同时运行监控、报表、Dashboard 和报警。

### 1. 安装软件

```bash
dnf install -y nfs-utils httpd curl
systemctl enable --now httpd
```

### 2. 创建挂载点

```bash
mkdir -p /mnt/share
```

### 3. 配置 `/etc/fstab`

仓库中保存了当前样例：

```text
fileserver/system-config/fstab-nfs-client.example
```

示例内容：

```fstab
172.23.18.10:/share /mnt/share nfs vers=4.2,defaults,_netdev,nofail,x-systemd.automount 0 0
```

这个配置非常关键。它表示 File Server 重启后仍然会把 NFS Server 的 `/share` 挂载到本地 `/mnt/share`。

挂载并验证：

```bash
mount -a
findmnt --mountpoint /mnt/share
df -hT /mnt/share
```

### 4. 部署监控项目

复制仓库中的内容到 File Server：

```text
fileserver/opt/nfs-monitor/ -> /opt/nfs-monitor/
```

生成正式配置：

```bash
cd /opt/nfs-monitor/config
cp config.conf.example config.conf
```

修改 `config.conf` 中的 NFS 地址、挂载点、阈值、企业微信 webhook。

### 5. 配置 Apache 发布 Dashboard

仓库中保存了当前 Apache 配置样例：

```text
fileserver/system-config/httpd-nfs-monitor.conf.example
```

部署位置：

```text
/etc/httpd/conf.d/nfs-monitor.conf
```

重启 Apache：

```bash
systemctl restart httpd
```

访问：

```text
http://172.23.18.20:8080/
```

### 6. 配置 File Server Cron

参考文件：

```text
fileserver/system-config/root-crontab.example
fileserver/opt/nfs-monitor/cron/nfs-monitor.cron.example
```

当前定时任务包括：

```text
NFS 挂载检查
磁盘使用率检查
用户占用检查
Top10 报告生成
Dashboard 刷新
```

### 7. 验证

```bash
findmnt --mountpoint /mnt/share
df -hT /mnt/share
/opt/nfs-monitor/scripts/check_nfs_mount.sh
/opt/nfs-monitor/scripts/check_disk_usage.sh
/opt/nfs-monitor/scripts/check_user_usage.sh
/opt/nfs-monitor/scripts/generate_top10_report.sh
/opt/nfs-monitor/scripts/generate_dashboard.sh
```

参考文件：

```text
fileserver/system-config/mount-verification.txt
```

## 四、企业微信报警

配置文件中使用示例值：

```bash
WECHAT_ENABLED="true"
WECHAT_WEBHOOK_URL="https://qyapi.weixin.qq.com/cgi-bin/webhook/send?key=your-key-here"
```

注意：真实 webhook 不要提交到 GitHub。

## 五、最终验收清单

Storage Server：

```bash
targetcli ls
firewall-cmd --list-all
lsblk
```

NFS Server：

```bash
iscsiadm -m session
findmnt --mountpoint /share
df -hT /share
pvs
vgs
lvs
exportfs -v
```

File Server：

```bash
findmnt --mountpoint /mnt/share
df -hT /mnt/share
curl http://127.0.0.1:8080/
```

Dashboard：

```text
http://172.23.18.20:8080/
```

## 六、回滚思路

实验环境建议优先使用 VMware 快照恢复。

手工回滚思路：

- File Server：删除 Cron，卸载 `/mnt/share`，恢复 `/etc/fstab`，删除 `/opt/nfs-monitor`。
- NFS Server：删除 Cron，停止 NFS 服务，卸载 `/share`，恢复 `/etc/exports` 和 `/etc/fstab`。
- Storage Server：删除或恢复 iSCSI Target 配置。

生产环境中应先备份配置文件，再执行任何涉及 `/etc/fstab`、NFS、iSCSI、LVM 的修改。
