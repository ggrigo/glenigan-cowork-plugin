---
name: enrich-project
description: >
  This skill should be used when the user asks to "enrich projects",
  "find planning portal", "research project", "look up planning reference",
  "check portal", "qualify leads", or wants to add intelligence to
  imported Glenigan projects. Performs progressive enrichment passes on
  projects in the SQLite database.
---

# Enrich Glenigan Project

Progressive enrichment skill that adds intelligence to imported projects. Operates in passes, each independent. A project can be partially enriched and still useful.

## Prerequisites

- Glenigan database must exist with imported projects (use `find_glenigan_db()` from `references/db-discovery.md`)
- Follow `references/fuse-constraints.md` for all SQLite operations
- Read current enrichment state before starting (don't re-enrich what's already done)

## Enrichment Passes

### Pass 1: Classification

**Delegate to the `classify-opportunities` skill.** Do not reimplement classification here.

That skill reads sector mappings and value thresholds from `config/client.json` (not hardcoded), processes in batches of 20, asks the user for confirmation, and writes to `enrichment_classification`.

If the user says "enrich projects" and Pass 1 is incomplete, load and run the `classify-opportunities` skill first, then proceed to Pass 2.

### Pass 2: Portal Discovery & Keyval Extraction

For QUALIFIED or MAYBE projects without an `enrichment_portal` row, find the planning portal and extract the keyval.

**Pre-check: Pretrained keyval cache.**
Before any browser work, check the `portal_keyvals` table for known keyvals:
```sql
SELECT keyval, status, authority_name FROM portal_keyvals WHERE planning_ref = ?
```
Three outcomes: (1) `status='found'` → use keyval directly, skip portal crawl entirely. (2) `status='not_found'` → ref doesn't exist on portal, mark UNMAPPABLE. (3) `status='portal_error'` → authority is known-broken, check if still down or retry. The pretrained cache covers 107 refs across 68 authorities and eliminates most live extraction.

**Browser tool check (run before any portal work):**

Before starting Pass 2, verify that at least one browser tool is available. Try calling `playwright_navigate` with the URL `about:blank`. If it fails with a tool-not-found error, check if Chrome MCP tools (`find`, `navigate`) are available instead. If neither is connected, stop Pass 2 and tell the user:

> "Pass 2 requires browser automation. Connect the Playwright MCP server or enable Claude in Chrome, then retry."

Do not attempt HTTP-only extraction (idox-extractor) as the primary path — its success rate is too low to be useful at scale.

**Prioritization via portal_registry connectivity:**

Before picking which projects to enrich, query `v_enrichment_queue` — it ranks projects by portal connectivity status. Connected portals first (we know we can get data), then untested, then failed. This maximizes yield per enrichment cycle.

```sql
-- Next batch to enrich: projects on connected portals first
SELECT project_id, planning_authority, planning_ref, connectivity, portal_url
FROM v_enrichment_queue
WHERE planning_ref IS NOT NULL
LIMIT 10;
```

**Group by authority first.** Once a portal is verified for one project, all other projects at the same authority reuse it. Don't rediscover the same portal per project.

#### Step 1: Resolve Portal URL

Check `portal_registry` for the project's `planning_authority`. If connectivity = 'connected', use the stored `portal_url` directly — skip to Step 3.

If untested or not in registry, discover the portal. Load the `idox-portal-intelligence` skill and read `references/portal-registry.md` for known URLs. If the authority is listed there, use the verified URL.

If the authority is not in any registry, discover via browser:
- Google: `"{planning_authority}" council planning applications search`
- Click the council's own page (first result)
- Find "Search applications" link — that's the portal URL
- **Never guess the URL.** Subdomains vary (`publicaccess.`, `planning.`, `pa.`, `pam.`) and paths vary (`/online-applications/`, `/publicaccess/`)

#### Step 2: Identify Portal Type

From the verified URL:
- Contains `online-applications` or `publicaccess` + Idox footer → **Idox**
- Contains `Northgate/PlanningExplorer` → Northgate
- Contains `planit` → PlanIt
- Contains `.site.com` or `Arcus_BE` → Arcus
- None of the above → mark as 'other'

