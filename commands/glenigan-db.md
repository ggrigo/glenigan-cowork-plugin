---
description: Database health check, backup, and recovery for Glenigan pipeline
allowed-tools: Bash, Read, Write
argument-hint: "<action: check | backup | recover | export>"
---

Manages the Glenigan database lifecycle. Solves the **Cowork session restart problem**: SQLite `.db` files frequently corrupt between sessions because the VM resets and journal files become orphaned.

## The Problem

Cowork's lightweight Linux VM resets between sessions. SQLite databases in the workspace folder (`/mnt/cowork/`) survive as files, but:
1. Journal files (`.db-journal`, `.db-wal`) get orphaned
2. The DB file itself may become inconsistent
3. Next session gets `disk I/O error` or `file is not a database`

This means **all enrichment progress is lost** unless we have a recovery mechanism.

## Solution: Dual-Format Persistence

After every DB write, we save a SQL dump (`.sql`) alongside the `.db` file. On session start, if the `.db` is corrupt, we rebuild from the dump. Zero data loss.

## Usage

- `/glenigan-db check` → Test DB health, report status
- `/glenigan-db backup` → Create SQL dump of current DB
- `/glenigan-db recover` → Rebuild DB from latest SQL dump
- `/glenigan-db export` → Export as CSV files for external use

## Health Check

```python
import sqlite3, os

db_path = find_glenigan_db('{workspace}')  # See references/db-discovery.md
dump_path = db_path.replace('.db', '.sql') if db_path else '{workspace}/glenigan.sql'

def check_db_health(db_path):
    """Returns (healthy: bool, message: str)"""
    if not os.path.exists(db_path):
        return False, "DB file missing"
    if os.path.getsize(db_path) == 0:
        return False, "DB file is 0 bytes"
    try:
        conn = sqlite3.connect(db_path)
        # Quick integrity check
        result = conn.execute("PRAGMA integrity_check").fetchone()
        if result[0] != 'ok':
            return False, f"Integrity check failed: {result[0]}"
        # Verify core table exists
        tables = conn.execute("SELECT COUNT(*) FROM sqlite_master WHERE type='table'").fetchone()[0]
        if tables == 0:
            return False, "No tables found"
        projects = conn.execute("SELECT COUNT(*) FROM projects").fetchone()[0]
        conn.close()
        return True, f"Healthy: {tables} tables, {projects} projects"
    except Exception as e:
        return False, f"Error: {str(e)}"
```

## Backup (SQL Dump)

Run after every write operation. The dump includes schema + data.

```python
import sqlite3

def backup_db(db_path, dump_path):
    """Create SQL dump for recovery. Call after every DB write."""
    conn = sqlite3.connect(db_path)
    with open(dump_path, 'w') as f:
        for line in conn.iterdump():
            f.write(line + '\n')
    conn.close()
    size_mb = os.path.getsize(dump_path) / 1024 / 1024
    return f"Backup saved: {dump_path} ({size_mb:.1f} MB)"
```

**When to call backup:**
- After `ingest-pdf` completes
- After `classify-opportunities` writes results
- After `enrich-project` writes portal/web/contact data
- After `glenigan-crm` logs activities or moves deals
- After any INSERT/UPDATE to the DB

## Recovery

If health check fails and a `.sql` dump exists, rebuild automatically.

```python
def recover_db(dump_path, db_path):
    """Rebuild DB from SQL dump."""
    if not os.path.exists(dump_path):
        return False, "No SQL dump found. Must re-init and re-ingest."

    import uuid
    tmp_path = f'/tmp/glenigan_{uuid.uuid4().hex[:8]}.db'

    conn = sqlite3.connect(tmp_path)
    with open(dump_path, 'r') as f:
        sql = f.read()
    conn.executescript(sql)

    # Verify recovery
    tables = conn.execute("SELECT COUNT(*) FROM sqlite_master WHERE type='table'").fetchone()[0]
    projects = conn.execute("SELECT COUNT(*) FROM projects").fetchone()[0]
    conn.close()

    # Copy to workspace
    import shutil
    shutil.copy2(tmp_path, db_path)

    return True, f"Recovered: {tables} tables, {projects} projects"
```

## Auto-Recovery Protocol

**Every command and skill MUST start with DB discovery** (see `references/db-discovery.md`). Don't hardcode `glenigan.db` — it may be `glenigan_v2.db` or another variant.

```python
import sqlite3, os, shutil, uuid

workspace = '{workspace}'

# Step 1: Discover the DB (checks glenigan_v2.db, glenigan.db, etc.)
# See references/db-discovery.md for the full find_glenigan_db() function
db_path = find_glenigan_db(workspace)

if not db_path:
    # Step 2: Try recovery from dump
    sql_files = sorted(
        [f for f in os.listdir(workspace) if f.startswith('glenigan') and f.endswith('.sql')],
        key=lambda f: os.path.getmtime(os.path.join(workspace, f)), reverse=True
    )
    if sql_files:
        # Recover from newest dump — see Recovery section above
        pass
    else:
        print("No DB and no dump. Run /glenigan-init")
        # STOP

# Step 3: Copy to /tmp for work (see references/fuse-constraints.md)
tmp_db = f'/tmp/glenigan_{uuid.uuid4().hex[:8]}.db'
shutil.copy2(db_path, tmp_db)
conn = sqlite3.connect(tmp_db)
conn.execute("PRAGMA journal_mode=DELETE")
conn.execute("PRAGMA synchronous=OFF")
# ... do work ...
conn.commit()
conn.close()

# Step 4: Copy back + backup
shutil.copy2(tmp_db, db_path)
os.remove(tmp_db)
backup_db(db_path, db_path.replace('.db', '.sql'))
```

## Export (CSV)

For sending data to external tools:

```python
import csv

tables_to_export = ['projects', 'enrichment_classification', 'enrichment_portal', 'crm_deals']
for table in tables_to_export:
    rows = conn.execute(f"SELECT * FROM {table}").fetchall()
    cols = [d[0] for d in conn.description]
    with open(f'{workspace}/export_{table}.csv', 'w', newline='') as f:
        writer = csv.writer(f)
        writer.writerow(cols)
        writer.writerows(rows)
```

## Filesystem Rules (Same as All Commands)

- Create in `/tmp/` first, `cp` to workspace
- No WAL mode
- No `rm` on workspace files (overwrite via `cp`)
- SQL dump is plain text — survives filesystem quirks that break binary `.db` files
