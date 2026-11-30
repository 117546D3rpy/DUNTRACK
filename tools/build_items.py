#!/usr/bin/env python3
"""Разовая сборка data/items_ru.json для Dungeon Tracker.

Источники (вне проекта, клонируются вручную):
  --srd   C:/AI/GodotProjects/MyGame/tools_tmp/srd-dnd-5e-ru
          (обычное снаряжение и состав магических предметов SRD 5.1, RU)
  --ru    C:/AI/GodotProjects/MyGame/tools_tmp/dnd_items_ru
          (русские названия и описания магических предметов)

Запуск (Python 3, только стандартная библиотека):
  python -I tools/build_items.py --srd <путь> --ru <путь> --out data/items_ru.json

Скрипт только читает чужие каталоги и пишет JSON. Никакой код из них
не исполняется.
"""

import glob
import html
import json
import os
import re
import sys
import unicodedata

DEFAULT_SRD = r"C:/AI/GodotProjects/MyGame/tools_tmp/srd-dnd-5e-ru"
DEFAULT_RU = r"C:/AI/GodotProjects/MyGame/tools_tmp/dnd_items_ru"
DEFAULT_OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))),
                           "data", "items_ru.json")

RARITY_RU = {
    "common": "обычный",
    "uncommon": "необычный",
    "rare": "редкий",
    "very rare": "очень редкий",
    "legendary": "легендарный",
    "artifact": "артефакт",
    "varies": "разная",
}
RARITY_BY_CODE = {1: "обычный", 2: "необычный", 3: "редкий", 4: "очень редкий",
                  5: "легендарный", 6: "артефакт", 0: "разная"}

# Каталог dnd_items_ru местами использует «новые» имена SRD (Kwalish, Daern...).
# Ключ — нормализованное имя из palikhov/srd-dnd-5e-ru, значение — имена каталога.
ALIASES = {
    "ammunition +1 +2 or +3": ["ammunition +1", "ammunition +2", "ammunition +3"],
    "armor +1 +2 or +3": ["armor +1", "armor +2", "armor +3"],
    "weapon +1 +2 or +3": ["weapon +1", "weapon +2", "weapon +3"],
    "wand of the war mage +1 +2 or +3": ["wand of the war mage +1", "wand of the war mage +2",
                                        "wand of the war mage +3"],
    "belt of giant strength": ["belt of hill giant strength", "belt of stone giant strength",
                               "belt of frost giant strength", "belt of fire giant strength",
                               "belt of cloud giant strength", "belt of storm giant strength"],
    "ioun stone": ["ioun stone absorption", "ioun stone agility", "ioun stone awareness",
                   "ioun stone fortitude", "ioun stone greater absorption",
                   "ioun stone insight", "ioun stone intellect", "ioun stone leadership",
                   "ioun stone mastery", "ioun stone protection", "ioun stone regeneration",
                   "ioun stone reserve", "ioun stone strength", "ioun stone sustenance"],
    "figurine of wondrous power": [
        "bronze griffon figurine of wondrous power", "ebony fly figurine of wondrous power",
        "ivory goats figurine of wondrous power", "marble elephant figurine of wondrous power",
        "obsidian steed figurine of wondrous power", "onyx dog figurine of wondrous power",
        "serpentine owl figurine of wondrous power", "silver raven figurine of wondrous power"],
    "ring of elemental command": [
        "ring of air elemental command", "ring of earth elemental command",
        "ring of fire elemental command", "ring of water elemental command"],
    "potion of giant strength": ["potion of hill giant strength",
                                 "potion of stone giant strength",
                                 "potion of frost giant strength",
                                 "potion of fire giant strength",
                                 "potion of cloud giant strength",
                                 "potion of storm giant strength"],
    "spell scroll": ["spell scroll cantrip", "spell scroll 1 lvl", "spell scroll 2 lvl",
                     "spell scroll 3 lvl", "spell scroll 4 lvl", "spell scroll 5 lvl",
                     "spell scroll 6 lvl", "spell scroll 7 lvl", "spell scroll 8 lvl",
                     "spell scroll 9 lvl"],
    "apparatus of the crab": ["apparatus of kwalish"],
    "bowl of command water elementals": ["bowl of commanding water elementals"],
    "efficient quiver": ["quiver of ehlonna"],
    "feather token": ["quaals feather token"],
    "handy haversack": ["hewards handy haversack"],
    "instant fortress": ["daerns instant fortress"],
    "iron bands of binding": ["iron bands of bilarro"],
    "marvelous pigments": ["nolzurs marvelous pigments"],
    "necklace of adaption": ["necklace of adaptation"],
    "restorative ointment": ["keoghtoms ointment"],
    "ring of djinni": ["ring of djinni summoning"],
}

