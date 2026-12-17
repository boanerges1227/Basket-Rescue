#!/usr/bin/env python3
"""Build a local IPM source archive from the classes, fixtures and browser assets."""

import argparse
import gzip
import tarfile
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).resolve().parent


def stable_metadata(member):
    """Normalize archive metadata so identical inputs produce the same SHA-256."""
    member.mtime = member.uid = member.gid = 0
    member.uname = member.gname = ""
    member.mode = 0o755 if member.isdir() else 0o644
    return member


def build_archive(output):
    """Map flat ObjectScript sources into the package directory IPM expects."""
    import sales
    import json
    (ROOT/"web/sales.json").write_text(json.dumps(sales.build(),separators=(",",":")))
    entries = [(ROOT / name, name) for name in ("module.xml", "LICENSE")]
    for directory in ("ipm", "ipm/cls", "ipm/cls/BasketRescue"):
        entries.append((ROOT / "src", directory))
    for source in sorted((ROOT / "src").glob("*.cls")):
        entries.append((source, f"ipm/cls/BasketRescue/{source.name}"))
    # Include the weather adapter for SCO installations that extract it from the archive.
    entries.append((ROOT / "weather" / "server.py", "weather/server.py"))
    for folder in ("data", "web"):
        entries.append((ROOT / folder, folder))
        for source in sorted((ROOT / folder).rglob("*")):
            relative = source.relative_to(ROOT)
            if not any(part.startswith(".") for part in relative.parts):
                entries.append((source, relative.as_posix()))

    output.parent.mkdir(parents=True, exist_ok=True)
    with output.open("wb") as raw, gzip.GzipFile(fileobj=raw, filename="", mode="wb", mtime=0) as compressed:
        with tarfile.open(fileobj=compressed, mode="w", format=tarfile.USTAR_FORMAT) as archive:
            for source, name in entries:
                archive.add(source, name, recursive=False, filter=stable_metadata)


if __name__ == "__main__":
    module = ET.parse(ROOT / "module.xml").find("./Document/Module")
    default = ROOT / "dist" / f"{module.findtext('Name')}-{module.findtext('Version')}.tgz"
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", nargs="?", type=Path, default=default, help="Destination .tgz file")
    build_archive(parser.parse_args().output)
