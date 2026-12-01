# parse 2D sweep results and generate heatmaps

import re
import os
import sys

DESIGNS = ["behavioral", "behavioral-icg", "structural-baseline", "structural-icg"]
WEIGHT_GRID = [0, 10, 20, 30, 40, 50, 60, 70, 80, 90]
ACT_GRID    = [0, 10, 20, 30, 40, 50, 60, 70, 80, 90]

LABELS = {
    "behavioral":          "Behavioral",
    "behavioral-icg":      "Behavioral ICG",
    "structural-baseline": "Structural Baseline",
    "structural-icg":      "Structural ICG",
}

TOTAL_RE = re.compile(
    r'^Total\s+([\d.e+\-]+)\s+([\d.e+\-]+)\s+([\d.e+\-]+)\s+([\d.e+\-]+)',
    re.MULTILINE
)

data = {}   # data[design][w][a] = total_mw
rows = []
missing = 0

for design in DESIGNS:
    data[design] = {}
    for w in WEIGHT_GRID:
        data[design][w] = {}
        for a in ACT_GRID:
            path = os.path.join(design, "sim_out", "sweep2d",
                                f"power_report_w{w}_a{a}.log")
            if not os.path.exists(path):
                missing += 1
                continue
            m = TOTAL_RE.search(open(path).read())
            if not m:
                missing += 1
                continue
            total_mw = float(m.group(4)) * 1000
            data[design][w][a] = total_mw
            rows.append({
                "design":       design,
                "weight_pct":   w,
                "act_pct":      a,
                "internal_mw":  float(m.group(1)) * 1000,
                "switching_mw": float(m.group(2)) * 1000,
                "leakage_mw":   float(m.group(3)) * 1000,
                "total_mw":     total_mw,
            })

if not rows:
    print("No data found. Run ./run_sweep_2d.sh first.")
    sys.exit(1)

if missing:
    print(f"WARNING: {missing} missing/unparseable log files (shown as --- below)")

with open("sweep_results_2d.csv", "w") as f:
    f.write("design,weight_pct,act_pct,internal_mw,switching_mw,leakage_mw,total_mw\n")
    for r in rows:
        f.write(f"{r['design']},{r['weight_pct']},{r['act_pct']},"
                f"{r['internal_mw']:.4f},{r['switching_mw']:.4f},"
                f"{r['leakage_mw']:.6f},{r['total_mw']:.4f}\n")


def print_heatmap(title, grid_w, grid_a, cell_fn, fmt="{:.3f}"):
    """Print a weight×activation grid table to stdout."""
    cell_w = len(fmt.format(0.0)) + 1
    header = f"{'act→':>6}" + "".join(f"{a:>{cell_w}}" for a in grid_a)
    print(f"\n{'='*len(header)}")
    print(title)
    print(f"{'='*len(header)}")
    print(header)
    print("-" * len(header))
    for w in grid_w:
        row = f"w={w:>3}%"
        for a in grid_a:
            val = cell_fn(w, a)
            row += f" {fmt.format(val):>{cell_w-1}}" if val is not None else f" {'---':>{cell_w-1}}"
        print(row)

# Power heatmaps per design
for design in DESIGNS:
    def cell(w, a, d=design):
        return data[d][w].get(a)
    print_heatmap(
        f"Total Power (mW) - {LABELS[design]}",
        WEIGHT_GRID, ACT_GRID, cell
    )

# ICG saving heatmaps
def saving(w, a, base_design, icg_design):
    b = data[base_design][w].get(a)
    i = data[icg_design][w].get(a)
    if b and i:
        return (b - i) / b * 100
    return None

print_heatmap(
    "ICG Saving % - Behavioral ICG vs Behavioral",
    WEIGHT_GRID, ACT_GRID,
    lambda w, a: saving(w, a, "behavioral", "behavioral-icg"),
    fmt="{:.1f}%"
)

print_heatmap(
    "ICG Saving % - Structural ICG vs Structural Baseline",
    WEIGHT_GRID, ACT_GRID,
    lambda w, a: saving(w, a, "structural-baseline", "structural-icg"),
    fmt="{:.1f}%"
)


os.makedirs("docs", exist_ok=True)

PLOT_GRID = [0, 30, 60, 90]  # 4×4 subset for PNG heatmaps

try:
    import matplotlib
    matplotlib.use('Agg')
    import matplotlib.pyplot as plt
    import numpy as np

    def make_saving_heatmap(title, grid_w, grid_a, cell_fn, fname):
        Z = []
        for w in grid_w:
            row = []
            for a in grid_a:
                v = cell_fn(w, a)
                row.append(v if v is not None else float('nan'))
            Z.append(row)
        Z = np.array(Z)

        fig, ax = plt.subplots(figsize=(5, 4))
        im = ax.imshow(Z, aspect='auto', origin='lower', cmap="RdYlGn",
                       vmin=-15, vmax=60)

        ax.set_xticks(range(len(grid_a)))
        ax.set_yticks(range(len(grid_w)))
        ax.set_xticklabels([f"{a}%" for a in grid_a], fontsize=10)
        ax.set_yticklabels([f"{w}%" for w in grid_w], fontsize=10)
        ax.set_xlabel("Activation Sparsity", fontsize=10)
        ax.set_ylabel("Weight Sparsity", fontsize=10)
        ax.set_title(title, fontsize=10)

        for i, w in enumerate(grid_w):
            for j, a in enumerate(grid_a):
                v = cell_fn(w, a)
                if v is not None:
                    text_color = "black" if -5 < v < 45 else "white"
                    ax.text(j, i, f"{v:.1f}%", ha="center", va="center",
                            fontsize=9, color=text_color, fontweight="bold")

        fig.colorbar(im, ax=ax, label="ICG Saving (%)")
        fig.tight_layout()
        fig.savefig(fname, dpi=150)
        plt.close(fig)

    make_saving_heatmap(
        "ICG Saving - Behavioral ICG vs Behavioral",
        PLOT_GRID, PLOT_GRID,
        lambda w, a: saving(w, a, "behavioral", "behavioral-icg"),
        "docs/heatmap_saving_behavioral.png",
    )
    make_saving_heatmap(
        "ICG Saving - Structural ICG vs Structural Baseline",
        PLOT_GRID, PLOT_GRID,
        lambda w, a: saving(w, a, "structural-baseline", "structural-icg"),
        "docs/heatmap_saving_structural.png",
    )

except ImportError:
    pass
