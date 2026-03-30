#!/usr/bin/env bash
# simulate-repair.sh
# Simulates repair execution with realistic outcomes.
# Reads data/work-orders.json and writes data/repair-results.json.
# Outcomes: success (70%), partial (20%), failed (10%) — weighted random.

set -euo pipefail

WORK_ORDERS_FILE="data/work-orders.json"
REPAIR_RESULTS_FILE="data/repair-results.json"

if [[ ! -f "$WORK_ORDERS_FILE" ]]; then
  echo "ERROR: data/work-orders.json not found. Run dispatch-repair phase first."
  exit 1
fi

# Count work orders
WO_COUNT=$(python3 -c "
import json
with open('$WORK_ORDERS_FILE') as f:
    data = json.load(f)
if isinstance(data, list):
    print(len(data))
else:
    print(len(data.get('work_orders', [])))
" 2>/dev/null || echo 0)

echo "Processing $WO_COUNT work orders..."

# Generate repair results with weighted random outcomes
python3 << 'PYEOF'
import json
import random
import datetime

random.seed(42)  # Deterministic for testing — remove for true randomness

with open('data/work-orders.json') as f:
    raw = json.load(f)

# Handle both array and object shapes
if isinstance(raw, list):
    work_orders = raw
else:
    work_orders = raw.get('work_orders', raw.get('items', []))

now = datetime.datetime.utcnow()
results = []

for wo in work_orders:
    wo_id = wo.get('work_order_id', 'WO-UNKNOWN')
    fg_id = wo.get('fault_group_id', 'FG-UNKNOWN')
    repair_type = wo.get('repair_type', 'remote-fix')
    priority = wo.get('priority', 'P3-minor')

    # Weighted outcome: critical/major faults succeed more often (crew motivation)
    if 'P1' in priority or 'P2' in priority:
        weights = [0.80, 0.15, 0.05]   # success, partial, failed
    else:
        weights = [0.70, 0.20, 0.10]

    outcome = random.choices(['success', 'partial', 'failed'], weights=weights)[0]

    # Simulate realistic repair durations
    if repair_type == 'remote-fix':
        duration_minutes = random.randint(15, 45)
    else:
        duration_minutes = random.randint(60, 240)  # Field dispatch takes longer

    completed_at = (now + datetime.timedelta(minutes=duration_minutes)).strftime('%Y-%m-%dT%H:%M:%SZ')

    result = {
        'work_order_id': wo_id,
        'fault_group_id': fg_id,
        'repair_type': repair_type,
        'outcome': outcome,
        'completed_at': completed_at,
        'duration_minutes': duration_minutes
    }

    if outcome == 'success':
        result['notes'] = f'Repair completed successfully. Root cause resolved. All alarms expected to clear within 5 minutes.'
        result['alarms_cleared'] = True
        result['technician_notes'] = (
            'Fiber splice completed successfully' if repair_type == 'field-dispatch'
            else 'Remote fix applied. Configuration verified. Service restored.'
        )
    elif outcome == 'partial':
        result['notes'] = 'Partial repair completed. Primary fault resolved but one secondary issue remains.'
        result['alarms_cleared'] = False
        result['remaining_issue'] = 'Secondary interface error counters still incrementing — may need SFP replacement'
        result['technician_notes'] = 'Fiber spliced but connector quality marginal. Recommend SFP replacement at next opportunity.'
    else:
        result['notes'] = 'Repair attempt FAILED. Fault condition persists.'
        result['alarms_cleared'] = False
        result['failure_reason'] = (
            'Access denied — locked equipment room. Awaiting facilities key.' if repair_type == 'field-dispatch'
            else 'Remote login failed — credentials expired. NOC team cannot access device.'
        )
        result['next_action'] = 'Escalate to shift lead. Alternate repair path required.'

    results.append(result)
    print(f"  {wo_id}: {outcome.upper()} ({duration_minutes} min)")

with open('data/repair-results.json', 'w') as f:
    json.dump(results, f, indent=2)

success_count = sum(1 for r in results if r['outcome'] == 'success')
print(f"\nRepair simulation complete: {success_count}/{len(results)} successful")
print(f"Results written to data/repair-results.json")
PYEOF
