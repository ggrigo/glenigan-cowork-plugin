---
name: analyze-documents
description: >
  Extract structured data from downloaded planning documents. Triggers on:
  "analyze documents", "read planning docs", "summarize documents",
  "extract from documents", "what's in the documents". Runs after
  download-documents as a post-download enrichment step.
---

# Analyze Downloaded Documents

Extract structured intelligence from downloaded planning PDFs. This step bridges the gap between raw document downloads and actionable lead data.

## Prerequisites

- Glenigan database must exist (use `find_glenigan_db()` from `references/db-discovery.md`)
- `downloaded_documents` table must have entries (download-documents skill completed)
- Documents saved to `{workspace}/documents/{project_id}/`

## What It Extracts

For each downloaded PDF, extract:

| Field | Source Documents | Example |
|-------|-----------------|---------|
| Size (sqft/sqm) | Design & Access Statement, Planning Statement | "4,090 sqm GIA" |
| Development type | Design & Access Statement | "New Build", "Refurbishment", "Mixed" |
| Materials mentions | Any document | solar PV, LED, lighting controls, DALI, BMS |
| Energy targets | Sustainability Statement, D&A | BREEAM Excellent, EPC A, net-zero |
| Key contacts | Cover letters, Agent details | Names not in Glenigan data |
| M&E scope | D&A, MEP reports | "Full mechanical and electrical installation" |
| Lighting specification | Any document | "500 lux minimum", "emergency lighting throughout" |

## Processing Flow

### Step 1: Select Targets

```python
targets = c.execute("""
    SELECT dd.project_id, dd.filename, dd.document_type, dd.priority,
           p.title, p.value_numeric
    FROM downloaded_documents dd
    JOIN projects p ON dd.project_id = p.project_id
    WHERE dd.content_summary IS NULL
    ORDER BY
        CASE dd.priority WHEN 'HIGH' THEN 1 WHEN 'MEDIUM' THEN 2 ELSE 3 END,
        p.value_numeric DESC
""").fetchall()
```

### Step 2: Read and Analyze Each Document

Use pdfplumber (install via pip if needed) to extract text:

```python
import pdfplumber

with pdfplumber.open(pdf_path) as pdf:
    text = "\n".join(page.extract_text() or "" for page in pdf.pages)
```

For each document, scan for:

**Size indicators:**
```python
import re
size_patterns = [
    r'(\d[\d,]*)\s*(?:sq\s*m|sqm|m²|square\s*metres?)',
    r'(\d[\d,]*)\s*(?:sq\s*ft|sqft|ft²|square\s*feet)',
    r'GIA\s*(?:of\s*)?(\d[\d,]*)',
    r'NIA\s*(?:of\s*)?(\d[\d,]*)',
    r'(\d[\d,]*)\s*(?:GIA|NIA|GEA)',
]
```

**Energy/sustainability keywords:**
```python
energy_keywords = {
    'solar_pv': ['solar pv', 'photovoltaic', 'solar panel', 'solar array'],
    'led': ['led lighting', 'led luminaire', 'led fixture', 'led retrofit'],
    'lighting_controls': ['dali', 'lighting control', 'daylight sensor', 'occupancy sensor', 'pir sensor', 'bms integration'],
    'breeam': ['breeam', 'breeam excellent', 'breeam very good', 'breeam outstanding'],
    'net_zero': ['net zero', 'net-zero', 'zero carbon', 'carbon neutral'],
    'heat_pump': ['heat pump', 'ashp', 'gshp', 'air source'],
    'epc': ['epc rating', 'epc a', 'epc b', 'energy performance'],
}
```

**Lighting scope indicators:**
```python
lighting_keywords = [
    'lux', 'luminaire', 'lighting design', 'lighting scheme',
    'emergency lighting', 'external lighting', 'floodlight',
    'lighting installation', 'lighting specification',
]
```

### Step 3: Generate Summary

For each document, write a concise summary (max 200 words) of relevant findings. Store in `downloaded_documents.content_summary`.

```python
c.execute("""
    UPDATE downloaded_documents
    SET content_summary = ?
    WHERE id = ?
""", (summary, doc_id))
```

### Step 4: Update Enrichment

If analysis reveals significant new intelligence (explicit lighting scope, energy targets, larger size than Glenigan indicated), update `enrichment_web` or add a `crm_note`:

```python
# If lighting/energy scope found, note it
if found_lighting or found_energy:
    c.execute("""
        INSERT INTO crm_notes (project_id, note, created_at)
        VALUES (?, ?, ?)
    """, (project_id, f"DOCUMENT ANALYSIS: {key_findings}", now))
```

## Batch Behavior

User can say:
- "analyze documents for project 26065152" — single project
- "analyze all documents" — all unanalyzed downloaded documents
- "summarize documents" — same as analyze all

Always report findings per project: which documents were analyzed, key discoveries (especially lighting/energy scope mentions).

## Post-Analysis Nudge

> "Analyzed 12 documents across 3 projects. Found explicit lighting scope in 2 projects. Say 'score projects' to update priorities."

Always append the pipeline nudge.
