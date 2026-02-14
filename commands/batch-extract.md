---
description: Batch extract keyvals for multiple planning references
argument-hint: <json-file-path>
allowed-tools: ["mcp__playwright__playwright_navigate", "mcp__playwright__playwright_fill", "mcp__playwright__playwright_click", "mcp__playwright__playwright_evaluate", "mcp__playwright__playwright_screenshot", "mcp__playwright__playwright_get_visible_html", "mcp__playwright__playwright_close", "Read", "Write"]
---

Batch extract Idox keyvals from a JSON file at `$1`.

Load the idox-portal-intelligence skill for portal patterns and extraction strategies.

## Input Format

Read the JSON file. Expect an array of objects:
```json
[
  {"planning_ref": "26/AP/0176", "authority": "Southwark", "project_id": "26058369"},
  {"planning_ref": "BH2026/00020", "authority": "Brighton & Hove", "project_id": "26058370"}
]
```

## Execution Strategy

1. **Group by authority** to minimize portal switching. Process all refs for one authority before moving to the next.

2. **Navigate once per authority** to the search page. Reuse the browser session across all refs for that authority.

3. **For each reference within an authority:**
   - Fill the search field and submit
   - Extract the keyval
   - Navigate back to the search page for the next ref
   - Wait 2 seconds between searches to avoid rate limiting

4. **Track results** in a results array with status for each ref.

## Output

Write results to a JSON file next to the input file (append `-results` to filename):

```json
{
  "timestamp": "2026-02-14T12:00:00Z",
  "total": 10,
  "success": 8,
  "failed": 2,
  "results": [
    {
      "project_id": "26058369",
      "planning_ref": "26/AP/0176",
      "authority": "Southwark",
      "keyval": "T99B5SKBKHJ00",
      "status": "SUCCESS",
      "direct_url": "https://planning.southwark.gov.uk/online-applications/applicationDetails.do?keyVal=T99B5SKBKHJ00&activeTab=documents"
    }
  ]
}
```

Print a summary table when complete.
