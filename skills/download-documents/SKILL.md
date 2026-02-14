---
name: download-documents
description: >
  Retrieve planning documents from council portals via browser automation.
  Triggers on: "download documents", "get planning docs", "fetch documents
  for project", "download from portal". Uses Cowork browser tools to
  navigate planning portals and download application documents.
---

# Download Planning Documents

Browser automation skill for retrieving planning application documents from UK council portals. This is a key enrichment step — documents contain decision notices, plans, design statements, and officer reports that reveal project scope and status.

## Prerequisites

- Glenigan database must exist with projects that have `enrichment_portal` rows — use `find_glenigan_db()` from `references/db-discovery.md` (Pass 2 complete)
- Projects need either a `keyVal` (Idox direct access) or `verified_ref` + `portal_url`
- Portal must have `connectivity` = 'connected' or 'partial' in portal_registry

## Safety Rules

- **Never bypass CAPTCHAs or bot detection**
- **Never submit login forms**
- **Respect robots.txt** — if a portal blocks automated access, mark it and move on
- **Rate limit**: wait 3-5 seconds between page loads on the same portal
- **One portal at a time** — don't open multiple portal sessions

## Document Retrieval Flow

### Step 1: Select Target

```python
# Find projects with portal data and no downloaded documents
targets = c.execute("""
    SELECT p.project_id, p.title, p.planning_authority, p.planning_ref,
           ep.portal_url, ep.portal_type, ep.keyval, ep.portal_status,
           pr.csrf_required
    FROM projects p
    JOIN enrichment_portal ep ON p.project_id = ep.project_id
    JOIN portal_registry pr ON p.planning_authority = pr.authority_name
    WHERE ep.portal_status = 'CRAWLABLE'
      AND p.project_id NOT IN (
          SELECT DISTINCT project_id FROM downloaded_documents
      )
    ORDER BY p.value_numeric DESC
    LIMIT 5
""").fetchall()
```

### Step 2: Navigate to Documents Tab

**Browser tool priority:** Use Playwright MCP as primary. Fall back to Chrome MCP if Playwright is unavailable or fails.

**For Idox portals with keyVal (direct access):**

Navigate directly using `playwright_navigate`:
```
URL: {portal_base}/online-applications/applicationDetails.do?activeTab=documents&keyVal={keyval}
```

No search needed. This is the fastest path.

**For Idox portals without keyVal (search required):**

Load the `idox-portal-intelligence` skill for the full extraction sequence:

1. `playwright_navigate` to `{portal_url}/search.do?action=advanced`
2. `playwright_get_visible_html` with `selector: "form"` to detect the field name
3. `playwright_fill` the detected field with the planning ref + `playwright_click` submit
4. `playwright_evaluate` to extract keyval from result links
5. Navigate to the documents tab using the extracted keyval

**Chrome MCP fallback** (if Playwright fails):
1. Use `find()` to locate the search input
2. Use `form_input()` to set the ref — **do NOT use `type()`, it doesn't stick in Idox fields**
3. Use `find()` for the Search button, click it
4. Wait 5s, navigate to Documents tab
5. Read keyVal from the tab URL (Chrome extension blocks it in JS)

**For non-Idox portals:**
- Navigate to portal URL via Playwright
- Search for the planning reference
- Find the documents section
- If structure is unfamiliar, take a screenshot and analyze

### Step 3: List Available Documents

On the documents page, read the document list. Typical Idox layout:

```
| Date | Description | Type | Size |
| 01/02/2025 | Design and Access Statement | Application | 2.4MB |
| 01/02/2025 | Site Location Plan | Application | 500KB |
| 15/03/2025 | Decision Notice | Decision | 150KB |
```

**Document priority is CLIENT-DRIVEN. Read `config/client.json` first.**

Baresquare works with clients (e.g. CILS) to qualify Glenigan leads. Each client tells us which documents matter for their business. The client config file (`config/client.json`) contains `document_priorities` with HIGH/MEDIUM/LOW keyword lists.

```python
import json, os

config_path = os.path.join(plugin_dir, 'config', 'client.json')
with open(config_path) as f:
    client = json.load(f)

high_kw = client['document_priorities']['HIGH']['keywords']
med_kw = client['document_priorities']['MEDIUM']['keywords']
low_kw = client['document_priorities']['LOW']['keywords']

def classify_doc(description, filename):
    combined = f"{description} {filename}".lower()
    if any(kw in combined for kw in high_kw):
        return 'HIGH'
    if any(kw in combined for kw in med_kw):
        return 'MEDIUM'
    if any(kw in combined for kw in low_kw):
        return 'LOW'
    return 'SKIP'
```

