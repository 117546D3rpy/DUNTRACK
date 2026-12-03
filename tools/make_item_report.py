#!/usr/bin/env python3
"""Excel-отчёты: улучшения предметов и оружие.

Запуск: python -I tools/make_item_report.py
Результат: build/item_improvements.xlsx и build/weapons.xlsx
"""

import io
import json
import os
import sys
import zipfile
from xml.sax.saxutils import escape

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_site_items as builder  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ITEMS = os.path.join(ROOT, "data", "items.json")
OUT = os.environ.get("REPORT_OUT",
                     os.path.join(ROOT, "build", "item_improvements.xlsx"))
WEAPONS_OUT = os.environ.get("WEAPONS_OUT",
                             os.path.join(ROOT, "build", "weapons.xlsx"))

HEADERS = ["Название предмета", "Усиление", "База", "Формула",
           "Было усилением", "Категория"]
WEAPON_HEADERS = ["Название оружия", "Тип оружия", "Формула", "Описание"]


def base_type(item):
    tags = set(item.get("tags") or [])
    if "Фокусировка друидов" in tags:
        return "фокусировка друида"
    if "Магическая фокусировка" in tags:
        return "магическая фокусировка"
    if "Оружие" in tags:
        if "Дальнобойное оружие" in tags:
            return "оружие: дальнобойное (лук/арбалет)"
        if "Рукопашное оружие" in tags:
            return "оружие: ближнего боя"
        return "оружие"
    if "Доспех" in tags:
        for armor in ("Лёгкий доспех", "Средний доспех", "Тяжёлый доспех"):
            if armor in tags:
                return "доспех: " + armor.lower().replace(" доспех", "")
        return "доспех"
    if "Щит" in tags:
        return "щит"
    if "Боеприпасы" in tags:
        return "боеприпасы"
    return ""


def base_label(item):
    note = str(item.get("base_note", "")).strip()
    if note:
        return "база: " + note
    concrete = builder.concrete_base(str(item.get("name", "")))
    if concrete:
        return "есть база в названии: " + concrete
    modifier = item.get("modifier") or {}
    if modifier.get("base_label"):
        return "тип базы: " + str(modifier["base_label"])
    kind = base_type(item)
    return ("тип базы: " + kind) if kind else "—"


def rows_for(items, old_modifiers):
    rows = []
    for item in items:
        name = str(item.get("name", ""))
        is_mod = bool(item.get("modifier"))
        was_mod = bool(old_modifiers.get(name))
        rows.append([name, "да" if is_mod else "нет", base_label(item),
                str(item.get("formula", "")), "да" if was_mod else "нет",
                str(item.get("category", ""))])
    return rows


def cell(value, style=0):
    text = escape(str(value))
    style_attr = ' s="%d"' % style if style else ""
    return '<c t="inlineStr"%s><is><t xml:space="preserve">%s</t></is></c>' % (
        style_attr, text)


def sheet_xml(rows, headers=None, widths=None):
    headers = headers or HEADERS
    if widths is None:
        widths = [44, 13, 42, 30, 17, 13]
    columns = "".join('<col min="%d" max="%d" width="%d" customWidth="1"/>' % (
        i + 1, i + 1, width) for i, width in enumerate(widths))
    last_col = chr(ord("A") + len(headers) - 1)
    out = ['<?xml version="1.0" encoding="UTF-8" standalone="yes"?>',
           '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">',
           '<sheetViews><sheetView workbookViewId="0"><pane ySplit="1" topLeftCell="A2" '
           'activePane="bottomLeft" state="frozen"/></sheetView></sheetViews>',
           '<cols>' + columns + '</cols>',
           '<sheetData>']
    out.append('<row r="1">' + "".join(cell(h, 1) for h in headers) + '</row>')
    for index, row in enumerate(rows, start=2):
        out.append('<row r="%d">' % index + "".join(cell(v) for v in row) + '</row>')
    out.append('</sheetData>')
    out.append('<autoFilter ref="A1:%s%d"/>' % (last_col, len(rows) + 1))
    out.append('</worksheet>')
    return "".join(out)


def styles_xml():
    return '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
