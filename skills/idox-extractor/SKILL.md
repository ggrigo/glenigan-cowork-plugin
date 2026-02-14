---
name: idox-extractor
description: >
  Python script for CSRF-aware Idox portal scraping. Triggers on:
  "extract from Idox", "scrape portal", "get keyval", "portal extraction",
  "CSRF portal". Runs a bundled Python script that handles session cookies
  and CSRF tokens for reliable Idox data extraction.
---

# Idox Extractor

Bundled Python script that handles Idox planning portal interactions programmatically. Solves the CSRF token problem that browser automation struggles with at scale.

## Why This Exists

Idox portals (the most common UK planning portal system) sometimes require CSRF tokens for search form submissions. Browser automation can handle this, but it's slow and fragile. This Python script:

1. Maintains a `requests.Session` for cookie persistence
2. GETs the search page, parses HTML for CSRF token
3. POSTs the search with CSRF + planning reference
4. Parses results for keyVal and document links
5. Returns structured data via stdout (JSON)

## Prerequisites

- Python 3 with `requests` and `beautifulsoup4`
- Install: `pip install requests beautifulsoup4 --break-system-packages`

## Script: idox_extractor.py

Create this script in the working directory when the skill is invoked:

```python
#!/usr/bin/env python3
"""
Idox Portal Extractor
Handles CSRF tokens, session cookies, and search form submission.
Returns JSON with keyVal, documents list, and portal metadata.
"""

import requests
from bs4 import BeautifulSoup
import json
import sys
import time
import re
from urllib.parse import urljoin, urlparse, parse_qs

class IdoxExtractor:
    def __init__(self, base_url, csrf_required=False):
        self.base_url = base_url.rstrip('/')
        self.csrf_required = csrf_required
        self.session = requests.Session()
        self.session.headers.update({
            'User-Agent': 'Mozilla/5.0 (compatible; research-bot)',
            'Accept': 'text/html,application/xhtml+xml',
        })
        self.keyval = None

    def search(self, planning_ref):
        """Search for a planning reference. Returns dict with results."""
        result = {
            'planning_ref': planning_ref,
            'portal_url': self.base_url,
            'keyval': None,
            'documents': [],
            'status': 'unknown',
            'error': None,
        }

        try:
            # Step 1: GET the search page
            search_url = f"{self.base_url}/search.do?action=simple"
            resp = self.session.get(search_url, timeout=15)
            resp.raise_for_status()

            # Step 2: Extract CSRF token if needed
            csrf_token = None
            if self.csrf_required:
                soup = BeautifulSoup(resp.text, 'html.parser')
                csrf_input = soup.find('input', {'name': '_csrf'})
                if csrf_input:
                    csrf_token = csrf_input.get('value')
                else:
                    # Try meta tag
                    meta = soup.find('meta', {'name': '_csrf'})
                    if meta:
                        csrf_token = meta.get('content')

                if not csrf_token:
                    result['status'] = 'csrf_missing'
                    result['error'] = 'CSRF token not found in search page HTML'
                    return result

            # Step 3: POST the search form
            time.sleep(1)  # Rate limit
            form_data = {
                'searchCriteria.reference': planning_ref,
                'action': 'firstPage',
            }
            if csrf_token:
                form_data['_csrf'] = csrf_token

            search_results_url = f"{self.base_url}/simpleSearchResults.do"
            resp = self.session.post(search_results_url, data=form_data, timeout=15)

            if resp.status_code == 403:
                result['status'] = 'blocked'
                result['error'] = f'403 Forbidden — likely CSRF issue (csrf_required={self.csrf_required})'
                return result

            resp.raise_for_status()

            # Step 4: Parse results for keyVal
            soup = BeautifulSoup(resp.text, 'html.parser')

            # Check if we got redirected to application details directly
            current_url = resp.url
            keyval_match = re.search(r'keyVal=([A-Za-z0-9]+)', current_url)
            if keyval_match:
                self.keyval = keyval_match.group(1)
                result['keyval'] = self.keyval
                result['status'] = 'found'
            else:
                # Search results page — find application links
                links = soup.find_all('a', href=re.compile(r'keyVal='))
                if links:
                    href = links[0].get('href')
                    kv = re.search(r'keyVal=([A-Za-z0-9]+)', href)
                    if kv:
                        self.keyval = kv.group(1)
                        result['keyval'] = self.keyval
                        result['status'] = 'found'
                else:
                    # No results
                    no_results = soup.find(text=re.compile(r'No results', re.I))
                    if no_results:
                        result['status'] = 'not_found'
                        result['error'] = 'No results for this planning reference'
                    else:
                        result['status'] = 'parse_error'
                        result['error'] = 'Could not parse search results page'

            return result

        except requests.Timeout:
            result['status'] = 'timeout'
            result['error'] = f'Request timed out after 15s'
            return result
        except requests.RequestException as e:
            result['status'] = 'error'
            result['error'] = str(e)
            return result

    def get_documents(self):
        """Fetch document list for the current keyVal. Call after search()."""
        if not self.keyval:
            return []

        try:
            time.sleep(1)  # Rate limit
            docs_url = f"{self.base_url}/applicationDetails.do?activeTab=documents&keyVal={self.keyval}"
            resp = self.session.get(docs_url, timeout=15)
            resp.raise_for_status()

            soup = BeautifulSoup(resp.text, 'html.parser')
            documents = []

            # Idox document tables vary, but typically have rows with links
            doc_links = soup.find_all('a', href=re.compile(r'documentfiles'))
            for link in doc_links:
                row = link.find_parent('tr')
                cells = row.find_all('td') if row else []

                doc = {
                    'url': urljoin(self.base_url, link.get('href', '')),
                    'description': link.get_text(strip=True),
                }

                # Try to extract date, type, size from sibling cells
                if len(cells) >= 3:
                    doc['date'] = cells[0].get_text(strip=True)
                    doc['type'] = cells[-1].get_text(strip=True) if len(cells) > 3 else ''

                documents.append(doc)

            return documents

        except Exception as e:
            return [{'error': str(e)}]

    def extract(self, planning_ref):
        """Full extraction: search + documents. Returns complete result dict."""
        result = self.search(planning_ref)

        if result['status'] == 'found' and self.keyval:
            result['documents'] = self.get_documents()
            result['documents_url'] = (
                f"{self.base_url}/applicationDetails.do"
                f"?activeTab=documents&keyVal={self.keyval}"
            )

        return result


def main():
    """CLI entry point. Args: base_url planning_ref [--csrf]"""
    if len(sys.argv) < 3:
        print(json.dumps({'error': 'Usage: idox_extractor.py <base_url> <planning_ref> [--csrf]'}))
        sys.exit(1)

    base_url = sys.argv[1]
    planning_ref = sys.argv[2]
    csrf = '--csrf' in sys.argv

    extractor = IdoxExtractor(base_url, csrf_required=csrf)
    result = extractor.extract(planning_ref)
    print(json.dumps(result, indent=2))


if __name__ == '__main__':
    main()
```

