#!/usr/bin/env python3
"""service-health.py — check required systemd services and report failures.

Usage:
    python3 scripts/service-health.py [service1 service2 ...]
    Default services: firewalld auditd chronyd sshd node-exporter
"""
import subprocess
import sys

DEFAULT_SERVICES = ["firewalld", "auditd", "chronyd", "sshd", "node-exporter"]

services = sys.argv[1:] if len(sys.argv) > 1 else DEFAULT_SERVICES

failed = []
for svc in services:
    result = subprocess.run(
        ["systemctl", "is-active", svc],
        capture_output=True, text=True
    )
    state = result.stdout.strip()
    if state == "active":
        print(f"OK:      {svc}")
    else:
        print(f"FAILED:  {svc}  (state: {state})")
        failed.append(svc)

print()
if failed:
    print(f"SUMMARY: {len(failed)} service(s) not active: {', '.join(failed)}")
    sys.exit(1)
else:
    print(f"SUMMARY: all {len(services)} service(s) active")
    sys.exit(0)