TRANSLIT = {
    "а": "a", "б": "b", "в": "v", "г": "g", "д": "d", "е": "e", "ё": "e", "ж": "zh",
    "з": "z", "и": "i", "й": "y", "к": "k", "л": "l", "м": "m", "н": "n", "о": "o",
    "п": "p", "р": "r", "с": "s", "т": "t", "у": "u", "ф": "f", "х": "kh", "ц": "ts",
    "ч": "ch", "ш": "sh", "щ": "shch", "ъ": "", "ы": "y", "ь": "", "э": "e", "ю": "yu",
    "я": "ya",
}


def log(msg):
    print(msg)


def norm(text):
    text = str(text).lower().replace("ё", "е")
    text = text.replace("'", "").replace("’", "")
    text = re.sub(r"[^a-zа-я0-9+ ]", " ", text)
    text = re.sub(r"\s+", " ", text).strip()
    return text


def clean_name(name):
    name = name.replace("**", "").replace("*", "").strip()
    name = re.sub(r"\s+", " ", name)
    return name


def slug(text):
    out = []
    for ch in str(text).lower().replace("ё", "е"):
        out.append(TRANSLIT.get(ch, ch))
    s = "".join(out)
    s = unicodedata.normalize("NFKD", s).encode("ascii", "ignore").decode("ascii")
    s = re.sub(r"[^a-z0-9]+", "_", s).strip("_")
    return s or "item"


def parse_price(raw):
    s = (raw or "").replace("\xa0", " ").strip().lower()
    if not s or s.startswith("—") or s.startswith("×") or s == "-":
        return None
    m = re.search(r"(\d[\d\s.,]*)", s)
    if not m:
        return None
    num = m.group(1).replace(" ", "").replace(",", "")
    try:
        value = int(float(num))
    except ValueError:
        return None
    unit = s[m.end():].strip()
    rates = (("мм", 1), ("см", 10), ("зм", 100), ("эм", 50), ("пм", 1000))
    for prefix, rate in rates:
        if unit.startswith(prefix):
            return value * rate
    return None


def parse_weight(raw):
    s = (raw or "").replace("\xa0", " ").strip().lower()
    if not s or s.startswith("—") or s == "-":
        return 0.0
    if "×" in s:
        return None
    m = re.match(r"(\d+)\s*/\s*(\d+)", s)
    if m:
        denom = int(m.group(2))
        return float(int(m.group(1))) / float(denom) if denom else None
    m = re.match(r"(\d+(?:[.,]\d+)?)", s)
    if m:
        return float(m.group(1).replace(",", "."))
    return None


def empty_effects():
    return {
        "damage_dice": "",
        "damage_type": "",
        "weapon_stat": "",
        "attack_bonus": 0,
        "damage_bonus": 0,
        "ac_base": None,
        "dex_cap": None,
        "ac_bonus": 0,
        "dc_bonus": 0,
    }


def parse_tables(path):
    lines = open(path, encoding="utf-8").read().splitlines()
    tables = []
    i = 0
    while i < len(lines) - 1:
        line = lines[i].strip()
        nxt = lines[i + 1].strip()
        if line.startswith("|") and re.match(r"^\|[\s:\-|]+\|?$", nxt) and "|" in nxt:
            header = [c.strip() for c in line.strip("|").split("|")]
            title = ""
            k = i - 1
            while k >= 0:
                prev = lines[k].strip()
                if prev:
                    if "**" in prev:
                        title = clean_name(prev)
                    break
                k -= 1
            rows = []
            j = i + 2
            while j < len(lines) and lines[j].strip().startswith("|"):
                cells = [c.strip() for c in lines[j].strip().strip("|").split("|")]
                rows.append(cells)
                j += 1
            tables.append({"title": title, "header": header, "rows": rows})
            i = j
        else:
            i += 1
    return tables


def col(header, *keywords):
    for idx, cell in enumerate(header):
        low = cell.lower()
        if all(word in low for word in keywords):
            return idx
    return -1


def cell(row, idx):
    if idx < 0 or idx >= len(row):
        return ""
    return row[idx]


