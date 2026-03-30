# Network Fault Manager — Agent Context

## What This Project Does

Automated telecom network fault management pipeline. Ingests SNMP traps and syslog alarms
from network elements, correlates them into fault groups, diagnoses root causes, dispatches
repairs (remote or field crew), verifies restoration, and generates RCA reports.

Runs every 15 minutes via scheduled workflow. Three-shift triage runs at 06:00, 14:00, 22:00.

## Network Under Management

Metro-area fiber network with:
- 2 core routers (RTR-CORE-01/02) at DC-MAIN
- 4 aggregation switches (SW-AGG-03..06) at 2 central offices
- 5 OLTs (OLT-DIST-07..11) serving ~1,700 residential subscribers and 45 enterprise customers

The most critical path is `RTR-CORE-01 → SW-AGG-04 → OLT-DIST-09` which carries enterprise
customers including Metro Hospital (SLA: 2 hours).

## Key Config Files

- `config/network-elements.yaml` — full element inventory with IPs, locations, service tiers
- `config/network-topology.yaml` — adjacency graph, fiber spans, service paths
- `config/known-faults.yaml` — fault signature library (7 patterns: fiber cut, BGP flap, etc.)
- `config/field-crews.yaml` — technician roster with skills, zones, availability

## Data Flow

Each pipeline run writes to `data/`:
1. `alarms-raw.json` — raw SNMP/syslog input (from ingest script)
2. `alarms-normalized.json` — enriched, deduplicated (alarm-collector agent)
3. `fault-groups.json` — correlated groups with severity (event-correlator agent)
4. `diagnosis.json` — root cause per fault group (diagnostician agent)
5. `work-orders.json` — repair assignments (repair-dispatcher agent)
6. `repair-results.json` — repair outcomes (simulate-repair script)
7. `verification.json` — restoration verification (fix-verifier agent)

Reports land in `reports/rca-{date}-{fault-group-id}.md`.

## Alarm Severity Routing

- **critical / major** → full pipeline: normalize → correlate → diagnose → dispatch → repair → verify → report
- **minor / warning** → skip to report (log only, no repair dispatch)

This matches real NOC operations: not every alarm gets a truck roll.

## Rework Loop

If `verify-fix` verdict is `rework`, the pipeline loops back to `dispatch-repair` with
up to 3 retries. After 3 failed verifications, a manual escalation gate triggers — the
NOC shift lead must intervene.

## When Modifying This Project

- Do not change the data file names in `data/` — agents and scripts reference them by exact path
- The `config/network-topology.yaml` adjacency graph is the most critical config — the correlator
  and diagnostician depend on it for fault propagation analysis
- CREW-ELEC-02 is currently BUSY (assigned to TKT-2026-0298) — don't assign them to new P1 orders
- Metro Hospital has a 2-hour SLA — any fault on path RTR-CORE-01→SW-AGG-04→OLT-DIST-09 is P1
