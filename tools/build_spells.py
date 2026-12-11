#!/usr/bin/env python3
"""Сборка data/spells.json и расширение data/classes.json из выгрузки API.

Сырые карточки лежат в tools/ttg/spells/*.json и tools/ttg/classes/*.json
(каталог tools/ttg/ в .gitignore). В приложение попадают только собранные
data/spells.json и data/classes.json.

Запуск:
  python -I tools/build_spells.py

Сборщик воспроизводим: удалите data/spells.json и запустите снова —
получится тот же файл.
"""

import glob
import io
import json
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from ttg_decode import decode_paragraphs  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TTG = os.path.join(ROOT, "tools", "ttg")
SPELLS_OUT = os.path.join(ROOT, "data", "spells.json")
CLASSES_OUT = os.path.join(ROOT, "data", "classes.json")
SPELLS_LIST = os.path.join(ROOT, "tools", "site_spells.json")
CLASSES_REF = os.path.join(ROOT, "tools", "api_classes_reference.json")
CLASSES_ALL = os.path.join(ROOT, "tools", "api_classes_all.json")

## 13 классов приложения; sidekick и homebrew не добавляются.
APP_CLASSES = [
    "barbarian", "bard", "wizard", "cleric", "druid", "fighter", "monk",
    "paladin", "ranger", "artificer", "rogue", "sorcerer", "warlock",
]

## Порядок книг: основной вариант остаётся без суффикса.
BOOK_PRIORITY = {"PHB": 0, "DMG": 1, "XGE": 2, "TCE": 3}
BOOK_PRIORITY_DEFAULT = 10
BOOK_PRIORITY_LAST = {"UA": 100}

SCHOOL_ENG = {
    "воплощение": "evocation",
    "вызов": "conjuration",
    "иллюзия": "illusion",
    "ограждение": "abjuration",
    "очарование": "enchantment",
    "некромантия": "necromancy",
    "прорицание": "divination",
    "преобразование": "transmutation",
}

DAMAGE_TYPES = {
    "ACID": "кислота",
    "BLUDGEONING": "дробящий",
    "COLD": "холод",
    "FAIR": "огонь",
    "FIRE": "огонь",
    "FORCE": "силовое поле",
    "LIGHTNING": "электричество",
    "NECROTIC": "некротический",
    "PIERCING": "колющий",
    "POISON": "яд",
    "PSYCHIC": "психический",
    "RADIANT": "излучение",
    "SLASHING": "рубящий",
    "THUNDER": "звук",
}

CAST_STAT = {
    "INTELLIGENCE": "int",
    "WISDOM": "wis",
    "CHARISMA": "cha",
}

PREPARED_CLASSES = {"cleric", "druid", "wizard", "artificer"}
SPELLBOOK_CLASSES = {"wizard"}
## Третьи кастеры: подкласс открывает список волшебника.
THIRD_CASTER_SUBCLASSES = {
    "fighter/eldritch_knight": "wizard",
    "rogue/arcane_trickster": "wizard",
}

## Ручная прогрессия EK/AT (в API их таблиц нет).
EK_CANTRIPS = [0, 0] + [2] * 7 + [3] * 4 + [4] * 7
EK_KNOWN = [0, 0, 3, 4, 4, 4, 5, 6, 6, 7, 8, 8, 9, 10, 10, 11, 11, 11, 12, 13]


def level_table(traits, feature_name):
    """20 значений по уровням класса из classFeatureLevels/levels."""
    features = traits.get("classFeatureLevels") or []
    index = -1
    for position, feature in enumerate(features):
        if str(feature.get("name", "")).strip().lower() == feature_name.lower():
            index = position
            break
    if index < 0:
        return None
    table = [0] * 20
    for row in traits.get("levels") or []:
        try:
            level = int(row.get("level", 0))
        except (TypeError, ValueError):
            continue
        if level < 1 or level > 20:
            continue
        values = row.get("classFeatureValues") or []
        if index >= len(values):
            continue
        raw = str(values[index]).strip()
        if raw in ("", "—", "-", "–"):
            continue
        try:
            table[level - 1] = int(raw)
        except ValueError:
            continue
    return table

STOP_WORDS = {"для", "под", "над", "без", "или", "как", "при", "это", "все",
              "любой", "любая", "любое", "его", "чем", "что", "the", "and"}


def read_json(path, default=None):
    try:
        with io.open(path, encoding="utf-8") as handle:
            return json.load(handle)
    except (OSError, ValueError):
        return default


def norm(text):
    text = str(text or "").lower().replace("ё", "е")
    text = re.sub(r"[^a-zа-я0-9]+", " ", text)
    return re.sub(r"\s+", " ", text).strip()