def parse_icon_line(line):
    low = line.lower()
    rarity = None
    for word in ("artifact", "legendary", "very rare", "rare", "uncommon", "common", "varies"):
        if word in low:
            rarity = RARITY_RU[word]
            break
    kind = line.split(",")[0].strip() if "," in line else ""
    return kind, rarity, "requires attunement" in low


def load_ru_catalog(path):
    js = open(path, encoding="utf-8").read()
    js = re.sub(r"/\*.*?\*/", "", js, flags=re.S)
    start = js.find("var allItems")
    if start < 0:
        raise SystemExit("allItems не найден в каталоге dnd_items_ru")
    block = js[start:]
    array = block[block.find("["): block.rfind("]") + 1]
    items = json.loads(array)
    result = {}
    for item in items:
        key = norm(item["en"]["name"])
        result.setdefault(key, []).append(item)
    return result


def strip_html(text):
    text = re.sub(r"<a[^>]*>(.*?)</a>", r"\1", text or "", flags=re.S | re.I)
    text = re.sub(r"<br\s*/?>", "\n", text, flags=re.I)
    text = re.sub(r"<[^>]+>", "", text)
    text = html.unescape(text)
    text = text.replace("**", "").replace("\xa0", " ").strip()
    text = re.sub(r"[ \t]+", " ", text)
    return text


def parse_effects_ru(text):
    low = text.lower()
    effects = empty_effects()
    attack_patterns = (
        r"\+\s*(\d+)\s*к\s*(?:броскам атаки и урона|атаке и урону|атакам и урону|"
        r"броску атаки|броскам атаки)",
        r"(?:броскам атаки и урона|атаке и урону|атакам и урону|броску атаки)\s*\+?\s*(\d+)",
    )
    for pattern in attack_patterns:
        m = re.search(pattern, low)
        if m:
            effects["attack_bonus"] = int(m.group(1))
            effects["damage_bonus"] = int(m.group(1))
            break
    ac_patterns = (
        r"\+\s*(\d+)\s*к\s*(?:кд|уз|классу доспеха|классу защиты)",
        r"к\s*(?:кд|уз|классу доспеха|классу защиты)\s*\+?\s*(\d+)",
    )
    for pattern in ac_patterns:
        m = re.search(pattern, low)
        if m:
            effects["ac_bonus"] = int(m.group(1))
            break
    m = re.search(r"(?:кд|уз)\s*(\d+)", low)
    if m:
        effects["ac_base"] = int(m.group(1))
    m = re.search(r"макс\.?\s*(\d+)", low)
    if m:
        effects["dex_cap"] = int(m.group(1))
    return effects


def parse_charges(text):
    m = re.search(r"(\d+)\s+заряд", text.lower())
    if m:
        return int(m.group(1))
    return None


CONSUMABLE_WORDS = ("зелье", "кислота", "алхимический огонь", "противоядие", "яд",
                    "святая вода", "масло (колба)", "рационы")

# Модификаторы «+N» и «жестокое оружие» не добавляются отдельными предметами:
# при выборе игрок указывает базовый предмет, а бонус сливается с ним.
MODIFIER_TRAITS = {
    "oruzhie_1": {"target": "weapon", "bonus": 1},
    "oruzhie_2": {"target": "weapon", "bonus": 2},
    "oruzhie_3": {"target": "weapon", "bonus": 3},
    "boepripasy_1": {"target": "ammo", "bonus": 1},
    "boepripasy_2": {"target": "ammo", "bonus": 2},
    "boepripasy_3": {"target": "ammo", "bonus": 3},
    "dospekh_1": {"target": "armor", "bonus": 1},
    "dospekh_2": {"target": "armor", "bonus": 2},
    "dospekh_3": {"target": "armor", "bonus": 3},
    "adamantinovyy_dospekh": {"target": "armor", "prefix_forms": {
        "m": "Адамантиновый", "f": "Адамантиновая",
        "n": "Адамантиновое", "pl": "Адамантиновые"}},
    "mifrilnyy_dospekh": {"target": "armor", "prefix_forms": {
        "m": "Мифрильный", "f": "Мифрильная",
        "n": "Мифрильное", "pl": "Мифрильные"}},
    "dospekh_soprotivleniya": {"target": "armor", "suffix": "сопротивления"},
    "dospekh_uyazvimosti": {"target": "armor", "suffix": "уязвимости"},
    "zhestokoe_oruzhie": {"target": "weapon", "vicious": True},
    "volshebnaya_palochka_boevogo_maga_1": {"target": "focus", "bonus": 1,
                                            "suffix": "боевого мага"},
    "volshebnaya_palochka_boevogo_maga_2": {"target": "focus", "bonus": 2,
                                            "suffix": "боевого мага"},
    "volshebnaya_palochka_boevogo_maga_3": {"target": "focus", "bonus": 3,
                                            "suffix": "боевого мага"},
}
FOCUS_IDS = ("kristall", "shar", "zhezl", "posokh", "palochka", "vetochka_omely",
             "totem", "derevyannyy_posokh", "tisovaya_palochka", "amulet",
             "relikvariy")
