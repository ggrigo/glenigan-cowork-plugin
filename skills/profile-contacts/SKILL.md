---
name: profile-contacts
description: >
  Profile architect and consultant contacts for qualified Glenigan projects.
  Triggers on: "profile contacts", "assess contacts", "profile architects",
  "check consultants", "competitive analysis", "who are the consultants",
  "contact quality". Runs as Pass 5 in the enrichment pipeline.
---

# Profile Contacts

Two-part contact profiling for qualified projects: architect quality assessment and consultant competitive analysis.

## Prerequisites

- Glenigan database must exist with imported projects (use `find_glenigan_db()` from `references/db-discovery.md`)
- Projects should have `enrichment_classification` rows (Pass 1 complete)
- Best run after Pass 4 (contact assessment) but works independently

## Part A: Architect Profiling

For each qualified project, find the architect role and assess contact quality via web research.

### Target Selection

```python
targets = c.execute("""
    SELECT p.project_id, p.title, p.value_numeric,
           pr.company_name, pr.company_address, pr.phone, pr.email, pr.website,
           c.name as contact_name, c.position, c.email as contact_email,
           c.phone as contact_phone, c.mobile
    FROM projects p
    JOIN enrichment_classification ec ON p.project_id = ec.project_id
    JOIN project_roles pr ON p.project_id = pr.project_id
    LEFT JOIN contacts c ON pr.id = c.role_id
    WHERE ec.status IN ('QUALIFIED', 'MAYBE')
      AND pr.role_type LIKE '%Architect%'
      AND p.project_id NOT IN (SELECT project_id FROM enrichment_contacts)
    ORDER BY p.value_numeric DESC
    LIMIT 10
""").fetchall()
```

### Subagent Approach

Spawn one subagent per project using the Task tool. Use `model: "haiku"` for speed. Send in parallel batches of 5-10.

Read `references/prompts.md` for the full "Architect Profile Prompt" template.

Each subagent:
1. Web searches for the company and contact name
2. Verifies/finds: website, LinkedIn, direct email, direct phone
3. Assesses email quality: HIGH (personal) / MEDIUM (generic info@) / LOW (none)
4. Assesses phone quality: HIGH (mobile/direct 07xxx) / MEDIUM (switchboard) / LOW (none)
5. Recommends action: PHONE → EMAIL → LINKEDIN → RESEARCH_NEEDED

### Contact Priority Hierarchy

When multiple roles exist, prioritize outreach targets:
1. **Client / Promoter** — holds budget, makes decisions
2. **Architect** — influences specification
3. **M&E Consultant (PARTNER)** — potential joint proposal
4. **Planning authority / public records** — fallback

### Email Quality Patterns

| Quality | Patterns |
|---------|----------|
| HIGH | firstname.lastname@, firstname_lastname@, firstname@ (2+ chars) |
| MEDIUM | info@, enquiries@, contact@, hello@, studio@, office@, admin@, reception@, general@ |
| LOW | No email found |

### Phone Quality Patterns

| Quality | Patterns |
|---------|----------|
| HIGH | UK mobile (07xxx, +447), labeled "direct line" or "mobile" |
| MEDIUM | Landline, labeled "switchboard", "main", "reception" |
| LOW | No phone found |

### Write to DB

```python
now = datetime.utcnow().isoformat() + 'Z'
c.execute("""
    INSERT OR REPLACE INTO enrichment_contacts
    (project_id, architect_quality, linkedin_urls, outreach_action, enriched_at, enriched_by)
    VALUES (?, ?, ?, ?, ?, 'profile-contacts')
""", (project_id, quality_json, linkedin_json, recommended_action, now))
```

## Part B: Consultant Competitive Analysis

Many Glenigan exports list only Client and Architect — no M&E or specialist consultants. This is normal. In a typical 15-project batch, expect 0-3 projects with relevant consultant data. If none found, skip entirely.

### Pass 1 — Type Classification

For each consultant role on qualified projects, classify relevance:

| Type | Relevant? |
|------|-----------|
| Lighting consultant | YES |
| Energy consultant | YES |
| Sustainability consultant | YES |
| M&E consultant | YES |
| Structural engineer | NO |
| QS / Cost consultant | NO |
| Other | NO |

Spawn haiku subagents in parallel. Read `references/prompts.md` → "Consultant Type Prompt".

### Pass 2 — Competitive Assessment (relevant consultants only)

For consultants classified as relevant, assess competitive position:

| Classification | Meaning | Action |
|---------------|---------|--------|
| COMPETITOR | Does design + installation (competes directly) | Track, don't contact |
| PARTNER | Design-only or energy audits (can deliver their recommendations) | Potential joint proposal |
| IRRELEVANT | No meaningful overlap | Ignore |

Spawn haiku subagents. Read `references/prompts.md` → "Consultant Competitive Prompt".

### Store Results

Store consultant profiles in `crm_notes` linked to the project:

```python
c.execute("""
    INSERT INTO crm_notes (project_id, note, created_at)
    VALUES (?, ?, ?)
""", (project_id, f"CONSULTANT PROFILE: {company} — {type} — {classification}. {reasoning}", now))
```

## Batch Behavior

User can say:
- "profile contacts for project 26065152" — single project
- "profile all contacts" — all qualified projects without enrichment_contacts
- "check consultants" — consultant competitive analysis only

## Post-Profiling Nudge

After profiling, suggest next action:
> "Profiled 8 architects. 3 HIGH quality contacts ready for outreach. Say '/glenigan-crm add qualified' to create deals."

Always append the pipeline nudge.
