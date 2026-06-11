# INC-001: Disk Pressure Above Threshold on serverb

| Field       | Value                                   |
|-------------|-----------------------------------------|
| Incident ID | INC-001                                 |
| Host        | serverb                                 |
| Severity    | Medium                                  |
| Detected    | 2026-06-11 17:42 (local)                |
| Resolved    | 2026-06-11 17:43 (local)                |
| Operator    | 00linux                                 |

---

## Summary

A 2 GB file was created in `/var/tmp` that pushed disk utilization
toward the alert threshold. `scripts/disk-health.sh` flagged the
filesystem; investigation identified the file and removed it.

**Technical summary (for engineers):**
A large file at `/var/tmp/inc001-testfile` consumed 2 GB of the
28 GB root filesystem, raising usage from 9% to 16%. The
`disk-health.sh` script detected the rise; `du -sh /var/tmp/*`
located the file in under two minutes.

**Plain-English summary (for managers):**
One of our Linux servers showed elevated storage usage during a
health check. The cause was a single large temporary file left
by a test. Removing the file immediately restored normal disk
levels. No data loss occurred and no services were affected.

---

## Detection

```bash
$ bash scripts/disk-health.sh
WARNING: / on /dev/mapper/rhel-root is 16% used (threshold 80%)
```

*(In a real production scenario, this would fire via a Prometheus
alert when the threshold is exceeded.)*

---

## Investigation

```bash
# Check overall disk state
$ df -h -x tmpfs -x devtmpfs -x iso9660 -x squashfs
Filesystem             Size  Used Avail Use% Mounted on
/dev/mapper/rhel-root   28G  4.4G   24G  16% /
/dev/sda2              960M  349M  612M  37% /boot

# Find the largest directories
$ du -sh /var/tmp/* 2>/dev/null | sort -rh | head -5
2.0G    /var/tmp/inc001-testfile

# Confirm the file
$ ls -lh /var/tmp/inc001-testfile
-rw-r--r--. 1 root root 2.0G Jun 11 17:42 /var/tmp/inc001-testfile
```

---

## Root Cause

A temporary test file created by a previous operation was not
cleaned up. The file was unrelated to any running service.

---

## Fix

```bash
$ rm -f /var/tmp/inc001-testfile
$ df -h / | tail -1
/dev/mapper/rhel-root   28G  2.4G   26G   9% /
```

---

## Prevention

1. Run `scripts/disk-health.sh` as a cron job (or systemd timer)
   on every managed host to catch growth before it hits a service-
   impacting threshold.
2. Configure a Prometheus alert on
   `100 - node_filesystem_avail_bytes / node_filesystem_size_bytes * 100 > 80`
   for early warning.
3. Add `/tmp` and `/var/tmp` cleanup to the quarterly update
   playbook pre-checks.

---

## Lessons Learned

- The `du -sh` approach is fast but does not reveal deleted-but-
  open files (files held open by a process retain disk space even
  after `rm`). For those, use `lsof | grep deleted | awk '{print $7}'`
  to find the holding process.
- Sparse files created by `fallocate` occupy disk space immediately
  but may not show up in backup tools that check only logical file
  size. Always check actual disk usage with `df`, not just `du`.
