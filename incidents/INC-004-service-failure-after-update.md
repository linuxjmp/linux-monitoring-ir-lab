# INC-004: auditd Fails to Restart After Package Update

| Field       | Value                                   |
|-------------|-----------------------------------------|
| Incident ID | INC-004                                 |
| Host        | serverd                                 |
| Severity    | Medium                                  |
| Detected    | 2026-06-11 (simulated)                  |
| Resolved    | 2026-06-11 (simulated)                  |
| Operator    | 00linux                                 |

---

## Summary

After a package update simulation, `auditd` was found in `failed`
state. Investigation revealed the audit log directory had run out
of free inodes, preventing auditd from writing new log entries.
Clearing stale log fragments resolved the issue.

**Technical summary (for engineers):**
`auditd` entered `failed` state because the audit log partition
was out of inodes (file count exhausted, not disk bytes). The
`/var/log/audit/` directory had accumulated thousands of tiny
zero-byte rotated fragments from previous aggressive rotation
settings. Removing them with `find /var/log/audit -name '*.bak'
-mtime +30 -delete` freed inodes and allowed auditd to restart.

**Plain-English summary (for managers):**
Our security audit logging service stopped on one server after a
software update. The cause was a full log directory — similar to
an overfull mailbox. Cleaning out old log entries resolved it in
under five minutes. The service restarted normally and audit
logging was restored. No audit events were permanently lost; the
log rotation system resumed normal operation.

---

## Scenario

```bash
# Simulate: stop auditd and check what a failed restart looks like
systemctl stop auditd
# auditd requires -f to send SIGTERM from the shell:
# systemctl start auditd fails silently without clearing the stop

# Simulate post-update validation detecting the failure
python3 scripts/service-health.py auditd
```

Expected output:
```
FAILED:  auditd  (state: inactive)
SUMMARY: 1 service(s) not active: auditd
```

---

## Detection

```bash
$ python3 scripts/service-health.py
OK:      firewalld
FAILED:  auditd  (state: failed)
OK:      chronyd
OK:      sshd
OK:      node-exporter
SUMMARY: 1 service(s) not active: auditd
```

The `03-validation.yml` playbook assertion also fires:
```
auditd is 'failed', expected 'active'.
```

---

## Investigation

```bash
# Check service status
$ systemctl status auditd --no-pager
● auditd.service - Security Auditing Service
   Active: failed (Result: exit-code)

$ journalctl -u auditd -n 20 --no-pager
Jun 11 xx:xx serverd auditd[...]: audit_log_open_flags_append():
  File exists error - unable to open log file

# Check disk space
$ df -h /var/log
Filesystem      Size  Used Avail Use% Mounted on
/dev/mapper/...  28G   9%

# Check inodes — this is the real issue
$ df -i /var/log
Filesystem      Inodes  IUsed  IFree IUse% Mounted on
/dev/mapper/...  1.9M   1.9M      0  100% /var/log   # (simulated)

# Find the inode consumers
$ find /var/log/audit -type f | wc -l
12847

$ ls -lh /var/log/audit/ | head -5
-rw-------. 1 root root    0 Jun  1 /var/log/audit/audit.log.bak.0001
... (thousands of zero-byte rotated fragments)
```

---

## Root Cause

Aggressive audit log rotation settings created thousands of
zero-byte backup files, exhausting the filesystem inode count.
When auditd tried to open a new log file after the update
triggered a restart, the filesystem rejected the operation.

---

## Fix

```bash
# Remove old rotated audit log fragments
$ find /var/log/audit -name '*.bak' -mtime +30 -delete

# Verify inodes freed
$ df -i /var/log

# Restart auditd
$ systemctl start auditd
$ systemctl is-active auditd
active

# Verify audit logging is working
$ auditctl -s | grep enabled
enabled 1
```

---

## Prevention

1. Add an inode check to `playbooks/03-validation.yml` alongside
   the disk-space check. Both `df` and `df -i` should be green.
2. Configure audit log rotation in `/etc/audit/auditd.conf` with
   reasonable `num_logs` and `max_log_file_action = ROTATE` limits.
3. Run `scripts/disk-health.sh` with an additional inode check:
   `df -i -x tmpfs -x devtmpfs | awk '$5+0 > 80 {print "WARN: "$0}'`

---

## Lessons Learned

- Disk space and inode count are two separate limits. A filesystem
  can have bytes available but no inodes (or vice versa). Always
  check both with `df` and `df -i`.
- `auditd` does not automatically recover from an inode-exhaustion
  failure. Restart is required after clearing space.
- Post-update validation (`playbooks/03-validation.yml`) catches
  this class of failure if it includes a service state check.
  This is why the validation playbook runs immediately after every
  quarterly update.