def book_rank(abbr):
    abbr = str(abbr or "")
    if abbr in BOOK_PRIORITY:
        return BOOK_PRIORITY[abbr]
    if abbr in BOOK_PRIORITY_LAST:
        return BOOK_PRIORITY_LAST[abbr]
    return BOOK_PRIORITY_DEFAULT


def slug_of(url):
    return str(url or "").rstrip("/").rsplit("/", 1)[-1]


def safe_name(slug):
    return re.sub(r'[\\/:*?"<>|]', "_", str(slug)).strip()


def subclass_slug(url):
    parts = [part for part in str(url or "").split("/") if part]
    if len(parts) >= 3 and parts[0] == "classes":
        return "%s/%s" % (parts[1], parts[2])
    return ""


def dice_to_ru(dice):
    return re.sub(r"(\d+)\s*d\s*(\d+)", r"\1к\2", str(dice or ""))


def types_to_ru(types):
    result = []
    for value in types or []:
        label = DAMAGE_TYPES.get(str(value))
        if label and label not in result:
            result.append(label)
    return "/".join(result)


def formula_of(damage):
    if not isinstance(damage, dict):
        return ""
    parts = []
    for roll in damage.get("rolls") or []:
        if not isinstance(roll, dict):
            continue
        dice = dice_to_ru(roll.get("dice", ""))
        if not dice:
            continue
        bonus = int(roll.get("bonus") or 0)
        if bonus > 0:
            dice += "+%d" % bonus
        elif bonus < 0:
            dice += "%d" % bonus
        if roll.get("abilityModifier"):
            dice += " + мод."
        if roll.get("healing"):
            parts.append(dice + ", лечение")
            continue
        label = types_to_ru(roll.get("types"))
        parts.append(dice + (" " + label if label else ""))
    return ", ".join(parts)


def concentration_of(card):
    if card.get("concentration") is not None:
        return bool(card.get("concentration"))
    return "концентрац" in str(card.get("duration", "")).lower()


def description_of(card):
    description = card.get("description")
    if isinstance(description, list):
        return decode_paragraphs(description)
    if isinstance(description, str):
        return decode_paragraphs([description])
    return ""


def upper_of(card):
    upper = card.get("upper")
    if isinstance(upper, list):
        return decode_paragraphs(upper)
    if isinstance(upper, str):
        return decode_paragraphs([upper])
    return ""


def strip_parenthetical(name):
    text = re.sub(r"\([^)]*\)", " ", str(name))
    return re.sub(r"\s+", " ", text).strip()


def build_synonyms(record, class_names):
    name = str(record.get("name", "")).strip()
    result = []
    seen = set()

    def add(value):
        text = re.sub(r"\s+", " ", str(value or "")).strip()
        key = norm(text)
        if not key or key == norm(name) or key in seen:
            return
        seen.add(key)
        result.append(text)

    add(strip_parenthetical(name))
    add(record.get("name_eng"))
    for word in re.findall(r"[А-Яа-яЁёA-Za-z]{3,}", strip_parenthetical(name)):
        if norm(word) not in STOP_WORDS:
            add(word)
    add(record.get("school"))
    for class_id in record.get("classes") or []:
        add(class_names.get(str(class_id), str(class_id)))
    add(record.get("source"))
    for word in re.findall(r"[A-Za-z0-9]{3,}", str(record.get("name_eng", ""))):
        add(word)
    for word in str(record.get("id", "")).replace("_", " ").split():
        if len(word) >= 3:
            add(word)
    return result[:12]


def read_spell_cards():
    cards = {}
    for path in sorted(glob.glob(os.path.join(TTG, "spells", "*.json"))):
        payload = read_json(path)
        if not isinstance(payload, dict):
            continue
        card = payload.get("_data")
        if isinstance(card, dict):
            slug = slug_of(card.get("url")) or os.path.basename(path)[:-5]
            cards[slug] = card
    return cards


