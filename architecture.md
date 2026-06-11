# Architecture

## System Overview

The `linux-monitoring-ir-lab` deploys a Prometheus-based monitoring
stack on `servera` (acting as `monitor01`) and installs
`node_exporter` on all four hosts. Containers run as systemd
services via Podman Quadlet, which is the recommended RHEL approach
for production-grade container lifecycle management.

```
+------------------------------------------+
| servera (monitor01)                       |
|                                           |
|  prometheus.service (Quadlet container)   |
|  - listens on :9090                       |
|  - scrapes :9100 on all hosts every 15s  |
|  - data stored in /var/lib/prometheus     |
|                                           |
|  grafana.service (Quadlet container)      |
|  - listens on :3000                       |
|  - auto-provisioned datasource + dashboard|
|                                           |
|  node-exporter.service (Quadlet)          |
|  - exposes host metrics on :9100          |
+-----+----+----+---+----------------------+
      |    |    |   |
      |    |    |   | HTTP :9100 (metrics scrape)
      |    |    |   |
+-----+  +-+--+  +-+--+
|server|  |serv|  |serv|
|  b   |  | c  |  | d  |
| :9100|  |:910|  |:910|
+------+  +----+  +----+
```

---

## Components

| Component | Host | Port | Purpose |
|-----------|------|------|---------|
| Prometheus | servera | 9090 | Metrics collection and TSDB |
| Grafana | servera | 3000 | Dashboards and visualization |
| node_exporter | all hosts | 9100 | Linux host metrics |

---

## Container Runtime

All containers use **Podman Quadlet** — systemd-native container
management introduced in Podman 4.4. Quadlet files live at
`/etc/containers/systemd/*.container` and are converted to
systemd service units by a generator at boot time.

Benefits of Quadlet over `podman generate systemd` or cron:
- Containers start in the correct systemd dependency order
- Restart policy and watchdog are managed by systemd
- Containers appear as first-class systemd services
- No cron or wrapper scripts required

---

## Metrics Flow

```
node_exporter (host)
  → exposes /metrics on :9100
  → Prometheus scrapes every 15s
  → stores in TSDB (/var/lib/prometheus)
  → Grafana queries via HTTP API
  → dashboards display to user
```

---

## Firewall Rules Added

| Host | Port | Reason |
|------|------|--------|
| all hosts | 9100/tcp | node_exporter metrics endpoint |
| servera | 9090/tcp | Prometheus web UI and API |
| servera | 3000/tcp | Grafana web UI |

---

## Port Conflict: Cockpit on 9090

RHEL ships with `cockpit.socket` active by default, which
pre-binds port 9090. On the monitor host, the deployment playbook
stops and masks `cockpit.socket`. See the Known Issues section of
[README.md](README.md).

---

## Security Posture

| Control | State |
|---------|-------|
| SELinux | Enforcing (unchanged) |
| firewalld | Enabled; only monitoring ports added |
| node_exporter | No auth (lab); add TLS + basic auth for production |
| Grafana | Password auth; anonymous access disabled |
| Prometheus | No auth (lab); restrict access via firewall zone |
| Container runtime | Podman (rootful, system scope) |

---

## What Is Not Covered (Intentionally)

- **TLS on metrics endpoints**: node_exporter supports TLS; not
  configured here because the lab runs on a trusted private
  network. In production, add a TLS cert and configure
  `scrape_configs` with `scheme: https` and `tls_config`.
- **Alertmanager**: alerts fire from Prometheus but are not
  routed anywhere. Wiring Alertmanager to email/PagerDuty is a
  natural next step.
- **Long-term storage**: Prometheus default retention is 15 days.
  For longer history, add a remote write target (Thanos, Cortex,
  Mimir).
