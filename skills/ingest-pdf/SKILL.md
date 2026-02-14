---
name: ingest-pdf
description: >
  This skill should be used when the user uploads a Glenigan PDF export,
  asks to "import Glenigan projects", "ingest PDF", "load projects",
  "process Glenigan export", or drops a multi-project Glenigan PDF.
  Extracts all projects with strict accuracy validation and writes to SQLite.
---

# Ingest Glenigan PDF

Extract projects from a Glenigan multi-project PDF export into the SQLite database. Accuracy is paramount: fail the entire batch if extraction quality drops below 95%.

## Prerequisites — Auto-Init Guard

Before doing anything else, use the discovery function from `references/db-discovery.md`:

```python
# See references/db-discovery.md for the full find_glenigan_db() function
db_path = find_glenigan_db(workspace_folder)
if not db_path:
    # No healthy database found — run /glenigan-init automatically
    pass  # Trigger the glenigan-init command, then re-discover
```

If no database is found, **do not ask the user** — run `/glenigan-init` automatically, then proceed with ingestion. The user should never need to think about init vs ingest as separate steps.

## PDF Library Selection

Try `pdfplumber` first. If it crashes with `LookupError: unknown encoding: UTF-16BE` (common with embedded CJK fonts in Glenigan PDFs), fall back to **PyMuPDF** (`fitz`):

```python
try:
    import pdfplumber
    pdf = pdfplumber.open(pdf_path)
    pages = [(i+1, page.extract_text() or '') for i, page in enumerate(pdf.pages)]
except (LookupError, Exception) as e:
    if 'encoding' in str(e).lower() or 'UTF-16' in str(e):
        import fitz  # PyMuPDF — pip install PyMuPDF --break-system-packages
        doc = fitz.open(pdf_path)
        pages = [(i+1, doc[i].get_text() or '') for i in range(len(doc))]
    else:
        raise
```

Install fallback: `pip install PyMuPDF --break-system-packages`

## Extraction Strategy

The PDF has a predictable structure:

1. **Page 1**: Cover page. Skip. Extract `source_pdf` name and delivery date.
2. **Pages 2-N**: Index table. Parse for project_id, region, town, title, stage, value, new/updated flag.
3. **Remaining pages**: Detail pages, one per project. Parse each for full project data.

### Step 1: Parse the Index

The index is grouped by REGION headers (all caps, e.g. "WEST MIDLANDS", "LONDON"). Under each region, rows follow the pattern:

```
ID 26065152 U Dudley Light Industrial/Warehouse Pre-Tender £3,900,000
```

Extract:
- `project_id`: The 8-digit number after "ID"
- `is_new`: "N" = 1, "U" = 0 (the letter after the ID)
- `town`: First word(s) after the flag
- `title`: Description text (everything between town and stage)
- `contact_stage`: "Pre-Tender" or "Contract Awarded"
- `value_text`: The £-prefixed amount
- `region`: The current region header

Build a dictionary keyed by project_id with these index fields.

### Step 2: Parse Detail Pages

Each detail page starts with "Back to Index" and contains structured sections. Parse each page to extract:

**Header block:**
- Title + NEW/UPDATED flag + date
- Address line (first line under title)
- Full address with postcode
- Value + funding type + value basis

**Dates block:**
- Start Date, End Date, Contract Period
- Whether dates are "Calculated" or "Guideline"

**Stages block (two PDF layouts exist — handle both):**
- Layout A (53%): `S In Progress P Pre-Planning C Pre-Tender` — S/P/C markers inline with values. Split on the single-letter markers.
- Layout B (47%): `S P C` on one line, then `In Progress Detailed Plans Submitted Pre-Tender` on the next. Match against known stage values working backwards (contact stage from end, then planning stage, then project status).
- Extract: Project Status, Planning Stage, Contact Stage as separate clean values.

**Project Summary block:**
- Development Type, Floor Area, Planning Authority (with planning ref in parentheses), Units, Site Number, Storeys

**Sectors block:**
- List of sector names, identify which has "(Primary)"

