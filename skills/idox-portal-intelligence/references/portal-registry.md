# UK Planning Portal Registry

Portal URL mappings for Idox-based UK planning authorities. Cleaned and verified February 14, 2026.

This file is the reference source for seeding the `portal_registry` SQLite table via `/glenigan-init`. The database table is the live, self-updating version; this file is the baseline.

## Verified Idox Portals (100% extraction rate in testing)

Tested live with Playwright MCP on Feb 14, 2026. All returned correct keyvals.

| Authority | Portal URL | Pattern | Notes |
|-----------|-----------|---------|-------|
| Bristol | `https://pa.bristol.gov.uk/online-applications` | searchCriteria | Cloudflare active, Playwright handles it. CSRF required for HTTP. Docs often paginated — check for Next links. |
| Southwark | `https://planning.southwark.gov.uk/online-applications` | searchCriteria | Documents often paginated |
| Oxford | `https://public.oxford.gov.uk/online-applications` | searchCriteria | Previously listed as caseReference, actually searchCriteria. Lazy-loaded doc tables — add 2s wait. |
| Barnet | `https://publicaccess.barnet.gov.uk/online-applications` | searchCriteria | Standard Idox |
| Solihull | `https://publicaccess.solihull.gov.uk/online-applications` | searchCriteria | Standard Idox |
| Sefton | `https://pa.sefton.gov.uk/online-applications` | searchCriteria | Standard Idox |
| Westminster | `https://idoxpa.westminster.gov.uk/online-applications` | searchCriteria | Aggressive rate limiting, use 3-5s delays |
| Wolverhampton | `https://planningonline.wolverhampton.gov.uk/online-applications` | searchCriteria | Standard Idox |

## Other Known Idox Portals (not yet verified)

| Authority | Portal URL | Pattern | Notes |
|-----------|-----------|---------|-------|
| Brighton & Hove | `https://planningapps.brighton-hove.gov.uk/online-applications` | searchCriteria | Uses `searchCriteria.do` pattern. Works with HTTP + headers too |
| Cornwall | `https://planning.cornwall.gov.uk/online-applications` | searchCriteria | Standard Idox |
| Gloucestershire | `https://planning.gloucestershire.gov.uk/online-applications` | searchCriteria | Standard Idox |
| Medway | `https://publicaccess.medway.gov.uk/online-applications` | searchCriteria | Standard Idox |
| Tower Hamlets | `https://development.towerhamlets.gov.uk/online-applications` | searchCriteria | Standard Idox |
| Southampton | `https://planningpublicaccess.southampton.gov.uk/online-applications` | searchCriteria | Standard |
| Leeds | `https://publicaccess.leeds.gov.uk/online-applications` | searchCriteria | Standard |

## Idox PublicAccess Variants

These use `/publicaccess/` instead of `/online-applications/`. Same search patterns work, different base URL.

| Authority | Portal URL | Notes |
|-----------|-----------|-------|
| Swindon | `https://pa.swindon.gov.uk/publicaccess` | Verified working Feb 2026. Uses S/ prefix in refs. |
| Caerphilly | `https://publicaccess.caerphilly.gov.uk/PublicAccess` | Note capital P in PublicAccess |
| Horsham | `https://public-access.horsham.gov.uk/public-access` | Hyphenated variant |
| Sandwell | `https://webcaps.sandwell.gov.uk/publicaccess` | Standard |
| Cardiff | `https://www.cardiffidoxcloud.wales/publicaccess` | Welsh authority, .wales domain |

## NOT Idox (Reclassified)

Do not attempt Idox extraction patterns on these portals.

### Arcus/Salesforce Portals
Built on Salesforce, recognisable by `.site.com` domains or `Arcus_BE` in URL.

| Authority | Portal URL | System |
|-----------|-----------|--------|
| Salford | `https://salfordcitycouncil.my.site.com/pr/s/register-view` | Arcus |
| Bromley | `https://planningaccess.bromley.gov.uk/pr/s/register-view` | Arcus |
| Milton Keynes | `https://www.be.milton-keynes.gov.uk/pr/s/register-view` | Arcus |
| Havant | `https://service.havant.gov.uk/pr/s/register-view` | Arcus |

### Custom/Non-Standard Portals

