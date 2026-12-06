"""Generate the Power BI project (PBIP) for the dashboard from the exported data.

    python scripts/export_powerbi_data.py      # data extracts
    python scripts/build_powerbi_project.py    # this script

Writes dashboard/NY_Hospital_Analytics.pbip with:
  NY_Hospital_Analytics.SemanticModel/  data model in TMDL (tables, relationships, measures)
  NY_Hospital_Analytics.Report/         5 report pages in PBIR (JSON)

Open the .pbip in Power BI Desktop and click Refresh to load the data.
Measures come from dashboard/measures.dax; table schemas from dashboard/data/.
"""

from __future__ import annotations

import json
import re
import shutil
import uuid
from pathlib import Path

import pandas as pd

ROOT = Path(__file__).resolve().parent.parent
DASH = ROOT / "dashboard"
DATA = DASH / "data"
NAME = "NY_Hospital_Analytics"
MODEL = DASH / f"{NAME}.SemanticModel"
REPORT = DASH / f"{NAME}.Report"
SCHEMA = "https://developer.microsoft.com/json-schemas/fabric"

# ---------------------------------------------------------------------------
# Semantic model (TMDL)
# ---------------------------------------------------------------------------

# Columns visible in report view, with sort-by and format settings. Every other
# column of these tables is hidden (keys, sort helpers, all raw fact columns).
VISIBLE = {
    "hospitals": ["hospital_label", "facility_name", "hospital_county", "region", "peer_group", "is_benchmarkable",
                  "stays", "avg_los", "los_oe", "mortality_pct", "expected_deaths", "mortality_oe", "markup",
                  "charge_index", "cost_index", "cost_per_day", "pct_medicaid", "mortality_outlier", "los_outlier"],
    "drgs": ["drg_label", "drg_description", "medical_surgical"],
    "mdc": ["mdc_label"],
    "severity": ["severity_description"],
    "payer_groups": ["payer_group"],
    "age_groups": ["age_group"],
    "hospital_drg_prices": ["hospital_label", "region", "drg_label", "drg_description", "severity_description", "stays",
                            "median_charge", "median_cost", "state_median_charge", "price_ratio"],
}
SORT_BY = {("age_groups", "age_group"): "age_sort", ("payer_groups", "payer_group"): "payer_sort",
           ("severity", "severity_description"): "severity_code"}
FORMATS = {"median_charge": r"\$#,0", "median_cost": r"\$#,0", "state_median_charge": r"\$#,0",
           "cost_per_day": r"\$#,0", "price_ratio": "0.00", "los_oe": "0.00", "mortality_oe": "0.00",
           "markup": "0.00", "charge_index": "0.00", "cost_index": "0.00", "avg_los": "0.00"}

RELATIONSHIPS = [
    ("discharge_summary", "facility_id", "hospitals", "facility_id"),
    ("discharge_summary", "drg_code", "drgs", "drg_code"),
    ("discharge_summary", "mdc_code", "mdc", "mdc_code"),
    ("discharge_summary", "severity_code", "severity", "severity_code"),
    ("discharge_summary", "payer_group", "payer_groups", "payer_group"),
    ("discharge_summary", "age_group", "age_groups", "age_group"),
    ("hospital_drg_prices", "facility_id", "hospitals", "facility_id"),
    ("hospital_drg_prices", "drg_code", "drgs", "drg_code"),
    ("hospital_drg_prices", "severity_code", "severity", "severity_code"),
]


def q(name: str) -> str:
    """Quote a TMDL object name when it has anything but letters, digits and underscores."""
    return name if re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]*", name) else "'" + name.replace("'", "''") + "'"


def tmdl_type(dtype) -> tuple[str, str]:
    if pd.api.types.is_bool_dtype(dtype):
        return "boolean", "type logical"
    if pd.api.types.is_integer_dtype(dtype):
        return "int64", "Int64.Type"
    if pd.api.types.is_float_dtype(dtype):
        return "double", "type number"
    return "string", "type text"


def load(name: str) -> pd.DataFrame:
    if name == "discharge_summary":
        return pd.read_parquet(DATA / f"{name}.parquet")
    return pd.read_csv(DATA / f"{name}.csv")


