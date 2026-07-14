# 企业级 NFS 共享存储监控与自动扩容项目

这是一个基于 Rocky Linux 9 的共享存储运维项目。项目将 NFS、iSCSI、LVM、Shell 监控、企业微信报警、Cron 定时任务和 Apache Dashboard 组合在一起，用来模拟企业内部文件共享平台。

项目的核心思想是：

- 员工只登录 File Server，不直接登录 NFS Server 或 Storage Server。
- File Server 通过 NFS 使用共享目录 `/mnt/share`。
- NFS Server 对外固定导出 `/share`，对内通过 iSCSI + LVM 管理底层存储。
- Storage Server 只提供 iSCSI LUN，不承载业务脚本。
- 监控、报表、报警、Dashboard 均工程化拆分，不写成单个大脚本。

## 架构总览

```text
员工用户 user1 ~ user10
        |
        | SSH 登录
        v
File Server：318file-server / 172.23.18.20
        |
        | NFS 挂载：172.23.18.10:/share -> /mnt/share
        v
NFS Server：318nfs-server / 172.23.18.10
        |
        | iSCSI Initiator + LVM
        v
Storage Server：318storage-server / 172.23.18.30
```

底层数据链路：

```text
/mnt/share
 -> 172.23.18.10:/share
 -> XFS
 -> LV lv_share
 -> VG vg_nfs_share
 -> PV
 -> iSCSI LUN
 -> Storage Server 数据盘
```

## 服务器职责

| 角色 | 主机名 | IP | 职责 |
|---|---|---|---|
| Storage Server | `318storage-server` | `172.23.18.30` | 提供 iSCSI Target 和 LUN |
| NFS Server | `318nfs-server` | `172.23.18.10` | 接入 iSCSI，管理 LVM，导出 `/share` |
| File Server | `318file-server` | `172.23.18.20` | 员工入口，挂载 NFS，运行监控、Dashboard、报警 |

## 功能列表

- NFS 挂载状态检查
- 共享磁盘使用率检查
- 用户目录实际占用统计
- Top10 用户占用报告
- 用户超限报警
- 企业微信机器人报警
- Apache Dashboard 展示
- iSCSI + LVM 底层状态采集
- `/share` 在线自动扩容

## 仓库结构

```text
.
├── fileserver/
│   ├── opt/nfs-monitor/       # File Server 上运行的监控项目
│   └── system-config/         # File Server 的 fstab、Apache、Cron 等样例
├── nfsserver/
│   ├── opt/nfs-monitor/       # NFS Server 上运行的 storage 模块
│   └── system-config/         # NFS Server 的 exports、fstab、iSCSI 等样例
├── storage-server/
│   └── system-config/         # Storage Server 的 targetcli、磁盘和防火墙状态
├── docs/
│   ├── deployment.md          # 完整部署说明
│   ├── configuration.md       # 配置文件说明
│   ├── demo-guide.md          # 课堂演示指南
│   └── security-and-git.md    # GitHub 脱敏说明
└── README.md
```

## 重要说明

仓库保存的是“可复现的项目代码和部署资料”，不是服务器运行现场。

不会提交：

- 真实 root 密码
- 真实企业微信 webhook
- 真实日志
- 用户数据
- 测试大文件
- 运行时生成的 Dashboard 页面

配置文件均以 `.example` 形式保存。部署时需要复制为正式配置文件再修改：

```bash
cp config.conf.example config.conf
cp storage.conf.example storage.conf
```

## 快速阅读顺序

1. 先读本文档，理解整体架构。
2. 再读 [docs/deployment.md](docs/deployment.md)，了解三台服务器如何部署。
3. 再读 [docs/configuration.md](docs/configuration.md)，理解配置文件和系统配置。
4. 演示前读 [docs/demo-guide.md](docs/demo-guide.md)。
5. 上传 GitHub 前读 [docs/security-and-git.md](docs/security-and-git.md)。

## 常用验证命令

File Server：

```bash
findmnt --mountpoint /mnt/share
df -hT /mnt/share
/opt/nfs-monitor/scripts/check_nfs_mount.sh
/opt/nfs-monitor/scripts/check_disk_usage.sh
/opt/nfs-monitor/scripts/generate_dashboard.sh
```

NFS Server：

```bash
findmnt --mountpoint /share
df -hT /share
iscsiadm -m session
pvs
vgs
lvs
/opt/nfs-monitor/storage/check_storage_status.sh
/opt/nfs-monitor/storage/auto_extend_share_lvm.sh
```

Storage Server：

```bash
targetcli ls
lsblk
firewall-cmd --list-all
```

Dashboard：

```text
http://172.23.18.20:8080/
```

## 项目总结

本项目模拟了一套完整的企业共享存储平台：底层由 Storage Server 提供 iSCSI 块存储，中间由 NFS Server 统一管理 `/share` 并对外导出，上层由 File Server 提供员工访问入口、监控平台、Dashboard 和报警能力。当共享目录使用率达到阈值后，NFS Server 可以通过 LVM 对 `/share` 进行在线扩容，File Server 和员工无需重新挂载。
