"""Download the NY SPARCS 2024 inpatient discharge data (de-identified public use file).

Source: New York State Department of Health, Health Data NY
Dataset: Hospital Inpatient Discharges (SPARCS De-Identified): 2024
Page:    https://health.data.ny.gov/d/sf4k-39ay
API:     https://health.data.ny.gov/resource/sf4k-39ay.csv  (Socrata SODA)

The full year is ~2.2M rows (~1 GB), so the raw file is kept out of git
(see .gitignore). Run this once before loading the database:

    python scripts/download_data.py

Pages through the API in a stable order (:id) and writes one CSV with
snake_case column names to data/raw/sparcs_inpatient_2024.csv.
"""

from __future__ import annotations

import sys
import time
from pathlib import Path

import requests

DATASET_ID = "sf4k-39ay"
BASE_URL = f"https://health.data.ny.gov/resource/{DATASET_ID}.csv"
PAGE_SIZE = 250_000
OUT_PATH = Path(__file__).resolve().parent.parent / "data" / "raw" / "sparcs_inpatient_2024.csv"


def expected_rows(session: requests.Session) -> int:
    resp = session.get(BASE_URL.replace(".csv", ".json"), params={"$select": "count(*)"}, timeout=60)
    resp.raise_for_status()
    return int(resp.json()[0]["count"])


def fetch_page(session: requests.Session, offset: int, retries: int = 5) -> str:
    params = {"$limit": PAGE_SIZE, "$offset": offset, "$order": ":id"}
    for attempt in range(1, retries + 1):
        try:
            resp = session.get(BASE_URL, params=params, timeout=600)
            resp.raise_for_status()
            resp.encoding = "utf-8"
            return resp.text
        except requests.RequestException as exc:
            if attempt == retries:
                raise
            wait = 10 * attempt
            print(f"  page at offset {offset:,} failed ({exc}); retrying in {wait}s")
            time.sleep(wait)
    raise RuntimeError("unreachable")


def main() -> int:
    if OUT_PATH.exists() and "--force" not in sys.argv:
        print(f"{OUT_PATH} already exists; pass --force to download again.")
        return 0

    OUT_PATH.parent.mkdir(parents=True, exist_ok=True)
    tmp_path = OUT_PATH.with_suffix(".csv.part")

    with requests.Session() as session:
        total = expected_rows(session)
        print(f"Downloading {total:,} rows from {BASE_URL}")

        written = 0
        offset = 0
        with tmp_path.open("w", encoding="utf-8", newline="") as out:
            while offset < total:
                text = fetch_page(session, offset)
                header, _, body = text.partition("\n")
                if offset == 0:
                    out.write(header + "\n")
                if not body.strip():
                    break
                out.write(body if body.endswith("\n") else body + "\n")
                # count records, not lines: quoted fields may contain newlines
                page_rows = min(PAGE_SIZE, total - offset)
                written += page_rows
                offset += PAGE_SIZE
                print(f"  {written:,} / {total:,} rows")

    tmp_path.replace(OUT_PATH)
    size_mb = OUT_PATH.stat().st_size / 1_048_576
    print(f"Saved {OUT_PATH} ({size_mb:,.0f} MB)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