def m_source(name: str, df: pd.DataFrame) -> str:
    types = ",\n".join(f'        {{"{c}", {tmdl_type(t)[1]}}}' for c, t in df.dtypes.items())
    if name == "discharge_summary":
        src = f'Parquet.Document(File.Contents(DataFolder & "{name}.parquet"))'
        return f"let\n    Source = {src},\n    Typed = Table.TransformColumnTypes(Source, {{\n{types}\n    }})\nin\n    Typed"
    src = f'Csv.Document(File.Contents(DataFolder & "{name}.csv"), [Delimiter = ",", Encoding = 65001, QuoteStyle = QuoteStyle.Csv])'
    return (f"let\n    Source = {src},\n    Headers = Table.PromoteHeaders(Source, [PromoteAllScalars = true]),\n"
            f"    Typed = Table.TransformColumnTypes(Headers, {{\n{types}\n    }}, \"en-US\")\nin\n    Typed")


def indent(text: str, tabs: int) -> str:
    return "\n".join("\t" * tabs + line if line.strip() else "" for line in text.splitlines())


def table_tmdl(name: str, df: pd.DataFrame) -> str:
    out = [f"table {q(name)}", f"\tlineageTag: {uuid.uuid5(uuid.NAMESPACE_URL, name)}", ""]
    visible = VISIBLE.get(name, [])
    for col, dtype in df.dtypes.items():
        dt, _ = tmdl_type(dtype)
        out.append(f"\tcolumn {q(col)}")
        out.append(f"\t\tdataType: {dt}")
        if col not in visible:
            out.append("\t\tisHidden")
        if col in FORMATS:
            out.append(f"\t\tformatString: {FORMATS[col]}")
        elif dt == "int64":
            out.append("\t\tformatString: 0")
        numeric = dt in ("int64", "double")
        out.append(f"\t\tsummarizeBy: {'sum' if numeric and name == 'discharge_summary' and not col.endswith(('_id', '_code')) else 'none'}")
        out.append(f"\t\tsourceColumn: {col}")
        if (name, col) in SORT_BY:
            out.append(f"\t\tsortByColumn: {SORT_BY[(name, col)]}")
        out.append(f"\t\tlineageTag: {uuid.uuid5(uuid.NAMESPACE_URL, name + '.' + col)}")
        out.append("")
        out.append("\t\tannotation SummarizationSetBy = User")
        out.append("")
    out.append(f"\tpartition {q(name)} = m")
    out.append("\t\tmode: import")
    out.append("\t\tsource =")
    out.append(indent(m_source(name, df), 4))
    out.append("")
    return "\n".join(out) + "\n"


def parse_measures() -> list[dict]:
    """Read dashboard/measures.dax: a '// Format: X   Folder: Y' comment, then 'Name = expression'."""
    lines = (DASH / "measures.dax").read_text(encoding="utf-8").splitlines()
    measures, meta, i = [], {}, 0
    while i < len(lines):
        line = lines[i]
        m = re.match(r"//\s*(?:Format:\s*(.*?)\s{2,})?Folder:\s*(.+)$", line) or re.match(r"//\s*Format:\s*(.*?)\s{2,}Folder:\s*(.+)$", line)
        if m:
            meta = {"format": m.group(1), "folder": m.group(2).strip()}
        elif not line.startswith("//") and re.match(r"^[A-Za-z%][^=]*?\s=(\s|$)", line) and meta:
            name, _, first = line.partition(" = ")
            if not _:
                name, first = line.rstrip(" ="), ""
            body = [first] if first.strip() else []
            i += 1
            while i < len(lines) and lines[i].strip() and not lines[i].startswith("//"):
                body.append(lines[i])
                i += 1
            measures.append({"name": name.strip(), "expr": "\n".join(body).strip(), **meta})
            meta = {}
            continue
        i += 1
    return measures


