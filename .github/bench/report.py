"""Combine hyperfine results from every benchmark job into Markdown tables.

Usage: report.py <results-dir>. Every directory under it that contains a meta.json
(naming the OS and eatmydata mode) also holds one hyperfine 2.x JSON export per benchmark.
"""

import json
import sys
from pathlib import Path

MODES = ["off", "env", "system"]


def load(root: Path) -> dict[str, dict[str, dict[str, dict]]]:
    """Returns {os: {benchmark name: {mode: wall-clock summary}}}."""
    table: dict[str, dict[str, dict[str, dict]]] = {}
    for meta_path in sorted(root.rglob("meta.json")):
        meta = json.loads(meta_path.read_text())
        for result_path in sorted(meta_path.parent.glob("*.json")):
            if result_path == meta_path:
                continue
            for result in json.loads(result_path.read_text())["results"]:
                benches = table.setdefault(meta["os"], {})
                wall_clock = result["summary"]["time_wall_clock"]
                benches.setdefault(result["name"], {})[meta["mode"]] = wall_clock
    return table


def cell(summary: dict | None) -> str:
    if summary is None:
        return "–"
    return f"{summary['mean']:.2f} s ± {summary.get('stddev') or 0:.2f}"


def speedup(baseline: dict | None, summary: dict | None) -> str:
    if baseline is None or summary is None:
        return "–"
    return f"{baseline['mean'] / summary['mean']:.1f}×"


def render(table: dict[str, dict[str, dict[str, dict]]]) -> str:
    lines = ["## eatmydata benchmark", ""]
    for os_name, benches in sorted(table.items()):
        lines += [
            f"### {os_name}",
            "",
            "| Benchmark | off | env | env speedup | system | system speedup |",
            "| --- | ---: | ---: | ---: | ---: | ---: |",
        ]
        for name, by_mode in benches.items():
            off = by_mode.get("off")
            row = [name, cell(off)]
            for mode in MODES[1:]:
                row += [cell(by_mode.get(mode)), speedup(off, by_mode.get(mode))]
            lines.append("| " + " | ".join(row) + " |")
        lines.append("")
    return "\n".join(lines)


if __name__ == "__main__":
    print(render(load(Path(sys.argv[1]))))
