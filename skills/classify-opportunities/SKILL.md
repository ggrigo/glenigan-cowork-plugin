---
name: classify-opportunities
description: >
  Batch-classify Glenigan projects for client fit. Triggers on:
  "classify projects", "classify opportunities", "run classification",
  "Pass 1", "which projects are relevant". Writes to enrichment_classification.
---

# Classify Opportunities (Pass 1)

Batch-classify imported Glenigan projects for client fit. This is Pass 1 of the enrichment pipeline — every project gets a QUALIFIED / MAYBE / REJECTED status.

## Prerequisites

- Glenigan database must exist with imported projects (use `find_glenigan_db()` from `references/db-discovery.md`)
- Follow `references/fuse-constraints.md` for all SQLite operations
- If DB missing, auto-run `/glenigan-init` then tell user to ingest PDFs first

## Client Configuration

**All sector mappings, value thresholds, and exclusion patterns are CLIENT-DRIVEN. Read `config/client.json` first.**

Baresquare qualifies Glenigan leads on behalf of clients. The current client's profile lives in `config/client.json`. Switch clients by editing that file.

```python
import json, os

config_path = os.path.join(plugin_dir, 'config', 'client.json')
with open(config_path) as f:
    client = json.load(f)

STRONG_SECTORS = set(client['sector_relevance']['STRONG'])
GOOD_SECTORS = set(client['sector_relevance']['GOOD'])
EXCLUDED_SECTORS = set(client['sector_relevance']['EXCLUDED'])

QUALIFIED_MIN = client['value_thresholds']['qualified_min']     # e.g. 500000
MAYBE_MIN = client['value_thresholds']['maybe_min']             # e.g. 200000
BIG_UNKNOWN_MIN = client['value_thresholds']['big_unknown_min'] # e.g. 2000000
SMALL_PROJECT_CUTOFF = client['value_thresholds'].get('small_project_cutoff', 250000)

EXCLUSION_PATTERNS = client.get('exclusion_patterns', {})
EXISTING_CLIENTS = set(client.get('existing_clients', []))
SCORING = client.get('scoring', {})
```

Current client: **{client_name}** — {client_description}

## Pre-Classification Filters

Apply these BEFORE the decision tree. They catch common false positives:

### 1. Minor Alterations Filter

Auto-REJECT regardless of value or sector if title or scheme_description matches:

```python
minor_patterns = EXCLUSION_PATTERNS.get('minor_alterations', [
    "relocation of entrance", "shopfront alterations", "fascia replacement",
    "signage installation", "single room refurb", "door replacement"
])

def is_minor_alteration(title, description):
    combined = f"{title} {description}".lower()
    return any(p.lower() in combined for p in minor_patterns)
```

**Exception:** If the alteration is part of a larger refurbishment with explicit lighting/energy scope, don't reject.

### 2. Sports Outdoor Exclusion

Auto-REJECT outdoor sports pitch lighting:

```python
sports_patterns = EXCLUSION_PATTERNS.get('sports_outdoor', [
    "golf course", "tennis court", "cricket pitch",
    "athletics track", "single sports pitch"
])
```

**Exception:** Indoor sports halls, multi-storey car parks, or projects where sports pitch is part of a larger building.

### 3. Timing Filter

If start date is <3 months away AND no explicit lighting/energy scope mentioned → REJECT or deduct 20 points. Rationale: contractor already selected, too late to influence specification.

```python
from datetime import datetime, timedelta

def check_timing_risk(start_date_str, description):
    if not start_date_str:
        return False  # unknown = no penalty
    start = datetime.strptime(start_date_str, '%Y-%m-%d')
    months_away = (start - datetime.utcnow()).days / 30
    if months_away < 3:
        # Check for explicit scope
        scope_keywords = ['lighting', 'led', 'luminaire', 'solar', 'energy', 'bms']
        has_scope = any(kw in (description or '').lower() for kw in scope_keywords)
        return not has_scope  # True = timing risk
    return False
```

### 4. Small Project Filter

