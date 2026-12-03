"""One look for every data plot: white background, light grid, KU blue / orange / grey, Arial-like font."""
import matplotlib
from matplotlib import font_manager

KU_BLUE, ORANGE, GREY, GREEN, RED = "#0047BA", "#E07B00", "#7F7F7F", "#2E7D32", "#C62828"


def apply():
    fam = "DejaVu Sans"
    for f in ("Arial", "Liberation Sans"):
        if any(f in x.name for x in font_manager.fontManager.ttflist):
            fam = f
            break
    matplotlib.rcParams.update({
        "font.family": fam, "font.size": 9, "axes.titlesize": 10, "axes.labelsize": 9,
        "axes.edgecolor": "#595959", "axes.linewidth": 0.8, "axes.grid": True, "grid.color": "#E3E3E3",
        "grid.linewidth": 0.7, "axes.spines.top": False, "axes.spines.right": False,
        "axes.prop_cycle": matplotlib.cycler(color=[KU_BLUE, ORANGE, GREY, GREEN, RED]),
        "legend.frameon": False, "legend.fontsize": 8, "xtick.labelsize": 8, "ytick.labelsize": 8,
        "savefig.dpi": 200, "figure.dpi": 100, "lines.linewidth": 1.4,
    })


def measure_box(ax, text, loc="upper left"):
    x, ha = (0.01, "left") if "left" in loc else (0.99, "right")
    y, va = (0.98, "top") if "upper" in loc else (0.02, "bottom")
    ax.text(x, y, text, transform=ax.transAxes, ha=ha, va=va, fontsize=8, family="monospace",
            bbox=dict(fc="white", ec="#BFBFBF", lw=0.8, pad=4))