def measures_tmdl(measures: list[dict]) -> str:
    out = ["table _Measures", "\tlineageTag: " + str(uuid.uuid5(uuid.NAMESPACE_URL, "_Measures")), ""]
    for m in measures:
        if "\n" in m["expr"]:
            out.append(f"\tmeasure {q(m['name'])} =")
            out.append(indent(m["expr"], 3))
        else:
            out.append(f"\tmeasure {q(m['name'])} = {m['expr']}")
        if m.get("format"):
            out.append(f"\t\tformatString: {m['format']}")
        out.append(f"\t\tdisplayFolder: {m['folder']}")
        out.append(f"\t\tlineageTag: {uuid.uuid5(uuid.NAMESPACE_URL, 'measure.' + m['name'])}")
        out.append("")
    out += ["\tcolumn Placeholder", "\t\tdataType: string", "\t\tisHidden", "\t\tsummarizeBy: none",
            "\t\tsourceColumn: Placeholder", "\t\tlineageTag: " + str(uuid.uuid5(uuid.NAMESPACE_URL, "_Measures.ph")), "",
            "\tpartition _Measures = m", "\t\tmode: import", "\t\tsource =",
            indent('let\n    Source = #table(type table [Placeholder = text], {})\nin\n    Source', 4), ""]
    return "\n".join(out) + "\n"


def write_model(tables: dict[str, pd.DataFrame], measures: list[dict]) -> None:
    d = MODEL / "definition"
    (d / "tables").mkdir(parents=True, exist_ok=True)
    (MODEL / "definition.pbism").write_text(json.dumps({
        "$schema": f"{SCHEMA}/item/semanticModel/definitionProperties/1.0.0/schema.json",
        "version": "4.2", "settings": {}}, indent=2), encoding="utf-8")
    (d / "database.tmdl").write_text("database\n\tcompatibilityLevel: 1600\n", encoding="utf-8")
    order = ["DataFolder", *tables, "_Measures"]
    (d / "model.tmdl").write_text(
        "model Model\n\tculture: en-US\n\tdefaultPowerBIDataSourceVersion: powerBI_V3\n\tsourceQueryCulture: en-US\n"
        "\tdataAccessOptions\n\t\tlegacyRedirects\n\t\treturnErrorValuesAsNull\n\n"
        f"annotation PBI_QueryOrder = {json.dumps(order)}\n\n"
        "annotation __PBI_TimeIntelligenceEnabled = 0\n\n"
        + "".join(f"ref table {q(t)}\n" for t in [*tables, "_Measures"]), encoding="utf-8")
    folder = str(DATA) + "\\"
    (d / "expressions.tmdl").write_text(
        f'expression DataFolder = "{folder}" meta [IsParameterQuery=true, Type="Text", IsParameterQueryRequired=true]\n'
        f"\tlineageTag: {uuid.uuid5(uuid.NAMESPACE_URL, 'DataFolder')}\n\n"
        "\tannotation PBI_ResultType = Text\n", encoding="utf-8")
    rel = []
    for f_t, f_c, t_t, t_c in RELATIONSHIPS:
        rel += [f"relationship {uuid.uuid5(uuid.NAMESPACE_URL, f'{f_t}.{f_c}->{t_t}')}",
                f"\tfromColumn: {q(f_t)}.{q(f_c)}", f"\ttoColumn: {q(t_t)}.{q(t_c)}", ""]
    (d / "relationships.tmdl").write_text("\n".join(rel), encoding="utf-8")
    for name, df in tables.items():
        (d / "tables" / f"{name}.tmdl").write_text(table_tmdl(name, df), encoding="utf-8")
    (d / "tables" / "_Measures.tmdl").write_text(measures_tmdl(measures), encoding="utf-8")


# ---------------------------------------------------------------------------
# Report (PBIR)
# ---------------------------------------------------------------------------

def lit(value) -> dict:
    if isinstance(value, bool):
        v = "true" if value else "false"
    elif isinstance(value, (int, float)):
        v = f"{value}D"
    else:
        v = "'" + str(value).replace("'", "''") + "'"
    return {"expr": {"Literal": {"Value": v}}}


def col(entity: str, prop: str, display: str | None = None) -> dict:
    p = {"field": {"Column": {"Expression": {"SourceRef": {"Entity": entity}}, "Property": prop}},
         "queryRef": f"{entity}.{prop}", "nativeQueryRef": prop}
    if display:
        p["displayName"] = display
    return p


