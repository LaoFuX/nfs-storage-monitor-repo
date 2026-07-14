# NFS Monitor

NFS Monitor is a modular Shell monitoring project for the File Server.
All scripts run on the File Server. The NFS Server does not run monitoring scripts.

## Layout

- `config/config.conf`: global configuration
- `lib/`: shared functions
- `scripts/`: executable monitoring tasks
- `logs/`: runtime logs
- `report/top10/`: generated Top10 reports
- `cron/nfs-monitor.cron.example`: recommended cron entries
- `storage/`: stage 3 storage management scripts
- `config/storage.conf`: stage 3 iSCSI and LVM configuration
- `docs/stage3-storage-upgrade.md`: stage 3 architecture and verification notes

## Manual Commands

```bash
/opt/nfs-monitor/scripts/check_nfs_mount.sh
/opt/nfs-monitor/scripts/check_disk_usage.sh
/opt/nfs-monitor/scripts/check_user_usage.sh
/opt/nfs-monitor/scripts/generate_top10_report.sh
```

## Logs

- `logs/monitor.log`: normal monitor logs
- `logs/alarm.log`: alarm logs
- `logs/top10.log`: appended Top10 reports
- `logs/cron.log`: recommended cron stdout/stderr target
- `logs/storage.log`: stage 3 storage operation logs
- `logs/storage-cron.log`: stage 3 storage cron output

## Stage 3 Storage Backend

The business interface stays unchanged:

```text
Storage Server -> iSCSI Target -> NFS Server -> LVM -> /share -> NFS -> File Server /mnt/share
```

Current storage scripts support two-level online expansion:

- Level 1: extend `lv_share` directly when `vg_nfs_share` has enough free space.
- Level 2: when VG free space is insufficient, rescan configured expansion LUNs, add one safe LUN to `vg_nfs_share`, then extend `lv_share`.

Expansion LUNs are controlled by `config/storage.conf` and restricted to the configured iSCSI Target and LUN IDs.

## Mail

Mail sending is prepared but disabled in this phase.
Change only `lib/alarm.sh` and `config/config.conf` when real mail or webhook delivery is required.

## Test Data Plan

The current disk should not be filled completely. Recommended scaled plan:

```text
user1    100M
user2    150M
user3    200M
user4    300M
user5    400M
user6    500M
user7    600M
user8    700M
user9    800M
user10   900M
```

Generate data later from the File Server as each user. Do not use sparse files for real usage tests.