Projects below `small_project_cutoff` (default £250k) require EXPLICIT lighting/energy scope in the title or scheme_description to qualify. Without it → REJECT.

## Decision Tree

After pre-filters pass:

```
IF any sector matches EXCLUDED list → REJECTED
ELIF value_basis = 'Guideline' AND value_numeric < MAYBE_MIN → REJECTED (placeholder value)
ELIF is_minor_alteration(title, description) → REJECTED
ELIF is_sports_outdoor(title, description) → REJECTED
ELIF any sector matches STRONG list AND value_numeric >= QUALIFIED_MIN → QUALIFIED
ELIF any sector matches GOOD list AND value_numeric >= QUALIFIED_MIN → QUALIFIED
ELIF any sector matches STRONG list AND value_numeric < QUALIFIED_MIN → MAYBE (good fit, small)
ELIF value_numeric >= BIG_UNKNOWN_MIN AND sector is UNKNOWN → MAYBE (big enough to investigate)
ELIF existing_client_match(roles) → MAYBE (existing relationship, always worth a look)
ELSE → REJECTED
```

### Existing Client Boost

If any company in `project_roles` matches the `existing_clients` list, boost:
- Add +20 to priority score
- If would otherwise be REJECTED on value alone, upgrade to MAYBE

```python
def check_existing_client(project_id):
    roles = c.execute("SELECT company_name FROM project_roles WHERE project_id = ?", (project_id,)).fetchall()
    return any(r['company_name'] in EXISTING_CLIENTS for r in roles)
```

## Classification Methods

### Method A: Local Decision Tree (default, fast)

Apply the decision tree above directly in Python. Best for large batches (20+).

### Method B: Subagent Classification (thorough, slower)

For ambiguous projects or when the user wants deeper analysis, spawn haiku subagents via the Task tool. Best for batches of 10-15.

Read `references/prompts.md` → "Classification Prompt" for the full 5-criteria template. Each subagent evaluates: scale fit, lighting relevance, sector fit, commercial viability, timing.

```
Task tool call:
  subagent_type: "general-purpose"
  model: "haiku"
  description: "Classify project {project_id}"
  prompt: [filled template from prompts.md]
```

Spawn independent subagents in parallel within a single message for speed.

**When to use Method B:** When there are fewer than 15 projects, or the user asks for "thorough classification" or "deep classify".

## Sector-to-Tier Mapping

Glenigan sector names don't always match config tier names directly:

| Glenigan Sector | Maps To | Tier |
|----------------|---------|------|
| Warehousing/Storage, Light Industrial, Distribution | Industrial | STRONG |
| Indoor Play Areas, Leisure, Sports Halls | Leisure/Sports | STRONG |
| Hospitals, Medical Centres, Healthcare | Healthcare | STRONG |
| Council, Government, Public Buildings | Public Sector | STRONG |
| Colleges, Schools, Universities | Education | GOOD |
| Office Buildings, Commercial | Commercial | GOOD |
| Shops, Retail | Retail | GOOD |
| Community Centres | Community | GOOD |
| Pubs/Wine Bars, Cafes, Restaurants | Hospitality | GOOD or EXCLUDED (per config) |
| Hotels | Hospitality | GOOD or EXCLUDED (per config) |
| Kindergartens/Nurseries | Education | GOOD |

When the sector name is ambiguous, classify based on scheme_description.

## Confidence Score

The classification confidence (0.0-1.0):
- 0.9+ → sector exactly matches, value is high, description confirms
- 0.7-0.9 → sector matches but value is borderline, or description is ambiguous
- 0.5-0.7 → inferred from description keywords, no clear sector match
- < 0.5 → guesswork based on title alone

## Reasoning

One sentence explaining the classification. Examples:
- "Retail warehouse development with Guideline £13K value — excluded on value."
- "£3.9M industrial/warehouse in West Midlands — strong logistics vertical."
- "Minor shopfront alteration — rejected as minor works."
- "£500K office refurb starting in 2 months with no lighting scope — timing risk, rejected."

## Scoring (for prioritization)