SPELL_ATTACK_BONUS = {
    "volshebnaya_palochka_boevogo_maga_1": 1,
    "volshebnaya_palochka_boevogo_maga_2": 2,
    "volshebnaya_palochka_boevogo_maga_3": 3,
}


def apply_item_traits(items):
    by_id = {item["id"]: item for item in items}
    for item_id, modifier in MODIFIER_TRAITS.items():
        if item_id in by_id:
            by_id[item_id]["modifier"] = dict(modifier)
    for item_id in FOCUS_IDS:
        if item_id in by_id:
            by_id[item_id]["focus"] = True
    for item_id, bonus in SPELL_ATTACK_BONUS.items():
        if item_id in by_id:
            item = by_id[item_id]
            item["effects"]["attack_bonus"] = 0
            item["effects"]["damage_bonus"] = 0
            item["effects"]["spell_attack_bonus"] = bonus
            item["formula"] = "+%d к атаке заклинаний" % bonus



def build_normal(srd_dir):
    files = [
        ("adventuring/equipment/weapons.md", "weapon"),
        ("adventuring/equipment/armor.md", "armor"),
        ("adventuring/equipment/adventuring_gear.md", "gear"),
        ("adventuring/equipment/tools.md", "tool"),
        ("adventuring/equipment/mounts_and_vehicles.md", "gear"),
    ]
    items = []
    seen_names = set()
    for rel, default_category in files:
        path = os.path.join(srd_dir, "docs", rel)
        if not os.path.exists(path):
            log("НЕТ ФАЙЛА: " + path)
            continue
        for table in parse_tables(path):
            header = table["header"]
            name_i = 0
            price_i = col(header, "стоимость")
            weight_i = col(header, "вес")
            damage_i = col(header, "урон")
            ac_i = col(header, "защит")
            props_i = col(header, "свойства")
            if price_i < 0 or weight_i < 0:
                continue
            title = table["title"].lower()
            if "вместимость" in title:
                continue
            context = ""
            for row in table["rows"]:
                raw_name = cell(row, name_i)
                if "**" in raw_name:
                    context = clean_name(raw_name)
                    continue
                name = clean_name(raw_name)
                if not name:
                    continue
                rest = [cell(row, idx) for idx in range(len(header)) if idx != name_i]
                if all(not value.strip() or value.strip() in ("—", "-") for value in rest):
                    continue
                price = parse_price(cell(row, price_i))
                weight = parse_weight(cell(row, weight_i))
                if price is None or weight is None:
                    log("ПРОПУСК (цена/вес): %s" % name)
                    continue
                category = default_category
                if default_category == "armor":
                    if "щит" in context.lower() or name.lower().startswith("щит"):
                        category = "shield"
                if default_category == "gear" and "adventuring_gear" in rel:
                    if "боеприс" in title or "боеприс" in context.lower():
                        category = "ammo"
                effects = empty_effects()
                formula = ""
                description = ""
                if category == "weapon":
                    dmg_raw = cell(row, damage_i)
                    dice, dtype = "", ""
                    m = re.search(r"(\d*)\s*к\s*(\d+)\s+([а-я]+)", dmg_raw.lower())
                    if m:
                        dice = "%sк%s" % (m.group(1) or "1", m.group(2))
                        dtype = m.group(3)
                    else:
                        m = re.search(r"(\d+)\s+([а-я]+)", dmg_raw.lower())
                        if m:
                            dice, dtype = m.group(1), m.group(2)
                    props = cell(row, props_i)
                    props_low = props.lower()
                    if "фехтовальн" in props_low:
                        weapon_stat = "finesse"
                    elif "боеприпас" in props_low or "дальнобойн" in context.lower():
                        weapon_stat = "dex"
                    else:
                        weapon_stat = "str"
                    effects["damage_dice"] = dice
                    effects["damage_type"] = dtype
                    effects["weapon_stat"] = weapon_stat
                    formula = "%s (%s)" % (dice, dtype) if dice else ""
                    if props and props != "—":
                        if formula:
                            formula += ", " + props
                        description = "Свойства: " + props
                elif category == "armor":
                    ac_raw = cell(row, ac_i)
                    m = re.search(r"(\d+)", ac_raw)
                    if m:
                        effects["ac_base"] = int(m.group(1))
                    if "модификатор" in ac_raw.lower():
                        effects["dex_cap"] = 2 if "макс" in ac_raw.lower() else None
                        formula = "КД %d + Лов" % effects["ac_base"]
                        if effects["dex_cap"] == 2:
                            formula += " (макс. 2)"
                    else:
                        effects["dex_cap"] = 0
                        formula = "КД %d" % effects["ac_base"]
                    strength = cell(row, col(header, "сила"))
                    stealth = cell(row, col(header, "скрытность"))
                    parts = []
                    if strength and strength != "—":
                        parts.append("Сила: " + strength)
                    if stealth and stealth != "—":
                        parts.append("Скрытность: " + stealth)
                    description = ". ".join(parts)
                elif category == "shield":
                    formula = "КД +2"
                consumable = any(name.lower().startswith(word) for word in CONSUMABLE_WORDS)
                key = norm(name)
                if key in seen_names:
                    log("ДУБЛИКАТ имени (пропуск): " + name)
                    continue
                seen_names.add(key)
                item = {
                    "id": slug(name),
                    "name": name,
                    "category": category,
                    "weight_lb": round(weight, 3),
                    "price_cp": price,
                    "rarity": None,
                    "attunement": False,
                    "consumable": consumable,
                    "charges_max": None,
                    "description": description,
                    "formula": formula,
                    "effects": effects,
                }
                items.append(item)
    return items


