#!/usr/bin/env bash
# ingest-alarms.sh
# Simulates SNMP trap and syslog alarm ingestion from network elements.
# Generates a realistic burst of correlated alarms: fiber cut scenario with cascade.
# Output: data/alarms-raw.json

set -euo pipefail

mkdir -p data

# Base timestamp — alarms start cascading from this point
BASE_TS="2026-03-30T14:23:17Z"

# Determine scenario (rotate through 3 scenarios for variety in repeated runs)
SCENARIO_FILE="data/.last-scenario"
if [[ -f "$SCENARIO_FILE" ]]; then
  LAST=$(cat "$SCENARIO_FILE")
else
  LAST=0
fi
SCENARIO=$(( (LAST % 3) + 1 ))
echo "$SCENARIO" > "$SCENARIO_FILE"

case $SCENARIO in
  1)
    echo "Generating scenario 1: Fiber cut on span B-7 (RTR-CORE-01 → SW-AGG-03)"
    cat > data/alarms-raw.json << 'EOF'
[
  {
    "alarm_id": "ALM-2026-00142",
    "source": "snmp-trap",
    "element_id": "RTR-CORE-01",
    "alarm_code": "linkDown",
    "severity_raw": "critical",
    "timestamp": "2026-03-30T14:23:17Z",
    "description": "Interface GigabitEthernet0/1 link down",
    "oid": "1.3.6.1.6.3.1.1.5.3",
    "additional_info": {
      "interface": "GigabitEthernet0/1",
      "if_index": 2,
      "admin_status": "up",
      "oper_status": "down",
      "last_change": "2026-03-30T14:23:17Z"
    }
  },
  {
    "alarm_id": "ALM-2026-00143",
    "source": "snmp-trap",
    "element_id": "SW-AGG-03",
    "alarm_code": "linkDown",
    "severity_raw": "critical",
    "timestamp": "2026-03-30T14:23:22Z",
    "description": "Interface xe-0/0/0 link down — uplink to RTR-CORE-01 lost",
    "oid": "1.3.6.1.6.3.1.1.5.3",
    "additional_info": {
      "interface": "xe-0/0/0",
      "if_index": 1,
      "admin_status": "up",
      "oper_status": "down"
    }
  },
  {
    "alarm_id": "ALM-2026-00144",
    "source": "syslog",
    "element_id": "SW-AGG-03",
    "alarm_code": "linkDown",
    "severity_raw": "critical",
    "timestamp": "2026-03-30T14:23:22Z",
    "description": "LINK-3-UPDOWN: Interface xe-0/0/0, changed state to down",
    "facility": "local7",
    "priority": 2,
    "additional_info": {
      "interface": "xe-0/0/0",
      "reason": "carrier-loss"
    }
  },
  {
    "alarm_id": "ALM-2026-00145",
    "source": "snmp-trap",
    "element_id": "OLT-DIST-07",
    "alarm_code": "linkDown",
    "severity_raw": "major",
    "timestamp": "2026-03-30T14:23:38Z",
    "description": "OLT uplink lost — 480 subscribers affected",
    "oid": "1.3.6.1.6.3.1.1.5.3",
    "additional_info": {
      "interface": "uplink-1",
      "subscriber_count": 480,
      "affected_pon_ports": [1, 2, 3, 4, 5, 6, 7, 8]
    }
  },
  {
    "alarm_id": "ALM-2026-00146",
    "source": "snmp-trap",
    "element_id": "OLT-DIST-08",
    "alarm_code": "linkDown",
    "severity_raw": "major",
    "timestamp": "2026-03-30T14:23:41Z",
    "description": "OLT uplink lost — 320 subscribers affected",
    "oid": "1.3.6.1.6.3.1.1.5.3",
    "additional_info": {
      "interface": "uplink-1",
      "subscriber_count": 320,
      "affected_pon_ports": [1, 2, 3, 4, 5, 6]
    }
  },
  {
    "alarm_id": "ALM-2026-00147",
    "source": "syslog",
    "element_id": "RTR-CORE-01",
    "alarm_code": "linkDown",
    "severity_raw": "critical",
    "timestamp": "2026-03-30T14:23:17Z",
    "description": "LINK-3-UPDOWN: Interface GigabitEthernet0/1, changed state to down",
    "facility": "local7",
    "priority": 2,
    "additional_info": {
      "interface": "GigabitEthernet0/1",
      "reason": "carrier-loss",
      "last_flap_count": 1
    }
  },
  {
    "alarm_id": "ALM-2026-00148",
    "source": "snmp-trap",
    "element_id": "SW-AGG-03",
    "alarm_code": "ponPortDown",
    "severity_raw": "major",
    "timestamp": "2026-03-30T14:23:52Z",
    "description": "PON port downstream loss due to uplink failure",
    "oid": "1.3.6.1.4.1.637.61.1",
    "additional_info": {
      "affected_ports": 16,
      "cause": "uplink-failure"
    }
  }
]
EOF
    ;;
  2)
    echo "Generating scenario 2: BGP session drop on RTR-CORE-02 (remote fix)"
    cat > data/alarms-raw.json << 'EOF'