After classification, calculate a preliminary priority score for QUALIFIED and MAYBE projects:

| Factor | Logic | Points |
|--------|-------|--------|
| Start Date | 0-1mo: 30, 1-3mo: 27, 3-6mo: 21, 6-12mo: 15, 12-18mo: 12, 18+mo: 9, unknown: 15 | 0-30 |
| Vertical | STRONG: +25, GOOD: +10, EXCLUDED: n/a | 0-25 |
| Value | 5 points per £100k (capped at 50) | 0-50 |
| Existing Client | Match in client list: +20 | 0-20 |

Store in `enrichment_scoring` after all passes complete. The score gets updated as enrichment progresses (second_pass_status adds/subtracts points).

## Batch Processing

```python
import sqlite3, json, uuid, shutil, os
from datetime import datetime

# See references/db-discovery.md and references/fuse-constraints.md
db_path = find_glenigan_db(workspace)
tmp_path = f'/tmp/glenigan_{uuid.uuid4().hex[:8]}.db'
shutil.copy2(db_path, tmp_path)
conn = sqlite3.connect(tmp_path)
conn.execute("PRAGMA journal_mode=DELETE")
conn.execute("PRAGMA synchronous=OFF")
conn.row_factory = sqlite3.Row
c = conn.cursor()

# Find unclassified projects
unclassified = c.execute("""
    SELECT p.project_id, p.title, p.scheme_description, p.value_numeric,
           p.value_basis, p.development_type, p.region, p.start_date,
           GROUP_CONCAT(s.sector_name, '|') as sectors
    FROM projects p
    LEFT JOIN sectors s ON p.project_id = s.project_id
    WHERE p.project_id NOT IN (SELECT project_id FROM enrichment_classification)
    GROUP BY p.project_id
    ORDER BY p.value_numeric DESC
""").fetchall()

BATCH_SIZE = 20
batch = unclassified[:BATCH_SIZE]
```

Present to user as a table:

```
| # | ID | Title | Value | Sectors | Status | Vertical | Confidence | Reasoning |
```

**Ask user to confirm before writing.** Then INSERT:

```python
now = datetime.utcnow().isoformat() + 'Z'
for result in confirmed_results:
    c.execute("""
        INSERT INTO enrichment_classification
        (project_id, status, vertical, reasoning, confidence, enriched_at, enriched_by)
        VALUES (?, ?, ?, ?, ?, ?, 'classify-opportunities')
    """, (result['project_id'], result['status'], result['vertical'],
          result['reasoning'], result['confidence'], now))

    c.execute("""
        INSERT INTO processing_log (project_id, stage, timestamp, skill, notes)
        VALUES (?, 'classified', ?, 'classify-opportunities', ?)
    """, (result['project_id'], now, f"{result['status']} ({result['vertical']})"))

conn.commit()
```

Then copy back AND create SQL dump (see `references/fuse-constraints.md`):
```python
# SQL dump first (while connection is open)
dump_path = db_path.replace('.db', '.sql')
with open(dump_path, 'w') as f:
    for line in conn.iterdump():
        f.write(line + '\n')
conn.close()

# Copy back to workspace
shutil.copy2(tmp_path, db_path)
os.remove(tmp_path)
```

## User Interaction Flow

1. Report: "{n} unclassified projects found. Processing batch of {batch_size}..."
2. Show classification table for the batch
3. Ask: "Approve these {batch_size} classifications? (y/n/edit)"
4. If approved, write to DB
5. Report: "{n} classified. {remaining} remaining."
6. **Append nudge** — either "Continue classifying?" or move to Pass 2 if done

## Region-Filtered Classification

User can say "classify London projects" or "classify West Midlands":

```python
unclassified = c.execute("""
    SELECT ... FROM projects p
    WHERE p.region = ? AND p.project_id NOT IN (SELECT project_id FROM enrichment_classification)
    ...
""", (region.upper(),)).fetchall()
```

## Post-Classification Nudge

Always end with the pipeline nudge. If classification is complete, suggest Pass 2 (portal discovery).