def meas(prop: str, display: str | None = None) -> dict:
    p = {"field": {"Measure": {"Expression": {"SourceRef": {"Entity": "_Measures"}}, "Property": prop}},
         "queryRef": f"_Measures.{prop}", "nativeQueryRef": prop}
    if display:
        p["displayName"] = display
    return p


def in_filter(entity: str, prop: str, value: str) -> dict:
    """Saved slicer selection: entity[prop] = value."""
    return {"filter": {"Version": 2, "From": [{"Name": "t", "Entity": entity, "Type": 0}],
                       "Where": [{"Condition": {"In": {
                           "Expressions": [{"Column": {"Expression": {"SourceRef": {"Source": "t"}}, "Property": prop}}],
                           "Values": [[{"Literal": {"Value": "'" + value.replace("'", "''") + "'"}}]]}}}]}}


def series_color(entity: str, prop: str, value: str, color: str) -> dict:
    return {"properties": {"fill": {"solid": {"color": lit(color)}}},
            "selector": {"data": [{"scopeId": {"Comparison": {
                "ComparisonKind": 0,
                "Left": {"Column": {"Expression": {"SourceRef": {"Entity": entity}}, "Property": prop}},
                "Right": {"Literal": {"Value": "'" + value + "'"}}}}}]}}


PAGE_H = 800