def build_magic(srd_dir, ru_dir):
    ru_path = os.path.join(ru_dir, "data", "allitems.js")
    catalog = load_ru_catalog(ru_path)
    md_dir = os.path.join(srd_dir, "docs", "gamemaster_rules", "magic_items")
    files = sorted(glob.glob(os.path.join(md_dir, "*.md")))
    items = []
    used_ids = set()
    seen_names = set()
    skipped = []
    for path in files:
        base = os.path.basename(path)
        if base == "index.md":
            continue
        text = open(path, encoding="utf-8").read()
        m = re.search(r"^name:\s*(.+)$", text, re.M)
        english_name = m.group(1).strip() if m else os.path.splitext(base)[0]
        icon_line = ""
        for line in text.splitlines():
            line = line.strip()
            if line.startswith("_") and line.endswith("_") and len(line) > 2:
                icon_line = line.strip("_").strip()
                break
        kind, rarity_from_md, attune = parse_icon_line(icon_line)
        key = norm(english_name)
        partners = ALIASES.get(key, [key])
        added = 0
        for partner in partners:
            for entry in catalog.get(partner, []):
                ru = entry.get("ru", {})
                name = (ru.get("name") or "").strip()
                description = strip_html(ru.get("text", ""))
                if not name or not description:
                    continue
                name_key = norm(name)
                if name_key in seen_names:
                    continue
                seen_names.add(name_key)
                catalog_type = (entry["en"].get("type") or kind or "").strip()
                rarity = RARITY_BY_CODE.get(entry["en"].get("rarity")) or rarity_from_md or "разная"
                entry_attune = bool(attune)
                if entry["en"].get("attunement") or ru.get("attunement"):
                    entry_attune = True
                effects = parse_effects_ru(description)
                charges = parse_charges(description)
                consumable = catalog_type.lower() in ("potion", "scroll", "wand")
                if effects["attack_bonus"]:
                    formula = "+%d к атаке и урону" % effects["attack_bonus"]
                elif effects["ac_bonus"]:
                    formula = "+%d к КД" % effects["ac_bonus"]
                elif effects["ac_base"]:
                    formula = "КД %d" % effects["ac_base"]
                else:
                    formula = ""
                item_id = slug(name)
                candidate = item_id
                counter = 2
                while candidate in used_ids:
                    candidate = "%s_%d" % (item_id, counter)
                    counter += 1
                used_ids.add(candidate)
                items.append({
                    "id": candidate,
                    "name": name,
                    "category": "magic",
                    "weight_lb": None,
                    "price_cp": None,
                    "rarity": rarity,
                    "attunement": entry_attune,
                    "consumable": bool(consumable),
                    "charges_max": charges,
                    "description": description,
                    "formula": formula,
                    "effects": effects,
                    "kind": catalog_type,
                })
                added += 1
        if added == 0:
            skipped.append(english_name)
    if skipped:
        log("Магические без русского перевода (пропущены, %d): %s"
            % (len(skipped), ", ".join(skipped)))
    return items


