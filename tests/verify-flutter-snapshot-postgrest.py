#!/usr/bin/env python3
"""Verify the Flutter initial-snapshot PostgREST contracts against applied migrations.

The table/column lists are read directly from SyncEngine so this test cannot
silently drift into a separate, hand-maintained schema contract.
"""
from __future__ import annotations

import json
import os
import re
import sys
from pathlib import Path
from urllib.error import HTTPError, URLError
from urllib.parse import urlencode, quote
from urllib.request import Request, urlopen


def snapshot_tables(source: str, declaration: str) -> list[tuple[str, str, bool]]:
    marker = f"static const {declaration}"
    start = source.find(marker)
    if start < 0:
        raise RuntimeError(f"Could not find {declaration} in SyncEngine")
    end = source.find("];", start)
    if end < 0:
        raise RuntimeError(f"Could not find the end of {declaration}")
    section = source[start:end]
    tables: list[tuple[str, str, bool]] = []
    for match in re.finditer(r"_SnapshotTable\((.*?)\),", section, re.DOTALL):
        block = match.group(1)
        literals = re.findall(r"'([^']*)'", block)
        if len(literals) < 2:
            raise RuntimeError(f"Could not parse a snapshot table in {declaration}: {block}")
        table_name = literals[0]
        columns = "".join(literals[1:])
        has_store_id = re.search(r"hasStoreId\s*:\s*false", block) is None
        if not table_name or not columns:
            raise RuntimeError(f"Empty table or column contract in {declaration}")
        tables.append((table_name, columns, has_store_id))
    if not tables:
        raise RuntimeError(f"No snapshot tables parsed from {declaration}")
    return tables


def main() -> int:
    role = os.environ.get("SNAPSHOT_ROLE", "")
    token_name = "OWNER_ACCESS_TOKEN" if role == "owner" else "SELLER_ACCESS_TOKEN"
    if role not in {"owner", "seller"}:
        raise RuntimeError("SNAPSHOT_ROLE must be owner or seller")

    api_url = os.environ["API_URL"].rstrip("/")
    anon_key = os.environ["ANON_KEY"]
    store_id = os.environ["STORE_ID"]
    token = os.environ[token_name]

    root = Path(__file__).resolve().parents[1]
    source = (root / "apps/atack_plus_app/lib/src/sync_engine.dart").read_text()
    tables = snapshot_tables(source, "_snapshotTables")
    if role == "owner":
        tables += snapshot_tables(source, "_ownerSnapshotTables")

    failures: list[str] = []
    for table_name, columns, has_store_id in tables:
        params = {"select": columns, "limit": "1"}
        if has_store_id:
            params["store_id"] = f"eq.{store_id}"
        url = f"{api_url}/rest/v1/{quote(table_name)}?{urlencode(params)}"
        request = Request(
            url,
            headers={
                "apikey": anon_key,
                "Authorization": f"Bearer {token}",
                "Accept": "application/json",
            },
        )
        try:
            with urlopen(request, timeout=20) as response:
                payload = json.loads(response.read().decode("utf-8"))
                if not isinstance(payload, list):
                    failures.append(f"{table_name}: expected a JSON array")
        except HTTPError as error:
            body = error.read().decode("utf-8", errors="replace")[:700]
            failures.append(f"{table_name}: HTTP {error.code}: {body}")
        except (URLError, TimeoutError, json.JSONDecodeError) as error:
            failures.append(f"{table_name}: {type(error).__name__}: {error}")

    if failures:
        print(f"FAIL: {role} initial snapshot PostgREST contract")
        for failure in failures:
            print(f" - {failure}")
        return 1

    print(f"PASS: {role} initial snapshot PostgREST contract ({len(tables)} tables)")
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except Exception as error:
        print(f"FAIL: snapshot contract setup: {error}", file=sys.stderr)
        raise SystemExit(2)
