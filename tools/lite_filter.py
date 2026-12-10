"""Which campus objects the Auditorium edition keeps.

Kept: the auditorium building (E*), the central plaza and gardens, site ground.
The main building (R2 main block, B, B10, its roof) is dropped too.
Dropped: the glazed D building (D7/D9), the detached glazed block, the street
fence, map-only massing and rooftop solar arrays (invisible from the ground).

Usage: python tools/lite_filter.py SOURCE_MANIFEST OUT_MANIFEST
Writes the filtered manifest plus tools/lite_keep.json (kept source names) that
tools/bake_lite_campus.gd reads.
"""
import json
import sys
from pathlib import Path

DROP_PREFIXES = ("D7 - ", "D9 - ", "C and F", "R2 - Detached glazed block", "R2 - Extended street boundary",
                 "R3 - Glazed roof", "R3 - Main roof solar array",
                 # The main building (cream entrance, bench hall) was removed on request.
                 "R2 - Detached main block", "B - ", "B10 - ", "R3 - Main roof and three lightwells")
# Loose landscape objects survive only inside the playable area.
AREA_MIN = (-66.0, -136.0)
# North edge stops before the removed main building and its garden strip.
AREA_MAX = (12.0, -45.0)


# Wide plaza terrace steps ran east to the dropped D building and ended in nothing.
# The D10 garden slab and its two zellige basins make room for the fountain.
DROP_NAME_PREFIXES = ("Campus plaza broad terrace step", "D10 cast concrete garden slab", "D10 zellige basin rim",
                      "D10 basin gravel bed")
# Lawn squares removed on request (x0, x1, z0, z1): plaza west pair and the east one.
# Everything up to 9.5 m centred inside goes (lawn, borders, planting); trees stay.
DROP_AREAS = [(-57.1, -48.9, -77.7, -68.3), (-57.1, -48.9, -101.7, -92.3), (-5.2, 3.2, -101.7, -92.3)]


def keep(record):
    if record["name"].startswith(DROP_NAME_PREFIXES):
        return False
    lo, hi = record["godot_min"], record["godot_max"]
    cx, cz = (lo[0] + hi[0]) / 2, (lo[2] + hi[2]) / 2
    small = max(hi[0] - lo[0], hi[2] - lo[2]) <= 9.5
    if small and "tree" not in record["name"] and any(x0 <= cx <= x1 and z0 <= cz <= z1 for x0, x1, z0, z1 in DROP_AREAS):
        return False
    cols = record.get("collections") or []
    if any(c.startswith(DROP_PREFIXES) for c in cols):
        return False
    if record["name"] == "Site base":
        return True
    lo, hi = record["godot_min"], record["godot_max"]
    cx, cz = (lo[0] + hi[0]) / 2, (lo[2] + hi[2]) / 2
    return AREA_MIN[0] <= cx <= AREA_MAX[0] and AREA_MIN[1] <= cz <= AREA_MAX[1]


def main():
    src, out = Path(sys.argv[1]), Path(sys.argv[2])
    manifest = json.loads(src.read_text(encoding="utf-8"))
    kept = [r for r in manifest["nodes"] if keep(r)]
    dropped = len(manifest["nodes"]) - len(kept)
    manifest["nodes"] = kept
    manifest["lite_edition"] = {"kept": len(kept), "dropped": dropped}
    out.write_text(json.dumps(manifest), encoding="utf-8")
    (Path(__file__).parent / "lite_keep.json").write_text(json.dumps(sorted(r["name"] for r in kept)), encoding="utf-8")
    print("kept", len(kept), "dropped", dropped)


if __name__ == "__main__":
    main()