**For Idox portals → use the `idox-portal-intelligence` skill for extraction (Steps 3-5).**

#### Step 3: Search for Planning Reference (Idox — Playwright MCP)

**Primary method: Playwright MCP (4 tool calls, 90%+ success rate).**

Load the `idox-portal-intelligence` skill for the full extraction sequence. In summary:

1. **Navigate** to `{portal_url}/search.do?action=advanced` using `playwright_navigate`
2. **Detect field pattern** using `playwright_get_visible_html` with `selector: "form"`, `cleanHtml: true`. Check for field names in order:
   - `searchCriteria.reference` (25% of portals)
   - `caseReference` (35% of portals)
   - `searchCriteria.simpleSearchString` (fallback)
   - `applicationReference` (rare)
3. **Fill and submit** using `playwright_fill` + `playwright_click` on `input[type="submit"][value*="Search"]`
4. **Extract keyval** using `playwright_evaluate`:
   ```javascript
   const el = document.querySelector('a[href*="activeTab=summary"]');
   el ? el.getAttribute('href').match(/Val=([A-Z0-9]+)/)[1] : null;
   ```
   Alternative: check URL bar for single-result redirect (`window.location.href.match(/keyVal=([A-Z0-9]+)/)`)

**Rate limiting:** Wait 2s between searches. Westminster and some London boroughs need 3-5s delays.

#### Step 3 Fallback A: Chrome MCP (8 tool calls, 90%+ success)

If Playwright fails (CAPTCHAs, dynamic JS forms), fall back to Chrome MCP:
1. Use `find()` to locate the search input
2. Use `form_input()` to set the ref value — **do NOT use `type()`, it doesn't stick in Idox fields**
3. Use `find()` for the Search button, click it
4. Wait 5 seconds, check tab title
5. Click "Documents tab" to get the keyVal from the URL
6. **Chrome extension blocks keyVal in JavaScript** — read it from the tab URL context instead

#### Step 3 Fallback B: Python idox-extractor (~15% success)

If both browser methods fail, use the `idox-extractor` skill. This handles CSRF tokens via `requests.Session` + BeautifulSoup. Only works on portals without Cloudflare.

#### Step 4: Log Connectivity to portal_registry

Every attempt feeds back into the registry. This is critical for future runs:

```sql
-- On success:
UPDATE portal_registry SET
    connectivity = 'connected',
    last_attempt = '{now}',
    last_success = '{now}',
    success_count = success_count + 1,
    portal_url = '{url}',
    portal_type = '{type}',
    capabilities = '{json}'
WHERE authority_name = '{authority}';

-- If authority not in registry yet:
INSERT INTO portal_registry (authority_name, portal_url, portal_type, connectivity, last_attempt, last_success, success_count)
VALUES ('{authority}', '{url}', '{type}', 'connected', '{now}', '{now}', 1);

-- On partial (portal found but search blocked):
UPDATE portal_registry SET
    connectivity = 'partial',
    last_attempt = '{now}',
    portal_url = '{url}',
    portal_type = '{type}',
    last_error = '{error}'
WHERE authority_name = '{authority}';

-- On failure:
UPDATE portal_registry SET
    connectivity = 'failed',
    last_attempt = '{now}',
    fail_count = fail_count + 1,
    last_error = '{error}'
WHERE authority_name = '{authority}';
```

#### Step 5: Write enrichment_portal Row

Status values:
- **CRAWLABLE**: portal found, search works, keyval obtained
- **ADVANCED_CRAWLING**: portal found but needs CSRF or special handling
- **UNMAPPABLE**: couldn't find or access the portal

```python
from datetime import datetime
now = datetime.utcnow().isoformat() + 'Z'

c.execute("""
    INSERT OR REPLACE INTO enrichment_portal
    (project_id, portal_status, portal_url, portal_type, keyval,
     verified_ref, csrf_required, enriched_at, enriched_by)
    VALUES (?, ?, ?, ?, ?, ?, ?, ?, 'enrich-project')
""", (project_id, status, portal_url, portal_type, keyval,
      planning_ref, csrf_required, now))
```

