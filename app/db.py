import json
from contextlib import contextmanager
from typing import Any, Generator

import pymysql
from pymysql.cursors import DictCursor

from app.config import settings


def _connect() -> pymysql.connections.Connection:
    return pymysql.connect(
        host=settings.db_host,
        port=settings.db_port,
        user=settings.db_user,
        password=settings.db_password or None,
        database=settings.db_name,
        charset="utf8mb4",
        cursorclass=DictCursor,
        autocommit=False,
    )


@contextmanager
def get_connection() -> Generator[pymysql.connections.Connection, None, None]:
    conn = _connect()
    try:
        yield conn
        conn.commit()
    except Exception:
        conn.rollback()
        raise
    finally:
        conn.close()


def fetch_all_dict(cursor: pymysql.cursors.Cursor) -> list[dict[str, Any]]:
    rows = cursor.fetchall()
    return [dict(r) for r in rows] if rows else []


def call_proc_result_sets(cursor: pymysql.cursors.Cursor, proc: str, args: tuple = ()) -> list[list[dict[str, Any]]]:
    """Call a stored procedure and return its result sets.

    PyMySQL exposes the first result set directly on the cursor used
    for ``callproc``. Our procedures currently return a single SELECT,
    so we keep the implementation simple and wrap that in a list.
    """
    cursor.callproc(proc, args)
    rows = fetch_all_dict(cursor)
    return [rows] if rows else []


def json_for_distribution_items(items: list[dict]) -> str:
    payload = [
        {"stock_id": int(i["stock_id"]), "qte": int(i["qte"]), "benef": int(i.get("benef", 1))}
        for i in items
    ]
    return json.dumps(payload, ensure_ascii=False)
