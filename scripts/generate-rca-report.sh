#!/usr/bin/env bash
# generate-rca-report.sh
# Compiles all pipeline data into structured RCA report(s).
# Output: reports/rca-{YYYY-MM-DD}-{fault-group-id}.md (one per fault group)

set -euo pipefail

mkdir -p reports

TODAY=$(date -u +%Y-%m-%d)

echo "Generating RCA reports for $TODAY..."

python3 << 'PYEOF'
import json
import os
import datetime

today = datetime.date.today().isoformat()

# Load available data files (gracefully handle missing ones)
def load_json(path):
    if os.path.exists(path):
        with open(path) as f:
            return json.load(f)
    return None

def load_list(path, list_key=None):
    data = load_json(path)
    if data is None:
        return []
    if isinstance(data, list):
        return data
    if list_key and list_key in data:
        return data[list_key]
    # Try common keys
    for k in ['alarms', 'fault_groups', 'work_orders', 'items']:
        if k in data:
            return data[k]
    return []

alarms = load_list('data/alarms-normalized.json', 'alarms')
fault_groups = load_list('data/fault-groups.json')
diagnoses = load_list('data/diagnosis.json')
work_orders = load_list('data/work-orders.json')
repair_results = load_list('data/repair-results.json')
verification = load_list('data/verification.json')

# Index by fault_group_id for easy lookup
diag_by_fg = {d['fault_group_id']: d for d in diagnoses if 'fault_group_id' in d}
wo_by_fg = {w['fault_group_id']: w for w in work_orders if 'fault_group_id' in w}
repair_by_wo = {r['work_order_id']: r for r in repair_results if 'work_order_id' in r}
verify_by_fg = {v['fault_group_id']: v for v in verification if 'fault_group_id' in v}

if not fault_groups:
    # Minimal report if no fault groups (warning/no-alarm scenario)
    report_path = f'reports/rca-{today}-no-faults.md'
    with open(report_path, 'w') as f:
        f.write(f'# Network Fault Report — {today}\n\n')
        f.write('**No fault groups identified in this monitoring cycle.**\n\n')
        f.write(f'- Alarms processed: {len(alarms)}\n')
        f.write(f'- Fault groups: 0\n')
        f.write(f'- All alarms are informational/warning severity. No repair action required.\n')
    print(f'Written: {report_path}')
