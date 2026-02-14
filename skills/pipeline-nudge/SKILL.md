---
name: pipeline-nudge
description: >
  Async enrichment nudge. Emulates a cron job by generating a contextual
  "next best action" suggestion every time Cowork interacts with the
  Glenigan pipeline. Triggered automatically at the end of /glenigan-pipeline,
  after PDF ingestion, and after each enrichment pass. Can also be called
  directly: "what should I do next", "nudge", "next action".
---

# Pipeline Nudge

Generate a short, specific, actionable enrichment suggestion based on current DB state. This is the async heartbeat of the pipeline — since Cowork can't run cron jobs, every interaction is an opportunity to push the pipeline forward.

## Design Principle

Every nudge must be:
1. **Specific** — not "enrich some projects" but "Classify 15 West Midlands industrial projects worth £23M"
2. **Actionable** — the user can say "yes, do it" and Cowork knows exactly what to run
3. **Value-anchored** — always show the £ value at stake to create urgency
4. **One thing** — never suggest two actions. Pick the single highest-impact next step.

## How to Generate the Nudge

Use the discovery function from `references/db-discovery.md` to find the database, then query it:

```python
import sqlite3, json, os

# DB discovery — don't hardcode glenigan.db (may be glenigan_v2.db, etc.)
# See references/db-discovery.md for the full find_glenigan_db() function
db_path = find_glenigan_db(workspace_folder)
if not db_path:
    print("> Upload a Glenigan PDF export to get started.")
    return
conn = sqlite3.connect(db_path)
conn.row_factory = sqlite3.Row
c = conn.cursor()

# Counts for each enrichment pass
total = c.execute("SELECT COUNT(*) FROM projects").fetchone()[0]
classified = c.execute("SELECT COUNT(*) FROM enrichment_classification").fetchone()[0]
qualified = c.execute("SELECT COUNT(*) FROM enrichment_classification WHERE status='QUALIFIED'").fetchone()[0]
maybe = c.execute("SELECT COUNT(*) FROM enrichment_classification WHERE status='MAYBE'").fetchone()[0]
portal_done = c.execute("SELECT COUNT(*) FROM enrichment_portal").fetchone()[0]
web_done = c.execute("SELECT COUNT(*) FROM enrichment_web").fetchone()[0]
contacts_done = c.execute("SELECT COUNT(*) FROM enrichment_contacts").fetchone()[0]
scored = c.execute("SELECT COUNT(*) FROM enrichment_scoring").fetchone()[0]

# What needs doing?
unclassified = total - classified
needs_portal = qualified + maybe - portal_done
needs_web = qualified - web_done
needs_contacts = qualified - contacts_done
needs_scoring = qualified - scored
```

## Nudge Priority Waterfall

Work through this in order. The first match wins:

### Priority 0: No database
If `find_glenigan_db()` returns None → nudge is: "Upload a Glenigan PDF export to get started."

### Priority 1: Unclassified projects (Pass 1)
If unclassified > 0:

```python
# Find the richest unclassified batch
batch = c.execute("""
    SELECT region, COUNT(*) as cnt, CAST(SUM(value_numeric) AS INTEGER) as total_value
    FROM projects
    WHERE project_id NOT IN (SELECT project_id FROM enrichment_classification)
    GROUP BY region
    ORDER BY total_value DESC
    LIMIT 1
""").fetchone()
```

Nudge: `"⚡ {unclassified} projects unclassified. Next: Classify {batch.cnt} {batch.region} projects (£{format_value(batch.total_value)}). Say 'classify {batch.region} projects' to start."`

### Priority 2: Portal discovery (Pass 2)
If needs_portal > 0:

```python
# Find the best portal target: connected authority with most unprocessed projects
best_portal = c.execute("""
    SELECT planning_authority, connectivity, COUNT(*) as cnt,
           CAST(SUM(value_numeric) AS INTEGER) as total_value
    FROM v_enrichment_queue
    WHERE planning_ref IS NOT NULL
    GROUP BY planning_authority
    ORDER BY
        CASE WHEN connectivity='connected' THEN 1
             WHEN connectivity='untested' THEN 2
             ELSE 3 END,
        total_value DESC
    LIMIT 1
""").fetchone()
```

