# File Server 目录说明

File Server 是员工入口，也是监控平台和 Dashboard 所在服务器。

部署目标路径：

```text
/opt/nfs-monitor/
```

主要内容：

```text
opt/nfs-monitor/config/   配置模板
opt/nfs-monitor/lib/      公共函数库
opt/nfs-monitor/scripts/  监控、统计、Dashboard 生成脚本
opt/nfs-monitor/cron/     Cron 示例
system-config/            fstab、Apache、root crontab 等系统配置样例
```

File Server 负责：

- 接收员工 SSH 登录。
- 挂载 `172.23.18.10:/share` 到 `/mnt/share`。
- 检查 NFS 挂载状态。
- 检查共享磁盘使用率。
- 统计用户目录占用。
- 生成 Top10 报告。
- 生成 Dashboard 页面。
- 发送企业微信报警。

注意：

```text
真实日志、报告、运行时 Dashboard 页面不放入仓库。
```
