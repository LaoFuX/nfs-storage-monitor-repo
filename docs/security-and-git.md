# GitHub 脱敏说明

本仓库适合上传到 GitHub、GitLab 或 Gitea，但上传前必须确保只包含“可复现的项目代码和文档”，不要包含真实运行现场的敏感信息。

## 可以上传

- Shell 脚本
- 公共函数库
- 配置模板 `.example`
- Apache 配置样例
- fstab 配置样例
- exports 配置样例
- Cron 样例
- iSCSI Target 配置参考
- 部署文档
- 演示文档
- 架构图
- Dashboard 截图

## 不要上传

- root 密码
- SSH 私钥
- 企业微信真实 webhook
- 真实日志
- 用户真实数据
- 测试大文件
- 服务器快照
- `/share/home/user*` 下的数据
- `/opt/nfs-monitor/logs/`
- `/opt/nfs-monitor/report/`
- 运行时生成的 `/opt/nfs-monitor/web/index.html`

## 配置文件处理方式

真实配置文件不要提交：

```text
config.conf
storage.conf
```

只提交示例文件：

```text
config.conf.example
storage.conf.example
```

真实企业微信 webhook 应写成：

```bash
WECHAT_WEBHOOK_URL="https://qyapi.weixin.qq.com/cgi-bin/webhook/send?key=your-key-here"
```

## 提交前检查

在仓库目录执行：

```bash
grep -R "<old-password-or-test-password>" .
grep -R "webhook/send?key=" .
grep -R "<old-webhook-key-fragment>" .
```

如果有真实密码或真实 webhook，必须删除或替换后再提交。

## 推荐 `.gitignore`

仓库根目录已经包含 `.gitignore`，用于排除日志、报告、真实配置和测试大文件。

重点规则：

```gitignore
logs/
report/
*.log
*.bin
config.conf
storage.conf
storage-status.env
web/index.html
```

## 现实中的做法

企业中这类项目通常会放到：

- GitLab 私有仓库
- GitHub Private Repository
- Gitea
- 公司内部代码平台

仓库中保存的是代码、配置模板、部署文档和运维手册。

真实密码、真实 webhook、真实业务数据不会进入仓库。
