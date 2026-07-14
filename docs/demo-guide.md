# 演示指南

本文档用于课堂或答辩演示。建议按“先架构、再功能、最后自动扩容”的顺序讲。

## 一、先讲整体架构

可以这样讲：

```text
员工用户不直接访问 NFS Server，也不直接访问 Storage Server。
员工只 SSH 登录 File Server。
File Server 把 NFS Server 的 /share 挂载成本地 /mnt/share。
NFS Server 的 /share 底层不是系统盘，而是 iSCSI LUN 经过 LVM 和 XFS 后形成的共享目录。
Storage Server 只负责提供 iSCSI 块存储。
```

验证命令：

File Server：

```bash
findmnt --mountpoint /mnt/share
df -hT /mnt/share
```

NFS Server：

```bash
findmnt --mountpoint /share
df -hT /share
iscsiadm -m session
pvs
vgs
lvs
```

Storage Server：

```bash
targetcli ls
lsblk
```

## 二、演示 NFS 挂载状态检查

脚本位置：

```text
File Server：/opt/nfs-monitor/scripts/check_nfs_mount.sh
```

正常演示：

```bash
/opt/nfs-monitor/scripts/check_nfs_mount.sh
```

预期结果：

```text
NFS mount healthy
```

如果要演示故障报警，可以临时停止 NFS 服务或断开挂载，但这会影响环境。演示前建议先创建虚拟机快照。

## 三、演示磁盘使用率检查

脚本位置：

```text
File Server：/opt/nfs-monitor/scripts/check_disk_usage.sh
```

运行：

```bash
/opt/nfs-monitor/scripts/check_disk_usage.sh
```

正常结果：

```text
disk usage healthy
```

说明：

```text
File Server 负责发现 /mnt/share 使用率过高。
真正的 LVM 自动扩容由 NFS Server 上的 auto_extend_share_lvm.sh 执行。
```

## 四、演示用户超限报警

脚本位置：

```text
File Server：/opt/nfs-monitor/scripts/check_user_usage.sh
```

生成测试文件：

```bash
su - user10 -c 'dd if=/dev/zero of=~/demo_user_limit_1200M.bin bs=1M count=1200'
```

运行检查：

```bash
/opt/nfs-monitor/scripts/check_user_usage.sh
```

预期结果：

```text
user10 超过 USER_LIMIT_MB 阈值
写入日志
发送企业微信报警
```

清理：

```bash
su - user10 -c 'rm -f ~/demo_user_limit_1200M.bin'
```

## 五、演示 Top10 报告

脚本位置：

```text
File Server：/opt/nfs-monitor/scripts/generate_top10_report.sh
```

运行：

```bash
/opt/nfs-monitor/scripts/generate_top10_report.sh
ls -lh /opt/nfs-monitor/report/top10/
```

说明：

```text
脚本会统计 /mnt/share/home 下每个用户目录的实际占用，并按占用空间降序输出 Top10。
```

## 六、演示 Dashboard

脚本位置：

```text
File Server：/opt/nfs-monitor/scripts/generate_dashboard.sh
```

运行：

```bash
/opt/nfs-monitor/scripts/generate_dashboard.sh
```

浏览器访问：

```text
http://172.23.18.20:8080/
```

Dashboard 展示：

- NFS 挂载状态
- 磁盘使用率
- Top10 用户占用
- 用户超限状态
- 日志摘要
- 底层 iSCSI + LVM 存储状态

## 七、演示底层存储状态

脚本位置：

```text
NFS Server：/opt/nfs-monitor/storage/check_storage_status.sh
```

运行：

```bash
/opt/nfs-monitor/storage/check_storage_status.sh
cat /share/.nfs-monitor/storage-status.env
```

File Server 读取同一个状态文件：

```bash
cat /mnt/share/.nfs-monitor/storage-status.env
```

讲解重点：

```text
NFS Server 把底层存储状态写入 /share。
File Server 因为挂载了 /share，所以可以从 /mnt/share 读取同一份状态文件。
Dashboard 再把这些状态展示出来。
```

## 八、演示自动扩容逻辑

脚本位置：

```text
NFS Server：/opt/nfs-monitor/storage/auto_extend_share_lvm.sh
```

安全演示：

```bash
/opt/nfs-monitor/storage/auto_extend_share_lvm.sh
tail -n 50 /opt/nfs-monitor/logs/storage.log
```

如果当前使用率低于 80%，预期结果：

```text
usage below threshold; no extension needed
```

讲解自动扩容流程：

```text
1. 检查 /share 使用率。
2. 如果低于 80%，不扩容。
3. 如果达到 80%，先看 VG 是否还有空闲空间。
4. 如果 VG 有空闲空间，直接 lvextend 并在线扩展 XFS。
5. 如果 VG 空间不足，扫描新的 iSCSI LUN。
6. 找到未使用的 LUN 后，执行 pvcreate、vgextend、lvextend、xfs_growfs。
7. 扩容成功或失败都会写日志并发送企业微信报警。
```

注意：

```text
自动扩容会真实改变 LVM 容量。
XFS 可以在线扩容，但不能在线缩容。
课堂演示前建议创建虚拟机快照。
```

## 九、演示周期性任务

File Server：

```bash
crontab -l
```

NFS Server：

```bash
crontab -l
```

讲解：

```text
Cron 让脚本周期性执行。
所以监控不是手工跑一次，而是长期自动运行。
```

## 十、推荐讲解顺序

```text
1. 展示架构图。
2. 说明员工只登录 File Server。
3. 验证 File Server 的 /mnt/share。
4. 验证 NFS Server 的 /share。
5. 验证 iSCSI 和 LVM。
6. 演示 NFS 挂载检查。
7. 演示用户超限。
8. 演示 Top10。
9. 演示 Dashboard。
10. 讲解自动扩容逻辑和企业微信报警。
```
