# Network Fault Manager — Build Plan

## Overview

Telecom network fault management pipeline — ingest SNMP traps and syslog alarms, normalize
and deduplicate, correlate events across network elements into fault groups, assess severity,
diagnose root cause, dispatch repair (remote command or field technician), verify fix, update
trouble tickets, and generate root cause analysis reports.

Demonstrates AO managing continuous telecom network operations with severity-based routing,
command phases for alarm ingestion and repair simulation, and a multi-agent pipeline for
complex fault correlation and diagnosis.

## Agents

| Agent | Model | Role |
|---|---|---|
| **alarm-collector** | claude-haiku-4-5 | Fast alarm normalization — reads raw alarms, deduplicates, enriches with element metadata |
| **event-correlator** | claude-sonnet-4-6 | Correlates alarms into fault groups, identifies upstream/downstream relationships, assesses severity |
| **diagnostician** | claude-opus-4-6 | Deep root cause analysis using sequential thinking — traces fault propagation, identifies origin |
| **repair-dispatcher** | claude-sonnet-4-6 | Creates work orders — routes remote fixes vs field dispatch based on fault type and severity |
| **fix-verifier** | claude-sonnet-4-6 | Verifies repair was successful by checking alarm clearance and service restoration |
| **rca-reporter** | claude-haiku-4-5 | Compiles structured root cause analysis report with timeline, impact, and prevention recommendations |

## Phase Pipeline

```
ingest-alarms (command)
    ↓
normalize-alarms (agent: alarm-collector)
    ↓
correlate-events (agent: event-correlator)
    ├─ critical → diagnose-root-cause (full RCA path)
    ├─ major    → diagnose-root-cause (full RCA path)
    ├─ minor    → generate-rca-report (skip repair — log-only)
    └─ warning  → generate-rca-report (skip repair — log-only)
    ↓
diagnose-root-cause (agent: diagnostician)
    ↓
dispatch-repair (agent: repair-dispatcher)
    ↓
simulate-repair (command)
    ↓
verify-fix (agent: fix-verifier)
    ├─ pass   → generate-rca-report
    └─ rework → dispatch-repair (retry repair)
    ↓
generate-rca-report (command)
```

## Phase Details

### 1. `ingest-alarms` (command)
- Script: `scripts/ingest-alarms.sh`
- Simulates SNMP trap and syslog alarm ingestion from network elements
- Generates a realistic burst of correlated alarms (fiber cut scenario, card failure, link flap, etc.)
- Outputs: `data/alarms-raw.json` — array of raw alarm records with timestamps, element IDs, alarm codes

### 2. `normalize-alarms` (agent: alarm-collector)
- Reads `data/alarms-raw.json`
- Cross-references `config/network-elements.yaml` for element metadata (type, location, hierarchy)
- Normalizes alarm formats (SNMP vs syslog), deduplicates repeated alarms
- Enriches with element name, site, region, service impact tier
- Outputs: `data/alarms-normalized.json` — clean alarm records with element metadata
- Output contract: structured JSON with normalization stats and enriched alarm array

### 3. `correlate-events` (agent: event-correlator)
- Reads `data/alarms-normalized.json` and `config/network-topology.yaml`
- Groups alarms into fault groups by temporal proximity and topological adjacency
- Identifies upstream vs downstream alarms (root vs symptomatic)
- Assesses overall severity per fault group: critical / major / minor / warning
- Decision contract:
  - `critical` or `major` → continue to diagnosis and repair
  - `minor` or `warning` → skip ahead to RCA report (monitoring only)
- Outputs: `data/fault-groups.json` — correlated fault groups with severity and topology mapping

### 4. `diagnose-root-cause` (agent: diagnostician)
- Reads `data/fault-groups.json`, `config/network-topology.yaml`, `config/known-faults.yaml`
- Uses sequential-thinking to trace fault propagation paths
- Cross-references known fault signatures in `config/known-faults.yaml`
- For each fault group, produces: probable root cause, confidence level, affected services, blast radius
- Outputs: `data/diagnosis.json` — structured diagnosis per fault group
- Output contract: root cause, confidence, affected_services, recommended_action

