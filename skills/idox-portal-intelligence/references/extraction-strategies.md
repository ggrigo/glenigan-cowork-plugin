# Extraction Strategies and Error Handling

Fallback methods and error recovery for keyval extraction.

## Strategy Cascade

Execute in order. Stop at first success.

### Strategy 1: Playwright Advanced Search (Primary)

1. Navigate to `{portal_url}/search.do?action=advanced`
2. Detect field pattern
3. Fill reference and submit
4. Extract keyval from result links

**Expected**: 4 Playwright tool calls. ~5 seconds per keyval.

### Strategy 2: Playwright Simple Search (Fallback)

If advanced search fails (form not found, different layout):

1. Navigate to `{portal_url}/search.do?action=simple`
2. Look for `searchCriteria.simpleSearchString`
3. Fill and submit
4. Extract keyval

**When to use**: When advanced search page returns an error or has no reference field.

### Strategy 3: Direct URL Probe

Some portals accept planning refs directly in the URL:

```
{portal_url}/simpleSearchResults.do?action=firstPage&searchType=Application&searchCriteria.reference={ref}
```

Use `playwright_navigate` directly. If the page loads with results, extract the keyval.

**When to use**: When form-based approaches fail repeatedly.

### Strategy 4: Chrome MCP (Last Resort)

Use Chrome MCP browser tools when Playwright fails:
- Portals requiring CAPTCHA solving (user interaction needed)
- Portals with JavaScript-heavy dynamic forms
- Sessions that require cookie acceptance dialogs

## Error Diagnosis

### Cloudflare Challenge
**Symptom**: Page shows "Checking your browser" or "Just a moment"
**Solution**: Wait 5-10 seconds. Playwright handles JS challenges. If persistent, the portal may be blocking automated browsers entirely.

### 403 Forbidden
**Symptom**: HTTP 403 response
**Solution**: This is expected for direct HTTP. Playwright bypasses this via real browser context. If Playwright also gets 403, the portal is blocking aggressively.

### Session Expired / 500 Error
**Symptom**: Server error after form submission
**Solution**: Close browser, open fresh session. Navigate to homepage first, then to search.

### No Results Found
**Symptom**: Valid planning ref returns zero results
**Possible causes**:
- Wrong authority (ref belongs to different council)
- Ref format mismatch (some portals need slashes, some don't)
- Application not yet on portal (recent submissions)

### Rate Limited
**Symptom**: 429 status or connections timing out
**Solution**: Exponential backoff. 2s → 5s → 10s → 30s. Switch to different authority if processing a batch.

## Keyval Validation

After extraction, validate the keyval:
- Must be 10-14 uppercase alphanumeric characters
- Must match pattern: `/^[A-Z0-9]{10,14}$/`
- Test by constructing a direct URL and checking it returns 200

```javascript
// Quick validation via Playwright
const testUrl = `${portalUrl}/applicationDetails.do?keyVal=${keyval}&activeTab=summary`;
// Navigate and check title contains the planning ref
```

## Batch Optimization

### Group by Authority
Process all refs for one authority before switching. This:
- Maintains browser session and cookies
- Avoids re-navigating to search page from scratch
- Reduces Cloudflare challenges (session is established)

### Navigate Back After Each Search
After extracting a keyval, navigate back to the search page:
```
playwright_navigate: {portal_url}/search.do?action=advanced
```

This is faster than re-establishing the session.

### Delay Between Searches
- Standard portals: 2 seconds
- Westminster / rate-limited portals: 3-5 seconds
- After an error: 5-10 seconds

### Browser Session Management
- Keep one Playwright browser open for the entire batch
- Close and reopen only if errors accumulate (3+ consecutive failures)
- Use `playwright_close` at the end of the batch
