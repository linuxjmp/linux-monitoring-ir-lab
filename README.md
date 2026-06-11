# linux-monitoring-ir-lab

**Linux Operating Environment Monitoring and Incident Response Lab**

A portfolio home lab that deploys Prometheus, Grafana, and
node_exporter across a four-host Linux fleet using Ansible and
Podman Quadlet, then simulates and documents five real production
incidents to demonstrate monitoring, troubleshooting, and
communication skills.

---

## Purpose

Demonstrate operational readiness for a Linux infrastructure role:

- Monitoring stack deployment and configuration
- Health check scripting (Bash, Python)
- Incident detection, investigation, and resolution
- Technical and non-technical incident communication
- SELinux, systemd, and log analysis in live conditions

---

## Architecture

```
+--------------------+
| servera (monitor)  |
| Prometheus :9090   |
| Grafana    :3000   |
| node_exporter :9100|
+---------+----------+
          |
          | Prometheus scrape (HTTP :9100)
          |
+---------+----+   +---------+   +---------+
| serverb      |   | serverc |   | serverd |
| node_exporter|   | node_ex |   | node_ex |
+--------------+   +---------+   +---------+
```

See [architecture.md](architecture.md) for the full component diagram.

---

## Technologies

- RHEL / Rocky / AlmaLinux
- Prometheus + Grafana (Podman Quadlet containers)
- node_exporter (Podman Quadlet)
- Ansible (deployment and validation)
- systemd, SELinux, auditd, firewalld

---

## Repository Layout

```
linux-monitoring-ir-lab/
├── README.md
├── architecture.md
├── ansible.cfg
├── inventory
├── group_vars/
│   └── all.yml               # image names, ports, scrape targets
├── playbooks/
│   ├── 01-deploy-node-exporter.yml
│   ├── 02-deploy-monitoring-stack.yml
│   └── 03-validate-monitoring.yml
├── configs/
│   ├── prometheus/
│   │   └── prometheus.yml    # scrape config
│   └── grafana/
│       └── provisioning/     # auto-loaded datasource + dashboards
├── dashboards/
│   └── linux-node-health.json
├── scripts/
│   ├── disk-health.sh
│   ├── service-health.py
│   └── network-check.sh
├── incidents/
│   ├── INC-001-disk-full.md
│   ├── INC-002-ssh-failure.md
│   ├── INC-003-selinux-denial.md
│   ├── INC-004-service-failure-after-update.md
│   └── INC-005-dns-outage.md
├── docs/
│   ├── monitoring-runbook.md
│   └── lessons-learned.md
└── screenshots/
    ├── monitoring-validation.txt
    └── prometheus-targets.txt
```

---

## Quick Start

```bash
# Deploy node_exporter on all hosts
ansible-playbook playbooks/01-deploy-node-exporter.yml

# Deploy Prometheus + Grafana on the monitor host (servera)
ansible-playbook playbooks/02-deploy-monitoring-stack.yml

# Validate the full stack
ansible-playbook playbooks/03-validate-monitoring.yml
```

Access Grafana at `http://servera:3000` (admin / admin).
Access Prometheus at `http://servera:9090`.

---

## Health Check Scripts

Run directly on any managed host:

```bash
bash scripts/disk-health.sh          # check disk usage
python3 scripts/service-health.py    # check required services
bash scripts/network-check.sh        # check DNS + gateway + ports
```

---

## Incidents

Five simulated incidents with full investigation and documentation:

| ID      | Scenario                              | Severity |
|---------|---------------------------------------|----------|
| INC-001 | Disk pressure from large temporary file | Medium |
| INC-002 | SSH config typo causes reload failure   | High   |
| INC-003 | SELinux blocks httpd on port 8888       | Medium |
| INC-004 | auditd fails after inode exhaustion     | Medium |
| INC-005 | DNS outage from /etc/resolv.conf change | High   |

Each incident includes a technical summary, plain-English summary,
investigation commands with real output, root cause, fix, and
lessons learned.

---

## Portfolio Proof

| File | What it shows |
|------|---------------|
| `screenshots/monitoring-validation.txt` | All validation checks passed |
| `screenshots/prometheus-targets.txt` | All scrape targets UP |
| `incidents/INC-001..005.md` | Five incident investigations with real command output |
| `dashboards/linux-node-health.json` | Grafana dashboard (importable) |

---

## Known Issues and Deployment Notes

**Cockpit / Port 9090 conflict:** RHEL systems run a Cockpit
socket (`cockpit.socket`) that pre-binds port 9090 at boot. The
deployment playbook stops and masks this socket on the monitor
host before starting Prometheus. On shared hosts, change
`prometheus_port` in `group_vars/all.yml` instead.

See [docs/monitoring-runbook.md](docs/monitoring-runbook.md) for
full operational notes.

---

## Resume Bullet

> Deployed a Linux monitoring and incident response lab using
> Prometheus, Grafana, node_exporter, and Podman Quadlet across
> four RHEL hosts, automated with Ansible; investigated and
> documented five simulated production incidents covering disk
> pressure, SSH failures, SELinux denials, service failures, and
> DNS outages.
