# Colleague Access Guide

## Quick Access

**Repository**: https://github.com/baresquare/glenigan-cowork-plugin

**Installation**: See [INSTALLATION.md](INSTALLATION.md)

## What This Plugin Does

Transform Glenigan PDF exports into qualified, ranked leads with full contact intelligence and CRM integration.

**Input**: Glenigan PDF report with construction projects
**Output**: Ranked HTML report with architect contacts, consultant intelligence, and priority scores

## Key Features

✅ **Automated Classification** - 5-criteria filtering with client-specific rules  
✅ **Portal Intelligence** - Extracts keyvals from 90+ UK planning portals  
✅ **Document Download** - Browser automation for planning documents  
✅ **Contact Profiling** - Architect quality assessment + consultant competitive analysis  
✅ **CRM Integration** - Built-in deal tracking and follow-up management  
✅ **Client Configurable** - Easy switching between client profiles

## Workflow

1. **Upload PDF** → Plugin parses all projects automatically
2. **Classification** → AI filters by sector, value, timing, description patterns  
3. **Portal Extraction** → Finds planning documents via Playwright automation
4. **Web Research** → Enriches each project with planning intelligence
5. **Contact Intelligence** → Profiles architects (email quality, phone quality, LinkedIn)
6. **Competitive Analysis** → Maps consultants as competitors vs partners
7. **Scoring & Ranking** → Calculates priority scores (start date + sector + value + enrichment)
8. **HTML Report** → Generates executive summary with contact cards
9. **CRM Sync** → Creates deals, tasks, and follow-up reminders

## Getting Started

```
# Install plugin in CoWork
# Then say:
"initialize Glenigan pipeline"

# Upload a PDF when prompted
# Follow the nudge suggestions through each pass

# Generate final report:
"/glenigan-report"
```

## File Structure

```
glenigan-cowork-plugin/
├── README.md              # Architecture overview
├── INSTALLATION.md        # Setup instructions  
├── commands/              # 7 CoWork commands
├── skills/                # 8 AI skills
├── config/client.json     # Client-specific settings
└── references/            # Database schemas, prompts
```

## Client Configuration

**Current Client**: CILS (Commercial & Industrial Lighting Solutions)

To switch clients, edit `config/client.json`:
- Services offered
- Document priorities (what to download first)
- Sector relevance (strong/good/excluded building types)
- Value thresholds
- Scoring weights
- Exclusion patterns

## Database

Uses SQLite with 3-tier architecture:
- **Core**: PDF data (projects, contacts, sectors)
- **Enrichment**: Classification, portal intel, web research
- **Operational**: CRM deals, activities, follow-ups

All data persists between sessions. Database auto-backs up to `.sql` dumps.

## Support

- **Issues**: GitHub Issues tab
- **Architecture**: See README.md for technical details
- **Configuration**: All prompts in `references/prompts.md`

## Performance

- **Classification**: ~30 seconds for 50 projects (parallel subagents)
- **Portal Extraction**: ~2 minutes for 20 keyvals (Playwright automation)  
- **Web Research**: ~5 minutes for 20 projects (parallel enrichment)
- **Contact Profiling**: ~3 minutes for 20 contacts (architect + consultant analysis)

**Total**: ~10 minutes from PDF upload to final HTML report

---

**Questions?** Check the README.md or raise a GitHub issue.