# FUSE Mount Constraints

All Cowork workspace folders run on a FUSE mount. Every skill that touches the filesystem must follow these rules.

## SQLite

Direct writes to workspace-mounted `.db` files fail with `disk I/O error` on commit. The workaround:

```python
import uuid, shutil, sqlite3, os

# 1. Find the DB (see references/db-discovery.md)
db_path = find_glenigan_db(workspace_folder)

# 2. Copy to /tmp/ for all work
tmp_path = f"/tmp/glenigan_{uuid.uuid4().hex[:8]}.db"
if db_path and os.path.exists(db_path):
    shutil.copy2(db_path, tmp_path)

# 3. Open with safe pragmas
conn = sqlite3.connect(tmp_path)
conn.execute("PRAGMA journal_mode=DELETE")   # WAL fails on FUSE
conn.execute("PRAGMA synchronous=OFF")       # Safe because we copy on close

# 4. Do ALL reads and writes in /tmp/
# ...
conn.commit()

# 5. SQL dump (the real backup — survives DB corruption)
dump_dest = os.path.join(workspace_folder, 'glenigan_v2.sql')
with open(dump_dest, 'w') as f:
    for line in conn.iterdump():
        f.write(line + '\n')
conn.close()

# 6. Copy back to workspace
shutil.copy2(tmp_path, db_path)
os.remove(tmp_path)
```

## File Deletion

`os.remove()` and `rm` both fail with `PermissionError: [Errno 1] Operation not permitted` on workspace files. You cannot delete files on the mount.

Workarounds:
- Overwrite with `shutil.copy2()` (works)
- Use a new filename if the old one is corrupted (e.g. `glenigan_v2.db`)
- Treat the `.sql` dump as the authoritative backup

## WAL Mode

`PRAGMA journal_mode=WAL` silently fails or causes corruption. Always use `journal_mode=DELETE`.

## Temp File Naming

Always use UUID suffixes for temp files to avoid collision with other sessions or stale files:
```python
tmp_path = f"/tmp/glenigan_{uuid.uuid4().hex[:8]}.db"
```

Never use a fixed path like `/tmp/glenigan.db`.

## Alternatives to SQLite

For datasets that don't need transactional writes:
- **JSON-lines** (`.jsonl`): One JSON object per line. Appendable. No locking issues.
- **Parquet**: Columnar format. Fast reads. Write-once.
- Both write directly to the workspace mount without the `/tmp/` dance.

SQLite is the right choice for the Glenigan pipeline (relational queries, multi-table joins, enrichment layers), but the `/tmp/` pattern adds complexity that every skill author must know about.
