# Database Discovery

The pipeline database filename may vary (`glenigan.db`, `glenigan_v2.db`, etc.) because corrupted files on the FUSE mount cannot be deleted — only overwritten or replaced with a new name.

Every skill that needs the database must use this discovery pattern instead of hardcoding a filename.

## Discovery Function

```python
import os, sqlite3

def find_glenigan_db(workspace_folder):
    """
    Find the current Glenigan pipeline database.
    Returns the path to the healthiest .db file, or None.

    Search order:
    1. glenigan_v2.db (latest known good)
    2. glenigan.db (original)
    3. Any glenigan_v*.db (fallback)
    """
    candidates = ['glenigan_v2.db', 'glenigan.db']

    # Also check for any glenigan_v*.db
    try:
        for f in os.listdir(workspace_folder):
            if f.startswith('glenigan_v') and f.endswith('.db') and f not in candidates:
                candidates.append(f)
    except OSError:
        pass

    for name in candidates:
        path = os.path.join(workspace_folder, name)
        if os.path.exists(path):
            # Quick health check
            try:
                conn = sqlite3.connect(path)
                result = conn.execute("PRAGMA integrity_check").fetchone()
                has_projects = conn.execute(
                    "SELECT COUNT(*) FROM projects"
                ).fetchone()[0]
                conn.close()
                if result[0] == 'ok' and has_projects > 0:
                    return path
            except Exception:
                continue  # Corrupted, try next

    return None  # No healthy DB found
```

## Usage in Skills

Every skill should start with:

```python
db_path = find_glenigan_db(workspace_folder)
if not db_path:
    # No database — either run /glenigan-init or tell the user
    print("No Glenigan database found. Run /glenigan-init first.")
```

Then follow the FUSE constraints (see `references/fuse-constraints.md`) for all SQLite operations.

## Recovery from SQL Dump

If no healthy `.db` file exists but a `.sql` dump does:

```python
import glob

sql_files = sorted(
    glob.glob(os.path.join(workspace_folder, 'glenigan*.sql')),
    key=os.path.getmtime, reverse=True
)
if sql_files:
    # Recover from newest dump
    tmp_path = f"/tmp/glenigan_{uuid.uuid4().hex[:8]}.db"
    conn = sqlite3.connect(tmp_path)
    with open(sql_files[0]) as f:
        conn.executescript(f.read())
    conn.close()

    dest = os.path.join(workspace_folder, 'glenigan_v2.db')
    shutil.copy2(tmp_path, dest)
    os.remove(tmp_path)
    db_path = dest
```

## Why Not a Config File?

A config file (`db_config.json` with `{"current_db": "glenigan_v2.db"}`) was considered but rejected:
- Config files can also get corrupted/stale on the FUSE mount
- The discovery function is 20 lines and self-healing
- It finds the right DB even after session restarts with no state
