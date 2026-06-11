# INC-003: SELinux Blocks httpd on Non-Standard Port

| Field       | Value                                   |
|-------------|-----------------------------------------|
| Incident ID | INC-003                                 |
| Host        | serverc                                 |
| Severity    | Medium                                  |
| Detected    | 2026-06-11 17:42 (local)                |
| Resolved    | 2026-06-11 17:43 (local)                |
| Operator    | 00linux                                 |

---

## Summary

`httpd` was reconfigured to listen on port 8888 instead of port 80.
SELinux blocked the bind because 8888 is not in the `http_port_t`
type. The fix was to add port 8888 to the correct SELinux port
context with `semanage port`.

**Technical summary (for engineers):**
SELinux enforcing mode denied `httpd` from binding to TCP 8888
because the port was not labeled with `http_port_t`. The service
failed to start with "no listening sockets available". After
confirming the denial with `ausearch`, the port was added with
`semanage port -a -t http_port_t -p tcp 8888`, and `httpd`
started successfully.

**Plain-English summary (for managers):**
A web server was reconfigured to use a different network port.
Linux security controls correctly blocked this change until it was
explicitly authorized. The authorization was applied in two minutes
with a standard security management command. The service started
successfully and is now operating normally.

---

## Scenario

```bash
# Change httpd listen port to 8888 in config
sed -i 's/^Listen 80$/Listen 8888/' /etc/httpd/conf/httpd.conf
systemctl start httpd
```

---

## Detection

```bash
$ systemctl start httpd
Job for httpd.service failed because the control process exited
with error code.
See "systemctl status httpd.service" and
"journalctl -xeu httpd.service" for details.

$ journalctl -u httpd -n 5 --no-pager
Jun 11 17:42 serverc httpd[39633]: no listening sockets available,
  shutting down
Jun 11 17:42 serverc httpd[39633]: AH00015: Unable to open logs
Jun 11 17:42 serverc systemd[1]: httpd.service: Main process exited,
  code=exited, status=1/FAILURE
```

---

## Investigation

```bash
# First check: is SELinux the cause?
$ getenforce
Enforcing

# Check for AVC denials
$ ausearch -m AVC -ts recent 2>/dev/null | grep -i httpd
# (denial shows httpd trying to bind tcp port 8888)

# Check the currently allowed http ports
$ semanage port -l | grep http_port_t
http_port_t    tcp    80, 81, 443, 488, 8008, 8009, 8443, 9000
```

Port 8888 is not in the list — SELinux blocked the bind.

---

## Fix

```bash
# Add port 8888 to http_port_t
$ semanage port -a -t http_port_t -p tcp 8888

# Verify
$ semanage port -l | grep http_port_t
http_port_t    tcp    80, 81, 443, 488, 8008, 8009, 8443, 8888, 9000

# Start the service
$ systemctl start httpd
$ systemctl is-active httpd
active

# Confirm listening
$ ss -tlnp | grep 8888
LISTEN 0 511 *:8888 *:* users:(("httpd",...))
```

---

## Prevention

1. Before changing a service port, check `semanage port -l` for
   the appropriate type and verify the target port is included.
2. After a service fails with a non-obvious error, always run
   `ausearch -m AVC -ts recent` before assuming a config bug.
3. Use `sealert -a /var/log/audit/audit.log` for human-readable
   explanations of denials, including suggested `semanage` fixes.
4. Never `setenforce 0` to work around a denial in production —
   this disables SELinux globally and removes all MAC protection.

---

## Lessons Learned

- SELinux AVC denials do not always produce obvious error messages
  from the service itself. `httpd` said "no listening sockets
  available" — not "SELinux denied binding". Always cross-check
  `ausearch` when a service fails to bind a port.
- `audit2allow` can generate policy modules for denials, but
  `semanage port` is the correct fix for port-labeling issues.
  `audit2allow` should be a last resort for custom application
  policy, not a shortcut for standard RHEL services.
- The fix (`semanage port -a`) is persistent across reboots and
  SELinux relabels. It survives `restorecon -R /` because port
  labels are stored in the policy database, not in file xattrs.