Nudge: `"🔍 {needs_portal} projects need portal discovery. Next: Check {best_portal.planning_authority} portal — {best_portal.cnt} projects worth £{format_value(best_portal.total_value)}. Say 'enrich portals for {best_portal.planning_authority}' to start."`

### Priority 3: Web research (Pass 3)
If needs_web > 0:

```python
best_web = c.execute("""
    SELECT p.region, COUNT(*) as cnt, CAST(SUM(p.value_numeric) AS INTEGER) as total_value
    FROM projects p
    JOIN enrichment_classification ec ON p.project_id = ec.project_id
    WHERE ec.status = 'QUALIFIED'
      AND p.project_id NOT IN (SELECT project_id FROM enrichment_web)
    GROUP BY p.region
    ORDER BY total_value DESC
    LIMIT 1
""").fetchone()
```

Nudge: `"🌐 {needs_web} qualified projects need web research. Next: Research {best_web.cnt} {best_web.region} projects (£{format_value(best_web.total_value)}). Say 'research {best_web.region} projects' to start."`

### Priority 4: Contact assessment (Pass 4)
If needs_contacts > 0:

Nudge: `"👤 {needs_contacts} qualified projects need contact assessment. Say 'assess contacts' to start."`

### Priority 5: Scoring
If needs_scoring > 0:

Nudge: `"📊 {needs_scoring} projects ready for priority scoring. Say 'score projects' to finalize the pipeline."`

### Priority 6: CRM actions
All enrichment passes done. Check CRM state:

```python
deals_total = c.execute("SELECT COUNT(*) FROM crm_deals WHERE stage NOT IN ('won','lost','parked')").fetchone()[0]
undealed = c.execute("""
    SELECT COUNT(*) FROM enrichment_classification ec
    WHERE ec.status = 'QUALIFIED'
      AND ec.project_id NOT IN (SELECT project_id FROM crm_deals)
""").fetchone()[0]
overdue = c.execute("SELECT COUNT(*) FROM v_crm_overdue").fetchone()[0]
today_actions = c.execute("SELECT COUNT(*) FROM v_crm_today").fetchone()[0]
```

**6a. Qualified projects not in CRM:**
If undealed > 0:
Nudge: `"📋 {undealed} qualified projects not yet in CRM. Say 'add qualified to CRM' to create deals."`

**6b. Overdue follow-ups:**
If overdue > 0:
Nudge: `"⏰ {overdue} overdue follow-ups. Say '/glenigan-crm overdue' to see them."`

**6c. Today's actions:**
If today_actions > 0:
Nudge: `"📞 {today_actions} actions due today. Say '/glenigan-crm today' to see them."`

**6d. Pipeline healthy:**
Nudge: `"✅ {deals_total} active deals in pipeline. Say '/glenigan-crm' for full view."`

## Value Formatting

```python
def format_value(v):
    if v >= 1_000_000:
        return f"£{v/1_000_000:.1f}M"
    elif v >= 1_000:
        return f"£{v/1_000:.0f}K"
    else:
        return f"£{v:.0f}"
```

## Output Format

The nudge is always a single line, rendered as a blockquote at the very end of the response:

```
> ⚡ 296 projects unclassified. Next: Classify 45 WEST MIDLANDS projects (£12.3M). Say "classify West Midlands projects" to start.
```

## Integration Points

This nudge MUST appear at the end of:
1. Every `/glenigan-pipeline` response
2. Every `ingest-pdf` completion message
3. Every `enrich-project` pass completion
4. Every `/glenigan-crm` response
5. Direct calls: "what should I do next", "nudge", "next action", "pipeline status"

The nudge query is lightweight (< 50ms) and should never be skipped.
