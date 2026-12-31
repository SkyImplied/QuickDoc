#!/usr/bin/env python3
"""Verify all built-in QuickDoc file types and Office templates use modern formats."""

from __future__ import annotations

import posixpath
import re
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
TEMPLATES_DIR = ROOT / "QuickDocFinderSync" / "Resources" / "Templates"
FINDER_SYNC_SWIFT = ROOT / "QuickDocFinderSync" / "FinderSync.swift"
CATALOG_SWIFT = ROOT / "QuickDoc" / "Models" / "FileTypesCatalog.swift"

CT_NS = "http://schemas.openxmlformats.org/package/2006/content-types"
REL_NS = "http://schemas.openxmlformats.org/package/2006/relationships"
R_NS = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
W_NS = "http://schemas.openxmlformats.org/wordprocessingml/2006/main"
A_NS = "http://schemas.openxmlformats.org/drawingml/2006/main"
S_NS = "http://schemas.openxmlformats.org/spreadsheetml/2006/main"
P_NS = "http://schemas.openxmlformats.org/presentationml/2006/main"
MC_NS = "http://schemas.openxmlformats.org/markup-compatibility/2006"
EP_NS = "http://schemas.openxmlformats.org/officeDocument/2006/extended-properties"
CP_NS = "http://schemas.openxmlformats.org/package/2006/metadata/core-properties"
DC_NS = "http://purl.org/dc/elements/1.1/"

failures: list[str] = []
checks = 0


def expect(condition: bool, message: str) -> None:
    global checks
    checks += 1
    if not condition:
        failures.append(message)
        print(f"FAIL {message}", file=sys.stderr)