class Page:
    def __init__(self, name: str, display: str, title: str):
        self.name, self.display, self.visuals, self.z, self.interactions = name, display, [], 0, []
        self.text(title, 20, 8, 1240, 40, size=18, bold=True)

    def add(self, visual: dict, x, y, w, h, title: str | None = None, sort: dict | None = None, objects=None):
        self.z += 1000
        vid = f"v{len(self.visuals):02d}_{uuid.uuid5(uuid.NAMESPACE_URL, self.name + str(len(self.visuals))).hex[:12]}"
        body = {"visualType": visual["type"]}
        if visual.get("roles"):
            body["query"] = {"queryState": {role: {"projections": projs} for role, projs in visual["roles"].items()}}
            if sort:
                body["query"]["sortDefinition"] = {"sort": [{"field": sort["field"], "direction": sort["dir"]}],
                                                   "isDefaultSort": True}
        if objects:
            body["objects"] = objects
        container = {}
        if title:
            container["title"] = [{"properties": {"show": lit(True), "text": lit(title)}}]
        if visual["type"] not in ("textbox", "slicer"):
            container["border"] = [{"properties": {"show": lit(False)}}]
        if container:
            body["visualContainerObjects"] = container
        body["drillFilterOtherVisuals"] = True
        self.visuals.append({
            "$schema": f"{SCHEMA}/item/report/definition/visualContainer/1.0.0/schema.json",
            "name": vid,
            "position": {"x": x, "y": y, "z": self.z, "width": w, "height": h, "tabOrder": self.z},
            "visual": body,
        })
        return vid

    def text(self, text, x, y, w, h, size=10, bold=False, color="#191919"):
        style = {"fontSize": f"{size}pt", "color": color}
        if bold:
            style["fontWeight"] = "bold"
        return self.add({"type": "textbox"}, x, y, w, h, objects={
            "general": [{"properties": {"paragraphs": [{"textRuns": [{"value": text, "textStyle": style}]}]}}]})

    def card(self, measure, x, y, w=198, h=75, title=None, units=None, size=20):
        labels = {"fontSize": lit(size)}
        if units is not None:
            labels["labelDisplayUnits"] = lit(units)          # 1e6 = millions (locale-neutral)
            labels["labelPrecision"] = lit(2)
        return self.add({"type": "card", "roles": {"Values": [meas(measure)]}}, x, y, w, h, title=title,
                        objects={"labels": [{"properties": labels}],
                                 "categoryLabels": [{"properties": {"show": lit(title is None)}}]})

    def slicer(self, entity, prop, x, y, label, w=240, h=58, single=False, default=None):
        objects = {"data": [{"properties": {"mode": lit("Dropdown")}}]}
        if single:
            objects["selection"] = [{"properties": {"singleSelect": lit(True), "strictSingleSelect": lit(True)}}]
        if default:
            objects["general"] = [{"properties": {"filter": in_filter(entity, prop, default)}}]
        return self.add({"type": "slicer", "roles": {"Values": [col(entity, prop, label)]}}, x, y, w, h, objects=objects)

    def bar(self, category, measures, x, y, w, h, title, kind="clusteredBarChart", series=None, labels=True,
            sort_measure=None, sort_dir="Descending"):
        roles = {"Category": [category], "Y": [meas(m) if isinstance(m, str) else m for m in measures]}
        if series:
            roles["Series"] = [series]
        first = measures[0] if isinstance(measures[0], str) else measures[0]["nativeQueryRef"]
        sort = {"field": meas(sort_measure)["field"], "dir": sort_dir} if sort_measure else None
        objects = {"labels": [{"properties": {"show": lit(labels)}}],
                   "legend": [{"properties": {"showTitle": lit(False), "position": lit("Top")}}],
                   "categoryAxis": [{"properties": {"fontSize": lit(9), "maxMarginFactor": lit(40)}}],
                   "valueAxis": [{"properties": {"showAxisTitle": lit(False)}}]}
        return self.add({"type": kind, "roles": roles}, x, y, w, h, title=title, sort=sort, objects=objects)

    def scatter(self, category, x_m, y_m, x, y, w, h, title, x_label, y_label, size=None, legend=None, colors=None):
        roles = {"Category": [category], "X": [meas(x_m, x_label)], "Y": [meas(y_m, y_label)]}
        if size:
            roles["Size"] = [meas(size)]
        if legend:
            roles["Series"] = [legend]
        objects = {"legend": [{"properties": {"showTitle": lit(False), "position": lit("Top")}}]}
        if colors:
            objects["dataPoint"] = colors
        return self.add({"type": "scatterChart", "roles": roles}, x, y, w, h, title=title, objects=objects)

    def table(self, fields, x, y, w, h, title, sort=None):
        return self.add({"type": "tableEx", "roles": {"Values": fields}}, x, y, w, h, title=title, sort=sort,
                        objects={"total": [{"properties": {"totals": lit(False)}}]})

    def no_filter(self, source, targets):
        self.interactions += [{"source": source, "target": t, "type": "NoFilter"} for t in targets]

    def write(self, folder: Path):
        p = folder / self.name
        (p / "visuals").mkdir(parents=True, exist_ok=True)
        page = {"$schema": f"{SCHEMA}/item/report/definition/page/1.0.0/schema.json",
                "name": self.name, "displayName": self.display, "displayOption": "FitToPage",
                "height": PAGE_H, "width": 1280}
        if self.interactions:
            page["visualInteractions"] = self.interactions
        (p / "page.json").write_text(json.dumps(page, indent=2), encoding="utf-8")
        for v in self.visuals:
            (p / "visuals" / v["name"]).mkdir(exist_ok=True)
            (p / "visuals" / v["name"] / "visual.json").write_text(json.dumps(v, indent=2), encoding="utf-8")


SLICERS = [("hospitals", "region", "Region"), ("hospitals", "peer_group", "Peer group"),
           ("payer_groups", "payer_group", "Payer"), ("age_groups", "age_group", "Age group"),
           ("mdc", "mdc_label", "Body system (MDC)")]
ROW_A, ROW_B, ROW_H = 215, 505, 280       # chart rows on an 800px-high page


def common_header(p: Page):
    p.card("Selection Label", 20, 44, 1240, 26)
    p.visuals[-1]["visual"]["objects"] = {
        "labels": [{"properties": {"fontSize": lit(10), "color": {"solid": {"color": lit("#666666")}}}}],
        "categoryLabels": [{"properties": {"show": lit(False)}}]}
    for i, (e, c, label) in enumerate(SLICERS):
        p.slicer(e, c, 20 + i * 250, 72, label)


def cards(p: Page, items, y=134, width=1240):
    w = (width - 10 * (len(items) - 1)) // len(items)
    for i, item in enumerate(items):
        m, t = item[0], item[1]
        p.card(m, 20 + i * (w + 10), y, w, 74, title=t, units=item[2] if len(item) > 2 else None)


