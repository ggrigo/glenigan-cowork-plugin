# Glenigan Pipeline v0.3.0

Full lead qualification pipeline for Glenigan construction project data. Consolidates keyval extraction, pipeline management, contact profiling, document analysis, and HTML reporting into a single plugin.

## What It Does

Import Glenigan PDF exports, classify opportunities against configurable client criteria (with pre-filters for minor works, timing, and sector exclusions), extract Idox keyvals via Playwright browser automation, enrich with web research and planning document analysis, profile architect contacts with quality assessment, map consultant competitors vs partners, score and rank all leads, generate a standalone HTML report, and manage deals in a built-in CRM.

All data persists in a single SQLite database with dual-format backup (`.db` + `.sql` dump) for session resilience.

## Architecture

Three-tier SQLite schema:

- **Core Layer** (immutable): PDF-extracted project data, contacts, sectors, materials
- **Enrichment Layer** (progressive): classification, portal intel, web research, contact assessment, document analysis, scoring
- **Operational Layer** (workflow): CRM deals, activities, processing log

## Commands

| Command | Description |
|---------|-------------|
| `/glenigan-init` | Create database and workspace |
| `/glenigan-pipeline` | View and query the project pipeline |
| `/glenigan-crm` | Manage CRM deals, activities, follow-ups |
| `/glenigan-db` | Database health check, backup, recovery, export |
| `/glenigan-report` | Generate ranked HTML lead report |
| `/extract-keyval` | Extract single Idox keyval via Playwright |
| `/batch-extract` | Batch extract keyvals from JSON file |

## Skills

| Skill | Pass | Description |
|-------|------|-------------|
| `ingest-pdf` | -- | Parse Glenigan multi-project PDFs into SQLite |
| `classify-opportunities` | 1 | 5-criteria classification with pre-filters, subagent parallelism, scoring |
| `enrich-project` | 1-6 | Progressive enrichment orchestrator across all passes |
| `idox-portal-intelligence` | 2 | Playwright-based Idox keyval extraction (primary method) |
| `idox-extractor` | 2 | Python CSRF-aware HTTP fallback for Idox portals |
| `download-documents` | -- | Browser automation for retrieving planning documents |
| `analyze-documents` | 5 | Extract structured data from downloaded planning PDFs |
| `profile-contacts` | 6 | Architect profiling + consultant competitive analysis |
| `pipeline-nudge` | -- | Contextual "next best action" suggestions |

## Enrichment Pipeline

```
PDF Import
  -> Pass 1: Classify (5-criteria, pre-filters, subagent batches)
  -> Pass 2: Portal/Keyval (Playwright -> Chrome MCP -> Python fallback)
  -> Pass 3: Web Research (planning data, second-pass classification)
  -> Pass 4: Contact Assessment (quick, from PDF data)
  -> Download Documents (Playwright browser automation)
  -> Pass 5: Document Analysis (floor area, energy targets, lighting scope)
  -> Pass 6: Contact Profiling (architect quality, consultant competitors)
  -> Score (start date, vertical, value, enrichment, existing client)
  -> Report (ranked HTML with contact cards and score breakdowns)
  -> CRM (deals, activities, follow-ups)
```

Pass 2 extraction method priority:
1. **Playwright MCP** (4 tool calls, 90%+ success) -- primary
2. **Chrome MCP** (8 tool calls, 90%+ success) -- fallback for CAPTCHAs
3. **Python requests** (~15% success) -- last resort, CSRF-aware

## Shared References

| File | Purpose |
|------|---------|
| `references/prompts.md` | All subagent prompt templates (classification, enrichment, architect, consultant) |
| `config/client.json` | Client profile, sector relevance, scoring weights, exclusion patterns |

## Client Configuration

`config/client.json` drives sector relevance, scoring weights, exclusion patterns, value thresholds, services list, and existing client boost. Currently configured for **CILS**. Switch clients by editing that file.

## Quick Start

1. Install plugin
2. Say "initialize Glenigan pipeline" (`/glenigan-init`)
3. Upload a Glenigan PDF export
4. Follow the nudge suggestions through each enrichment pass
5. Say `/glenigan-report` when ready for the final HTML output

## Author

Baresquare