def check_opc_package(kind: str) -> dict[str, bytes]:
    archive_path = TEMPLATES_DIR / f"blank.{kind}"
    source_dir = TEMPLATES_DIR / kind
    expect(archive_path.is_file(), f"blank.{kind} must exist")
    expect(source_dir.is_dir(), f"Templates/{kind}/ source directory must exist")

    with zipfile.ZipFile(archive_path, "r") as zf:
        expect(zf.testzip() is None, f"blank.{kind} zip integrity check")
        infos = zf.infolist()
        names = [info.filename for info in infos]
        expect(all(not name.endswith("/") for name in names), f"blank.{kind} must not include empty directory entries")
        expect(all(".DS_Store" not in name and not posixpath.basename(name).startswith("._") for name in names), f"blank.{kind} must not include macOS metadata files")
        parts = {name: zf.read(name) for name in names}

    # Verify source XML tree matches packaged archive 1:1
    source_parts = {}
    for path in sorted(source_dir.rglob("*")):
        if path.is_file() and path.name != ".DS_Store" and not path.name.startswith("._"):
            source_parts[path.relative_to(source_dir).as_posix()] = path.read_bytes()
    expect(set(parts.keys()) == set(source_parts.keys()), f"blank.{kind} member list must match Templates/{kind}/")
    for rel, raw in source_parts.items():
        expect(parts.get(rel) == raw, f"blank.{kind} member {rel} must match Templates/{kind}/{rel}")

    parsed: dict[str, ET.Element] = {}
    for rel, raw in parts.items():
        expect(not raw.startswith(b"\xef\xbb\xbf"), f"blank.{kind}/{rel} must not contain UTF-8 BOM")
        if rel.endswith(".xml") or rel.endswith(".rels"):
            try:
                parsed[rel] = ET.fromstring(raw)
            except ET.ParseError as exc:
                expect(False, f"blank.{kind}/{rel} invalid XML: {exc}")

    expect("[Content_Types].xml" in parsed, f"blank.{kind} must include [Content_Types].xml")
    expect("_rels/.rels" in parsed, f"blank.{kind} must include _rels/.rels")

    if "[Content_Types].xml" in parsed:
        overrides = set()
        defaults = set()
        for child in parsed["[Content_Types].xml"]:
            if child.tag == f"{{{CT_NS}}}Override":
                part = child.attrib["PartName"].lstrip("/")
                expect(part in parts, f"blank.{kind} [Content_Types].xml Override points to existing part /{part}")
                overrides.add(part)
            elif child.tag == f"{{{CT_NS}}}Default":
                defaults.add(child.attrib["Extension"].lower())
        for rel in parts:
            if rel == "[Content_Types].xml":
                continue
            ext = rel.rsplit(".", 1)[-1].lower() if "." in rel else ""
            expect(rel in overrides or ext in defaults, f"blank.{kind}/{rel} covered by [Content_Types].xml")

    for rel, root in parsed.items():
        if rel.endswith(".rels"):
            rels_dir = posixpath.dirname(rel)
            base_dir = posixpath.dirname(rels_dir) if posixpath.basename(rels_dir) == "_rels" else rels_dir
            seen: set[str] = set()
            for child in root:
                if child.tag != f"{{{REL_NS}}}Relationship":
                    continue
                rid = child.attrib["Id"]
                expect(rid not in seen, f"blank.{kind}/{rel} unique Relationship Id {rid}")
                seen.add(rid)
                if child.attrib.get("TargetMode") == "External":
                    continue
                target = child.attrib["Target"]
                resolved = posixpath.normpath(target.lstrip("/")) if target.startswith("/") else (
                    posixpath.normpath(posixpath.join(base_dir, target)) if base_dir else posixpath.normpath(target)
                )
                expect(resolved in parts, f"blank.{kind}/{rel} target {target} resolves to {resolved}")
        elif rel.endswith(".xml"):
            rids = {
                v for el in root.iter() for k, v in el.attrib.items() if k.startswith(f"{{{R_NS}}}")
            }
            if rids:
                d = posixpath.dirname(rel)
                b = posixpath.basename(rel)
                rels_path = posixpath.join(d, "_rels", f"{b}.rels") if d else f"_rels/{b}.rels"
                expect(rels_path in parsed, f"blank.{kind}/{rel} has matching {rels_path}")
                if rels_path in parsed:
                    defined = {c.attrib["Id"] for c in parsed[rels_path] if c.tag == f"{{{REL_NS}}}Relationship"}
                    for rid in sorted(rids):
                        expect(rid in defined, f"blank.{kind}/{rel} rId {rid} defined in {rels_path}")

    # Verify clean core metadata without personal author info
    if "docProps/core.xml" in parsed:
        core = parsed["docProps/core.xml"]
        creator = (core.findtext(f"{{{DC_NS}}}creator") or "").strip()
        last_mod = (core.findtext(f"{{{CP_NS}}}lastModifiedBy") or "").strip()
        expect(creator == "", f"blank.{kind} docProps/core.xml dc:creator should be empty, got {creator!r}")
        expect(last_mod == "", f"blank.{kind} docProps/core.xml cp:lastModifiedBy should be empty, got {last_mod!r}")

    return parts


