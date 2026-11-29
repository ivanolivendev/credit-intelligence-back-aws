"""Adapt the versioned dashboard for a locally provisioned AMP data source."""

from __future__ import annotations

import json
import sys
from pathlib import Path
from typing import Any


DATASOURCE_TYPE = "grafana-amazonprometheus-datasource"
DATASOURCE_UID = "amp-poc"


def adapt(value: Any) -> Any:
    if isinstance(value, list):
        return [adapt(item) for item in value]
    if not isinstance(value, dict):
        return value

    for key in list(value):
        if key in {"__inputs", "__requires"}:
            del value[key]
            continue
        value[key] = adapt(value[key])

    datasource = value.get("datasource")
    if isinstance(datasource, dict) and datasource.get("uid") == "${DS_PROMETHEUS}":
        datasource["type"] = DATASOURCE_TYPE
        datasource["uid"] = DATASOURCE_UID
    elif datasource == "${DS_PROMETHEUS}":
        value["datasource"] = {"type": DATASOURCE_TYPE, "uid": DATASOURCE_UID}

    return value


def main() -> int:
    if len(sys.argv) != 3:
        print("usage: prepare_local_grafana.py INPUT_JSON OUTPUT_JSON", file=sys.stderr)
        return 2

    source = Path(sys.argv[1])
    destination = Path(sys.argv[2])
    dashboard = json.loads(source.read_text(encoding="utf-8"))
    adapted = adapt(dashboard)
    destination.parent.mkdir(parents=True, exist_ok=True)
    destination.write_text(json.dumps(adapted, indent=2) + "\n", encoding="utf-8")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
