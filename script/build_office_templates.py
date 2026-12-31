#!/usr/bin/env python3
"""Build blank.docx, blank.xlsx, and blank.pptx deterministically from source XML trees."""

from __future__ import annotations

import os
import posixpath
import sys
import xml.etree.ElementTree as ET
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
TEMPLATES_DIR = ROOT / "QuickDocFinderSync" / "Resources" / "Templates"
FIXED_ZIP_TIME = (2026, 1, 1, 0, 0, 0)
TEMPLATE_KINDS = ("docx", "xlsx", "pptx")

CT_NS = "http://schemas.openxmlformats.org/package/2006/content-types"
REL_NS = "http://schemas.openxmlformats.org/package/2006/relationships"


def collect_source_files(source_dir: Path) -> list[tuple[str, Path]]:
    entries: list[tuple[str, Path]] = []
    for path in sorted(source_dir.rglob("*")):
        if not path.is_file():
            continue
        if path.name == ".DS_Store" or path.name.startswith("._"):
            continue
        rel_path = path.relative_to(source_dir).as_posix()
        entries.append((rel_path, path))
    return entries


def validate_opc_tree(source_dir: Path, entries: list[tuple[str, Path]]) -> None:
    part_names = {rel for rel, _ in entries}

    if "[Content_Types].xml" not in part_names:
        raise ValueError(f"{source_dir.name}: missing [Content_Types].xml")
    if "_rels/.rels" not in part_names:
        raise ValueError(f"{source_dir.name}: missing _rels/.rels")

    parsed: dict[str, ET.Element] = {}
    for rel, path in entries:
        raw = path.read_bytes()
        if raw.startswith(b"\xef\xbb\xbf"):
            raise ValueError(f"{source_dir.name}/{rel}: contains UTF-8 BOM")
        if rel.endswith(".xml") or rel.endswith(".rels"):
            try:
                parsed[rel] = ET.fromstring(raw)
            except ET.ParseError as exc:
                raise ValueError(f"{source_dir.name}/{rel}: invalid XML: {exc}") from exc

    ct_root = parsed["[Content_Types].xml"]
    overrides = set()
    defaults = set()
    for child in ct_root:
        if child.tag == f"{{{CT_NS}}}Override":
            part = child.attrib["PartName"].lstrip("/")
            if part not in part_names:
                raise ValueError(f"{source_dir.name}: [Content_Types].xml Override missing part /{part}")
            overrides.add(part)
        elif child.tag == f"{{{CT_NS}}}Default":
            defaults.add(child.attrib["Extension"].lower())

    for rel in part_names:
        if rel == "[Content_Types].xml":
            continue
        ext = rel.rsplit(".", 1)[-1].lower() if "." in rel else ""
        if rel not in overrides and ext not in defaults:
            raise ValueError(f"{source_dir.name}: part {rel} has no matching Content_Types rule")

    for rel, root in parsed.items():
        if not rel.endswith(".rels"):
            continue
        rels_dir = posixpath.dirname(rel)
        base_dir = posixpath.dirname(rels_dir) if posixpath.basename(rels_dir) == "_rels" else rels_dir
        seen_ids: set[str] = set()
        for child in root:
            if child.tag != f"{{{REL_NS}}}Relationship":
                continue
            rid = child.attrib["Id"]
            if rid in seen_ids:
                raise ValueError(f"{source_dir.name}/{rel}: duplicate Relationship Id {rid}")
            seen_ids.add(rid)
            if child.attrib.get("TargetMode") == "External":
                continue
            target = child.attrib["Target"]
            if target.startswith("/"):
                resolved = posixpath.normpath(target.lstrip("/"))
            else:
                resolved = posixpath.normpath(posixpath.join(base_dir, target)) if base_dir else posixpath.normpath(target)
            if resolved not in part_names:
                raise ValueError(f"{source_dir.name}/{rel}: broken target {target} -> {resolved}")


def build_archive(kind: str) -> Path:
    source_dir = TEMPLATES_DIR / kind
    output_path = TEMPLATES_DIR / f"blank.{kind}"
    entries = collect_source_files(source_dir)
    validate_opc_tree(source_dir, entries)

    tmp_path = output_path.with_suffix(f".{kind}.tmp")
    try:
        with zipfile.ZipFile(tmp_path, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=9) as zf:
            for rel, path in entries:
                info = zipfile.ZipInfo(filename=rel, date_time=FIXED_ZIP_TIME)
                info.compress_type = zipfile.ZIP_DEFLATED
                info.external_attr = 0o644 << 16
                zf.writestr(info, path.read_bytes())

        with zipfile.ZipFile(tmp_path, "r") as zf:
            bad = zf.testzip()
            if bad is not None:
                raise ValueError(f"blank.{kind}: corrupt zip member {bad}")

        os.replace(tmp_path, output_path)
    finally:
        if tmp_path.exists():
            tmp_path.unlink()

    return output_path


def main() -> int:
    for kind in TEMPLATE_KINDS:
        output = build_archive(kind)
        print(f"Built {output.relative_to(ROOT)} ({output.stat().st_size} bytes)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