def check_docx(parts: dict[str, bytes]) -> None:
    required = [
        "word/document.xml",
        "word/settings.xml",
        "word/styles.xml",
        "word/webSettings.xml",
        "word/fontTable.xml",
        "word/theme/theme1.xml",
        "word/_rels/document.xml.rels",
        "docProps/core.xml",
        "docProps/app.xml",
    ]
    for req in required:
        expect(req in parts, f"blank.docx must contain {req}")

    doc = ET.fromstring(parts["word/document.xml"])
    ignorable = doc.attrib.get(f"{{{MC_NS}}}Ignorable", "").split()
    for prefix in ("w14", "w15", "w16", "w16cex", "w16cid", "w16du", "w16sdtdh", "w16sdtfl", "w16se"):
        expect(prefix in ignorable, f"blank.docx word/document.xml mc:Ignorable includes {prefix}")

    settings = ET.fromstring(parts["word/settings.xml"])
    compat_settings = {
        el.attrib.get(f"{{{W_NS}}}name"): (
            el.attrib.get(f"{{{W_NS}}}uri"),
            el.attrib.get(f"{{{W_NS}}}val"),
        )
        for el in settings.findall(f".//{{{W_NS}}}compatSetting")
    }
    expect(
        compat_settings.get("compatibilityMode") == ("http://schemas.microsoft.com/office/word", "15"),
        "blank.docx must declare compatibilityMode=15 (modern Word format, non-compatibility mode)",
    )
    expect(
        compat_settings.get("overrideTableStyleFontSizeAndJustification") == ("http://schemas.microsoft.com/office/word", "1"),
        "blank.docx enables overrideTableStyleFontSizeAndJustification",
    )
    expect(
        compat_settings.get("enableOpenTypeFeatures") == ("http://schemas.microsoft.com/office/word", "1"),
        "blank.docx enables OpenType features",
    )
    expect(
        compat_settings.get("doNotFlipMirrorIndents") == ("http://schemas.microsoft.com/office/word", "1"),
        "blank.docx enables doNotFlipMirrorIndents",
    )
    expect(
        compat_settings.get("differentiateMultirowTableHeaders") == ("http://schemas.microsoft.com/office/word", "1"),
        "blank.docx enables differentiateMultirowTableHeaders",
    )

    styles = ET.fromstring(parts["word/styles.xml"])
    rpr_default = styles.find(f"{{{W_NS}}}docDefaults/{{{W_NS}}}rPrDefault/{{{W_NS}}}rPr")
    expect(rpr_default is not None, "blank.docx styles.xml has docDefaults/rPrDefault")
    if rpr_default is not None:
        sz = rpr_default.find(f"{{{W_NS}}}sz")
        expect(sz is not None and sz.attrib.get(f"{{{W_NS}}}val") == "24", "blank.docx default font size is 12pt (24 half-points)")
        rfonts = rpr_default.find(f"{{{W_NS}}}rFonts")
        expect(
            rfonts is not None and rfonts.attrib.get(f"{{{W_NS}}}asciiTheme") == "minorHAnsi",
            "blank.docx default font inherits minorHAnsi theme font",
        )
    latent = styles.find(f"{{{W_NS}}}latentStyles")
    expect(latent is not None and int(latent.attrib.get(f"{{{W_NS}}}count", "0")) >= 376, "blank.docx includes modern 376 latent styles")
    style_ids = {el.attrib.get(f"{{{W_NS}}}styleId") for el in styles.findall(f"{{{W_NS}}}style")}
    expect({"Normal", "DefaultParagraphFont", "TableNormal", "NoList"}.issubset(style_ids), "blank.docx defines standard default styles")

    theme = ET.fromstring(parts["word/theme/theme1.xml"])
    major_latin = theme.find(f".//{{{A_NS}}}majorFont/{{{A_NS}}}latin")
    minor_latin = theme.find(f".//{{{A_NS}}}minorFont/{{{A_NS}}}latin")
    accent1 = theme.find(f".//{{{A_NS}}}accent1/{{{A_NS}}}srgbClr")
    expect(major_latin is not None and major_latin.attrib.get("typeface") == "Aptos Display", "blank.docx theme major font is Aptos Display")
    expect(minor_latin is not None and minor_latin.attrib.get("typeface") == "Aptos", "blank.docx theme minor font is Aptos")
    expect(accent1 is not None and accent1.attrib.get("val") == "156082", "blank.docx uses Microsoft 365 Office Theme palette")

    app = ET.fromstring(parts["docProps/app.xml"])
    expect(app.findtext(f"{{{EP_NS}}}AppVersion") == "16.0000", "blank.docx AppVersion is 16.0000")

    res = subprocess.run(["textutil", "-info", str(TEMPLATES_DIR / "blank.docx")], capture_output=True, text=True)
    expect(res.returncode == 0 and "Office Open XML" in res.stdout, "blank.docx parses cleanly via macOS textutil")


