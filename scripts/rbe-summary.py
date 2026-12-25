#!/usr/bin/env python3
"""Write a small, credential-safe summary from reclient's text metrics."""

from __future__ import annotations

import re
import sys
from pathlib import Path


SCALAR_RE = re.compile(r'^\s*([A-Za-z_][A-Za-z0-9_]*):\s*(.*?)\s*$')
MESSAGE_RE = re.compile(r'^\s*([A-Za-z_][A-Za-z0-9_]*)\s*\{\s*$')
QUOTED_RE = re.compile(r'^"((?:[^"\\]|\\.)*)"$')


def scalar_value(value: str) -> str:
    match = QUOTED_RE.fullmatch(value)
    return match.group(1) if match else value


def summarize(source: Path) -> list[str]:
    if not source.is_file():
        return ["No rbe_metrics.txt was produced for this stage."]

    lines = source.read_text(encoding="utf-8", errors="replace").splitlines()
    root_values: dict[str, str] = {}
    metrics: list[dict[str, object]] = []
    stack: list[str] = []
    current_metric: dict[str, object] | None = None
    current_value: dict[str, str] | None = None

    for line in lines:
        stripped = line.strip()
        if not stripped or stripped.startswith("#"):
            continue
        if stripped == "}":
            if stack:
                closed = stack.pop()
                if closed == "counts_by_value":
                    current_value = None
                elif closed == "stats":
                    if current_metric is not None:
                        metrics.append(current_metric)
                    current_metric = None
            continue

        message = MESSAGE_RE.match(line)
        if message:
            name = message.group(1)
            stack.append(name)
            if stack == ["stats"]:
                current_metric = {"values": []}
            elif stack == ["stats", "counts_by_value"]:
                current_value = {}
            continue

        scalar = SCALAR_RE.match(line)
        if not scalar:
            continue
        key, raw_value = scalar.groups()
        value = scalar_value(raw_value)
        if not stack and key in {
            "num_records",
            "build_cache_hit_ratio",
            "build_latency",
            "fatal_exit",
        }:
            root_values[key] = value
        elif stack == ["stats"] and current_metric is not None:
            if key in {"name", "count"}:
                current_metric[key] = value
        elif stack == ["stats", "counts_by_value"] and current_value is not None:
            if key in {"name", "count"}:
                current_value[key] = value
            if key == "count" and current_metric is not None:
                values = current_metric["values"]
                assert isinstance(values, list)
                values.append(current_value.copy())

    output = ["RBE action metrics (filtered; raw reclient logs and flags omitted):"]
    labels = (
        ("num_records", "Actions recorded"),
        ("build_cache_hit_ratio", "Cache hit ratio"),
        ("build_latency", "Action span, seconds"),
        ("fatal_exit", "Reclient fatal shutdown"),
    )
    found_root_value = False
    for key, label in labels:
        if key in root_values:
            output.append(f"{label}: {root_values[key]}")
            found_root_value = True

    action_stats = []
    for metric in metrics:
        name = str(metric.get("name", ""))
        count = metric.get("count")
        values = metric.get("values", [])
        if name.endswith(".CompletionStatus") and isinstance(values, list):
            for value in values:
                if isinstance(value, dict) and value.get("name"):
                    action_stats.append(
                        f"{name}: {value['name']} = {value.get('count', '0')}"
                    )
        elif name.endswith((".RemoteMetadata.CacheHit", ".LocalMetadata.ExecutedLocally")):
            if count is not None:
                action_stats.append(f"{name}: {count}")

    if action_stats:
        output.append("Selected action counts:")
        output.extend(f"  {item}" for item in action_stats)
    elif not found_root_value:
        output.append("Metrics file exists, but no recognized aggregate fields were found.")

    return output


def main() -> int:
    if len(sys.argv) != 3:
        print("usage: rbe-summary.py METRICS_FILE OUTPUT_FILE", file=sys.stderr)
        return 2
    source, destination = map(Path, sys.argv[1:])
    destination.parent.mkdir(parents=True, exist_ok=True)
    destination.write_text("\n".join(summarize(source)) + "\n", encoding="utf-8")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
