---
name: idox-portal-intelligence
description: >
  This skill should be used when the user asks to "extract keyval", "find keyval",
  "look up planning portal", "search Idox", "get planning documents", "portal lookup",
  or needs to access UK council planning portals programmatically. Covers Idox portal
  search patterns, Cloudflare bypass via Playwright, keyval extraction, field detection,
  and portal-specific configurations for 96+ UK authorities.
version: 0.2.0
---

# Idox Portal Intelligence

Extract keyvals from UK council Idox planning portals using Playwright MCP browser automation. Keyvals are permanent 10-14 character alphanumeric identifiers (e.g., `T8G0ERDMGOW00`) that provide direct access to planning application documents, contacts, and details.

## Why Playwright MCP

Benchmark results from live testing (February 2026):

| Method | Tool Calls | Success Rate | Notes |
|--------|-----------|-------------|-------|
| Playwright MCP | 4 | 90%+ | navigate, fill, click, evaluate |
| Chrome MCP step-by-step | 8 | 90%+ | Double the calls, screenshot/a11y overhead |
| Python requests (idox-extractor) | 1 | ~15% | Only works without Cloudflare; handles CSRF |
| JS fetch() in browser | 1 | ~25% | Cloudflare blocks search POST endpoints |

**Use Playwright MCP as the primary extraction method.** Fall back to Chrome MCP only for portals requiring visual interaction (CAPTCHAs). Use the Python `idox-extractor` skill only when Playwright is unavailable.

## Pretrained Keyval Cache

**Before any portal crawl, check the local cache first:**

```python
import json, os

cache_path = os.path.join(skill_dir, 'references', 'keyval-cache.json')
if os.path.exists(cache_path):
    with open(cache_path) as f:
        cache = json.load(f)

    # Direct lookup — skip portal entirely
    if planning_ref in cache['keyvals']:
        keyval = cache['keyvals'][planning_ref]
        # Use keyval directly, no crawl needed

    # Known absent — don't waste time
    elif planning_ref in cache['not_found']:
        # Mark as NOT_ON_PORTAL, skip

    # Authority has known errors — check before crawling
    elif authority in cache.get('portal_errors', {}):
        error_info = cache['portal_errors'][authority]
        # PORTAL_OFFLINE, TIMEOUT, etc. — consider skipping
```

The cache currently holds **107 keyvals** from 68 authorities (plus 48 not_found and 24 portal errors). After each successful live extraction, write the new keyval to the `portal_keyvals` database table — not the JSON cache, which is a pretrained snapshot regenerated periodically.

## Extraction Sequence (Playwright MCP)

### 1. Navigate to Advanced Search

```
{portal_url}/search.do?action=advanced
```

Use `playwright_navigate`. If the page shows a Cloudflare challenge, wait 5 seconds and retry. The Playwright browser handles JS challenges automatically.

### 2. Detect Search Field Pattern

Idox portals use different field names. Detect the pattern from the form HTML using `playwright_get_visible_html` with `selector: "form"`, `cleanHtml: true`.

Check for these field names in priority order:
1. `searchCriteria.reference` (25% of portals: Brighton, Bristol, Southwark, Westminster)
2. `caseReference` (35% of portals: Oxford, Southampton, Leeds, Manchester)
3. `searchCriteria.simpleSearchString` (fallback)
4. `applicationReference` (rare)

### 3. Fill and Submit

Use `playwright_fill` with the detected selector:
```
selector: input[name="searchCriteria.reference"]
value: {planning_ref}
```

Submit with `playwright_click`:
```
selector: input[type="submit"][value*="Search"]
```

Playwright automatically waits for navigation after click.

### 4. Extract Keyval

Use `playwright_evaluate` to extract the keyval from result links:

```javascript
const el = document.querySelector('a[href*="activeTab=summary"]');
el ? el.getAttribute('href').match(/Val=([A-Z0-9]+)/)[1] : null;
```

Alternative extraction points if primary fails:
- URL bar (single-result auto-redirect): `window.location.href.match(/keyVal=([A-Z0-9]+)/)`
- Any link containing `applicationDetails`: `document.querySelector('a[href*="applicationDetails"]')`
- Onclick handlers: `document.querySelector('a[onclick*="keyVal"]')`

### 5. Construct Direct Access URL

Once keyval is obtained, construct direct URLs:
```
Documents: {portal_url}/applicationDetails.do?keyVal={keyval}&activeTab=documents
Summary:   {portal_url}/applicationDetails.do?keyVal={keyval}&activeTab=summary
Contacts:  {portal_url}/applicationDetails.do?keyVal={keyval}&activeTab=contacts
```

## Keyval Properties

- **Format**: 10-14 alphanumeric characters, uppercase
- **Permanent**: Never changes once assigned
- **Cache forever**: Safe to cache with no expiry
- **Case sensitive**: Preserve exact case
- **Validation regex**: `/^[A-Z0-9]{10,14}$/`

## Rate Limiting

- Wait 2 seconds between searches on the same portal
- Batch by authority (one browser session per authority)
- Westminster and some London boroughs need 3-5 second delays
- If rate limited (429 or timeout), back off exponentially: 2s, 5s, 10s

## Error Recovery

If extraction fails:
1. Screenshot the page to diagnose (Cloudflare? Login wall? Error page?)
2. Try navigating to simple search instead: `search.do?action=simple`
3. Try alternative field patterns
4. Mark as NEEDS_MANUAL and move to next ref

## Chrome MCP Fallback

When Playwright fails (CAPTCHAs, dynamic JS forms), use Chrome MCP:
1. Use `find()` to locate the search input
2. Use `form_input()` to set the ref value — **do NOT use `type()`, it doesn't stick in Idox fields**
3. Use `find()` for the Search button, click it
4. Wait 5 seconds, check tab title
5. Click "Documents tab" to get the keyVal from the URL
6. **Chrome extension blocks keyVal in JavaScript** — read it from the tab URL context instead

## Integration with Pipeline DB

When used from the pipeline, write results to the database:
- On success: INSERT into `enrichment_portal` with status CRAWLABLE, update `portal_registry` connectivity
- On partial: INSERT with ADVANCED_CRAWLING, update registry
- On failure: INSERT with UNMAPPABLE, update registry fail_count

Every extraction attempt feeds back into the portal_registry, so future runs automatically route towards productive portals.

## Reference Files

- **`references/keyval-cache.json`** — Pretrained cache: 66 keyvals, 28 confirmed-absent refs, 4 error authorities. Check this BEFORE any portal crawl.
- **`references/portal-registry.md`** — URL mappings for 96+ UK planning authorities
- **`references/search-patterns.md`** — field detection patterns with portal examples
- **`references/extraction-strategies.md`** — fallback extraction methods and error handling
