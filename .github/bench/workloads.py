"""fsync-heavy workloads for the benchmark workflow."""

import os
import sqlite3
import sys


def small_files(directory: str, count: int = 1000) -> None:
    os.makedirs(directory, exist_ok=True)
    payload = os.urandom(4096)
    for i in range(count):
        with open(os.path.join(directory, f"{i}.bin"), "wb") as f:
            f.write(payload)
            f.flush()
            os.fsync(f.fileno())


def sqlite_inserts(path: str, rows: int = 1000) -> None:
    # isolation_level=None is autocommit, so every INSERT is its own durable transaction.
    db = sqlite3.connect(path, isolation_level=None)
    db.execute("PRAGMA synchronous = FULL")
    db.execute("CREATE TABLE t (id INTEGER PRIMARY KEY, value TEXT)")
    for i in range(rows):
        db.execute("INSERT INTO t (value) VALUES (?)", (str(i),))
    db.close()


WORKLOADS = {"files": small_files, "sqlite": sqlite_inserts}

if __name__ == "__main__":
    if len(sys.argv) != 3 or sys.argv[1] not in WORKLOADS:
        sys.exit(f"usage: workloads.py {{{'|'.join(WORKLOADS)}}} <path>")
    WORKLOADS[sys.argv[1]](sys.argv[2])