**Latest Information block:**
- Date in parentheses + free text
- Extract PP-reference if present (regex: `PP-\d{7,8}`)

**Scheme Description block:**
- Everything between "Scheme Description" header and next section

**Additional Text block (optional):**
- If present, capture

**Materials block:**
- Category: items pairs, one per line

**Project Roles block:**
- Parse role blocks. Each starts with a role label like "Client / Promoter" or "Architect / Plans By"
- Extract: company name, address, phone (TEL:), email (EMAIL:), website (WEB:)
- Under each role/company, parse contact rows: Name, Position, Email, Tel, Mobile

### Step 3: Merge Index + Detail

Match detail pages to index entries by project_id. The index provides region (which detail pages don't have). The detail page provides everything else.

### Step 4: Validate

For each project, validate:
- `project_id` matches pattern `^\d{7,8}$`
- `value_text` is parseable as currency
- `title` is at least 10 characters
- `value_numeric` > 0

Count valid vs total. If valid/total < 0.95, **abort the entire import** and report which projects failed validation and why.

### Step 5: Write to SQLite

**CRITICAL: All SQLite operations must happen in `/tmp/`, then copy the final file to the workspace.** Direct writes to the workspace FUSE mount cause `disk I/O error` on commit.

```python
import uuid, shutil, sqlite3

# 1. Copy existing DB to temp (or create fresh)
tmp_path = f"/tmp/glenigan_{uuid.uuid4().hex[:8]}.db"
existing_db = find_glenigan_db(workspace_folder)  # see references/db-discovery.md
if existing_db and os.path.exists(existing_db):
    shutil.copy2(existing_db, tmp_path)
else:
    existing_db = os.path.join(workspace_folder, 'glenigan_v2.db')  # new DB
conn = sqlite3.connect(tmp_path)
conn.execute("PRAGMA journal_mode=DELETE")   # WAL fails on FUSE
conn.execute("PRAGMA synchronous=OFF")

# 2. Do ALL inserts in /tmp/
# ... inserts here ...
conn.commit()

# 3. SQL dump backup
dump_path = os.path.join(workspace_folder, 'glenigan_v2.sql')
with open(dump_path, 'w') as f:
    for line in conn.iterdump():
        f.write(line + '\n')
conn.close()

# 4. Copy back to workspace (cannot delete old .db files on FUSE — use new filename if needed)
shutil.copy2(tmp_path, existing_db)
os.remove(tmp_path)
```

**Cannot delete files on workspace mount.** If the DB filename is corrupted, use a new filename (e.g. `glenigan_v2.db`, `glenigan_v3.db`).

For each valid project:
1. Check if project_id already exists. If yes, skip (log "duplicate skipped").
2. INSERT into `projects` table.
3. INSERT into `sectors`, `materials`, `project_roles`, `contacts` using **named columns** (these tables have auto-increment `id`).
4. INSERT into `processing_log` using **named columns**.

**Named-column INSERT patterns** (required because `sectors`, `materials`, `project_roles`, `contacts`, `processing_log` all have auto-increment `id`):

```python
# WRONG — positional INSERT fails (table has 4 cols but you supply 3)
conn.execute("INSERT INTO sectors VALUES (?, ?, ?)", (pid, name, is_primary))

# RIGHT — name the columns explicitly
conn.execute(
    "INSERT INTO sectors (project_id, sector_name, is_primary) VALUES (?, ?, ?)",
    (pid, name, is_primary)
)
conn.execute(
    "INSERT INTO materials (project_id, category, items) VALUES (?, ?, ?)",
    (pid, cat, items)
)
conn.execute(
    "INSERT INTO processing_log (project_id, stage, timestamp, skill, notes) VALUES (?, ?, ?, ?, ?)",
    (pid, 'imported', now_iso, 'ingest-pdf', None)
)
```

**`processing_log` columns are:** `id, project_id, stage, timestamp, skill, notes` — NOT `status`, `started_at`, `completed_at`.

### Step 6: Report

After import, report:
- Total projects found in PDF
- Successfully imported count
- Skipped (duplicate) count
- Failed validation count (with details)
- Breakdown by region
- Breakdown by contact_stage

## Accuracy Notes

Common extraction pitfalls to handle:

**Region detection (known issue):**
- Region headers appear as ALL-CAPS lines (e.g. "SOUTH WEST", "WEST MIDLANDS", "LONDON").
- Multiple region headers can appear on the same index page with no projects between them (e.g. "SOUTH WEST" then "SOUTH EAST" on consecutive lines before any project IDs appear). The parser must track ALL region headers and assign each project to the MOST RECENT region header above it.
- Known regions: SOUTH WEST, SOUTH EAST, WEST MIDLANDS, EAST MIDLANDS, LONDON, WALES, NORTH WEST, NORTH EAST, YORKSHIRE AND THE HUMBER, EAST OF ENGLAND, SCOTLAND, NORTHERN IRELAND.
- Only 4 of 12 regions were detected in testing. Use a regex like `^(SOUTH WEST|SOUTH EAST|WEST MIDLANDS|...)$` matching against trimmed lines, not a lookahead pattern.

**Value bleed on multi-line index entries:**
- Some index entries have multi-line descriptions that wrap to the next line. The value (£amount) always appears on the SAME line as the project ID, NOT on continuation lines.
- If a line contains a £ value but no "ID \d{7,8}" pattern, it belongs to the PREVIOUS project's continuation. Do not treat it as a new entry.
- Example: project 15321175 (3000 Residential Units, £1.9B) wraps, causing its £ value to appear near the next project 26039722. Parse the value from the ID-containing line only.

**Other pitfalls:**
- "Not Available" should be stored as-is, not as NULL (except for truly missing fields)
- Phone numbers may appear as "Removed to comply with Data Protection"
- Some projects span two PDF pages (long scheme descriptions or many roles)
- Planning ref format varies: "25/00798/SCREEN", "2025/06261/PA", "254840FUL", empty "()"
- The PP-reference in latest_info_text is a different identifier from the council planning_ref
- Value parsing: strip £ and commas, parse as float
- Date parsing: Glenigan uses "dd/mm/yyyy" format, convert to ISO "yyyy-mm-dd"

## Post-Ingestion Nudge

After reporting ingestion results, **always** append a nudge. The user just imported data — momentum is high. Don't rely on the `pipeline-nudge` skill being loaded separately; run this inline:

```python
# Inline nudge — runs immediately after import, no separate skill needed
try:
    total = conn.execute("SELECT COUNT(*) FROM projects").fetchone()[0]
    classified = conn.execute("SELECT COUNT(*) FROM enrichment_classification").fetchone()[0]
    unclassified = total - classified

    if unclassified > 0:
        batch = conn.execute("""
            SELECT region, COUNT(*) as cnt, CAST(SUM(value_numeric) AS INTEGER) as tv
            FROM projects
            WHERE project_id NOT IN (SELECT project_id FROM enrichment_classification)
            GROUP BY region ORDER BY tv DESC LIMIT 1
        """).fetchone()
        region, cnt, tv = batch
        val = f"£{tv/1_000_000:.1f}M" if tv >= 1_000_000 else f"£{tv/1_000:.0f}K"
        nudge = f"> {unclassified} projects unclassified. Next: Classify {cnt} {region} projects ({val}). Say 'classify {region} projects' to start."
    else:
        nudge = "> All projects classified. Say 'enrich projects' for the next pass."
except Exception:
    nudge = "> Import complete. Say 'classify projects' to start qualification."
```

Append the nudge as a blockquote at the very end of the response. This is the one place where the nudge is guaranteed to fire because it runs in the same connection, same script, same moment.

## Database Access

Use the shared discovery function from `references/db-discovery.md` to find the database. Use the FUSE constraints from `references/fuse-constraints.md` for all SQLite operations.

## Schema Reference

Read `references/schema.md` for the complete table definitions and field descriptions before implementing extraction.