OUTLIER_COLORS = [series_color("hospitals", "mortality_outlier", "Within limits", "#C2C2C2"),
                  series_color("hospitals", "mortality_outlier", "More deaths than expected", "#EC4647"),
                  series_color("hospitals", "mortality_outlier", "Fewer deaths than expected", "#257DE0")]


def build_pages() -> list[Page]:
    hosp_label = col("hospitals", "hospital_label", "Hospital")
    region = col("hospitals", "region", "Region")
    payer, age = col("payer_groups", "payer_group", "Payer"), col("age_groups", "age_group", "Age group")
    drg = col("drgs", "drg_label", "DRG")
    pages = []

    p = Page("p1_overview", "Executive overview", "2.2 million hospital stays in New York State, 2024")
    common_header(p)
    cards(p, [("Stays", "Hospital stays", 1000000), ("Avg Length of Stay", "Avg stay (days)"),
              ("Mortality %", "In-hospital mortality"), ("Total Charges", "Total charges"),
              ("Markup", "Markup (x)"), ("Government Payer %", "Medicare or Medicaid")])
    p.bar(age, [meas("% of Stays", "Share of stays"), meas("% of Costs", "Share of costs")], 20, ROW_A, 610, ROW_H,
          "Patients 50+ are 59% of stays but 69% of the cost of care", labels=False)
    p.bar(drg, [meas("Bed Days (Top 10 DRGs)", "Bed-days")], 650, ROW_A, 610, ROW_H,
          "Sepsis uses the most bed-days (top 10 DRGs)", sort_measure="Bed Days (Top 10 DRGs)")
    p.bar(region, [meas("Stays (Named Hospitals)", "Stays")], 20, ROW_B, 610, ROW_H, "Hospital stays by region",
          sort_measure="Stays (Named Hospitals)")
    p.bar(region, [meas("Stays (Named Hospitals)", "Stays")], 650, ROW_B, 610, ROW_H,
          "Payer mix by region: Medicaid covers 36% of NYC stays", kind="hundredPercentStackedBarChart",
          series=payer, labels=False)
    pages.append(p)

    p = Page("p2_prices", "Prices and markup", "The same stay can be charged 10x–19x more depending on the hospital")
    common_header(p)
    cards(p, [("Total Charges", "Total charges"), ("Total Costs", "Estimated cost of care"),
              ("Markup", "Markup (x)"), ("Charge Index", "Charge index (1 = state average)")])
    markup = p.bar(region, [meas("Markup (Named Hospitals)", "Markup")], 20, ROW_A, 400, ROW_H,
                   "Markup by region (charges ÷ cost)", sort_measure="Markup (Named Hospitals)")
    scatter = p.scatter(hosp_label, "Benchmark Cost Index", "Benchmark Charge Index", 440, ROW_A, 820, ROW_H,
                        "Some hospitals charge twice the state average for the same patients",
                        "Cost index (1 = state average)", "Charge index (1 = state average)")
    s1 = p.slicer("drgs", "drg_label", 20, ROW_B, "DRG", w=400, single=True, default="Vaginal delivery")
    s2 = p.slicer("severity", "severity_description", 20, ROW_B + 60, "Severity", w=400, single=True, default="Moderate")
    p.text("Pick a DRG and severity: the table compares what each hospital typically charges for that stay with the "
           "statewide median. Price ratio 2.0 = twice the state median. Hospitals with 20+ such stays.",
           20, ROW_B + 125, 400, 100, size=10, color="#666666")
    p.table([col("hospital_drg_prices", "hospital_label", "Hospital"), col("hospital_drg_prices", "region", "Region"),
             col("hospital_drg_prices", "stays", "Stays"), col("hospital_drg_prices", "median_charge", "Median charge"),
             col("hospital_drg_prices", "state_median_charge", "State median"),
             col("hospital_drg_prices", "price_ratio", "Price ratio")],
            440, ROW_B, 820, ROW_H, "What each hospital typically charges vs the state median",
            sort={"field": col("hospital_drg_prices", "price_ratio")["field"], "dir": "Descending"})
    card_ids = [v["name"] for v in p.visuals if v["visual"]["visualType"] == "card"]
    for s_ in (s1, s2):
        p.no_filter(s_, [markup, scatter, *card_ids])
    pages.append(p)

    p = Page("p3_operations", "Length of stay and flow", "Stays of 15+ days are 8% of admissions but 37% of bed-days")
    common_header(p)
    cards(p, [("Avg Length of Stay", "Avg stay (days)"), ("LOS O/E", "Stay O/E"),
              ("Long Stays %", "15+ day stays"), ("Long Stay Bed-Day Share", "Their bed-days"),
              ("ED Admission %", "Via the ED"), ("Left AMA %", "Left against advice")])
    p.bar(payer, [meas("LOS O/E", "LOS O/E")], 20, ROW_A, 400, ROW_H, "Stay vs expected by payer (1 = as expected)",
          sort_measure="LOS O/E")
    p.bar(payer, [meas("Left AMA %", "Left against advice")], 440, ROW_A, 400, ROW_H,
          "Left against medical advice, by payer", sort_measure="Left AMA %")
    p.bar(age, [meas("Discharged Home %", "Went home"), meas("Mortality %", "Died in hospital")], 860, ROW_A, 400, ROW_H,
          "Only 4 in 10 patients aged 70+ go home", labels=False)
    p.bar(hosp_label, [meas("Excess Bed Days (Top 15 Hospitals)", "Excess bed-days")], 20, ROW_B, 1240, ROW_H,
          "General hospitals with the most excess bed-days for their case mix (top 15)",
          sort_measure="Excess Bed Days (Top 15 Hospitals)")
    pages.append(p)

    p = Page("p4_performance", "Hospital performance", "Only 5 of 144 general hospitals are confirmed mortality outliers")
    common_header(p)
    p.scatter(hosp_label, "Benchmark LOS O/E", "Benchmark Mortality O/E", 20, 128, 620, 610,
              "Shorter stays go with fewer deaths (O/E: 1 = as expected)", "Length of stay O/E", "Mortality O/E",
              legend=col("hospitals", "mortality_outlier", "Mortality"), colors=OUTLIER_COLORS)
    p.table([hosp_label, col("hospitals", "region", "Region"), meas("Benchmark Stays", "Stays"),
             meas("Benchmark LOS O/E", "LOS O/E"), meas("Benchmark Mortality O/E", "Mortality O/E"),
             meas("Benchmark Charge Index", "Charge index"), col("hospitals", "mortality_outlier", "Mortality outlier"),
             col("hospitals", "los_outlier", "Length-of-stay outlier")], 660, 128, 600, 610,
            "Scorecard: general hospitals with 1,000+ stays (highest mortality O/E first)",
            sort={"field": meas("Benchmark Mortality O/E")["field"], "dir": "Descending"})
    p.text("O/E = observed ÷ expected for patients with the same DRG and risk group (1 = as expected). Outlier flags use "
           "overdispersion-adjusted 99.8% limits (Spiegelhalter method), see docs/statistical_findings.md. "
           "Mortality O/E is shown for hospitals with 50+ expected deaths, plus confirmed outliers.",
           20, 748, 1240, 44, size=9, color="#666666")
    pages.append(p)

    p = Page("p5_hospital", "Hospital detail", "Hospital detail: pick a hospital to compare it with New York State")
    p.slicer("hospitals", "hospital_label", 20, 52, "Hospital", w=500, single=True, default="Mount Sinai Hospital")
    p.card("Hospital Title", 540, 52, 720, 50)
    p.visuals[-1]["visual"]["objects"] = {"labels": [{"properties": {"fontSize": lit(14)}}],
                                          "categoryLabels": [{"properties": {"show": lit(False)}}]}
    cards(p, [("Stays", "Hospital stays"), ("Avg Length of Stay", "Avg stay (days)"),
              ("LOS O/E", "Stay O/E"), ("Mortality O/E", "Deaths O/E"),
              ("Markup", "Markup (x)"), ("Cost per Bed Day", "Cost per bed-day")], y=112)
    p.text("New York State: average stay 5.81 days · mortality 2.48% · markup 3.43x · cost per bed-day $4,547. "
           "O/E compares the hospital with patients of the same DRG and risk group statewide (1 = as expected).",
           20, 196, 1240, 30, size=10, color="#666666")
    for i, (m_, t) in enumerate([("Peer Group Label", "Peer group"), ("Mortality Outlier Label", "Mortality outlier status"),
                                 ("LOS Outlier Label", "Length-of-stay outlier status")]):
        p.card(m_, 20 + i * 420, 226, 400, 68, title=t, size=13)
    p.bar(payer, [meas("% of Stays", "Share of stays")], 20, 300, 400, 490, "Payer mix", sort_measure="% of Stays")
    p.bar(drg, [meas("Stays (Top 10 DRGs)", "Stays")], 440, 300, 400, 490, "Main services (top 10 DRGs)",
          sort_measure="Stays (Top 10 DRGs)")
    p.table([col("hospital_drg_prices", "price_ratio", "vs state"), col("hospital_drg_prices", "stays", "Stays"),
             col("hospital_drg_prices", "severity_description", "Severity"), col("hospital_drg_prices", "drg_label", "DRG")],
            860, 300, 400, 490, "Typical charge vs state median (2.0 = twice), most common stays first",
            sort={"field": col("hospital_drg_prices", "stays")["field"], "dir": "Descending"})
    pages.append(p)
    return pages