def build_spells(class_names):
    listing = read_json(SPELLS_LIST, [])
    cards = read_spell_cards()
    raw_records = []
    errors = []
    for list_entry in listing:
        url = str(list_entry.get("url") or "")
        slug = slug_of(url)
        card = cards.get(slug)
        if card is None:
            errors.append("%s: нет детальной карточки tools/ttg/spells/%s.json"
                          % (url or "?", slug))
            continue
        name_block = card.get("name") if isinstance(card.get("name"), dict) else {}
        name = str(name_block.get("rus") or
                   (list_entry.get("name") or {}).get("rus") or "").strip()
        if not name:
            errors.append("%s: пустое имя" % slug)
            continue
        source = card.get("source") if isinstance(card.get("source"), dict) \
            else list_entry.get("source") or {}
        record = {
            "id": slug,
            "name": name,
            "name_eng": str(name_block.get("eng") or
                            (list_entry.get("name") or {}).get("eng") or "").strip(),
            "level": int(card.get("level", list_entry.get("level", 0)) or 0),
            "school": str(card.get("school") or list_entry.get("school") or ""),
            "school_eng": SCHOOL_ENG.get(
                str(card.get("school") or list_entry.get("school") or ""), ""),
            "time": str(card.get("time") or ""),
            "range": str(card.get("range") or ""),
            "duration": str(card.get("duration") or ""),
            "concentration": concentration_of(card),
            "ritual": bool(card.get("ritual", False)),
            "components": {
                "v": bool((card.get("components") or {}).get("v", False)),
                "s": bool((card.get("components") or {}).get("s", False)),
                "m": str((card.get("components") or {}).get("m") or ""),
            },
            "classes": [],
            "subclasses": [],
            "source": str(source.get("shortName") or ""),
            "description": description_of(card),
            "upper": upper_of(card),
            "formula": formula_of(card.get("damage")),
            "damage": {
                "rolls": [
                    {
                        "dice": str(roll.get("dice", "")),
                        "bonus": int(roll.get("bonus") or 0),
                        "abilityModifier": bool(roll.get("abilityModifier", False)),
                        "types": [str(value) for value in roll.get("types") or []],
                        "healing": bool(roll.get("healing", False)),
                    }
                    for roll in (card.get("damage") or {}).get("rolls") or []
                    if isinstance(roll, dict)
                ],
                "upcast": str((card.get("damage") or {}).get("upcastDice") or ""),
            },
        }
        for item in card.get("classes") or []:
            class_id = slug_of(item.get("url") if isinstance(item, dict) else "")
            if class_id in APP_CLASSES and class_id not in record["classes"]:
                record["classes"].append(class_id)
        for item in card.get("subclasses") or []:
            if not isinstance(item, dict):
                continue
            sub_id = subclass_slug(item.get("url"))
            if not sub_id:
                continue
            if sub_id.split("/")[0] in APP_CLASSES \
                    and sub_id not in record["subclasses"]:
                record["subclasses"].append(sub_id)
        record["_book_rank"] = book_rank(record["source"])
        record["_slug"] = slug
        raw_records.append(record)

    ## Варианты с одинаковым именем из разных книг не сливаем: основной
    ## (приоритетная книга) остаётся без суффикса, остальные получают книгу.
    groups = {}
    for record in raw_records:
        groups.setdefault(norm(record["name"]), []).append(record)
    used_ids = set()
    for group in groups.values():
        group.sort(key=lambda item: (item["_book_rank"], item["_slug"]))
        for index, record in enumerate(group):
            if index > 0 and record["source"]:
                suffix = " (%s)" % record["source"]
                if not record["name"].endswith(suffix):
                    record["name"] += suffix
            base_id = record["_slug"]
            final_id = base_id
            counter = 2
            while final_id in used_ids:
                final_id = "%s_%d" % (base_id, counter)
                counter += 1
            used_ids.add(final_id)
            record["id"] = final_id

    records = []
    for record in raw_records:
        record.pop("_book_rank", None)
        record.pop("_slug", None)
        record["synonyms"] = build_synonyms(record, class_names)
        records.append(record)
    records.sort(key=lambda item: (int(item["level"]), item["name"], item["id"]))
    return records, errors


COUNTER_RECHARGE = {
    "SHORT_REST": "short",
    "LONG_REST": "long",
    "NONE": "none",
}


def counter_key(value):
    return re.sub(r"[^a-z0-9_]+", "_", str(value or "").strip().lower())


def counter_expression(value):
    """Разбор max ресурса подкласса: @mod.wis, @prof, 2*@classLevel+@mod.int."""
    text = str(value or "").strip()
    result = {}
    if text.isdigit():
        result["base"] = int(text)
        return result
    match = re.fullmatch(r"@mod\.(\w+)", text)
    if match:
        result["stat"] = match.group(1)
        return result
    if text == "@prof":
        result["prof_mult"] = 1
        return result
    if text == "@classLevel":
        result["level_mult"] = 1
        return result
    match = re.fullmatch(r"(\d+)\*@prof", text)
    if match:
        result["prof_mult"] = int(match.group(1))
        return result
    match = re.fullmatch(r"(\d+)\*@classLevel", text)
    if match:
        result["level_mult"] = int(match.group(1))
        return result
    match = re.fullmatch(r"(\d+)\+@classLevel", text)
    if match:
        result["base"] = int(match.group(1))
        result["level_mult"] = 1
        return result
    match = re.fullmatch(r"(\d+)\+@mod\.(\w+)", text)
    if match:
        result["base"] = int(match.group(1))
        result["stat"] = match.group(2)
        return result
    match = re.fullmatch(r"(\d+)\*@classLevel\+@mod\.(\w+)", text)
    if match:
        result["level_mult"] = int(match.group(1))
        result["stat"] = match.group(2)
        return result
    return {}


