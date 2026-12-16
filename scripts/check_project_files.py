#!/usr/bin/env python3
"""Check the explicit file paths and disabled incremental checkpoints in XPRs."""
import xml.etree.ElementTree as ET
from pathlib import Path
ROOT = Path(__file__).resolve().parents[1]
count = 0
projects = sorted((ROOT / "PROYECTOS").rglob("*.xpr"))
assert len(projects) == 7
for project in projects:
    tree = ET.parse(project)
    for node in tree.iter("File"):
        ref = node.get("Path")
        if not ref:
            continue
        path = Path(ref.replace("$PPRDIR", str(project.parent)).replace("$PSRCDIR", str(project.with_suffix(".srcs")))).resolve()
        assert path.is_relative_to(ROOT), (project, ref)
        assert path.is_file(), (project, ref)
        count += 1
    for run in tree.iter("Run"):
        assert not run.get("IncrementalCheckpoint")
        assert run.get("AutoIncrementalCheckpoint") != "true"
    print(project.relative_to(ROOT))
print(f"{len(projects)} Vivado projects, {count} explicit file references verified.")
