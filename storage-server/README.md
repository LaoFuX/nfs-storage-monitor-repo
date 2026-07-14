# Storage Server 目录说明

Storage Server 只负责提供 iSCSI 块存储，不运行 NFS、Dashboard 或监控脚本。

主要内容：

```text
system-config/targetcli-ls.txt
system-config/target-saveconfig.json.example
system-config/firewalld-list-all.txt
system-config/disk-layout.txt
```

Storage Server 负责：

- 提供 iSCSI Target。
- 管理 Backstore。
- 管理 LUN1、LUN2、LUN3。
- 通过 ACL 允许 NFS Server 的 Initiator 登录。
- 开放 TCP 3260。

磁盘规划：

```text
/dev/sdb -> LUN1 初始数据卷
/dev/sdc -> LUN2 扩容预留
/dev/sdd -> LUN3 扩容预留
```

注意：

```text
Storage Server 不保存业务逻辑，不提供 Web 页面，不允许员工访问。
```
