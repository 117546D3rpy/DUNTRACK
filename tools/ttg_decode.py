#!/usr/bin/env python3
"""Декодер разметки ttg.club ({@tag ...}) в простой текст.

Используется merge_ttg.py. Таблицы и списки превращаются в строки:
карточка предмета показывает описание одной меткой с переносами строк.
"""

import re


def _strip_english(text):
    """Убирает английские вставки в квадратных скобках: «оживление вещей [animate objects]»."""
    return re.sub(r"\s*\[[A-Za-z0-9'’ \-/]+\]", "", text)


def _primary(content):
    """Отделяет основной текст тега от параметров «| url:…», «| align:…», «| text:…»."""
    parts = _split_params(content)
    if not parts:
        return "", {}
    params = {}
    for part in parts[1:]:
        if ":" in part:
            key, value = part.split(":", 1)
            params[key.strip()] = value.strip()
        else:
            params[part.strip()] = ""
    return parts[0].strip(), params


def _split_params(content):
    """Делит содержимое тега по « | » вне вложенных фигурных скобок."""
    parts = []
    depth = 0
    current = []
    i = 0
    while i < len(content):
        ch = content[i]
        if ch == "{":
            depth += 1
        elif ch == "}":
            depth -= 1
        elif ch == "|" and depth == 0:
            # Параметр начинается после одиночной «|».
            parts.append("".join(current))
            current = []
            # Возможен прилипший пробел.
            if i + 1 < len(content) and content[i + 1] == " ":
                i += 1
            i += 1
            continue
        current.append(ch)
        i += 1
    parts.append("".join(current))
    return [p.strip() for p in parts if p.strip() != ""]


def _find_close(text, start):
    """Индекс закрывающей скобки для тега, открывшегося в позиции start (после «{@tag»)."""
    depth = 1
    i = start
    while i < len(text):
        if text[i] == "{":
            depth += 1
        elif text[i] == "}":
            depth -= 1
            if depth == 0:
                return i
        i += 1
    return len(text) - 1


def _render_row_cells(row_content):
    """Строку {@tr …} превращает в список текстов ячеек."""
    cells = []
    i = 0
    while i < len(row_content):
        m = re.match(r"\{@(th|td)\b", row_content[i:])
        if not m:
            i += 1
            continue
        open_end = i + m.end()
        close = _find_close(row_content, open_end)
        cell_text, _params = _primary(row_content[open_end:close])
        cell_text = decode(cell_text)
        cell_text = _strip_english(cell_text).strip()
        cell_text = re.sub(r"\s+", " ", cell_text)
        if cell_text:
            cells.append(cell_text)
        i = close + 1
    return cells


def _render_table(content):
    rows = []
    i = 0
    while i < len(content):
        m = re.match(r"\{@tr\b", content[i:])
        if not m:
            i += 1
            continue
        open_end = i + m.end()
        close = _find_close(content, open_end)
        cells = _render_row_cells(content[open_end:close])
        if cells:
            rows.append(" · ".join(cells))
        i = close + 1
    return "\n".join(rows)


def _render_list(content):
    items = []
    i = 0
    while i < len(content):
        m = re.match(r"\{@li\b", content[i:])
        if not m:
            i += 1
            continue
        open_end = i + m.end()
        close = _find_close(content, open_end)
        text, _params = _primary(content[open_end:close])
        text = decode(text).strip()
        if text:
            items.append("• " + re.sub(r"\s+", " ", text))
        i = close + 1
    return "\n".join(items)


def _render_tag(tag, content):
    if tag in ("table",):
        return "\n" + _render_table(content) + "\n"
    if tag in ("list",):
        return "\n" + _render_list(content) + "\n"
    if tag in ("p", "h", "quote"):
        text, params = _primary(content)
        inner = decode(text)
        inner = _strip_english(inner).strip()
        inner = re.sub(r"\s+", " ", inner)
        if tag == "quote":
            return "\n«%s»\n" % inner if inner else ""
        if not inner:
            return ""
        return "\n%s\n" % inner
    if tag == "br":
        return "\n"
    if tag == "roll":
        text, params = _primary(content)
        value = params.get("text") or text
        value = re.sub(r"(\d+)\s*d(\d+)", r"\1к\2", value)
        return re.sub(r"\s+", " ", value).strip()
    # Листовые теги: b, i, sup, spell, link, creature, item, magicItem, class,
    # feat, dice, species и прочие — оставляем основной текст.
    text, params = _primary(content)
    return decode(text)


def decode(text):
    """Превращает строку с разметкой ttg.club в простой текст."""
    out = []
    i = 0
    length = len(text)
    while i < length:
        m = re.match(r"\{@(\w+)\b", text[i:])
        if m:
            open_end = i + m.end()
            close = _find_close(text, open_end)
            out.append(_render_tag(m.group(1), text[open_end:close]))
            i = close + 1
            continue
        out.append(text[i])
        i += 1
    result = "".join(out)
    # Двойные пустые строки от блочных тегов сжимаем до одной.
    result = re.sub(r"\n{3,}", "\n\n", result)
    return result


def decode_paragraphs(paragraphs):
    """Массив абзацев карточки — в один текст описания."""
    if not isinstance(paragraphs, list):
        return ""
    chunks = []
    for para in paragraphs:
        text = decode(str(para)).strip()
        if text:
            chunks.append(text)
    return "\n\n".join(chunks)