[
  {
    "alarm_id": "ALM-2026-00200",
    "source": "syslog",
    "element_id": "RTR-CORE-02",
    "alarm_code": "bgpSessionDown",
    "severity_raw": "major",
    "timestamp": "2026-03-30T09:15:03Z",
    "description": "BGP neighbor 192.0.2.1 went down — session timed out",
    "facility": "local7",
    "priority": 4,
    "additional_info": {
      "neighbor_ip": "192.0.2.1",
      "neighbor_as": 65001,
      "reason": "hold-timer-expired",
      "prefixes_withdrawn": 142
    }
  },
  {
    "alarm_id": "ALM-2026-00201",
    "source": "snmp-trap",
    "element_id": "RTR-CORE-02",
    "alarm_code": "bgpSessionDown",
    "severity_raw": "major",
    "timestamp": "2026-03-30T09:15:04Z",
    "description": "BGP peer state change: established -> idle",
    "oid": "1.3.6.1.2.1.15.7",
    "additional_info": {
      "peer_address": "192.0.2.1",
      "old_state": 6,
      "new_state": 1
    }
  },
  {
    "alarm_id": "ALM-2026-00202",
    "source": "syslog",
    "element_id": "RTR-CORE-02",
    "alarm_code": "routeFlap",
    "severity_raw": "minor",
    "timestamp": "2026-03-30T09:15:10Z",
    "description": "Route instability detected — 142 prefixes withdrawn",
    "facility": "local7",
    "priority": 5,
    "additional_info": {
      "prefix_count": 142,
      "event": "withdraw"
    }
  }
]
EOF
    ;;
  3)
    echo "Generating scenario 3: Warning threshold crossing — minor alarms only"
    cat > data/alarms-raw.json << 'EOF'
[
  {
    "alarm_id": "ALM-2026-00300",
    "source": "snmp-trap",
    "element_id": "SW-AGG-05",
    "alarm_code": "cpuThresholdExceeded",
    "severity_raw": "warning",
    "timestamp": "2026-03-30T22:45:00Z",
    "description": "CPU utilization exceeded 80% threshold",
    "oid": "1.3.6.1.4.1.9.9.109.1.1.1.1.5",
    "additional_info": {
      "cpu_percent": 83,
      "threshold": 80,
      "duration_secs": 300
    }
  },
  {
    "alarm_id": "ALM-2026-00301",
    "source": "snmp-trap",
    "element_id": "SW-AGG-05",
    "alarm_code": "memoryThresholdExceeded",
    "severity_raw": "warning",
    "timestamp": "2026-03-30T22:45:12Z",
    "description": "Memory utilization exceeded 85% threshold",
    "oid": "1.3.6.1.4.1.9.9.48.1.1.1.5",
    "additional_info": {
      "memory_percent": 87,
      "threshold": 85,
      "free_mb": 256
    }
  }
]
EOF
    ;;
esac

echo "Alarm ingestion complete. $(python3 -c "import json; d=json.load(open('data/alarms-raw.json')); print(len(d))" 2>/dev/null || jq 'length' data/alarms-raw.json) alarms written to data/alarms-raw.json"