def dedupe(items):
    seen = set()
    result = []
    for item in items:
        key = norm(item["name"])
        if key in seen:
            log("ДУБЛИКАТ (пропуск): " + item["name"])
            continue
        seen.add(key)
        result.append(item)
    used = set()
    for item in result:
        candidate = item["id"]
        counter = 2
        while candidate in used:
            candidate = "%s_%d" % (item["id"], counter)
            counter += 1
        item["id"] = candidate
        used.add(candidate)
    return result


def preserve_existing_weights(items, out_path):
    """Массы магических предметов проставлены вручную; не терять их при пересборке."""
    if not os.path.exists(out_path):
        return
    try:
        with open(out_path, encoding="utf-8") as handle:
            old_items = json.load(handle)
    except (OSError, ValueError):
        return
    known = {item.get("id"): item.get("weight_lb")
             for item in old_items if item.get("weight_lb") is not None}
    for item in items:
        if item.get("weight_lb") is None and item.get("id") in known:
            item["weight_lb"] = known[item["id"]]


def preserve_existing_tags(items, out_path):
    """Теги проставлены в словаре; сохранять их при пересборке."""
    if not os.path.exists(out_path):
        return
    try:
        with open(out_path, encoding="utf-8") as handle:
            old_items = json.load(handle)
    except (OSError, ValueError):
        return
    known = {item.get("id"): item.get("tags") for item in old_items
             if item.get("tags")}
    for item in items:
        if not item.get("tags") and item.get("id") in known:
            item["tags"] = list(known[item["id"]])


def preserve_existing_modifiers(items, out_path):
    """Улучшения предметов размечены в словаре; сохранять при пересборке."""
    if not os.path.exists(out_path):
        return
    try:
        with open(out_path, encoding="utf-8") as handle:
            old_items = json.load(handle)
    except (OSError, ValueError):
        return
    known = {item.get("id"): item.get("modifier") for item in old_items
             if item.get("modifier")}
    for item in items:
        if not item.get("modifier") and item.get("id") in known:
            item["modifier"] = dict(known[item["id"]])


def main(argv):
    srd = DEFAULT_SRD
    ru = DEFAULT_RU
    out = DEFAULT_OUT
    i = 1
    while i < len(argv):
        if argv[i] == "--srd" and i + 1 < len(argv):
            srd = argv[i + 1]
            i += 2
        elif argv[i] == "--ru" and i + 1 < len(argv):
            ru = argv[i + 1]
            i += 2
        elif argv[i] == "--out" and i + 1 < len(argv):
            out = argv[i + 1]
            i += 2
        else:
            raise SystemExit("неизвестный аргумент: " + argv[i])
    if not os.path.isdir(srd):
        raise SystemExit("нет каталога SRD: " + srd)
    if not os.path.isdir(ru):
        raise SystemExit("нет каталога перевода: " + ru)

    normal = build_normal(srd)
    magic = build_magic(srd, ru)
    for item in normal + magic:
        item.pop("kind", None)
    items = dedupe(normal + magic)
    apply_item_traits(items)
    preserve_existing_weights(items, out)
    preserve_existing_tags(items, out)
    preserve_existing_modifiers(items, out)

    os.makedirs(os.path.dirname(out), exist_ok=True)
    with open(out, "w", encoding="utf-8", newline="\n") as handle:
        json.dump(items, handle, ensure_ascii=False, indent=1)
        handle.write("\n")

    normal_count = sum(1 for item in items if item["category"] != "magic")
    magic_count = sum(1 for item in items if item["category"] == "magic")
    log("Записано: %s" % out)
    log("Обычных: %d, магических: %d, всего: %d" % (normal_count, magic_count, len(items)))


if __name__ == "__main__":
    main(sys.argv)
