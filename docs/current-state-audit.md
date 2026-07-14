# 当前状态审计

本文件记录仓库提取时三台服务器的关键状态。它不是部署脚本，而是用于说明项目最终运行结果。

## File Server

主机：

```text
318file-server / 172.23.18.20
```

关键状态文件：

```text
fileserver/system-config/mount-verification.txt
fileserver/system-config/fstab-nfs-client.example
fileserver/system-config/httpd-nfs-monitor.conf.example
fileserver/system-config/root-crontab.example
fileserver/system-config/firewalld-list-all.txt
```

应重点关注：

- `/mnt/share` 是否来自 `172.23.18.10:/share`。
- `/etc/fstab` 是否配置了 NFS 永久挂载。
- Apache 是否发布 `/opt/nfs-monitor/web`。
- Cron 是否周期性执行监控脚本。

## NFS Server

主机：

```text
318nfs-server / 172.23.18.10
```

关键状态文件：

```text
nfsserver/system-config/iscsi-lvm-verification.txt
nfsserver/system-config/fstab-share-lvm.example
nfsserver/system-config/exports.example
nfsserver/system-config/initiatorname.iscsi.example
nfsserver/system-config/root-crontab.example
```

应重点关注：

- `/share` 是否挂载自 `/dev/vg_nfs_share/lv_share`。
- 文件系统是否为 XFS。
- `iscsiadm -m session` 是否存在 Storage Server 会话。
- `pvs`、`vgs`、`lvs` 是否显示 `vg_nfs_share` 和 `lv_share`。
- `/etc/exports` 是否导出 `/share` 给 File Server。

## Storage Server

主机：

```text
318storage-server / 172.23.18.30
```

关键状态文件：

```text
storage-server/system-config/targetcli-ls.txt
storage-server/system-config/target-saveconfig.json.example
storage-server/system-config/disk-layout.txt
storage-server/system-config/firewalld-list-all.txt
```

应重点关注：

- iSCSI Target 是否为 `iqn.2026-07.local.nfs-monitor:share`。
- 是否存在 LUN1、LUN2、LUN3。
- LUN 是否分别绑定 `/dev/sdb`、`/dev/sdc`、`/dev/sdd`。
- ACL 是否允许 NFS Server 的 Initiator IQN。
- 防火墙是否开放 `3260/tcp`。

## 为什么这些审计文件有价值

这个项目跨越三台服务器，不能只看 Shell 脚本是否存在。真正可运行还依赖：

- NFS 挂载关系。
- iSCSI Target 和 Initiator 关系。
- LVM 卷组和逻辑卷状态。
- `/etc/fstab` 的持久化挂载。
- `/etc/exports` 的 NFS 导出。
- Apache 的 Dashboard 发布配置。
- Cron 的周期性任务。

所以仓库中保留这些审计结果，可以帮助读者理解项目最终状态，也方便以后重建环境。
