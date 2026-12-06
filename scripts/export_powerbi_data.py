"""Export the Power BI data model from the analytics schema to dashboard/data/.

Run after building the database (sql/00_build_database.sql):

    python scripts/export_powerbi_data.py

Connection settings come from PGHOST / PGPORT / PGUSER / PGDATABASE; the
password from PGPASSWORD or a pgpass file. Writes:

    dashboard/data/discharge_summary.parquet   fact table (~450k rows)
    dashboard/data/*.csv                       dimension and KPI tables
    dashboard/power_query.m                    Power Query (M) code to load each table

Hospitals also get the overdispersion-adjusted outlier flags from
notebooks/02_statistical_analysis.ipynb (same Spiegelhalter method).
"""

from __future__ import annotations

import os
import re
from pathlib import Path

import numpy as np
import pandas as pd
import sqlalchemy as sa
from scipy import stats

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "dashboard" / "data"
Z998 = stats.norm.ppf(0.999)

ENGINE = sa.create_engine(sa.URL.create(
    "postgresql+psycopg",
    host=os.getenv("PGHOST", "localhost"),
    port=int(os.getenv("PGPORT", "5432")),
    username=os.getenv("PGUSER", "postgres"),
    database=os.getenv("PGDATABASE", "hospital_analytics"),
))


def q(sql: str) -> pd.DataFrame:
    with ENGINE.connect() as conn:
        return pd.read_sql(sa.text(sql), conn)


def short_name(name: str, limit: int = 60) -> str:
    acronyms = {"Nyu": "NYU", "Suny": "SUNY", "Nyp": "NYP", "Uhs": "UHS", "Lij": "LIJ", "Ny": "NY", "Cva": "CVA"}
    small = {"Of", "And", "The", "For", "At", "In"}
    words = str(name).title().split()
    out = " ".join(acronyms.get(w, w.lower() if i and w in small else w) for i, w in enumerate(words))
    out = re.sub(r"'S\b", "'s", out)
    return out if len(out) <= limit else out[:limit].rsplit(" ", 1)[0].rstrip(" -,;") + "…"


def sentence(text: str, limit: int = 60) -> str:
    text = str(text).capitalize()
    return text if len(text) <= limit else text[:limit].rsplit(" ", 1)[0].rstrip(" ,;") + "…"


def overdispersion_adjust(y, s, target=1.0, winsor=10):
    # Spiegelhalter (2005) - identical to notebooks/02_statistical_analysis.ipynb
    y, s = np.asarray(y, float), np.asarray(s, float)
    z = (y - target) / s
    lo, hi = np.percentile(z, [winsor, 100 - winsor])
    n = len(z)
    phi = np.mean(np.clip(z, lo, hi) ** 2)
    w = 1 / s ** 2
    tau2 = max(0.0, (n * phi - (n - 1)) / (w.sum() - (w ** 2).sum() / w.sum()))
    return (y - target) / np.sqrt(s ** 2 + tau2)