### 5. `dispatch-repair` (agent: repair-dispatcher)
- Reads `data/diagnosis.json`, `config/field-crews.yaml`, `data/ticket-status.yaml`
- For each diagnosed fault, determines repair type:
  - `remote-fix`: CLI command sequence, config push, software restart
  - `field-dispatch`: technician required — assigns based on skill, proximity, availability
- Creates trouble tickets in `data/tickets/`
- Outputs: `data/work-orders.json` — work orders with assignments, ETAs, escalation paths

### 6. `simulate-repair` (command)
- Script: `scripts/simulate-repair.sh`
- Simulates repair execution with realistic outcomes (success, partial fix, failed repair)
- Updates alarm state — some alarms clear, some persist
- Outputs: `data/repair-results.json` — repair outcome per work order

### 7. `verify-fix` (agent: fix-verifier)
- Reads `data/repair-results.json`, `data/alarms-normalized.json`, `data/fault-groups.json`
- Checks: did the root-cause alarm clear? Did downstream symptomatic alarms clear?
- Verifies service restoration by checking alarm absence for affected elements
- Decision contract:
  - `pass` — all critical/major alarms cleared, service restored
  - `rework` — root-cause alarm persists or new alarms appeared → retry repair
- Outputs: `data/verification.json` — per-fault-group pass/fail with evidence

### 8. `generate-rca-report` (command)
- Script: `scripts/generate-rca-report.sh`
- Compiles all data into structured RCA report
- Includes: fault timeline, root cause, impact assessment, repair actions, resolution time, prevention recommendations
- Outputs: `reports/rca-{YYYY-MM-DD}-{fault-group-id}.md`

## Workflows

### `fault-management` (default)
Full pipeline: ingest → normalize → correlate → diagnose → dispatch → repair → verify → report.
Severity routing: correlate-events verdict of minor/warning skips to generate-rca-report.
Fix verification can rework back to dispatch-repair (max 3 attempts).

### `alarm-triage`
Lightweight triage-only workflow for quick severity assessment without repair dispatch.
Phases: ingest-alarms → normalize-alarms → correlate-events → generate-rca-report.
Useful for shift-change handoffs or monitoring-only mode.

## Schedules

| Schedule | Cron | Workflow | Description |
|---|---|---|---|
| `continuous-monitoring` | `*/15 * * * *` | fault-management | Every 15 minutes — poll for new alarms and process |
| `shift-triage` | `0 6,14,22 * * *` | alarm-triage | Shift change triage — 06:00, 14:00, 22:00 |

## MCP Servers

- **filesystem** — read/write alarm data, config, tickets, reports
- **sequential-thinking** — diagnostician uses structured reasoning for root cause analysis

## Directory Structure

```
network-fault-manager/
├── .ao/workflows/
│   ├── agents.yaml
│   ├── phases.yaml
│   ├── workflows.yaml
│   ├── schedules.yaml
│   └── mcp-servers.yaml
├── config/
│   ├── network-elements.yaml     # Network element inventory: routers, switches, ONTs, OLTs
│   ├── network-topology.yaml     # Adjacency graph: what connects to what, fiber paths
│   ├── known-faults.yaml         # Known fault signatures and recommended remediations
│   └── field-crews.yaml          # Technician roster: skills, zones, availability
├── data/
│   ├── alarms-raw.json           # Raw alarm ingestion (generated)
│   ├── alarms-normalized.json    # Normalized + enriched alarms
│   ├── fault-groups.json         # Correlated fault groups with severity
│   ├── diagnosis.json            # Root cause diagnosis per fault group
│   ├── work-orders.json          # Repair work orders with assignments
│   ├── repair-results.json       # Repair simulation outcomes
│   ├── verification.json         # Fix verification results
│   ├── ticket-status.yaml        # Open trouble ticket tracker
│   └── tickets/                  # Individual ticket files
├── reports/                      # RCA reports (generated)
│   └── .gitkeep
├── scripts/
│   ├── ingest-alarms.sh          # Simulate SNMP/syslog alarm ingestion
│   ├── simulate-repair.sh        # Simulate repair execution with outcomes
│   └── generate-rca-report.sh    # Compile RCA report from all data
├── CLAUDE.md
└── README.md
```

## Key Design Decisions

- **Haiku for commodity work**: Alarm normalization and RCA report compilation are high-volume,
  pattern-matching tasks — Haiku handles them fast and cheap.
