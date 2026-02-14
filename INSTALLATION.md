# Installation Guide

## Quick Start

1. **Clone this repository**
   ```bash
   git clone https://github.com/baresquare/glenigan-cowork-plugin.git
   cd glenigan-cowork-plugin
   ```

2. **Install in CoWork**
   - Open CoWork
   - Go to Settings → Plugins
   - Click "Add Local Plugin"
   - Select this directory
   - Plugin should load with 7 commands and 8 skills

3. **Initialize**
   Say: "initialize Glenigan pipeline" or use `/glenigan-init`

## Requirements

- **CoWork**: Latest version with MCP support
- **Playwright MCP**: For keyval extraction (primary method)
- **Chrome MCP**: For keyval extraction (fallback)
- **Database**: SQLite (included)

## Verification

After installation, you should see:

### Commands Available
- `/glenigan-init` - Create database and workspace
- `/glenigan-pipeline` - View and query the project pipeline
- `/glenigan-crm` - Manage CRM deals, activities, follow-ups
- `/glenigan-db` - Database health check, backup, recovery, export
- `/glenigan-report` - Generate ranked HTML lead report
- `/extract-keyval` - Extract single Idox keyval via Playwright
- `/batch-extract` - Batch extract keyvals from JSON file

### Skills Available
- `ingest-pdf` - Parse Glenigan multi-project PDFs into SQLite
- `classify-opportunities` - 5-criteria classification with pre-filters
- `enrich-project` - Progressive enrichment orchestrator
- `idox-portal-intelligence` - Playwright-based Idox keyval extraction
- `idox-extractor` - Python CSRF-aware HTTP fallback
- `download-documents` - Browser automation for planning documents
- `analyze-documents` - Extract data from downloaded PDFs
- `profile-contacts` - Architect profiling + consultant analysis
- `pipeline-nudge` - Contextual "next best action" suggestions

## Client Configuration

Edit `config/client.json` to customize for your client:
- **Services**: What you provide
- **Document Priorities**: What documents to download first
- **Sector Relevance**: Which building types you target
- **Value Thresholds**: Minimum project values
- **Scoring**: How to rank opportunities

Currently configured for **CILS** (Commercial & Industrial Lighting Solutions).

## Support

- **Issues**: Report at [GitHub Issues](https://github.com/baresquare/glenigan-cowork-plugin/issues)
- **Documentation**: See README.md for full architecture details
- **Email**: support@baresquare.co.uk