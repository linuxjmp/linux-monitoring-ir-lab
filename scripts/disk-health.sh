#!/usr/bin/env bash
# disk-health.sh  — check all non-virtual filesystems against a threshold.
# Exits 1 and prints a warning line for any filesystem above the limit.
# Used as a standalone health check; can also be called from cron.
#
# Usage: ./scripts/disk-health.sh [threshold_percent]
#   Default threshold: 80

THRESHOLD=${1:-80}
EXIT=0

while IFS= read -r line; do
    pct=$(echo "$line" | awk '{gsub(/%/,""); print $2}')
    mnt=$(echo "$line" | awk '{print $3}')
    src=$(echo "$line" | awk '{print $1}')

    if [[ "$pct" -gt "$THRESHOLD" ]]; then
        echo "WARNING: $mnt on $src is ${pct}% used (threshold ${THRESHOLD}%)"
        EXIT=1
    else
        echo "OK: $mnt on $src is ${pct}% used"
    fi
done < <(df -x tmpfs -x devtmpfs -x squashfs -x iso9660 \
           --output=source,pcent,target | awk 'NR>1 {print}')

exit $EXIT