- **Opus for diagnosis only**: Root cause analysis in a complex network topology requires deep
  reasoning. The diagnostician is the only agent using Opus — worth the cost because a wrong
  diagnosis means dispatching the wrong repair.
- **Severity-based routing**: Minor/warning alarms skip the expensive diagnosis and repair path
  entirely. They're logged and reported but don't trigger technician dispatch. This mirrors
  real NOC operations where not every alarm gets a truck roll.
- **Rework loop on verification failure**: If the fix doesn't clear alarms, the pipeline loops
  back to dispatch-repair (not all the way to diagnosis). The root cause is already known —
  the repair approach needs adjustment.
- **Command phases for simulation**: Alarm ingestion and repair execution are script-driven.
  In production, these would connect to real NMS (Network Management System) APIs. The scripts
  generate realistic telecom scenarios (fiber cuts, card failures, power outages).
- **15-minute monitoring cycle**: Continuous alarm monitoring runs every 15 minutes. This is
  aggressive enough to catch issues quickly while giving each cycle time to complete.
- **Network topology as config**: The topology graph in `config/network-topology.yaml` enables
  the correlator and diagnostician to trace fault propagation paths. This is the most critical
  config file — it maps the physical/logical network.

## Sample Data Shapes

### Raw Alarm (data/alarms-raw.json)
```json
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
    "oper_status": "down"
  }
}
```

### Fault Group (data/fault-groups.json)
```json
{
  "fault_group_id": "FG-001",
  "severity": "critical",
  "alarm_count": 7,
  "root_alarm_id": "ALM-2026-00142",
  "symptomatic_alarm_ids": ["ALM-2026-00143", "ALM-2026-00145", "ALM-2026-00146"],
  "affected_elements": ["RTR-CORE-01", "SW-AGG-03", "SW-AGG-04", "OLT-DIST-07"],
  "affected_services": ["residential-internet-zone-3", "enterprise-vpn-acme"],
  "probable_topology_path": "RTR-CORE-01 → SW-AGG-03 → OLT-DIST-07",
  "time_span": {"first_alarm": "2026-03-30T14:23:17Z", "last_alarm": "2026-03-30T14:23:52Z"},
  "correlation_confidence": 0.92
}
```

### Diagnosis (data/diagnosis.json)
```json
{
  "fault_group_id": "FG-001",
  "root_cause": "Fiber cut on span RTR-CORE-01 ↔ SW-AGG-03 (inter-building fiber path B-7)",
  "confidence": 0.88,
  "evidence": [
    "linkDown on RTR-CORE-01 Gi0/1 (physical interface to SW-AGG-03)",
    "Multiple downstream elements lost connectivity within 35 seconds",
    "No power alarms — rules out power failure",
    "Matches known fault signature: KF-012 (fiber cut cascading loss)"
  ],
  "affected_services": ["residential-internet-zone-3", "enterprise-vpn-acme"],
  "blast_radius": "~1,200 residential subscribers, 3 enterprise customers",
  "recommended_action": "field-dispatch",
  "recommended_repair": "Fiber splice team to span B-7, outside plant between Building 1 and Building 3"
}
```

### Work Order (data/work-orders.json)
```json
{
  "work_order_id": "WO-2026-0087",
  "fault_group_id": "FG-001",
  "repair_type": "field-dispatch",
  "priority": "P1-critical",
  "assigned_crew": {
    "crew_id": "CREW-OSP-02",
    "lead_tech": "Mike Rodriguez",
    "skill": "fiber-splice",
    "zone": "metro-central"
  },
  "estimated_arrival": "2026-03-30T15:45:00Z",
  "estimated_resolution": "2026-03-30T17:30:00Z",
  "escalation_path": ["NOC-shift-lead", "Network-Engineering-Manager"],
  "ticket_id": "TKT-2026-0342"
}
```

### Verification (data/verification.json)
```json
{
  "fault_group_id": "FG-001",
  "verdict": "pass",
  "root_alarm_cleared": true,
  "symptomatic_alarms_cleared": 6,
  "symptomatic_alarms_remaining": 0,
  "service_restored": true,
  "verification_time": "2026-03-30T17:45:00Z",
  "time_to_restore": "3h 22m",
  "notes": "All alarms cleared. Fiber splice on span B-7 successful. Full service restoration confirmed."
}
```