def hospitals() -> pd.DataFrame:
    h = q("SELECT * FROM analytics.hospital_kpis")
    h.insert(2, "hospital_label", h.facility_name.map(short_name))
    dup = h.hospital_label.duplicated(keep=False)                   # 3 names belong to 2 facility ids each
    h.loc[dup, "hospital_label"] = h.hospital_label[dup] + " (" + h.facility_id[dup].astype(str) + ")"
    se = q('''
        SELECT f.facility_id, SQRT(SUM((f.length_of_stay - n.mean_los) ^ 2)) / SUM(n.mean_los) AS se_los_oe
        FROM fact_discharges f
        JOIN analytics.los_norms n ON n.drg_code = f.drg_code AND n.severity_code = f.severity_code
        WHERE f.facility_id IS NOT NULL
        GROUP BY f.facility_id
    ''')
    h = h.merge(se, on="facility_id", how="left")
    b = h.is_benchmarkable
    observed = (h.mortality_oe * h.expected_deaths).round()
    h.loc[b, "mortality_z_adj"] = overdispersion_adjust(np.sqrt(observed[b] / h.expected_deaths[b]),
                                                         1 / (2 * np.sqrt(h.expected_deaths[b])))
    h.loc[b, "los_z_adj"] = overdispersion_adjust(h.los_oe[b], h.se_los_oe[b])

    def flag(z, hi_text, lo_text):
        return np.select([z > Z998, z < -Z998, z.notna()], [hi_text, lo_text, "Within limits"], "Not benchmarked")

    h["mortality_outlier"] = flag(h.mortality_z_adj, "More deaths than expected", "Fewer deaths than expected")
    h["los_outlier"] = flag(h.los_z_adj, "Longer stays than expected", "Shorter stays than expected")
    return h.drop(columns="se_los_oe").round(4)


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)

    fact = q("SELECT * FROM analytics.pbi_discharge_summary")
    fact["facility_id"] = fact.facility_id.astype("Int64")          # NULL = redacted for confidentiality
    fact.to_parquet(OUT / "discharge_summary.parquet", index=False)

    tables = {
        "hospitals": hospitals(),
        "drgs": q('''
            SELECT g.drg_code, g.drg_description, g.medical_surgical,
                   k.stays, k.bed_days, k.avg_los, k.mortality_pct, k.markup, k.median_charge, k.avg_cost
            FROM dim_drg g JOIN analytics.drg_kpis k USING (drg_code)
        ''').assign(drg_label=lambda d: d.drg_description.map(sentence)),
        "mdc": q("SELECT mdc_code, mdc_description FROM dim_mdc").assign(
            mdc_label=lambda d: d.mdc_description.map(lambda t: sentence(t, 50))),
        "severity": q("SELECT severity_code, severity_description FROM dim_severity"),
        "payer_groups": pd.DataFrame({"payer_group": ["Medicare", "Medicaid", "Private", "Self-pay", "Other", "Unknown"],
                                      "payer_sort": range(1, 7)}),
        "age_groups": pd.DataFrame({"age_group": ["0-17", "18-29", "30-49", "50-69", "70 or Older"],
                                    "age_sort": range(1, 6)}),
        "hospital_drg_prices": q("SELECT * FROM analytics.hospital_drg_prices"),
    }
    labels = tables["hospitals"][["facility_id", "hospital_label"]]
    tables["hospital_drg_prices"] = (tables["hospital_drg_prices"]
                                     .merge(labels, on="facility_id", how="left")
                                     .merge(tables["drgs"][["drg_code", "drg_label"]], on="drg_code", how="left"))
    for name, df in tables.items():
        df.to_csv(OUT / f"{name}.csv", index=False, encoding="utf-8")

    write_power_query({"discharge_summary": fact, **tables})
    for f in sorted(OUT.iterdir()):
        print(f"{f.relative_to(ROOT)}  {f.stat().st_size / 1024:,.0f} KB")


def m_type(dtype) -> str:
    if pd.api.types.is_bool_dtype(dtype):
        return "type logical"
    if pd.api.types.is_integer_dtype(dtype):
        return "Int64.Type"
    if pd.api.types.is_float_dtype(dtype):
        return "type number"
    return "type text"


def write_power_query(tables: dict[str, pd.DataFrame]) -> None:
    # One Blank Query per table: paste each block into Power Query's Advanced Editor.
    blocks = ['// Power Query (M) code for the dashboard data model. Generated by scripts/export_powerbi_data.py.',
              '// 1. Create a text parameter named DataFolder holding the full path to dashboard\\data\\',
              '//    (with a trailing backslash), e.g. C:\\repos\\Hospital-Management-System\\dashboard\\data\\',
              '// 2. For each table: Home > New Source > Blank Query > Advanced Editor, paste the block,',
              '//    and rename the query to the name in its header.', '']
    for name, df in tables.items():
        types = ",\n        ".join(f'{{"{c}", {m_type(t)}}}' for c, t in df.dtypes.items())
        if name == "discharge_summary":
            source = f'Parquet.Document(File.Contents(DataFolder & "{name}.parquet"))'
            body = f'''let
    Source = {source},
    Typed = Table.TransformColumnTypes(Source, {{
        {types}
    }})
in
    Typed'''
        else:
            body = f'''let
    Source = Csv.Document(File.Contents(DataFolder & "{name}.csv"), [Delimiter = ",", Encoding = 65001, QuoteStyle = QuoteStyle.Csv]),
    Headers = Table.PromoteHeaders(Source, [PromoteAllScalars = true]),
    Typed = Table.TransformColumnTypes(Headers, {{
        {types}
    }}, "en-US")
in
    Typed'''
        blocks.append(f"// ===== Query: {name} =====\n{body}\n")
    (ROOT / "dashboard" / "power_query.m").write_text("\n".join(blocks), encoding="utf-8")


if __name__ == "__main__":
    main()