def subclass_resources(features, base_resources):
    """Свои ресурсы подкласса из mechanics.counters.

    Счётчики, повторяющие базовый ресурс класса (Проведение энергии,
    Ки, Очки чародейства), пропускаются: это варианты траты уже
    отслеживаемого ресурса, а не отдельный запас.
    """
    base_keys = {
        counter_key(resource.get("key"))
        for resource in base_resources
        if isinstance(resource, dict)
    }
    result = []
    for feature in features:
        if not isinstance(feature, dict) or not feature.get("archetypeFeature"):
            continue
        level = int(feature.get("level") or 1)
        mechanics = feature.get("mechanics") or {}
        for counter in mechanics.get("counters") or []:
            if not isinstance(counter, dict):
                continue
            key = counter_key(counter.get("key"))
            if key in base_keys:
                continue
            resource = {
                "key": "%s_%s" % (feature.get("id") or "feature", key),
                "name": str(counter.get("name") or feature.get("name") or "Ресурс"),
                "level": level,
                "recharge": COUNTER_RECHARGE.get(
                    str(counter.get("recovery") or "LONG_REST"), "long"),
            }
            scaling = counter.get("scaling")
            by_level = []
            if isinstance(scaling, list):
                for step in scaling:
                    if not isinstance(step, dict) or step.get("max") is None:
                        continue
                    try:
                        by_level.append([
                            int(step.get("level", level)),
                            int(step["max"]),
                        ])
                    except (TypeError, ValueError):
                        continue
            if by_level:
                resource["by_level"] = by_level
            else:
                resource.update(counter_expression(counter.get("max")))
            if counter.get("min") is not None:
                resource["min"] = int(counter.get("min"))
            if not any(option in resource for option in
                       ("by_level", "base", "stat", "prof_mult", "level_mult")):
                continue
            result.append(resource)
    return result