def check_xlsx(parts: dict[str, bytes]) -> None:
    required = [
        "xl/workbook.xml",
        "xl/_rels/workbook.xml.rels",
        "xl/worksheets/sheet1.xml",
        "xl/styles.xml",
        "xl/theme/theme1.xml",
        "docProps/core.xml",
        "docProps/app.xml",
    ]
    for req in required:
        expect(req in parts, f"blank.xlsx must contain {req}")

    wb = ET.fromstring(parts["xl/workbook.xml"])
    wb_ignorable = wb.attrib.get(f"{{{MC_NS}}}Ignorable", "").split()
    for prefix in ("x15", "xr", "xr6", "xr10", "xr2"):
        expect(prefix in wb_ignorable, f"blank.xlsx workbook.xml mc:Ignorable includes {prefix}")
    wb_pr = wb.find(f"{{{S_NS}}}workbookPr")
    expect(wb_pr is not None and wb_pr.attrib.get("defaultThemeVersion") == "202300", "blank.xlsx uses defaultThemeVersion=202300 (Aptos theme)")
    calc_pr = wb.find(f"{{{S_NS}}}calcPr")
    expect(calc_pr is not None and int(calc_pr.attrib.get("calcId", "0")) >= 191029, "blank.xlsx uses modern Excel 365 calcId")

    styles = ET.fromstring(parts["xl/styles.xml"])
    font_name = styles.find(f"{{{S_NS}}}fonts/{{{S_NS}}}font/{{{S_NS}}}name")
    font_sz = styles.find(f"{{{S_NS}}}fonts/{{{S_NS}}}font/{{{S_NS}}}sz")
    expect(font_name is not None and font_name.attrib.get("val") == "Aptos Narrow", "blank.xlsx styles.xml default font is Aptos Narrow")
    expect(font_sz is not None and font_sz.attrib.get("val") == "11", "blank.xlsx styles.xml default font size is 11")
    fills = styles.findall(f"{{{S_NS}}}fills/{{{S_NS}}}fill/{{{S_NS}}}patternFill")
    expect(len(fills) >= 2 and fills[0].attrib.get("patternType") == "none" and fills[1].attrib.get("patternType") == "gray125", "blank.xlsx styles.xml has required default fills")

    theme = ET.fromstring(parts["xl/theme/theme1.xml"])
    major_latin = theme.find(f".//{{{A_NS}}}majorFont/{{{A_NS}}}latin")
    minor_latin = theme.find(f".//{{{A_NS}}}minorFont/{{{A_NS}}}latin")
    accent1 = theme.find(f".//{{{A_NS}}}accent1/{{{A_NS}}}srgbClr")
    expect(major_latin is not None and major_latin.attrib.get("typeface") == "Aptos Display", "blank.xlsx theme major font is Aptos Display")
    expect(minor_latin is not None and minor_latin.attrib.get("typeface") == "Aptos Narrow", "blank.xlsx theme minor font is Aptos Narrow")
    expect(accent1 is not None and accent1.attrib.get("val") == "156082", "blank.xlsx uses Microsoft 365 Office Theme palette")

    sheet = ET.fromstring(parts["xl/worksheets/sheet1.xml"])
    expect(sheet.find(f"{{{S_NS}}}dimension") is not None, "blank.xlsx sheet1.xml includes dimension")
    expect(sheet.find(f"{{{S_NS}}}sheetViews/{{{S_NS}}}sheetView") is not None, "blank.xlsx sheet1.xml includes sheetViews")
    expect(sheet.find(f"{{{S_NS}}}sheetFormatPr") is not None, "blank.xlsx sheet1.xml includes sheetFormatPr")
    expect(sheet.find(f"{{{S_NS}}}pageMargins") is not None, "blank.xlsx sheet1.xml includes pageMargins")

    app = ET.fromstring(parts["docProps/app.xml"])
    expect(app.findtext(f"{{{EP_NS}}}AppVersion") == "16.0300", "blank.xlsx AppVersion is 16.0300")

    try:
        import openpyxl  # type: ignore

        loaded = openpyxl.load_workbook(TEMPLATES_DIR / "blank.xlsx")
        expect(loaded.sheetnames == ["Sheet1"], "openpyxl loads blank.xlsx with Sheet1")
        expect(loaded.active["A1"].font.name == "Aptos Narrow", "openpyxl reads Aptos Narrow default font")
    except ImportError:
        pass


