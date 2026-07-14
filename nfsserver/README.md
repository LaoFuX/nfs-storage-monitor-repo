# NFS Server 目录说明

NFS Server 负责接入 Storage Server 的 iSCSI LUN，并把最终共享目录 `/share` 通过 NFS 导出给 File Server。

部署目标路径：

```text
/opt/nfs-monitor/
```

主要内容：

```text
opt/nfs-monitor/config/   storage.conf 和报警配置模板
opt/nfs-monitor/lib/      storage 公共函数库和报警接口
opt/nfs-monitor/storage/  底层存储状态检查与自动扩容脚本
opt/nfs-monitor/cron/     Cron 示例
system-config/            fstab、exports、iSCSI、LVM 验证结果
```

NFS Server 负责：

- 作为 iSCSI Initiator 连接 Storage Server。
- 使用 LVM 管理 `vg_nfs_share` 和 `lv_share`。
- 将 XFS 文件系统挂载到 `/share`。
- 通过 NFS 导出 `/share`。
- 采集底层存储状态。
- 在 `/share` 达到阈值时自动扩容。

注意：

```text
普通员工不登录 NFS Server。
NFS Server 不运行 File Server 的用户统计脚本和 Dashboard 服务。
```
