#!/usr/bin/env bash
# network-check.sh — verify DNS, default gateway reachability, and
# that expected ports are listening locally.
#
# Usage: ./scripts/network-check.sh

EXIT=0

# ---------- DNS ----------
if host -W 2 google.com > /dev/null 2>&1; then
    echo "OK: DNS resolution works (google.com)"
else
    echo "WARNING: DNS resolution failed"
    EXIT=1
fi

# ---------- Default gateway ----------
GW=$(ip route show default 2>/dev/null | awk '/default/ {print $3}' | head -1)
if [[ -n "$GW" ]]; then
    if ping -c 1 -W 2 "$GW" > /dev/null 2>&1; then
        echo "OK: default gateway $GW is reachable"
    else
        echo "WARNING: default gateway $GW is not reachable"
        EXIT=1
    fi
else
    echo "WARNING: no default gateway found"
    EXIT=1
fi

# ---------- Local ports ----------
for port in 22 9100; do
    if ss -tlnp | grep -q ":${port} "; then
        echo "OK: port $port is listening"
    else
        echo "WARNING: port $port is NOT listening"
        EXIT=1
    fi
done

exit $EXIT
