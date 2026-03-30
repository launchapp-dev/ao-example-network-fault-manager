# Network Fault Manager

Automated telecom network fault management pipeline — detects SNMP/syslog alarms, correlates
events across network elements, diagnoses root cause, dispatches repair crews, verifies
restoration, and generates RCA reports. Runs every 15 minutes, around the clock.

## Workflow Diagram

```
Every 15 min (cron)
        │
        ▼
┌─────────────────┐
│  ingest-alarms  │  (command) Simulates SNMP trap + syslog ingestion
│     [bash]      │  → data/alarms-raw.json
└────────┬────────┘
         │
         ▼
┌─────────────────┐
│normalize-alarms │  (agent: alarm-collector / Haiku)
│                 │  Deduplicates, enriches with element metadata
└────────┬────────┘  → data/alarms-normalized.json
         │
         ▼
┌─────────────────┐
│correlate-events │  (agent: event-correlator / Sonnet)
│                 │  Groups alarms into fault groups, assesses severity
└──────┬──────────┘  → data/fault-groups.json
       │
       │ verdict: critical/major         verdict: minor/warning
       ▼                                      │
┌──────────────────┐                          │
│diagnose-root-cause│ (agent: diagnostician / Opus)
│                  │  Sequential reasoning, fault signature matching
└───────┬──────────┘  → data/diagnosis.json  │
        │                                     │
        ▼                                     │
┌──────────────────┐                          │
│ dispatch-repair  │  (agent: repair-dispatcher / Sonnet)
│                  │  Routes remote-fix vs field-dispatch
└───────┬──────────┘  → data/work-orders.json │
        │                                     │
        ▼                                     │
┌──────────────────┐                          │
│ simulate-repair  │  (command) Executes repair with realistic outcomes
│     [bash]       │  → data/repair-results.json
└───────┬──────────┘                          │
        │                                     │
        ▼                                     │
┌──────────────────┐                          │
│   verify-fix     │  (agent: fix-verifier / Sonnet)
│                  │  Checks alarm clearance + service restoration
└──┬───────────────┘  → data/verification.json│
   │ rework (×3 max)                          │
   │ └──→ dispatch-repair ◄──────────────────┘
   │ (on max rework: manual-escalation-review)
   │ pass
   ▼
┌──────────────────┐
│generate-rca-report│ (command) Compiles full RCA from all pipeline data
│     [bash]       │  → reports/rca-{date}-{fault-group-id}.md
└──────────────────┘
```

**alarm-triage workflow** (runs at 06:00, 14:00, 22:00 shift changes):
`ingest-alarms → normalize-alarms → correlate-events → generate-rca-report`
Severity assessment only — no repair dispatch.

## Quick Start

```bash
cd examples/network-fault-manager
ao daemon start

# Trigger a fault management cycle manually
ao workflow run fault-management

# Run triage-only (no repair dispatch)
ao workflow run alarm-triage

# Watch live execution
ao daemon stream --pretty
```

## Agents

| Agent | Model | Role |
|---|---|---|
| **alarm-collector** | claude-haiku-4-5 | Fast normalization — deduplicates SNMP traps and syslog alarms, enriches with element metadata |
| **event-correlator** | claude-sonnet-4-6 | Groups alarms into fault groups by temporal + topological adjacency, assesses severity |
| **diagnostician** | claude-opus-4-6 | Deep root cause analysis — traces fault propagation, matches known signatures |
| **repair-dispatcher** | claude-sonnet-4-6 | Routes to remote-fix or field-dispatch, assigns crews, creates work orders |
| **fix-verifier** | claude-sonnet-4-6 | Verifies alarm clearance and service restoration, votes pass/rework |

## AO Features Demonstrated

| Feature | Where |
|---|---|
| **Scheduled workflows** | `continuous-monitoring` (*/15) and `shift-triage` (6/14/22 UTC) |
| **Decision contracts** | `correlate-events` — verdict routes minor/warning to report-only path |
| **Multi-agent pipeline** | 5 specialized agents across 4 different models |
| **Command phases** | `ingest-alarms`, `simulate-repair`, `generate-rca-report` |
| **Rework loops** | `verify-fix` → `dispatch-repair` (max 3 retries) |
| **Manual escalation gate** | `manual-escalation-review` triggered after max rework exceeded |
| **Output contracts** | Structured JSON required from alarm-collector and repair-dispatcher |
| **Model mixing** | Haiku (commodity), Sonnet (reasoning), Opus (deep diagnosis) |

## Network Under Management

Metro-area fiber network:
- **2 core routers** (RTR-CORE-01/02) — backbone layer
- **4 aggregation switches** (SW-AGG-03..06) — two central offices
- **5 OLTs** (OLT-DIST-07..11) — serving ~1,700 residential + 45 enterprise subscribers

Critical enterprise path: `RTR-CORE-01 → SW-AGG-04 → OLT-DIST-09`
(Metro Hospital — 2-hour SLA)

## Sample Fault Scenarios

The `ingest-alarms.sh` script rotates through three realistic scenarios:

1. **Fiber cut on span B-7** — Critical cascade: RTR-CORE-01 → SW-AGG-03 → OLT-DIST-07/08
   (800 residential subscribers affected)
2. **BGP session drop on RTR-CORE-02** — Major routing instability, remote fix applicable
3. **Warning thresholds** — CPU/memory on SW-AGG-05, no service impact, report-only path

## Requirements

| Requirement | Details |
|---|---|
| **AO daemon** | `ao daemon start` from this directory |
| **Node.js** | For MCP servers (filesystem, sequential-thinking) |
| **Python 3** | For simulation and report generation scripts |
| **MCP: filesystem** | `@modelcontextprotocol/server-filesystem` (auto-installed via npx) |
| **MCP: sequential-thinking** | `@modelcontextprotocol/server-sequential-thinking` (auto-installed via npx) |
| **API keys** | Only Anthropic API key required (no third-party APIs) |

## Directory Structure

```
network-fault-manager/
├── .ao/workflows/
│   ├── agents.yaml          # 5 agents (Haiku/Sonnet/Opus)
│   ├── phases.yaml          # 8 phases (agent + command + manual)
│   ├── workflows.yaml       # fault-management + alarm-triage
│   ├── schedules.yaml       # continuous-monitoring + shift-triage
│   └── mcp-servers.yaml     # filesystem + sequential-thinking
├── config/
│   ├── network-elements.yaml   # 11 network elements with metadata
│   ├── network-topology.yaml   # Adjacency graph, fiber spans, service paths
│   ├── known-faults.yaml       # 7 fault signatures with repair procedures
│   └── field-crews.yaml        # 5 field crews + NOC teams + escalation contacts
├── data/                    # Pipeline working data (generated per run)
│   ├── tickets/             # Individual trouble tickets
│   └── ticket-status.yaml   # Open ticket tracker
├── reports/                 # RCA reports (generated per run)
├── scripts/
│   ├── ingest-alarms.sh        # Simulates SNMP/syslog alarm ingestion
│   ├── simulate-repair.sh      # Simulates repair execution with outcomes
│   └── generate-rca-report.sh  # Compiles RCA from pipeline data
├── CLAUDE.md
└── README.md
```