**Important constraints:**
- Do NOT attempt to bypass anti-bot measures
- If a portal blocks access, mark as ADVANCED_CRAWLING and move on
- Log the portal URL and type even if search fails (partial intel has value)
- Cookie banners: always "Allow all" (client preference)

### Pass 3: Web Research

For QUALIFIED projects without an `enrichment_web` row, perform web research.

1. Search for: `"{planning_ref}" {town}` or `"{title}" {town} planning`
2. Look for: council planning portal pages, local news articles, developer websites, construction trade press
3. Generate a concise summary (max 500 words) of what was found
4. Assess second_pass_status:
   - UPGRADED: web evidence suggests bigger/better opportunity than PDF indicated
   - CONFIRMED: web evidence matches PDF data
   - DOWNGRADED: web evidence suggests project is stalled, cancelled, or less promising
5. Store source URLs as JSON array
6. INSERT into enrichment_web

### Pass 4: Contact Assessment

For QUALIFIED projects without an `enrichment_contacts` row, assess contact quality.

1. Read the project's contacts from the contacts table
2. For the architect/primary contact:
   - HIGH quality: has email + phone, company has website, position is senior
   - MEDIUM quality: has email or phone, some data available
   - LOW quality: mostly "Not Available" or "Removed to comply with Data Protection"
3. Optionally search LinkedIn for key contacts (name + company)
4. Recommend outreach action: PHONE (if phone available), EMAIL (if email available), LINKEDIN (if neither)
5. INSERT into enrichment_contacts

### Pass 5: Document Analysis

**Delegate to the `analyze-documents` skill.** Runs after `download-documents` has retrieved planning PDFs.

For each project with downloaded but unanalyzed documents in `downloaded_documents`, extract structured data: floor area, development type, energy targets, lighting scope mentions, M&E scope, and key contacts not in the Glenigan data.

Findings are stored in `downloaded_documents.content_summary` and significant discoveries (explicit lighting scope, energy targets) are logged as `crm_notes`.

If no documents have been downloaded yet, skip this pass silently.

### Pass 6: Contact Profiling

**Delegate to the `profile-contacts` skill.** Runs as the final enrichment pass.

Two parts:
- **Part A — Architect Profiling:** For qualified projects without `enrichment_contacts` rows, spawn haiku subagents (batches of 5-10) to web-search each architect. Assesses email quality (HIGH/MEDIUM/LOW), phone quality (HIGH/MEDIUM/LOW), and recommends outreach action.
- **Part B — Consultant Competitive Analysis:** For projects with M&E, lighting, energy, or sustainability consultants, classify each as COMPETITOR, PARTNER, or IRRELEVANT relative to the client's services.

Read `references/prompts.md` for the subagent prompt templates used by this pass.

### Scoring

After all enrichment passes are complete (or after any pass that changes classification or enrichment data), run the scoring logic from `classify-opportunities` to update `enrichment_scoring`. Scoring factors: start date proximity, vertical tier, project value, second pass status, and existing client boost.

## User Interaction

When enriching, always:
- Tell the user which pass you're running and how many projects
- Show progress as you go
- Ask for confirmation before writing classification results (Pass 1)
- Report what was found/not found for portal discovery (Pass 2)
- Summarize web research findings (Pass 3)

## Batch Behavior

The user may ask to enrich:
- A single project: "enrich project 26065152"
- All un-enriched projects: "enrich all projects"
- A filtered set: "enrich qualified projects" or "enrich London projects"

Query the database to find the target set, check which enrichment passes are missing, and run only the missing passes.

## Post-Enrichment Nudge

After completing any enrichment pass, **always** append the next nudge using the `pipeline-nudge` skill logic. Each pass completion naturally leads to the next — keep the chain going.

## Full Pipeline Sequence

```
PDF Import
  → Pass 1: Classify (classify-opportunities)
  → Pass 2: Portal/Keyval (idox-portal-intelligence)
  → Pass 3: Web Research
  → Pass 4: Contact Assessment (quick, from PDF data)
  → Download Documents (download-documents)
  → Pass 5: Document Analysis (analyze-documents)
  → Pass 6: Contact Profiling (profile-contacts, subagent)
  → Score
  → Report (glenigan-report)
  → CRM (glenigan-crm)
```
