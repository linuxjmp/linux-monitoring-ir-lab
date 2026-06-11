# Monitoring Stack Runbook

Operational reference for deploying, operating, and troubleshooting
the `linux-monitoring-ir-lab` monitoring stack.

---

## Deployment

### First-time setup

```bash
# 1. Confirm all hosts are reachable
ansible -i inventory all_hosts -m ping

# 2. Deploy node_exporter on all hosts
ansible-playbook playbooks/01-deploy-node-exporter.yml

# 3. Deploy Prometheus + Grafana on the monitor host
ansible-playbook playbooks/02-deploy-monitoring-stack.yml

# 4. Validate the full stack
ansible-playbook playbooks/03-validate-monitoring.yml

# 5. Save the validation output as evidence
ansible-playbook playbooks/03-validate-monitoring.yml 2>&1 \
  | tee screenshots/monitoring-validation-$(date +%F).txt
```

### Idempotent re-deploy

All three playbooks are idempotent — re-running them applies any
config drift and leaves already-correct state unchanged.

---

## Day-to-Day Operations

### Check stack health

```bash
# From the control node
ansible-playbook playbooks/03-validate-monitoring.yml

# From servera directly
systemctl is-active prometheus grafana node-exporter
curl -s http://localhost:9090/-/healthy
curl -s http://localhost:3000/api/health
```

### View Prometheus targets

```bash
curl -s http://servera:9090/api/v1/targets | python3 -m json.tool | \
  grep -E '"health"|"scrapeUrl"'
```

Expected: all targets show `"health": "up"`.

### View live metrics

```bash
# CPU idle on servera
curl -s 'http://servera:9090/api/v1/query?query=node_cpu_seconds_total{mode="idle",instance="servera:9100"}' \
  | python3 -m json.tool | head -20

# Disk free bytes on serverb
curl -s 'http://servera:9090/api/v1/query?query=node_filesystem_avail_bytes{instance="serverb:9100",mountpoint="/"}' \
  | python3 -m json.tool | grep value
```

---

## Troubleshooting

### Prometheus fails to start (port 9090 busy)

Check if Cockpit is holding the port:

```bash
systemctl is-active cockpit.socket    # should be masked on monitor host
ss -tlnp | grep 9090
```

Fix: mask the socket (already done by deployment playbook):

```bash
systemctl stop cockpit.socket
systemctl mask cockpit.socket
systemctl start prometheus
```

### node_exporter not responding on a host

```bash
# On the affected host
systemctl status node-exporter
journalctl -u node-exporter -n 20 --no-pager

# Confirm port is open
ss -tlnp | grep 9100
firewall-cmd --list-ports | grep 9100
```

If the Quadlet unit is missing or malformed:

```bash
cat /etc/containers/systemd/node-exporter.container
systemctl daemon-reload
systemctl start node-exporter
```

### Grafana shows "No data" in dashboard

1. Confirm the Prometheus datasource is configured:
   `http://servera:3000/connections/datasources`
2. Confirm Prometheus is scraping the target:
   `http://servera:9090/targets`
3. Run a manual metric query in Grafana's Explore view with
   `node_uname_info` — if this returns results, the datasource
   is working and the panel query may be incorrect.

### Container image not found on restart after reboot

Podman stores pulled images in `/var/lib/containers/storage/`.
If the image was pulled but a system reboot cleared the cache:

```bash
podman images | grep -E "prometheus|grafana|node-exporter"
# If empty, re-pull:
podman pull docker.io/prom/prometheus:latest
podman pull docker.io/grafana/grafana:latest
podman pull docker.io/prom/node-exporter:latest
```

The deployment playbooks pull images as their first step and are
safe to re-run.

---

## Maintenance

### Reload Prometheus config (without restart)

```bash
# On servera
systemctl reload prometheus
# Or via the API:
curl -X POST http://localhost:9090/-/reload
```

### Update scrape targets

Edit `configs/prometheus/prometheus.yml`, then:

```bash
ansible-playbook playbooks/02-deploy-monitoring-stack.yml
# (the copy task triggers a reload handler)
```

### Upgrade container images

```bash
# Pull new image
ansible all_hosts -m shell -a 'podman pull docker.io/prom/node-exporter:latest'
ansible monitor   -m shell -a 'podman pull docker.io/prom/prometheus:latest'
ansible monitor   -m shell -a 'podman pull docker.io/grafana/grafana:latest'

# Restart services to use new images
ansible all_hosts -m systemd -a 'name=node-exporter state=restarted' -b
ansible monitor   -m systemd -a 'name=prometheus   state=restarted' -b
ansible monitor   -m systemd -a 'name=grafana       state=restarted' -b
```

---

## Why Quadlet Instead of docker-compose or podman-compose?

Quadlet is the RHEL-native way to run containers as systemd
services. Advantages relevant to this lab and to RHEL infrastructure
engineering work:

1. **Dependency ordering**: `After=prometheus.service` in the
   Grafana unit ensures correct startup order — no race condition.
2. **Restart handling**: managed by systemd's proven restart
   policy (`Restart=always`, `RestartSec=5`), not a separate
   daemon.
3. **Logging**: container output goes to journald and can be
   queried with `journalctl -u prometheus`, exactly like any
   other systemd service.
4. **Boot persistence**: services start at boot as part of the
   normal systemd target without additional tooling.
5. **RHEL alignment**: Red Hat recommends Quadlet for production
   container deployments on RHEL 9/10. Using it in a lab builds
   the right habit.