**Default BizDev fallback** (always download regardless of client config):
1. **Decision Notice** — confirms if project is live or dead
2. **Design and Access Statement** — project scope, end-use, tenant/occupier info
3. **Officer Report / Committee Report** — detailed assessment, decision-maker reasoning

**Always skip:**
- Neighbour notification letters
- Admin correspondence
- Duplicate/superseded versions
- Ownership certificates, fee calculations

### Step 4: Download

**Method waterfall (ranked by reliability):**

Try each method in order. Fall through on failure. Use whichever browser tool (Playwright or Chrome MCP) is available.

| # | Method | Success Rate | When to Use |
|---|--------|-------------|-------------|
| 1 | **Playwright click + download intercept** | ~95% | Default. `playwright_click` on the doc link, Playwright handles ViewDocument redirects and session cookies automatically. |
| 2 | **Playwright evaluate (fetch API)** | ~85% | Fallback when click doesn't trigger download. `playwright_evaluate` running `fetch(url, {credentials:'include'})` in page context to get blob. |
| 3 | **Chrome MCP click** | ~90% | If Playwright unavailable. Click doc link via Chrome MCP `find()` + `left_click`. |
| 4 | **JSZip batch download** | ~80% | Efficient for 5+ docs from same portal. Fetch all as blobs in-page via `playwright_evaluate`, zip them, return base64. |
| 5 | **Direct HTTP (requests)** | ~15% | Last resort. Almost always fails due to Cloudflare/session. Only try for direct PDF URLs (no ViewDocument redirect). |

**ViewDocument redirect pattern:** Most Idox doc links are `ViewDocument.pdf` URLs that 302-redirect to the actual PDF. Browser handles this natively. Direct HTTP usually fails here because it doesn't carry the session.

**Filename sanitization:**
```python
def sanitize_filename(filename, index):
    safe = filename.replace('/', '_').replace('\\', '_')
    if not safe.lower().endswith('.pdf'):
        safe += '.pdf'
    return f"{index+1:02d}_{safe[:100]}"
```

For each priority document:
1. Try Method 1 (click). If fails, try Method 2 (fetch). If fails, log and skip.
2. Save to: `{workspace}/documents/{project_id}/{sanitized_filename}`
3. Record in DB:

```python
c.execute("""
    INSERT INTO downloaded_documents
    (project_id, document_type, filename, source_url, downloaded_at, file_size)
    VALUES (?, ?, ?, ?, ?, ?)
""", (project_id, doc_type, filename, url, now, size))
```

### Step 5: Update Portal Registry

After each portal interaction, update connectivity:

```python
# Success
c.execute("""
    UPDATE portal_registry SET
        connectivity = 'connected',
        last_success = ?,
        success_count = success_count + 1
    WHERE authority_name = ?
""", (now, authority))

# Failure
c.execute("""
    UPDATE portal_registry SET
        last_attempt = ?,
        fail_count = fail_count + 1,
        last_error = ?
    WHERE authority_name = ?
""", (now, error_msg, authority))
```

## Schema

The `downloaded_documents` table is defined in `/glenigan-init`. It includes `priority` (from client config), `download_method` (which waterfall method succeeded), and `original_name` (before sanitization).

## Batch Behavior

User can say:
- "download documents for project 26065152" — single project
- "download documents for Oxford projects" — all CRAWLABLE Oxford projects
- "download documents" — next 5 highest-value CRAWLABLE projects

Always show the user what you plan to download before starting:

```
Found 3 CRAWLABLE projects for Oxford:
1. 26065152 — Light Industrial/Warehouse (£3.9M) — 8 documents available
2. 26070881 — Office Refurbishment (£1.2M) — 5 documents available
3. 26072345 — Retail Unit (£800K) — 3 documents available

Download priority documents from all 3? (y/n)
```

## Error Handling

| Error | Action |
|-------|--------|
| 403 Forbidden | Mark portal as 'failed', log error, skip |
| CAPTCHA detected | Mark as 'partial', note CAPTCHA, skip |
| No documents tab | Screenshot page, try alternate URL patterns |
| Document link 404 | Log, continue to next document |
| Timeout | Retry once after 10s, then skip |
| Portal redesigned | Screenshot, mark 'failed' with note |

## Post-Download Nudge

After downloading, suggest reading/summarizing the documents:
> "Downloaded 12 documents for 3 projects. Say 'summarize documents for {project_id}' to extract key intel."

Always append the pipeline nudge.