def check_pptx(parts: dict[str, bytes]) -> None:
    required = [
        "ppt/presentation.xml",
        "ppt/_rels/presentation.xml.rels",
        "ppt/presProps.xml",
        "ppt/viewProps.xml",
        "ppt/tableStyles.xml",
        "ppt/theme/theme1.xml",
        "ppt/slideMasters/slideMaster1.xml",
        "ppt/slideMasters/_rels/slideMaster1.xml.rels",
        "ppt/slides/slide1.xml",
        "ppt/slides/_rels/slide1.xml.rels",
        "docProps/core.xml",
        "docProps/app.xml",
    ] + [f"ppt/slideLayouts/slideLayout{i}.xml" for i in range(1, 12)] + [
        f"ppt/slideLayouts/_rels/slideLayout{i}.xml.rels" for i in range(1, 12)
    ]
    for req in required:
        expect(req in parts, f"blank.pptx must contain {req}")

    pres = ET.fromstring(parts["ppt/presentation.xml"])
    child_tags = [child.tag.split("}")[-1] for child in pres]
    expected_order = ["sldMasterIdLst", "sldIdLst", "sldSz", "notesSz", "defaultTextStyle"]
    expect(child_tags == expected_order, f"blank.pptx presentation.xml follows ECMA-376 order, got {child_tags}")
    sld_sz = pres.find(f"{{{P_NS}}}sldSz")
    expect(
        sld_sz is not None and sld_sz.attrib.get("cx") == "12192000" and sld_sz.attrib.get("cy") == "6858000",
        "blank.pptx uses 16:9 widescreen dimensions",
    )

    slide1 = ET.fromstring(parts["ppt/slides/slide1.xml"])
    ph_types = [el.attrib.get("type") for el in slide1.findall(f".//{{{P_NS}}}ph")]
    expect(ph_types == ["ctrTitle", "subTitle"], f"blank.pptx slide1 has Title and Subtitle placeholders, got {ph_types}")

    theme = ET.fromstring(parts["ppt/theme/theme1.xml"])
    major_latin = theme.find(f".//{{{A_NS}}}majorFont/{{{A_NS}}}latin")
    minor_latin = theme.find(f".//{{{A_NS}}}minorFont/{{{A_NS}}}latin")
    accent1 = theme.find(f".//{{{A_NS}}}accent1/{{{A_NS}}}srgbClr")
    expect(major_latin is not None and major_latin.attrib.get("typeface") == "Aptos Display", "blank.pptx theme major font is Aptos Display")
    expect(minor_latin is not None and minor_latin.attrib.get("typeface") == "Aptos", "blank.pptx theme minor font is Aptos")
    expect(accent1 is not None and accent1.attrib.get("val") == "156082", "blank.pptx uses Microsoft 365 Office Theme palette")

    app = ET.fromstring(parts["docProps/app.xml"])
    expect(app.findtext(f"{{{EP_NS}}}AppVersion") == "16.0000", "blank.pptx AppVersion is 16.0000")
    expect(app.findtext(f"{{{EP_NS}}}PresentationFormat") == "Widescreen", "blank.pptx PresentationFormat is Widescreen")

    expect(all(b"7/23/19" not in raw for raw in parts.values()), "blank.pptx has no stale 2019 hardcoded dates")


