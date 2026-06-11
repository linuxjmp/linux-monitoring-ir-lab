# INC-005: DNS Resolution Failure — All Managed Hosts

| Field       | Value                                    |
|-------------|------------------------------------------|
| Incident ID | INC-005                                  |
| Hosts       | serverb, serverc, serverd                |
| Severity    | High                                     |
| Detected    | 2026-06-11 (simulated)                   |
| Resolved    | 2026-06-11 (simulated)                   |
| Operator    | 00linux                                  |

---

## Summary

A misconfigured `/etc/resolv.conf` (nameserver line pointing to a
non-existent address) caused DNS resolution to fail on three hosts.
Ansible connectivity was maintained because SSH uses IP addresses
in inventory. Detection was via `scripts/network-check.sh`.
Resolution was restoring the correct nameserver entry.

**Technical summary (for engineers):**
The nameserver address in `/etc/resolv.conf` was changed from
the working upstream resolver to `192.168.99.99`, which does not
exist. All hostname lookups timed out with `SERVFAIL`. Package
manager operations that resolve hostnames (e.g. `dnf update`
against a named repo URL) would fail. The fix was restoring the
correct nameserver via `nmcli` to ensure the change survives
NetworkManager restarts.

**Plain-English summary (for managers):**
Three of our managed servers temporarily lost the ability to look
up hostnames. This would have prevented software updates and any
service that depends on resolving hostnames by name. The root
cause was an incorrect network configuration setting. It was
identified in under two minutes by our health check script and
corrected immediately. No services experienced downtime during
the brief detection and remediation window.

---

## Scenario

```bash
# Simulate: replace the nameserver with a non-existent address
# (on serverb, serverc, serverd)
echo "nameserver 192.168.99.99" > /etc/resolv.conf

# Trigger detection
bash scripts/network-check.sh
```

---

## Detection

```bash
$ bash scripts/network-check.sh
WARNING: DNS resolution failed
OK: default gateway 192.168.122.1 is reachable
OK: port 22 is listening
OK: port 9100 is listening

# Also visible in Prometheus: scrape targets for serverb/c/d would
# show errors if Prometheus were resolving them by hostname.

# Manual test
$ host -W 2 google.com
;; connection timed out; no servers could be reached
```

---

## Investigation

```bash
# Check current nameserver configuration
$ cat /etc/resolv.conf
nameserver 192.168.99.99

# Try each nameserver manually
$ dig @192.168.99.99 google.com +time=2
;; connection timed out; no servers could be reached

# Check what NetworkManager thinks the DNS should be
$ nmcli device show | grep DNS
IP4.DNS[1]:  192.168.122.1   # correct address

# Check if resolv.conf was overwritten manually (bypassing NM)
$ ls -la /etc/resolv.conf
-rw-r--r--. 1 root root 28 Jun 11 17:43 /etc/resolv.conf
# Note: resolv.conf is a plain file, not a symlink to NM-managed version
```

---

## Root Cause

`/etc/resolv.conf` was overwritten directly, bypassing
NetworkManager. The correct nameserver was available from
NetworkManager's configuration but was not reflected in the file.

---

## Fix

```bash
# Restore from NetworkManager's knowledge
$ nmcli general reload

# Or set it explicitly and let NM manage the file going forward
$ nmcli con mod "Wired connection 1" ipv4.dns "192.168.122.1"
$ nmcli con up "Wired connection 1"

# Verify resolution works
$ host -W 2 google.com
google.com has address 142.250.x.x

$ bash scripts/network-check.sh
OK: DNS resolution works (google.com)
OK: default gateway 192.168.122.1 is reachable
OK: port 22 is listening
OK: port 9100 is listening
```

---

## Prevention

1. Configure NetworkManager to manage `/etc/resolv.conf`:
   ensure `dns=default` in `/etc/NetworkManager/NetworkManager.conf`
   and that resolv.conf is a symlink to the NM-managed version or
   NM has `manage-dns=yes`.
2. Add a DNS resolution check to `scripts/network-check.sh` (it
   already exists in the lab version).
3. Include a DNS check in the post-change validation playbook for
   the quarterly update cycle.
4. Monitor with Prometheus: `probe_dns_lookup_time_seconds` from
   the `blackbox_exporter` can alert on slow or failing DNS
   resolution in real time.

---

## Lessons Learned

- Ansible connectivity (SSH by IP) can survive a DNS outage
  undetected at the control-node level — the hosts respond to
  Ansible but cannot resolve hostnames internally. This is why
  health checks run on the host itself, not just from the control
  node.
- `/etc/resolv.conf` is frequently managed by multiple actors:
  NetworkManager, systemd-resolved, DHCP, and manual writes.
  Check `systemctl is-active systemd-resolved` and `nmcli`
  before manually editing the file — one of them will overwrite
  your change.
- A three-host simultaneous DNS failure (vs. a single-host issue)
  strongly suggests a shared infrastructure change, not a
  per-host problem. Always check for common-cause failures
  (shared nameserver, same DHCP scope, same Ansible run) when
  multiple hosts show the same symptom at the same time.
