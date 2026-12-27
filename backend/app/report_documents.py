"""Small dependency-free PDF/XLSX writers for bounded tabular reports."""

import io
import re
import textwrap
from xml.etree.ElementTree import Element, SubElement, tostring
from zipfile import ZIP_DEFLATED, ZipFile

NS = "http://schemas.openxmlformats.org/spreadsheetml/2006/main"
REL = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
PKG = "http://schemas.openxmlformats.org/package/2006/relationships"
CT = "http://schemas.openxmlformats.org/package/2006/content-types"


def clean(value):
    return re.sub(
        r"[\x00-\x1f\x7f\ud800-\udfff\ufffe\uffff]",
        " ",
        str(value or "") if value is None else str(value),
    )


def metadata_lines(meta, dataset):
    return [
        ("Reporte", dataset.title),
        ("Criterio", dataset.basis),
        *meta.items(),
        *dataset.totals.items(),
    ]


def xml(root):
    return tostring(root, encoding="utf-8", xml_declaration=True)


def sheet(rows):
    root = Element("worksheet", xmlns=NS)
    views = SubElement(root, "sheetViews")
    view = SubElement(views, "sheetView", workbookViewId="0")
    SubElement(view, "pane", ySplit="1", topLeftCell="A2", activePane="bottomLeft", state="frozen")
    cols = SubElement(root, "cols")
    for j in range(len(rows[0])):
        width = min(65, max(14, max(len(clean(row[j])) for row in rows) + 2))
        SubElement(cols, "col", min=str(j + 1), max=str(j + 1), width=str(width), customWidth="1")
    data = SubElement(root, "sheetData")
    for i, values in enumerate(rows, 1):
        row = SubElement(data, "row", r=str(i))
        for j, value in enumerate(values):
            # Inline text is never a formula, including leading =, +, @, -.
            name = chr(65 + j) if j < 26 else "A" + chr(65 + j - 26)
            cell = SubElement(row, "c", r=f"{name}{i}")
            if isinstance(value, (int, float)) and not isinstance(value, bool):
                SubElement(cell, "v").text = str(value)
            else:
                cell.set("t", "inlineStr")
                SubElement(SubElement(cell, "is"), "t", {"xml:space": "preserve"}).text = clean(
                    value
                )
    return xml(root)


def xlsx(dataset, meta):
    stream = io.BytesIO()
    with ZipFile(stream, "w", ZIP_DEFLATED) as z:
        types = Element("Types", xmlns=CT)
        SubElement(
            types,
            "Default",
            Extension="rels",
            ContentType="application/vnd.openxmlformats-package.relationships+xml",
        )
        SubElement(types, "Default", Extension="xml", ContentType="application/xml")
        for name, typ in [
            (
                "/xl/workbook.xml",
                "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml",
            ),
            (
                "/xl/worksheets/sheet1.xml",
                "application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml",
            ),
            (
                "/xl/worksheets/sheet2.xml",
                "application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml",
            ),
        ]:
            SubElement(types, "Override", PartName=name, ContentType=typ)
        z.writestr("[Content_Types].xml", xml(types))
        rels = Element("Relationships", xmlns=PKG)
        SubElement(
            rels, "Relationship", Id="rId1", Type=REL + "/officeDocument", Target="xl/workbook.xml"
        )
        z.writestr("_rels/.rels", xml(rels))
        book = Element("workbook", {"xmlns": NS, "xmlns:r": REL})
        SubElement(SubElement(book, "bookViews"), "workbookView")
        sheets = SubElement(book, "sheets")
        rels = Element("Relationships", xmlns=PKG)
        for i, title in enumerate(["Datos", "Criterios y totales"], 1):
            SubElement(sheets, "sheet", {"name": title, "sheetId": str(i), "r:id": f"rId{i}"})
            SubElement(
                rels,
                "Relationship",
                Id=f"rId{i}",
                Type=REL + "/worksheet",
                Target=f"worksheets/sheet{i}.xml",
            )
        z.writestr("xl/workbook.xml", xml(book))
        z.writestr("xl/_rels/workbook.xml.rels", xml(rels))
        z.writestr("xl/worksheets/sheet1.xml", sheet([dataset.columns, *dataset.rows]))
        z.writestr(
            "xl/worksheets/sheet2.xml", sheet([["Campo", "Valor"], *metadata_lines(meta, dataset)])
        )
    return stream.getvalue()


def pdf_string(value):
    return (
        clean(value)
        .encode("cp1252", errors="replace")
        .replace(b"\\", b"\\\\")
        .replace(b"(", b"\\(")
        .replace(b")", b"\\)")
    )


def pdf(dataset, meta):
    # Each record is a labeled block; avoids illegible compressed wide tables.
    lines = []
    for key, value in metadata_lines(meta, dataset):
        lines.extend(textwrap.wrap(f"{key}: {clean(value)}", width=85) or [""])
    lines.append("")
    if not dataset.rows:
        lines.append("No hay registros con los filtros seleccionados.")
    for i, row in enumerate(dataset.rows, 1):
        lines.append(f"Registro {i} de {dataset.total}")
        for key, value in zip(dataset.columns, row, strict=True):
            lines.extend(textwrap.wrap(f"  {key}: {clean(value)}", width=85) or [""])
        lines.append("")
    chunks = [lines[i : i + 47] for i in range(0, len(lines), 47)]
    objects = [
        b"<< /Type /Catalog /Pages 2 0 R >>",
        b"",
        b"<< /Type /Font /Subtype /Type1 /BaseFont /Courier /Encoding /WinAnsiEncoding >>",
    ]
    kids = []
    for i, chunk in enumerate(chunks, 1):
        page_id = len(objects) + 1
        kids.append(f"{page_id} 0 R")
        instructions = [
            b"BT /F1 12 Tf 42 800 Td (Dengue360 - " + pdf_string(dataset.title) + b") Tj",
            b"/F1 9 Tf 0 -22 Td (Pagina "
            + str(i).encode()
            + b" de "
            + str(len(chunks)).encode()
            + b") Tj",
        ]
        for line in chunk:
            instructions.append(b"0 -15 Td (" + pdf_string(line) + b") Tj")
        instructions.append(b"ET")
        content = b"\n".join(instructions)
        objects.append(
            f"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources << /Font << /F1 3 0 R >> >> /Contents {page_id + 1} 0 R >>".encode()
        )
        objects.append(
            f"<< /Length {len(content)} >>\nstream\n".encode() + content + b"\nendstream"
        )
    objects[1] = f"<< /Type /Pages /Count {len(kids)} /Kids [{' '.join(kids)}] >>".encode()
    out = io.BytesIO()
    out.write(b"%PDF-1.4\n%\xe2\xe3\xcf\xd3\n")
    offsets = [0]
    for i, obj in enumerate(objects, 1):
        offsets.append(out.tell())
        out.write(f"{i} 0 obj\n".encode() + obj + b"\nendobj\n")
    xref = out.tell()
    out.write(f"xref\n0 {len(offsets)}\n0000000000 65535 f \n".encode())
    for offset in offsets[1:]:
        out.write(f"{offset:010d} 00000 n \n".encode())
    out.write(
        f"trailer\n<< /Size {len(offsets)} /Root 1 0 R >>\nstartxref\n{xref}\n%%EOF\n".encode()
    )
    return out.getvalue()