def build_classes(spell_id_by_slug):
    reference = read_json(CLASSES_REF, {})
    all_classes = read_json(CLASSES_ALL, {})
    current = read_json(CLASSES_OUT, {})
    classes = {}
    for class_id in APP_CLASSES:
        info = reference.get(class_id) or {}
        api_all = all_classes.get(class_id) or {}
        base = dict((current.get("classes") or {}).get(class_id) or {})
        class_detail = read_json(os.path.join(
            TTG, "classes", "%s.json" % safe_name(class_id)), {})
        class_card = class_detail.get("_data") if isinstance(class_detail, dict) else {}
        class_card = class_card if isinstance(class_card, dict) else {}
        slots_reset = str(class_card.get("slotsReset") or "long").strip().lower()
        try:
            subclass_level = int(class_card.get("enabledArhitypeLevel") or 3)
        except (TypeError, ValueError):
            subclass_level = 3
        class_traits = class_card.get("traits") or {}
        cantrips_by_level = level_table(class_traits, "Известные заговоры")
        known_by_level = level_table(class_traits, "Известные заклинания")
        if cantrips_by_level is None:
            cantrips_by_level = [0] * 20
        caster_type = str(api_all.get("spellcasterType", "NONE"))
        if class_id == "warlock":
            caster = "pact"
        elif class_id in ("fighter", "rogue"):
            caster = "third"
        elif caster_type == "FULL":
            caster = "full"
        elif caster_type == "HALF":
            caster = "half"
        else:
            caster = "none"
        subclasses = []
        for archetype in info.get("archetypes") or []:
            sub_url = str(archetype.get("url") or "")
            sub_slug = slug_of(sub_url)
            sub_id = "%s/%s" % (class_id, sub_slug)
            detail_path = os.path.join(TTG, "classes", "%s__%s.json"
                                       % (safe_name(class_id), safe_name(sub_slug)))
            detail = read_json(detail_path, {})
            table = (detail.get("_data") or {}).get("archetypeSpellTable") or {}
            ## CLASS_LEVEL — домены/клятвы: всегда подготовлены, ключи уровней
            ## класса. SPELL_LEVEL — расширение списка (покровители колдуна):
            ## не закреплены, ключи — уровни заклинаний.
            level_type = str(table.get("levelType") or "CLASS_LEVEL")
            is_always = level_type == "CLASS_LEVEL"
            levels = {}
            expanded = {}
            always = []
            for level_block in table.get("levels") or []:
                level = str(int(level_block.get("level", 0)))
                ids = []
                for spell in level_block.get("spells") or []:
                    slug = slug_of(spell.get("url"))
                    spell_id = spell_id_by_slug.get(slug, slug)
                    if spell_id and spell_id not in ids:
                        ids.append(spell_id)
                    if is_always and spell_id and spell_id not in always:
                        always.append(spell_id)
                if ids:
                    if is_always:
                        levels[level] = ids
                    else:
                        expanded[level] = ids
            entry = {
                "id": sub_id,
                "name": str(archetype.get("rus") or sub_slug),
                "name_eng": str(archetype.get("eng") or ""),
                "source": str(archetype.get("source") or ""),
                "url": sub_url,
                "level_type": level_type,
                "always_prepared": always,
                "levels": levels,
            }
            if not is_always:
                entry["expanded"] = expanded
            if sub_id in THIRD_CASTER_SUBCLASSES:
                entry["caster"] = "third"
                entry["spell_list"] = THIRD_CASTER_SUBCLASSES[sub_id]
                entry["cantrips_by_level"] = list(EK_CANTRIPS)
                entry["known_by_level"] = list(EK_KNOWN)
            features = ((detail.get("_data") or {}).get("traits") or {}).get(
                "features") or []
            sub_resources = subclass_resources(
                features, base.get("resources") or [])
            if sub_resources:
                entry["resources"] = sub_resources
            subclasses.append(entry)
        subclass_ids = {entry["id"] for entry in subclasses}
        resources = base.get("resources") or []
        if "resources" not in base:
            resources = []
        classes[class_id] = {
            "name": str(info.get("name_rus") or base.get("name") or class_id),
            "api_slug": class_id,
            "caster": caster,
            "cast_stat": CAST_STAT.get(str(api_all.get("spellAbility", ""))),
            "hit_die": int(base.get("hit_die", 8)),
            "slots_reset": slots_reset,
            "subclass_level": subclass_level,
            "preparation_prepared": class_id in PREPARED_CLASSES,
            "spellbook": class_id in SPELLBOOK_CLASSES,
            "cantrips_by_level": cantrips_by_level,
            "known_by_level": known_by_level,
            "resources": resources,
            "subclasses": subclasses,
        }
        if class_id in ("fighter", "rogue"):
            classes[class_id]["third_caster_subclasses"] = sorted(
                sub_id for sub_id in subclass_ids
                if sub_id in THIRD_CASTER_SUBCLASSES)
    order = [class_id for class_id in (current.get("order") or APP_CLASSES)
             if class_id in APP_CLASSES]
    for class_id in APP_CLASSES:
        if class_id not in order:
            order.append(class_id)
    return {
        "version": 3,
        "order": order,
        "classes": classes,
    }


def main():
    class_names = {}
    reference = read_json(CLASSES_REF, {})
    for class_id, info in reference.items():
        if class_id in APP_CLASSES:
            class_names[class_id] = str(info.get("name_rus") or class_id)
    spells, errors = build_spells(class_names)
    spell_id_by_slug = {}
    for record in spells:
        # Основной id всегда равен слагу, суффикс _2 — только при совпадении.
        base = re.sub(r"_\d+$", "", record["id"])
        spell_id_by_slug.setdefault(base, record["id"])
        spell_id_by_slug[record["id"]] = record["id"]
    classes = build_classes(spell_id_by_slug)

    with io.open(SPELLS_OUT, "w", encoding="utf-8", newline="\n") as handle:
        json.dump(spells, handle, ensure_ascii=False, separators=(",", ":"))
        handle.write("\n")
    with io.open(CLASSES_OUT, "w", encoding="utf-8", newline="\n") as handle:
        json.dump(classes, handle, ensure_ascii=False, indent=2)
        handle.write("\n")

    print("заклинаний:", len(spells))
    print("классов:", len(classes["classes"]))
    print("подклассов:", sum(len(item["subclasses"])
                             for item in classes["classes"].values()))
    if errors:
        print("ОШИБКИ ЗАГРУЗКИ (%d):" % len(errors))
        for message in errors:
            print(" -", message)
        return 1
    missing = [record["id"] for record in spells
               if not record["description"]]
    if missing:
        print("без описания:", len(missing), missing[:10])
    return 0


if __name__ == "__main__":
    sys.exit(main())
