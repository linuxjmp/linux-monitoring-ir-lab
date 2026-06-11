# Lessons Learned

Accumulated findings from building and operating the
`linux-monitoring-ir-lab`. Each entry: what happened, why it
matters, and what changed as a result.

---

## Deployment

### Cockpit pre-binds port 9090 on RHEL

**What happened:** Prometheus repeatedly failed to start with
`bind: address already in use` on port 9090. The culprit was
`cockpit.socket` — a systemd socket unit that RHEL installs and
activates by default to provide the Cockpit web-based management
UI. The socket is activated at boot and pre-binds port 9090 even
when Cockpit itself is not running.

**Why it matters:** This is an invisible conflict. `systemctl
is-active cockpit` may return `inactive` even while the socket
holds the port. The only reliable check is `ss -tlnp | grep 9090`.

**Fix applied:** The deployment playbook (`02-deploy-monitoring-
stack.yml`) now stops and masks `cockpit.socket` on the monitor
host before starting Prometheus.

**Broader lesson:** Before deploying any service on a new RHEL
host, scan for pre-bound sockets with `ss -tlnp`. Common RHEL
socket units that surprise people: `cockpit.socket` (9090),
`rpcbind.socket` (111), `cups.socket` (631).

---

### Quadlet Exec= must be a single line

**What happened:** The initial Prometheus Quadlet file used a
multi-line `Exec=` directive (with continuation indentation):

```ini
Exec=--config.file=/etc/prometheus/prometheus.yml
      --storage.tsdb.path=/prometheus
```

Quadlet's systemd unit generator silently ignored the continuation
lines, treating the first `Exec=` value as the complete command.
This produced a broken unit that never appeared in `systemctl
list-unit-files`.

**Why it matters:** The unit silently failed to generate — no
error, no service, no log entry. Debugging required running
`systemctl daemon-reload` manually and checking `systemctl
list-unit-files | grep prometheus`.

**Fix applied:** All `Exec=` lines in Quadlet files are now
single-line regardless of argument count.

**Lesson:** Quadlet does not support multi-line directives the
way shell or YAML do. Write each container Quadlet directive on
one line. If the command is long, use a shell wrapper script.

---

### daemon_reload must run before systemctl enable/start

**What happened:** The Ansible playbook wrote a Quadlet `.container`
file and then immediately ran `systemctl enable node-exporter` with
`daemon_reload: true` in the same task. Ansible reported "Could not
find the requested service node-exporter". The service didn't exist
yet because `daemon_reload` and the service lookup happened in the
same `systemd` task call — systemd had not finished generating the
service before the lookup ran.

**Fix applied:** Split into three sequential tasks:
1. Write the Quadlet file
2. `systemd: daemon_reload: true` (explicit, no service name)
3. `systemd: name=node-exporter state=started`

**Lesson:** In Ansible, always separate `daemon_reload` from
`state: started/enabled` when enabling a service that did not
exist before the play ran. The generator must complete before
the service name becomes resolvable.

---

## Incident Work

### Inode exhaustion looks identical to disk-full from a distance

**What happened:** Preparing INC-004 revealed that a service
failing to open log files presents the same symptom whether disk
bytes or inodes are exhausted. `df -h` showing available space
does not rule out a full filesystem.

**Lesson:** Always check both `df -h` (bytes) and `df -i` (inodes).
Add an inode check to any disk monitoring script or Prometheus
alert rule.

### Multi-host simultaneous failures point to shared infrastructure

**What happened:** In INC-005 (DNS outage), all three managed
nodes (serverb, serverc, serverd) showed the same symptom at the
same time. Rather than investigating each host individually,
recognizing the simultaneous pattern narrowed the search
immediately to a shared resource: the nameserver address or the
DHCP scope.

**Lesson:** When multiple hosts fail in the same way at the same
time, suspect shared infrastructure before host-specific
configuration. The investigation order is: shared → local, not
local → shared.

### SELinux diagnostics belong in every runbook

**What happened:** In INC-003, the error from `httpd` was "no
listening sockets available" — not "SELinux denied bind to port
8888". Without checking `ausearch`, the diagnosis might have been
a firewall rule or a config error.

**Lesson:** On RHEL with SELinux enforcing, `ausearch -m AVC -ts
recent` should be in the first 60 seconds of any service-failure
investigation, not as a last resort. The cost of one extra command
is negligible; missing an AVC denial wastes arbitrarily long.