| Authority | Portal URL | System | Notes |
|-----------|-----------|--------|-------|
| Bath & NE Somerset | `https://planning.bathnes.gov.uk/online-applications` | Custom | URL looks Idox but redirects to `app.bathnes.gov.uk/webforms/planning/` |
| Fylde | `https://pa.fylde.gov.uk/Search/Advanced/` | Unknown | Non-Idox search interface |
| East Hampshire | `https://publicaccess.easthants.gov.uk/planning/index.html` | Unknown | Custom planning interface |
| Cherwell | `https://planningregister.cherwell.gov.uk/Search/Advanced/` | Unknown | Non-Idox search interface |

### Dead/Broken URLs

| Authority | Portal URL | Issue |
|-----------|-----------|-------|
| Ealing | `https://pam.ealing.gov.uk/online-applications` | Returns 404 — needs manual URL verification |
| Thanet | Portal returns error page (Feb 2026) | Mark failed, retry later |

## Northgate Portals

Different system entirely. Recognisable by `/Northgate/PlanningExplorer` in URL.

| Authority | Portal URL | Notes |
|-----------|-----------|-------|
| Birmingham | `https://eplanning.birmingham.gov.uk/Northgate/PlanningExplorer` | Needs custom handler. ASP.NET forms. |

## URL Construction Patterns

### Standard Idox (`/online-applications/`)

```
Base:     {portal_url}
Search:   {portal_url}/search.do?action=advanced
Results:  {portal_url}/advancedSearchResults.do?action=firstPage
Details:  {portal_url}/applicationDetails.do?keyVal={keyval}&activeTab={tab}
```

### PublicAccess Variant (`/publicaccess/`)

Same pattern, different base path:
```
Base:     {portal_url}
Search:   {portal_url}/search.do?action=advanced
Results:  {portal_url}/advancedSearchResults.do?action=firstPage
Details:  {portal_url}/applicationDetails.do?keyVal={keyval}&activeTab={tab}
```

### Common Tab Names
- `summary` — Application summary
- `details` — Further information
- `contacts` — Agent, architect, applicant
- `documents` — All planning documents
- `dates` — Important dates
- `map` — Location map
- `makeComment` — Public comments
- `relatedCases` — Linked applications

## URL Discovery Order (when portal not in registry)

1. Check `portal_registry` DB table — if connectivity = `connected`, use the stored URL
2. Google: `"{authority_name}" council planning applications search`
3. Click the council's own page (first result, usually `{authority}.gov.uk`)
4. Find "Search applications" link — get the actual Idox portal URL
5. Record the verified URL in `portal_registry`

**Never guess the URL.** Idox subdomains vary (`publicaccess.`, `planning.`, `pa.`, `pam.`) and paths vary (`/online-applications/`, `/publicaccess/`).

## Planning Reference Formats

References vary by authority:
- `25/5020/FUL` (Barnet)
- `26/AP/0176` (Southwark)
- `S/LBC/26/0037` (Swindon — note the S/ prefix)
- `2025/06261/PA` (Birmingham)
- `254840FUL` (Ealing — no slashes)
- `26/0080/COU` (Caerphilly)
- `F/TH/25/1367` (Thanet — note the F/TH/ prefix)
- `PP-14683772` (National Planning Portal — different system entirely)

The PP- reference is from planningportal.co.uk, not the local council. Both useful but serve different purposes.

## Portal-Specific Quirks (from live testing)

| Authority | Quirk | Mitigation |
|-----------|-------|------------|
| Brighton & Hove | Uses `searchCriteria.do` pattern | Use alternate search URL |
| Bristol | CSRF required for HTTP; Docs often paginated | Playwright bypasses CSRF. Loop pages until no "Next" |
| Oxford | Lazy-loaded document tables | Add 2s wait after navigation |
| Westminster | Aggressive rate limiting | 5s delay between requests |
| Swindon | Uses `/publicaccess/` path not `/online-applications/` | Check actual URL, don't assume |
| Ealing | `pam.ealing.gov.uk` returns 404 | Portal URL needs rediscovery |
| Thanet | Portal returns error page (Feb 2026) | Mark failed, retry later |

## ViewDocument Redirect Pattern

Idox document links are `ViewDocument.pdf` URLs that 302-redirect to the actual PDF. Browser handles natively. Direct HTTP fails. Always prefer browser-based download.
