"""Shared helpers for the analysis notebooks: database access and chart style.

Connection settings come from the standard PostgreSQL environment variables
(PGHOST, PGPORT, PGUSER, PGDATABASE). The password is read by the driver from
PGPASSWORD or a pgpass file and is never stored in code.

Chart style follows a colorblind-validated palette: thin marks, hairline grid,
one value axis per chart, and a data table under every chart in the notebooks.
"""

from __future__ import annotations

import os
import re
from pathlib import Path

import matplotlib.pyplot as plt
import matplotlib.ticker as mtick
import pandas as pd
import sqlalchemy as sa
from matplotlib import font_manager

# ---------------------------------------------------------------------------
# Database
# ---------------------------------------------------------------------------

ENGINE = sa.create_engine(sa.URL.create(
    "postgresql+psycopg",
    host=os.getenv("PGHOST", "localhost"),
    port=int(os.getenv("PGPORT", "5432")),
    username=os.getenv("PGUSER", "postgres"),
    database=os.getenv("PGDATABASE", "hospital_analytics"),
))


def q(sql: str, **params) -> pd.DataFrame:
    """Run a query and return the result as a DataFrame."""
    with ENGINE.connect() as conn:
        return pd.read_sql(sa.text(sql), conn, params=params)


# ---------------------------------------------------------------------------
# Output
# ---------------------------------------------------------------------------

FIG_DIR = Path(__file__).resolve().parent.parent / "reports" / "figures"
FIG_DIR.mkdir(parents=True, exist_ok=True)
SOURCE = "Source: NYS DOH SPARCS De-Identified Inpatient Discharges, 2024."

# ---------------------------------------------------------------------------
# Palette (validated for colorblind separation; see README)
# ---------------------------------------------------------------------------

INK, INK_2 = "#191919", "#666666"
GRID, AXIS = "#e7e7e7", "#c2c2c2"
BLUE, ORANGE, RED = "#257de0", "#f47230", "#ec4647"
MUTED = "#c2c2c2"                                                   # de-emphasised marks
RAMP_5 = ["#84b9f3", "#519ced", "#2370cd", "#1757ac", "#0e3d7e"]    # ordered: light = low
RAMP_4 = ["#84b9f3", "#338ced", "#1b64be", "#0e3d7e"]

# Use the first system sans that is installed (Segoe UI on Windows, Helvetica on macOS).
_installed = {f.name for f in font_manager.fontManager.ttflist}
FONTS = [f for f in ["Segoe UI", "Helvetica Neue", "Helvetica", "Arial"] if f in _installed] + ["DejaVu Sans"]

plt.rcParams.update({
    "font.family": FONTS,
    "font.size": 10,
    "text.color": INK,
    "axes.labelcolor": INK_2,
    "axes.edgecolor": AXIS,
    "axes.linewidth": 0.8,
    "axes.grid": True,
    "grid.color": GRID,
    "grid.linewidth": 0.8,
    "axes.axisbelow": True,
    "axes.spines.top": False,
    "axes.spines.right": False,
    "xtick.color": INK_2,
    "ytick.color": INK_2,
    "xtick.major.size": 0,
    "ytick.major.size": 0,
    "legend.frameon": False,
    "figure.facecolor": "white",
    "axes.facecolor": "white",
    "figure.dpi": 110,
    "savefig.dpi": 160,
    "savefig.bbox": "tight",
})

money = mtick.FuncFormatter(lambda x, _: f"${x / 1000:,.0f}k" if x < 1e6 else f"${x / 1e6:,.1f}M")
pct = mtick.PercentFormatter(decimals=0)

# ---------------------------------------------------------------------------
# Chart helpers
# ---------------------------------------------------------------------------


def finish(fig, name: str, title: str, subtitle: str, note: str = SOURCE) -> None:
    """Place title, subtitle and source note from the drawn layout, then save the PNG."""
    fig.canvas.draw()
    r = fig.canvas.get_renderer()
    w, h = fig.get_size_inches()
    to_in = fig.dpi_scale_trans.inverted()
    whole = fig.get_tightbbox(r)                                    # inches
    top = max(ax.get_tightbbox(r).transformed(to_in).y1 for ax in fig.axes)
    x = whole.x0 / w
    fig.text(x, (top + 0.14) / h, subtitle, fontsize=10, color=INK_2, ha="left", va="bottom")
    fig.text(x, (top + 0.40) / h, title, fontsize=13.5, fontweight="bold", color=INK, ha="left", va="bottom")
    fig.text(x, (whole.y0 - 0.12) / h, note, fontsize=8, color=INK_2, ha="left", va="top")
    fig.savefig(FIG_DIR / f"{name}.png")


ACRONYMS = {"Nyu": "NYU", "Suny": "SUNY", "Nyp": "NYP", "Uhs": "UHS", "Lij": "LIJ", "Ny": "NY", "Cva": "CVA"}
SMALL_WORDS = {"Of", "And", "The", "For", "At", "In"}


def short_name(name: str, limit: int = 30) -> str:
    """Title-case an upper-case source name, keep acronyms, trim at a word boundary."""
    words = str(name).title().split()
    out = " ".join(ACRONYMS.get(w, w.lower() if i and w in SMALL_WORDS else w) for i, w in enumerate(words))
    out = re.sub(r"'S\b", "'s", out)
    if len(out) > limit:
        out = out[:limit].rsplit(" ", 1)[0].rstrip(" -,;") + "…"
    return out


def trim(text: str, limit: int = 52) -> str:
    """Sentence-case a description, drop parentheticals, trim at a word boundary."""
    text = re.sub(r"\s*\(.*\)", "", str(text)).capitalize()
    return text if len(text) <= limit else text[:limit].rsplit(" ", 1)[0].rstrip(" ,;") + "…"


def label_points(ax, rows: pd.DataFrame, x: str, y: str, name: str = "facility_name", min_gap: float = 12) -> None:
    """Label selected points; nudge a label down when it would collide with one already placed."""
    to_pt = 72 / ax.figure.dpi
    placed = []
    for r in rows.sort_values(y, ascending=False).itertuples():
        px, py = ax.transData.transform((getattr(r, x), getattr(r, y)))
        px, py = px * to_pt, py * to_pt
        oy = 3
        while any(abs(py + oy - qy) < min_gap and abs(px - qx) < 150 for qx, qy in placed):
            oy -= min_gap
        placed.append((px, py + oy))
        ax.annotate(short_name(getattr(r, name)), (getattr(r, x), getattr(r, y)), xytext=(7, oy),
                    textcoords="offset points", fontsize=8, color=INK, va="center",
                    arrowprops=dict(arrowstyle="-", color=AXIS, lw=0.6) if oy < -4 else None)


# APR-DRG short labels for charts
DRG_LABELS = {45: "Stroke (CVA with infarction)", 194: "Heart failure", 463: "Kidney & urinary tract infection",
              540: "Cesarean section", 560: "Vaginal delivery", 640: "Normal newborn (over 2.5 kg)",
              720: "Septicemia", 750: "Schizophrenia"}
