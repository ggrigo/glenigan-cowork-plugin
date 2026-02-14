---
description: Extract Idox keyval for a planning reference
argument-hint: <planning-ref> <authority-name>
allowed-tools: ["mcp__playwright__playwright_navigate", "mcp__playwright__playwright_fill", "mcp__playwright__playwright_click", "mcp__playwright__playwright_evaluate", "mcp__playwright__playwright_screenshot", "mcp__playwright__playwright_get_visible_html", "mcp__playwright__playwright_close", "Read", "Write"]
---

Extract the Idox keyval for planning reference `$1` at authority `$2`.

Load the idox-portal-intelligence skill for portal patterns and extraction strategies.

Follow this extraction sequence:

## Step 1: Resolve Portal URL

Look up the authority in the portal registry (references/portal-registry.md). If not found, attempt to construct the standard Idox URL pattern: `https://planning.{authority-slug}.gov.uk/online-applications`.

## Step 2: Navigate to Search Page

Use Playwright to navigate to the advanced search page:
`{portal_url}/search.do?action=advanced`

Take a screenshot to verify the page loaded (not a Cloudflare challenge).

## Step 3: Detect Search Field Pattern

Check the form HTML for the correct field name. Try in order:
1. `searchCriteria.reference`
2. `searchCriteria.simpleSearchString`
3. `caseReference`
4. `applicationReference`

Use `playwright_get_visible_html` with `selector: "form"` to inspect.

## Step 4: Fill and Submit

Use `playwright_fill` with the detected field selector and the planning reference.
Use `playwright_click` on `input[type="submit"][value*="Search"]`.

## Step 5: Extract Keyval

Use `playwright_evaluate` to run:
```javascript
const el = document.querySelector('a[href*="activeTab=summary"]');
el ? el.getAttribute('href').match(/Val=([A-Z0-9]+)/)[1] : null;
```

If null, try alternative selectors:
- `a[href*="applicationDetails"]`
- Check if URL contains keyVal (single-result redirect)

## Step 6: Report Result

Report the result as:
```
KEYVAL EXTRACTION RESULT
Planning Ref: {ref}
Authority: {authority}
Keyval: {keyval or FAILED}
Portal URL: {url}
Status: SUCCESS | NOT_FOUND | CLOUDFLARE_BLOCKED | PORTAL_ERROR
```

If successful, construct the direct access URL:
`{portal_url}/applicationDetails.do?keyVal={keyval}&activeTab=documents`