def check_built_in_text_formats() -> None:
    finder_src = FINDER_SYNC_SWIFT.read_text(encoding="utf-8")
    catalog_src = CATALOG_SWIFT.read_text(encoding="utf-8")

    catalog_ids = re.findall(r'FileType\(id:\s*"([^"]+)"', catalog_src)
    built_in_block = re.search(r"private let builtInDefinitions:\s*\[FileDefinition\]\s*=\s*\[(.*?)\n    \]", finder_src, re.S)
    expect(built_in_block is not None, "FinderSync defines builtInDefinitions array")
    finder_ids = re.findall(r'FileDefinition\(\s*id:\s*"([^"]+)"', built_in_block.group(1)) if built_in_block else []
    expect(catalog_ids == finder_ids, f"FileTypesCatalog IDs match FinderSync builtInDefinitions: {catalog_ids} vs {finder_ids}")

    # CSV: UTF-8 BOM + RFC 4180 CRLF
    expect(r'text: "\u{FEFF}Column A,Column B\r\n"' in finder_src, "CSV uses UTF-8 BOM + CRLF for Excel/Numbers compatibility")

    # HTML5: modern DOCTYPE, UTF-8, viewport meta, localized lang helper
    expect("<!DOCTYPE html>" in finder_src, "HTML uses canonical HTML5 DOCTYPE")
    expect('<meta charset="UTF-8">' in finder_src, "HTML uses canonical UTF-8 charset")
    expect('<meta name="viewport" content="width=device-width, initial-scale=1.0">' in finder_src, "HTML includes responsive viewport meta tag")
    expect("htmlLanguageTag(for:" in finder_src, "HTML resolves lang attribute dynamically for active language")

    # RTF: modern RTF 1.9.1 header with code page, uc1, fonttbl, colortbl, viewkind4, pard, 12pt Helvetica
    rtf_match = re.search(r'id:\s*"rtf".*?text:\s*"((?:\\.|[^"\\])*)"', finder_src, re.S)
    expect(rtf_match is not None, "FinderSync defines built-in RTF template text")
    if rtf_match is not None:
        raw_swift_literal = rtf_match.group(1)
        rtf_text = (
            raw_swift_literal
            .replace(r"\\", "\x00")
            .replace(r"\n", "\n")
            .replace(r"\"", '"')
            .replace("\x00", "\\")
        )
        expect(r"\rtf1\ansi\ansicpg1252\uc1\deff0" in rtf_text, "RTF header specifies ansicpg1252 and uc1")
        expect(r"{\fonttbl{\f0\fswiss\fcharset0 Helvetica;}}" in rtf_text, "RTF defines modern Helvetica font table")
        expect(r"\viewkind4\uc1\pard\f0\fs24" in rtf_text, "RTF sets viewkind4, uc1, pard, and 12pt default size")
        with tempfile.TemporaryDirectory() as tmpdir:
            rtf_path = Path(tmpdir) / "blank.rtf"
            rtf_path.write_text(rtf_text, encoding="utf-8")
            res = subprocess.run(["textutil", "-info", str(rtf_path)], capture_output=True, text=True)
            expect(res.returncode == 0 and "rich text format" in res.stdout, "RTF parses cleanly via macOS textutil")

    # JSON, Python, Shell remain modern standards
    expect(r'id: "json"' in finder_src and r'text: "{\n  \n}\n"' in finder_src, "JSON uses valid RFC 8259 UTF-8 without BOM")
    expect(r'id: "py"' in finder_src and r'text: "#!/usr/bin/env python3\n\n"' in finder_src, "Python uses python3 shebang")
    expect(r'id: "sh"' in finder_src and r'text: "#!/usr/bin/env bash\n\n", shouldBeExecutable: true' in finder_src, "Shell uses portable bash shebang with executable bit")


def main() -> int:
    docx_parts = check_opc_package("docx")
    xlsx_parts = check_opc_package("xlsx")
    pptx_parts = check_opc_package("pptx")

    check_docx(docx_parts)
    check_xlsx(xlsx_parts)
    check_pptx(pptx_parts)
    check_built_in_text_formats()

    if failures:
        print(f"FAIL {len(failures)} / {checks} checks failed", file=sys.stderr)
        return 1
    print(f"PASS {checks} checks")
    return 0


if __name__ == "__main__":
    sys.exit(main())
