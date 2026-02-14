---
description: Generate an HTML lead qualification report from the pipeline database
allowed-tools: Bash, Read, Write
argument-hint: "[all | qualified | region <name>]"
---

Generate a standalone HTML report from the Glenigan pipeline database. The report assembles all enrichment data into a visual, shareable document.

Read the `profile-contacts` and `pipeline-nudge` skills for context on contact quality and scoring.

## Prerequisites

- Glenigan database must exist with classified projects (use `find_glenigan_db()` from `references/db-discovery.md`)
- Best run after all enrichment passes are complete, but works with partial data

## Usage

- `/glenigan-report` or `/glenigan-report all` → Full report, all qualified + maybe projects
- `/glenigan-report qualified` → Only QUALIFIED projects
- `/glenigan-report region London` → Filter by region

## Report Structure

Generate a single standalone HTML file with inline CSS (no external dependencies). Build it with Python string formatting or f-strings.

### 1. Header

Company name (from `config/client.json`), source PDF count, generation date, pipeline version.

### 2. Summary Grid

```
Total projects: {n} | With value: {n} | Qualified: {n} | Maybe: {n} | Rejected: {n}
Portal coverage: {n} crawlable | {n} unmapped | {n} no ref
Enrichment: {n} web-enriched | {n} documents downloaded | {n} contacts profiled
```

### 3. Ranked Project Cards

One card per qualified/maybe project, sorted by priority score descending. Each card contains:

- **Rank badge + score** (colour-coded: green >80, amber 40-80, red <40)
- **Classification + second pass badges** (QUALIFIED/MAYBE, UPGRADED/CONFIRMED/DOWNGRADED)
- **Info grid:** value, location, start date, sectors, floor area, planning ref, authority
- **Scheme description** (collapsible if long)
- **Enrichment summary** (highlighted block, from enrichment_web)
- **Document analysis** (if analyze-documents has run)
- **Contact cards** with quality flags (HIGH=green, MEDIUM=amber, LOW=red)
- **Consultant profiles** (if profile-contacts Part B has run)
- **Recommended action box**
- **Score breakdown** (start date + vertical + value + second_pass + existing_client)

### 4. Rejected Projects Table

Compact table: ID, description, value, town, rejection reason. No cards.

### 5. Maybe Projects Table (unenriched)

For MAYBE projects that weren't enriched: rank, ID, description, value, town, preliminary score.

## Data Queries

```python
import sqlite3, json, os
from datetime import datetime

workspace = '{workspace}'
db_path = find_glenigan_db(workspace)  # See references/db-discovery.md
conn = sqlite3.connect(db_path)
conn.row_factory = sqlite3.Row

# All enriched projects with full data
projects = conn.execute("""
    SELECT p.*, ec.status, ec.vertical, ec.reasoning, ec.confidence,
           ep.portal_status, ep.portal_url, ep.keyval,
           ew.summary as web_summary, ew.second_pass_status, ew.sources,
           econ.architect_quality, econ.outreach_action,
           es.priority_score, es.rank
    FROM projects p
    LEFT JOIN enrichment_classification ec ON p.project_id = ec.project_id
    LEFT JOIN enrichment_portal ep ON p.project_id = ep.project_id
    LEFT JOIN enrichment_web ew ON p.project_id = ew.project_id
    LEFT JOIN enrichment_contacts econ ON p.project_id = econ.project_id
    LEFT JOIN enrichment_scoring es ON p.project_id = es.project_id
    WHERE ec.status IS NOT NULL
    ORDER BY es.priority_score DESC NULLS LAST, p.value_numeric DESC
""").fetchall()

# Contacts per project
for p in projects:
    contacts = conn.execute("""
        SELECT pr.role_type, pr.company_name, pr.phone, pr.email, pr.website,
               c.name, c.position, c.email as contact_email, c.phone as contact_phone
        FROM project_roles pr
        LEFT JOIN contacts c ON pr.id = c.role_id
        WHERE pr.project_id = ?
    """, (p['project_id'],)).fetchall()
```

## Design Notes

- Use a clean card-based layout
- Green for QUALIFIED/UPGRADED, amber for MAYBE/CONFIRMED, red for REJECTED/DOWNGRADED
- Contact quality: green for HIGH, amber for MEDIUM, red for LOW
- Score breakdown as a horizontal bar chart (CSS only)
- Responsive: readable on desktop and tablet
- Total file size should stay under 500KB

## Output

Save to `{workspace}/reports/leads_report_{timestamp}.html`.

Report the file path and key stats: total projects, qualified count, top 3 by score.

## Post-Report Nudge

Always append the pipeline nudge.