def write_report(pages: list[Page]) -> None:
    d = REPORT / "definition"
    (d / "pages").mkdir(parents=True, exist_ok=True)
    res = REPORT / "StaticResources" / "RegisteredResources"
    res.mkdir(parents=True, exist_ok=True)
    shutil.copy(DASH / "hospital_theme.json", res / "hospital_theme.json")
    (REPORT / "definition.pbir").write_text(json.dumps({
        "$schema": f"{SCHEMA}/item/report/definitionProperties/1.0.0/schema.json",
        "version": "4.0", "datasetReference": {"byPath": {"path": f"../{NAME}.SemanticModel"}}}, indent=2), encoding="utf-8")
    (d / "version.json").write_text(json.dumps({
        "$schema": f"{SCHEMA}/item/report/definition/versionMetadata/1.0.0/schema.json", "version": "2.0.0"}, indent=2),
        encoding="utf-8")
    (d / "report.json").write_text(json.dumps({
        "$schema": f"{SCHEMA}/item/report/definition/report/1.0.0/schema.json",
        "themeCollection": {"customTheme": {"name": "hospital_theme.json", "reportVersionAtImport": "5.59",
                                            "type": "RegisteredResources"}},
        "resourcePackages": [{"name": "RegisteredResources", "type": "RegisteredResources",
                              "items": [{"name": "hospital_theme.json", "path": "hospital_theme.json", "type": "CustomTheme"}]}],
        "layoutOptimization": "None",
        "settings": {"useStylableVisualContainerHeader": True, "defaultDrillFilterOtherVisuals": True},
    }, indent=2), encoding="utf-8")
    (d / "pages" / "pages.json").write_text(json.dumps({
        "$schema": f"{SCHEMA}/item/report/definition/pagesMetadata/1.0.0/schema.json",
        "pageOrder": [p.name for p in pages], "activePageName": pages[0].name}, indent=2), encoding="utf-8")
    for p in pages:
        p.write(d / "pages")


def main() -> None:
    for folder in (MODEL / "definition", REPORT / "definition", REPORT / "StaticResources"):
        if folder.exists():
            shutil.rmtree(folder)
    names = ["discharge_summary", "hospitals", "drgs", "mdc", "severity", "payer_groups", "age_groups", "hospital_drg_prices"]
    tables = {n: load(n) for n in names}
    measures = parse_measures()
    write_model(tables, measures)
    write_report(build_pages())
    (DASH / f"{NAME}.pbip").write_text(json.dumps({
        "$schema": f"{SCHEMA}/pbip/pbipProperties/1.0.0/schema.json", "version": "1.0",
        "artifacts": [{"report": {"path": f"{NAME}.Report"}}], "settings": {"enableAutoRecovery": True}}, indent=2),
        encoding="utf-8")
    print(f"{len(measures)} measures, {len(tables)} tables, {sum(len(p.visuals) for p in build_pages())} visuals on 5 pages")


if __name__ == "__main__":
    main()