<fonts count="2"><font><sz val="11"/><name val="Calibri"/></font>
<font><b/><sz val="11"/><name val="Calibri"/></font></fonts>
<fills count="3"><fill><patternFill patternType="none"/></fill>
<fill><patternFill patternType="gray125"/></fill>
<fill><patternFill patternType="solid"><fgColor rgb="FFE9D8B0"/></patternFill></fill>
</fills><borders count="1"><border/></borders>
<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>
<cellXfs count="2"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>
<xf numFmtId="0" fontId="1" fillId="2" borderId="0" xfId="0" applyFont="1" applyFill="1"/>
</cellXfs></styleSheet>'''


def workbook_xml(names):
    sheets = "".join('<sheet name="%s" sheetId="%d" r:id="rId%d"/>' % (
        escape(name), i + 1, i + 1) for i, name in enumerate(names))
    return ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
            '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
            'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
            '<sheets>' + sheets + '</sheets></workbook>')


def workbook_rels(count):
    rels = "".join('<Relationship Id="rId%d" Type="http://schemas.openxmlformats.org/'
                   'officeDocument/2006/relationships/worksheet" Target="worksheets/sheet%d.xml"/>'
                   % (i + 1, i + 1) for i in range(count))
    rels += ('<Relationship Id="rId%d" Type="http://schemas.openxmlformats.org/'
             'officeDocument/2006/relationships/styles" Target="styles.xml"/>'
             % (count + 1))
    return ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
            '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
            + rels + '</Relationships>')


def weapon_kind(item):
    note = str(item.get("base_note", "")).strip()
    if note:
        return note
    modifier = item.get("modifier") or {}
    label = str(modifier.get("base_label", "")).strip()
    if label:
        low = label.lower()
        if "меч" in low and "топор" in low:
            return "меч / топор"
        if "меч" in low:
            return "меч"
        if "лук" in low:
            return "лук"
        if "кастет" in low:
            return "кастет / нож-кастет / катар"
        if "дубинка" in low:
            return "дубинка / цеп / палица / молот / булава / посох"
        return label
    if str(item.get("category", "")) == "weapon":
        name = str(item.get("name", "")).strip()
        if "," in name:
            head, tail = name.split(",", 1)
            return (tail.strip() + " " + head.strip()).lower()
        return name.lower()
    concrete = builder.concrete_base(str(item.get("name", "")))
    if concrete:
        return concrete.lower()
    tags = set(item.get("tags") or [])
    if "Дальнобойное оружие" in tags:
        return "дальнобойное оружие"
    if "Рукопашное оружие" in tags:
        return "рукопашное оружие"
    return "оружие"


def weapon_rows(items):
    rows = []
    for item in items:
        tags = set(item.get("tags") or [])
        if "Оружие" not in tags and str(item.get("category", "")) != "weapon":
            continue
        description = " ".join(str(item.get("description", "")).split())
        rows.append([str(item.get("name", "")), weapon_kind(item),
                str(item.get("formula", "")), description])
    return rows


def write_workbook(path, sheets):
    """sheets: [(name, rows, headers, widths), ...]."""
    os.makedirs(os.path.dirname(path), exist_ok=True)
    names = [str(spec[0]) for spec in sheets]
    overrides = "".join(
        '<Override PartName="/xl/worksheets/sheet%d.xml" '
        'ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
        % (i + 1) for i in range(len(sheets)))
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("[Content_Types].xml",
                   '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
                   '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
                   '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
                   '<Default Extension="xml" ContentType="application/xml"/>'
                   '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
                   + overrides +
                   '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>'
                   '</Types>')
        z.writestr("_rels/.rels",
                   '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
                   '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
                   '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
                   '</Relationships>')
        z.writestr("xl/workbook.xml", workbook_xml(names))
        z.writestr("xl/_rels/workbook.xml.rels", workbook_rels(len(names)))
        z.writestr("xl/styles.xml", styles_xml())
        for i, (_name, rows, headers, widths) in enumerate(sheets, start=1):
            z.writestr("xl/worksheets/sheet%d.xml" % i,
                       sheet_xml(rows, headers, widths))


def main():
    with io.open(ITEMS, encoding="utf-8") as handle:
        items = json.load(handle)
    old_items = []
    old_path = os.environ.get("OLD_ITEMS_JSON")
    if old_path and os.path.exists(old_path):
        with io.open(old_path, encoding="utf-8") as handle:
            old_items = json.load(handle)
    old_modifiers = {str(x.get("name", "")): True for x in old_items if x.get("modifier")}

    equipment_tags = {"Оружие", "Доспех", "Щит", "Магическая фокусировка",
                      "Фокусировка друидов", "Боеприпасы"}
    equipment = [x for x in items if equipment_tags & set(x.get("tags") or [])
                 or x.get("modifier")]

    names = ["Все предметы", "Снаряжение"]
    sheets = [rows_for(items, old_modifiers), rows_for(equipment, old_modifiers)]
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    with zipfile.ZipFile(OUT, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("[Content_Types].xml",
                   '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
                   '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
                   '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
                   '<Default Extension="xml" ContentType="application/xml"/>'
                   '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
                   '<Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
                   '<Override PartName="/xl/worksheets/sheet2.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
                   '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>'
                   '</Types>')
        z.writestr("_rels/.rels",
                   '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
                   '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
                   '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
                   '</Relationships>')
        z.writestr("xl/workbook.xml", workbook_xml(names))
        z.writestr("xl/_rels/workbook.xml.rels", workbook_rels(len(names)))
        z.writestr("xl/styles.xml", styles_xml())
        for i, rows in enumerate(sheets, start=1):
            z.writestr("xl/worksheets/sheet%d.xml" % i, sheet_xml(rows))
    print("записано:", OUT)
    print("всего строк:", len(items), "| снаряжение:", len(equipment))

    weapons = weapon_rows(items)
    write_workbook(WEAPONS_OUT, [
        ("Оружие", weapons, WEAPON_HEADERS, [40, 34, 44, 110]),
    ])
    print("записано:", WEAPONS_OUT)
    print("оружия:", len(weapons))


if __name__ == "__main__":
    main()