else:
    for fg in fault_groups:
        fg_id = fg.get('fault_group_id', fg.get('id', 'FG-UNKNOWN'))
        severity = fg.get('severity', 'unknown')
        diag = diag_by_fg.get(fg_id, {})
        wo = wo_by_fg.get(fg_id, {})
        wo_id = wo.get('work_order_id')
        repair = repair_by_wo.get(wo_id, {}) if wo_id else {}
        verify = verify_by_fg.get(fg_id, {})

        report_path = f'reports/rca-{today}-{fg_id.lower()}.md'

        # Build timeline
        fg_alarms = [
            a for a in alarms
            if a.get('alarm_id') in (
                [fg.get('root_alarm_id')] + fg.get('symptomatic_alarm_ids', [])
            )
        ] or alarms[:len(fg.get('symptomatic_alarm_ids', [])) + 1]

        timeline_rows = []
        for a in sorted(fg_alarms, key=lambda x: x.get('timestamp', '')):
            timeline_rows.append(
                f"| {a.get('timestamp','?')} | {a.get('element_name', a.get('element_id','?'))} "
                f"| {a.get('alarm_code','?')} | {a.get('severity','?')} |"
            )

        # Verdict
        verify_verdict = verify.get('verdict', 'unknown')
        repair_outcome = repair.get('outcome', 'not-attempted')
        ttr = verify.get('time_to_restore', repair.get('duration_minutes', '?'))
        if isinstance(ttr, int):
            ttr = f'{ttr} min'

        with open(report_path, 'w') as f:
            f.write(f'# Root Cause Analysis Report\n')
            f.write(f'**Fault Group:** {fg_id}  \n')
            f.write(f'**Date:** {today}  \n')
            f.write(f'**Severity:** {severity.upper()}  \n')
            f.write(f'**Status:** {"RESOLVED" if verify_verdict == "pass" else "OPEN/ESCALATED"}\n\n')
            f.write('---\n\n')

            # 1. Executive Summary
            f.write('## 1. Executive Summary\n\n')
            root_cause = diag.get('root_cause', 'Under investigation')
            blast_radius = diag.get('blast_radius', fg.get('affected_services', ['unknown']))
            resolution = (
                f'Fault resolved. {verify.get("notes", "All alarms cleared.")}'
                if verify_verdict == 'pass'
                else f'Repair attempted ({repair_outcome}). Fault status: open.'
            )
            f.write(
                f'A {severity}-severity network fault was detected affecting {fg_id}. '
                f'Root cause: **{root_cause}**. '
                f'Customer impact: {blast_radius}. '
                f'{resolution}\n\n'
            )

            # 2. Incident Timeline
            f.write('## 2. Incident Timeline\n\n')
            f.write('| Timestamp | Element | Event | Severity |\n')
            f.write('|---|---|---|---|\n')
            if timeline_rows:
                f.write('\n'.join(timeline_rows) + '\n')
            else:
                f.write(f'| {fg.get("time_span", {}).get("first_alarm","?")} | Multiple | Fault group created | {severity} |\n')
            if verify.get('verification_time'):
                f.write(f'| {verify["verification_time"]} | Pipeline | Verification: {verify_verdict.upper()} | - |\n')
            f.write('\n')

            # 3. Affected Services
            f.write('## 3. Affected Services\n\n')
            services = diag.get('affected_services', fg.get('affected_services', []))
            if services:
                for svc in services:
                    f.write(f'- {svc}\n')
            else:
                f.write('- See fault group data for affected element list\n')
            f.write('\n')

            # 4. Root Cause
            f.write('## 4. Root Cause\n\n')
            if diag:
                f.write(f'**Cause:** {diag.get("root_cause", "Under investigation")}  \n')
                f.write(f'**Confidence:** {diag.get("confidence", "?")}  \n')
                f.write(f'**Recommended action:** {diag.get("recommended_action", "?")}  \n\n')
                evidence = diag.get('evidence', [])
                if evidence:
                    f.write('**Supporting evidence:**\n\n')
                    for e in evidence:
                        f.write(f'- {e}\n')
                    f.write('\n')
            else:
                f.write('Root cause analysis not available (minor/warning severity — diagnosis skipped).\n\n')

            # 5. Repair Actions
            f.write('## 5. Repair Actions\n\n')
            if wo:
                f.write(f'- **Work Order:** {wo.get("work_order_id","?")}  \n')
                f.write(f'- **Type:** {wo.get("repair_type","?")}  \n')
                f.write(f'- **Priority:** {wo.get("priority","?")}  \n')
                assignment = wo.get('assigned_crew', wo.get('assignment', {}))
                if isinstance(assignment, dict):
                    f.write(f'- **Assigned to:** {assignment.get("lead_tech", assignment.get("team", "?"))}  \n')
                if repair:
                    f.write(f'- **Outcome:** {repair.get("outcome","?").upper()}  \n')
                    if repair.get('technician_notes'):
                        f.write(f'- **Notes:** {repair["technician_notes"]}  \n')
                f.write('\n')
            else:
                f.write('No repair action dispatched (monitoring-only or minor severity).\n\n')

            # 6. Time to Restore
            f.write('## 6. Time to Restore\n\n')
            first_alarm = fg.get('time_span', {}).get('first_alarm', '?')
            f.write(f'- **First alarm:** {first_alarm}  \n')
            f.write(f'- **Time to restore (MTTR):** {ttr}  \n\n')

            # 7. Prevention Recommendations
            f.write('## 7. Prevention Recommendations\n\n')
            recommended_repair = diag.get('recommended_repair', '')
            if 'fiber' in recommended_repair.lower() or 'fiber' in root_cause.lower():
                f.write('- Schedule OTDR inspection of all aging fiber spans (>5 years) in the affected route\n')
                f.write('- Review outside plant cable routing — verify conduit integrity\n')
                f.write('- Consider redundant fiber path for enterprise-tier services\n')
            elif 'bgp' in root_cause.lower() or 'bgp' in recommended_repair.lower():
                f.write('- Review BGP timer configuration — consider BFD for faster failure detection\n')
                f.write('- Implement route dampening to prevent flap-induced instability\n')
            elif 'hardware' in root_cause.lower() or 'card' in root_cause.lower():
                f.write('- Schedule proactive hardware inspection for chassis in same vintage cohort\n')
                f.write('- Ensure spare card inventory is maintained for all deployed card types\n')
            else:
                f.write('- Review alarm thresholds and escalation paths for this fault category\n')
                f.write('- Document repair procedure in field ops knowledge base\n')
            f.write('\n')

            # 8. Open Items
            f.write('## 8. Open Items\n\n')
            if verify_verdict != 'pass' and repair_outcome != 'not-attempted':
                f.write(f'- [ ] **OPEN:** Fault {fg_id} not fully resolved. Follow up required.\n')
            if repair.get('remaining_issue'):
                f.write(f'- [ ] {repair["remaining_issue"]}\n')
            f.write('- [ ] Update network element maintenance log\n')
            f.write('- [ ] File insurance claim if third-party infrastructure damage (fiber cut cases)\n')
            f.write('\n---\n')
            f.write(f'*Report generated by network-fault-manager pipeline on {today}*\n')

        print(f'Written: {report_path}')

print(f'\nAll RCA reports written to reports/')
PYEOF