## Usage from Cowork

```bash
# Install dependencies (once)
pip install requests beautifulsoup4 --break-system-packages

# Non-CSRF portal (Oxford)
python3 idox_extractor.py \
    "https://public.oxford.gov.uk/online-applications" \
    "25/00798/SCREEN"

# CSRF portal (Bristol)
python3 idox_extractor.py \
    "https://pa.bristol.gov.uk/online-applications" \
    "24/05678/F" \
    --csrf
```

## Output Format

```json
{
    "planning_ref": "25/00798/SCREEN",
    "portal_url": "https://public.oxford.gov.uk/online-applications",
    "keyval": "STSIZ8MF0XY00",
    "status": "found",
    "error": null,
    "documents": [
        {
            "url": "https://public.oxford.gov.uk/.../documentfiles/...",
            "description": "Decision Notice",
            "date": "15/03/2025",
            "type": "Decision"
        }
    ],
    "documents_url": "https://public.oxford.gov.uk/online-applications/applicationDetails.do?activeTab=documents&keyVal=STSIZ8MF0XY00"
}
```

## Integration with Pipeline

After extraction, write results to the DB:

```python
import json
from datetime import datetime

now = datetime.utcnow().isoformat() + 'Z'

# Update enrichment_portal
if result['status'] == 'found':
    c.execute("""
        INSERT OR REPLACE INTO enrichment_portal
        (project_id, portal_status, portal_url, portal_type, keyval,
         verified_ref, csrf_required, enriched_at, enriched_by)
        VALUES (?, 'CRAWLABLE', ?, 'idox', ?, ?, ?, ?, 'idox-extractor')
    """, (project_id, result['portal_url'], result['keyval'],
          planning_ref, 1 if csrf else 0, now))

    # Update portal_registry
    c.execute("""
        UPDATE portal_registry SET
            connectivity = 'connected',
            last_attempt = ?,
            last_success = ?,
            success_count = success_count + 1,
            portal_type = 'idox',
            capabilities = ?
        WHERE authority_name = ?
    """, (now, now, json.dumps({
        'search': True,
        'documents': len(result['documents']) > 0,
        'keyval': True,
    }), authority))

elif result['status'] in ('blocked', 'csrf_missing'):
    c.execute("""
        INSERT OR REPLACE INTO enrichment_portal
        (project_id, portal_status, portal_url, portal_type,
         csrf_required, enriched_at, enriched_by)
        VALUES (?, 'ADVANCED_CRAWLING', ?, 'idox', 1, ?, 'idox-extractor')
    """, (project_id, result['portal_url'], now))
```

## Batch Processing

For batch extraction across multiple projects:

```python
targets = c.execute("""
    SELECT p.project_id, p.planning_ref, p.planning_authority,
           pr.portal_url, pr.csrf_required
    FROM projects p
    JOIN portal_registry pr ON p.planning_authority = pr.authority_name
    WHERE pr.connectivity IN ('connected', 'untested')
      AND p.planning_ref IS NOT NULL
      AND p.project_id NOT IN (SELECT project_id FROM enrichment_portal)
    ORDER BY p.value_numeric DESC
    LIMIT 10
""").fetchall()

for t in targets:
    extractor = IdoxExtractor(t['portal_url'], csrf_required=t['csrf_required'])
    result = extractor.extract(t['planning_ref'])
    # ... write to DB ...
    time.sleep(3)  # Rate limit between projects
```

## Error Recovery

| Status | Meaning | Next Step |
|--------|---------|-----------|
| found | keyVal obtained, docs listed | Write CRAWLABLE, proceed to download |
| not_found | Ref doesn't match portal records | Try alternate ref format, or PP ref |
| blocked | 403 — CSRF or IP block | Toggle --csrf flag, or mark ADVANCED_CRAWLING |
| csrf_missing | CSRF expected but not in HTML | Portal may have changed layout, investigate |
| timeout | Portal slow or down | Retry once, then mark failed |
| parse_error | Unexpected HTML structure | Screenshot via browser, investigate manually |

## Post-Extraction Nudge

Always append the pipeline nudge after batch extraction completes.
