# INC-002: SSH Connection Refused After sshd Config Change

| Field       | Value                                   |
|-------------|-----------------------------------------|
| Incident ID | INC-002                                 |
| Host        | serverb                                 |
| Severity    | High                                    |
| Detected    | 2026-06-11 (simulated)                  |
| Resolved    | 2026-06-11 (simulated)                  |
| Operator    | 00linux                                 |

---

## Summary

An incorrect edit to `/etc/ssh/sshd_config` caused `sshd` to fail
its configuration check and refuse to reload. The service appeared
active in systemd but the new setting was not applied.

**Technical summary (for engineers):**
A typo in the sshd drop-in config caused `sshd -t` (the config
test) to fail. Because the `ExecReload` in the sshd unit calls
`sshd -t` before reloading, the reload was rejected silently. The
old config remained active. Root cause was identified by running
`sshd -T` and `journalctl -u sshd` and corrected by fixing the
typo in the drop-in file.

**Plain-English summary (for managers):**
A configuration change to the remote-access service on one of our
servers contained a typo. The server correctly rejected the bad
config and kept using its previous (safe) settings, so access was
never lost. We identified the typo through log analysis and
corrected it. No downtime occurred.

---

## Scenario

```bash
# Introduce a bad drop-in (typo: "Porttt" instead of "Port")
echo 'Porttt 2222' >> /etc/ssh/sshd_config.d/99-test.conf
systemctl reload sshd
```

---

## Detection

```bash
# Ansible reports the host unreachable on a non-standard operation
TASK [sshd check] ****
fatal: [serverb]: FAILED! => {"msg": "SSH Error: ..."}

# Or: the health check script reports sshd not listening on expected port
$ bash scripts/network-check.sh
OK: port 22 is listening     # still up — old config active
```

---

## Investigation

```bash
# Test the current sshd config — always do this before reloading
$ sshd -t
/etc/ssh/sshd_config.d/99-test.conf line 1: Bad configuration option: porttt

# Check recent sshd journal entries
$ journalctl -u sshd -n 20 --no-pager
Jun 11 17:xx:xx serverb sshd[...]: error: /etc/ssh/sshd_config.d/99-test.conf
  line 1: Bad configuration option: porttt

# Confirm the effective config is still the old one
$ sshd -T | grep -E "^port|^passwordauthentication"
port 22
passwordauthentication no
```

---

## Root Cause

A typo (`Porttt` instead of `Port`) in a drop-in config file.
The sshd reload hook correctly rejected the bad config, so the
active configuration was never changed.

---

## Fix

```bash
# Fix the typo (or remove the bad drop-in)
$ rm /etc/ssh/sshd_config.d/99-test.conf

# Verify config passes
$ sshd -t && echo "config OK"
config OK

# Reload to apply any legitimate pending changes
$ systemctl reload sshd
```

---

## Prevention

1. Always run `sshd -t` before applying any sshd config change.
   The `baseline_hardening` role runs `sshd -T` as an Ansible
   task to verify the effective config post-change.
2. The `playbooks/01-baseline.yml --check` flag catches sshd
   config errors in dry-run mode before they reach production.
3. Maintain a second SSH session open during config changes as a
   recovery path if the primary session is lost.

---

## Lessons Learned

- `systemctl is-active sshd` returning `active` does NOT mean the
  config is correct — it means the process is running on the old
  config. The config test (`sshd -t`) and effective config dump
  (`sshd -T`) are separate checks.
- Drop-in files in `/etc/ssh/sshd_config.d/` are evaluated in
  alphabetical order and can override earlier settings. A 99-
  prefix file takes highest precedence and can silently break
  intended policy.
