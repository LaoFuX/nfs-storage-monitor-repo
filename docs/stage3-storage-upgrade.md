# Stage 3 Storage Upgrade

Goal:

- Keep the business interface stable: `/share`.
- Move `/share` from the NFS Server system disk to an iSCSI-backed LVM volume.
- Keep File Server access unchanged: `172.23.18.10:/share` mounted on `/mnt/share`.

Final path:

```text
Storage Server /dev/sdb
  -> iSCSI Target
  -> NFS Server iSCSI Initiator
  -> LVM vg_nfs_share/lv_share
  -> /share
  -> NFS export
  -> File Server /mnt/share
```

Scripts:

- `storage/setup_iscsi_target.sh`: run on Storage Server.
- `storage/setup_iscsi_initiator.sh`: run on NFS Server.
- `storage/prepare_share_lvm.sh`: run on NFS Server.
- `storage/migrate_share_to_lvm.sh`: run on NFS Server during a short maintenance window.
- `storage/auto_extend_share_lvm.sh`: run on NFS Server to extend the LV when threshold is reached.
- `storage/check_storage_status.sh`: run on NFS Server for status inspection.
- `storage/install_storage_cron.sh`: run on NFS Server to install managed storage cron jobs.

Cron:

- `check_storage_status.sh`: every 1 minute, exports `/share/.nfs-monitor/storage-status.env` for Dashboard.
- `auto_extend_share_lvm.sh`: every 5 minutes, extends `/share` by `LVM_EXTEND_SIZE` when usage reaches `LVM_AUTOEXTEND_THRESHOLD_PERCENT`.

Automatic expansion:

- Level 1: if `vg_nfs_share` still has enough free extents, `auto_extend_share_lvm.sh` runs `lvextend -r` directly.
- Level 2: if `vg_nfs_share` does not have enough free space, the script rescans the existing iSCSI session, looks only for configured expansion LUNs, runs `pvcreate`, `vgextend`, and then `lvextend -r`.
- Expansion LUNs are restricted by `ISCSI_EXPAND_LUN_IDS`, `ISCSI_EXPAND_BACKSTORE_DEVICES`, and `ISCSI_EXPAND_BACKSTORE_NAMES` in `config/storage.conf`.
- The NFS export path remains `/share`; File Server keeps mounting `172.23.18.10:/share`.

Verification:

- `iscsiadm -m session`
- `lsblk -o NAME,SIZE,TYPE,FSTYPE,MOUNTPOINTS`
- `pvs; vgs; lvs`
- `df -hT /share`
- `tail -n 50 /opt/nfs-monitor/logs/storage.log`

Important:

- NFS clients keep using `/mnt/share`.
- NFS export remains `/share`.
- Old `/share` data is preserved under `/share.pre-lvm-<timestamp>` after migration.
