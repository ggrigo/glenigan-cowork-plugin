# Search Field Detection Patterns

How to detect which search field pattern a portal uses, with CSS selectors for Playwright.

## Pattern 1: searchCriteria.reference (25% of portals)

**Detection**: Check for `input[name="searchCriteria.reference"]`

```javascript
// Playwright evaluate
document.querySelector('input[name="searchCriteria.reference"]') !== null
```

**Fill selector**: `input[name="searchCriteria.reference"]`

**Found in**: Brighton, Bristol, Southwark, Westminster, Tower Hamlets, Cornwall, Gloucestershire, Medway

**Submit button**: `input[type="submit"][value="Search"]` or `input[type="submit"][value*="Search"]`

## Pattern 2: caseReference (35% of portals)

**Detection**: Check for `input[name="caseReference"]`

```javascript
document.querySelector('input[name="caseReference"]') !== null
```

**Fill selector**: `input[name="caseReference"]`

**Found in**: Oxford, Southampton, Leeds, Manchester

**Submit button**: Same as Pattern 1

## Pattern 3: simpleSearchString (15% of portals)

**Detection**: Check for `input[name="searchCriteria.simpleSearchString"]`

```javascript
document.querySelector('input[name="searchCriteria.simpleSearchString"]') !== null
```

**Fill selector**: `input[name="searchCriteria.simpleSearchString"]`

**Notes**: Used on simple search pages. Navigate to `search.do?action=simple` instead of advanced.

## Pattern 4: applicationReference (5% of portals)

**Detection**: Check for `input[name="applicationReference"]`

**Fill selector**: `input[name="applicationReference"]`

**Notes**: Rare, found in some newer Idox installations.

## Universal Detection Script

Run this via `playwright_evaluate` to detect the pattern automatically:

```javascript
const patterns = [
  { name: 'searchCriteria.reference', selector: 'input[name="searchCriteria.reference"]' },
  { name: 'searchCriteria.simpleSearchString', selector: 'input[name="searchCriteria.simpleSearchString"]' },
  { name: 'caseReference', selector: 'input[name="caseReference"]' },
  { name: 'applicationReference', selector: 'input[name="applicationReference"]' }
];

const detected = patterns.find(p => document.querySelector(p.selector));
detected ? JSON.stringify(detected) : 'NO_PATTERN_FOUND';
```

## Form Submission Patterns

### Standard Submit Button
```
selector: input[type="submit"][value*="Search"]
```

### Alternative Submit
Some portals use a button element instead:
```
selector: button[type="submit"]
```

### CSRF Tokens
Most Idox forms include a hidden `_csrf` field. Playwright handles this automatically since it uses the real browser session. No need to extract or pass the token manually.

## Post-Search Behaviour

### Single Result
Some portals auto-redirect to the application detail page when only one result is found. In this case, the keyval is in the URL:
```javascript
window.location.href.match(/keyVal=([A-Z0-9]+)/)
```

### Multiple Results
Results are shown in a table. Extract the keyval from the first result link:
```javascript
document.querySelector('a[href*="activeTab=summary"]').getAttribute('href').match(/Val=([A-Z0-9]+)/)[1]
```

### No Results
The page shows "No results found" or similar. Check:
```javascript
document.body.textContent.includes('No results found') ||
document.body.textContent.includes('0 results')
```
