#!/usr/bin/env python3
"""Сборка компактного data/items.json из выгрузки 5e14.ttg.club.

Сырые карточки API лежат в tools/ttg/<секция>/*.json и в APK не попадают.
В data/items.json пишутся только поля, которые читает приложение: имя,
категория, масса, цена, описание простым текстом, эффекты, теги и улучшения.

Отсекаются неинвентарные записи: транспорт, ездовые животные, осадное
снаряжение, услуги и бытовые расходы.

Запуск:
  python -I tools/build_site_items.py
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
TTG_DIR = os.path.join(ROOT, "tools", "ttg")
OUT_PATH = os.path.join(ROOT, "data", "items.json")
LEGACY_PATH = os.path.join(ROOT, "tools", "legacy_items_ru.json")

SECTIONS = ["weapons", "armors", "items", "magic"]
SECTION_PRIORITY = {"items": 1, "armors": 2, "weapons": 3, "magic": 4}

# Неинвентарные категории сайта: транспорт, животные, осадные машины.
EXCLUDED_ITEM_RAW = {
    "VEHICLE_AIR", "VEHICLE_WATER", "VEHICLE_LAND", "VEHICLE_SPELLJAMMER",
    "MOUNT", "SIEGE_EQUIPMENT",
}
# Услуги/бытовые расходы и крупные боеприпасы, которые не лежат в кармане.
# Проверяем по границам слов: «доспех наемников» — предмет, а «наём» — услуга.
NON_INVENTORY_PATTERNS = (
    r"\bуслуг", r"\bпрожит", r"\bрасходы на жизнь\b", r"\bночлег", r"\bпроезд",
    r"\bаренд", r"\bна[её]м\b", r"\bтранспорт", r"\bкатапульт", r"\bбаллист",
)
# Магические предметы, которые нельзя унести в кармане: крупный транспорт
# или громоздкие устройства. Складная лодка сюда НЕ входит — это коробка 12″.
EXCLUDED_MAGIC_SLUGS = {
    "apparatus_of_kwalish",
    "bobbing_lily_pad",
    "tasha's_creeping_keelboat",
    "telescopic_transporter",
}

# Словарь тегов приложения (ItemInstance.TAG_VOCABULARY).
VOCAB = [
    "Боеприпасы", "Бросаемое", "Воинское оружие", "Дальнобойное оружие",
    "Доспех", "Еда и напитки", "Ездовое животное", "Игровой набор",
    "Инструменты", "Инструменты ремесленников", "Контейнеры", "Лёгкий доспех",
    "Магическая фокусировка", "Муз. инструменты", "Наборы", "Огнестрельное оружие",
    "Одежда", "Оружие", "Осадное снаряжение", "Освещение", "Простое оружие",
    "Рукопашное оружие", "Священный символ", "Снаряжение", "Средний доспех",
    "Товары", "Транспорт (водный)", "Транспорт (воздушный)",
    "Транспорт (космический)", "Транспорт (наземный)", "Тяжёлый доспех",
    "Фокусировка друидов", "Щит", "Экзотическое оружие", "Яды и противоядия",
]

RARITY_BY_RAW = {
    "COMMON": "обычный",
    "UNCOMMON": "необычный",
    "RARE": "редкий",
    "VERY_RARE": "очень редкий",
    "LEGENDARY": "легендарный",
    "ARTIFACT": "артефакт",
    "VARIES": "разная",
}

CURRENCY_CP = {"GM": 100, "SM": 10, "MM": 1, "EM": 50, "PM": 1000}

# Старые имена, которые должны продолжать находиться поиском.
NAME_ALIASES = {
    "Латный доспех": "Латы",
    "Чешуйчатый": "Чешуйчатый доспех",
    "Яд, базовый (флакон)": "Яд, простой (флакон)",
    "Двуручный топор": "Секира",
    "Пилум": "Метательное копьё",
    "Колотушка Сокрушитель": "Комета Сокрушитель",
    "Дварфийский метатель": "Дварфский метатель",
    "Гразчар": "Граз'чар, конец упадка",
    "Фенрас": "Фентрас",
    "Эфикус": "Эфиксис, лук Нилеи",
    "Темный укус зимы": "Тёмный укус зимы",
}
for _n in range(1, 10):
    NAME_ALIASES["Свиток заклинания %d уровня" % _n] = "Свиток заклинания (%d уровень)" % _n
for _n in (1, 2, 3):
    NAME_ALIASES["Боеприпасы +%d" % _n] = "Боеприпас +%d" % _n


def norm(text):
    text = str(text or "").lower().replace("ё", "е")
    text = re.sub(r"[^a-zа-я0-9]+", " ", text)
    return re.sub(r"\s+", " ", text).strip()


def load_legacy():
    if not os.path.exists(LEGACY_PATH):
        return {}
    try:
        with io.open(LEGACY_PATH, encoding="utf-8") as handle:
            entries = json.load(handle)
    except (OSError, ValueError):
        return {}
    result = {}
    for entry in entries:
        if isinstance(entry, dict):
            key = norm(entry.get("name"))
            if key:
                result.setdefault(key, entry)
    return result


def read_cards():
    for section in SECTIONS:
        for path in sorted(glob.glob(os.path.join(TTG_DIR, section, "*.json"))):
            try:
                with io.open(path, encoding="utf-8") as handle:
                    payload = json.load(handle)
            except (OSError, ValueError):
                continue
            card = payload.get("_data")
            if isinstance(card, dict):
                yield section, os.path.basename(path)[:-5], card


def card_text(card):
    description = card.get("description")
    if isinstance(description, list):
        return decode_paragraphs(description)
    if isinstance(description, str):
        return decode_paragraphs([description])
    return ""


def is_excluded(section, slug, card, text):
    if section == "magic" and slug in EXCLUDED_MAGIC_SLUGS:
        return "транспорт"
    if section == "items":
        raws = set(card.get("categoriesRaw") or [])
        if raws & EXCLUDED_ITEM_RAW:
            return "неинвентарная категория"
    # Отсекаем по названию и категориям, но не по описанию: в текстах
    # обычных предметов часто упоминаются услуги, наём и транспорт.
    name = str((card.get("name") or {}).get("rus", "")).lower()
    categories = " ".join(str(value) for value in card.get("categories") or [])
    haystack = name + " " + categories.lower()
    for pattern in NON_INVENTORY_PATTERNS:
        if re.search(pattern, haystack):
            return "неинвентарное: " + pattern
    return ""


ITEM_WEAPON_RAW = {
    "WEAPON", "SIMPLE_WEAPON", "MARTIAL_WEAPON", "MELE_WAPON", "RANGE_WAPON",
    "EXOTIC_WEAPON", "FIRE_WEAPON", "THROWABLE",
}
ITEM_ARMOR_RAW = {"ARMOR", "LIGHT_ARMOR", "MEDIUM_ARMOR", "HEAVY_ARMOR", "SHIELD"}
ITEM_FOCUS_RAW = {"FOCUSING", "DRUID_FOCUS", "HOLY_SYMBOL"}
WEAPON_GROUP_NAMES = {
    "Оружие", "Рукопашное оружие", "Воинское оружие", "Простое оружие",
    "Дальнобойное оружие", "Экзотическое оружие", "Огнестрельное оружие",
}
ARMOR_GROUP_NAMES = {
    "Доспех", "Лёгкий доспех", "Средний доспех", "Тяжёлый доспех", "Щит",
}


def category_of(section, card):
    if section == "magic":
        return "magic"
    if section == "weapons":
        return "weapon"
    if section == "armors":
        return "shield" if card.get("typeRaw") == "SHIELD" else "armor"
    raws = set(card.get("categoriesRaw") or [])
    groups = {str(group.get("name", "")) for group in card.get("categoryGroups") or []}
    # Фокусировки (посох, кристалл, амулет) важнее оружия: посох — ещё и фокус.
    if raws & ITEM_FOCUS_RAW:
        return "gear"
    if "AMMUNITION" in raws:
        return "ammo"
    if raws & ITEM_WEAPON_RAW or groups & WEAPON_GROUP_NAMES:
        return "weapon"
    if raws & ITEM_ARMOR_RAW or groups & ARMOR_GROUP_NAMES:
        return "shield" if ("SHIELD" in raws or "Щит" in groups) else "armor"
    if raws & {"ARTISANS_TOOLS", "TOOL", "GAME_SET"}:
        return "tool"
    return "gear"


def focus_of(section, card):
    if section != "items":
        return False
    raws = set(card.get("categoriesRaw") or [])
    return bool(raws & {"FOCUSING", "DRUID_FOCUS", "HOLY_SYMBOL"})


def tags_of(section, card, category):
    tags = []

    def add(tag):
        if tag in VOCAB and tag not in tags:
            tags.append(tag)

    if section == "items":
        for value in card.get("categories") or []:
            add(str(value))
        for group in card.get("categoryGroups") or []:
            add(str(group.get("name", "")))
    elif section == "weapons":
        type_name = str((card.get("type") or {}).get("name", ""))
        add("Оружие")
        if "Воинское" in type_name:
            add("Воинское оружие")
        elif "Простое" in type_name:
            add("Простое оружие")
        elif "Экзотическое" in type_name:
            add("Экзотическое оружие")
        if "рукопашное" in type_name.lower():
            add("Рукопашное оружие")
        elif "дальнобойное" in type_name.lower():
            add("Дальнобойное оружие")
        if "Огнестрельное" in type_name:
            add("Огнестрельное оружие")
        for prop in card.get("properties") or []:
            if str(prop.get("name", "")) == "Метательное":
                add("Бросаемое")
    elif section == "armors":
        type_name = str((card.get("type") or {}).get("name", ""))
        if type_name == "Щит" or category == "shield":
            add("Щит")
        else:
            add("Доспех")
            if "Легкий" in type_name or "Лёгкий" in type_name:
                add("Лёгкий доспех")
            elif "Средний" in type_name:
                add("Средний доспех")
            elif "Тяжелый" in type_name or "Тяжёлый" in type_name:
                add("Тяжёлый доспех")
    elif section == "magic":
        type_raw = card.get("typeRaw")
        if type_raw == "MELE_WEAPON":
            add("Оружие")
            add("Рукопашное оружие")
        elif type_raw == "RANGED_WEAPON":
            add("Оружие")
            add("Дальнобойное оружие")
        elif type_raw == "WEAPON":
            add("Оружие")
        elif type_raw == "AMMUNITION":
            add("Боеприпасы")
        elif type_raw == "ARMOR":
            add("Доспех")
        elif type_raw == "SHIELD":
            add("Щит")
        elif type_raw in ("WAND", "ROD", "STAFF"):
            add("Магическая фокусировка")
        elif type_raw == "POTION":
            add("Еда и напитки")
        else:
            add("Снаряжение")
    return tags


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
        "spell_attack_bonus": 0,
    }


def parse_effects_ru(text):
    low = text.lower()
    effects = empty_effects()
    # «+N к броскам атаки заклинаний» — это бонус фокуса, а не оружия.
    spell_match = re.search(r"\+\s*(\d+)\s*к\s*броскам атаки заклинани", low)
    if spell_match:
        effects["spell_attack_bonus"] = int(spell_match.group(1))
    else:
        attack_patterns = (
            r"\+\s*(\d+)\s*к\s*(?:броскам атаки и урона|атаке и урону|атакам и урону|"
            r"броску атаки|броскам атаки)",
            r"(?:броскам атаки и урона|атаке и урону|атакам и урону|броску атаки)\s*\+?\s*(\d+)",
        )
        for pattern in attack_patterns:
            match = re.search(pattern, low)
            if match:
                effects["attack_bonus"] = int(match.group(1))
                effects["damage_bonus"] = int(match.group(1))
                break
    ac_patterns = (
        r"\+\s*(\d+)\s*к\s*(?:кд|уз|классу доспеха|классу защиты)",
        r"к\s*(?:кд|уз|классу доспеха|классу защиты)\s*\+?\s*(\d+)",
    )
    for pattern in ac_patterns:
        match = re.search(pattern, low)
        if match:
            effects["ac_bonus"] = int(match.group(1))
            break
    match = re.search(r"(?:кд|уз)\s*(\d+)", low)
    if match:
        effects["ac_base"] = int(match.group(1))
    match = re.search(r"макс\.?\s*(\d+)", low)
    if match:
        effects["dex_cap"] = int(match.group(1))
    return effects


def dex_cap_of(card):
    armor_class = str(card.get("armorClass", "")).lower()
    if "модификатор" not in armor_class:
        return 0
    if "макс" in armor_class:
        match = re.search(r"макс\.?\s*(\d+)", armor_class)
        return int(match.group(1)) if match else 2
    return None


def weapon_stat_of(card):
    type_name = str((card.get("type") or {}).get("name", "")).lower()
    properties = [str(item.get("name", "")).lower() for item in card.get("properties") or []]
    if any("фехтовальн" in value for value in properties):
        return "finesse"
    if "дальнобойное" in type_name or any("боеприпас" in value for value in properties):
        return "dex"
    return "str"


def detail_base(card, base_weapons, base_armors):
    for detail in card.get("detailType") or []:
        url = str(detail.get("url", ""))
        slug = url.rsplit("/", 1)[-1]
        if url.startswith("/weapons/") and slug in base_weapons:
            return base_weapons[slug]
        if url.startswith("/armors/") and slug in base_armors:
            return base_armors[slug]
    return None


def parse_weapon_text(card, text):
    effects = empty_effects()
    damage = card.get("damage")
    if isinstance(damage, dict) and damage.get("dice"):
        effects["damage_dice"] = str(damage.get("dice", ""))
        effects["damage_type"] = str(damage.get("type", ""))
    else:
        low = text.lower()
        name = str((card.get("name") or {}).get("rus", "")).lower()
        # Разделочные когти: кость зависит от размера, он есть в названии.
        if "разделочные когти" in name:
            sizes = (("маленькие", "1к8"), ("средние", "1к10"),
                     ("большие", "1к12"), ("огромные", "2к8"))
            for word, dice in sizes:
                if word in name:
                    effects["damage_dice"] = dice
                    effects["damage_type"] = "режущий"
                    break
        damage_types = (r"((?:дробящ|колющ|рубящ|режущ|огн|холод|электр|кислот|"
                        r"яд|некрот|силов|психич|звук)[а-я]*)")
        if not effects["damage_dice"]:
            match = re.search(r"урон:\s*(\d*)\s*к\s*(\d+)\s*" + damage_types, low)
            if not match:
                match = re.search(r"(\d*)\s*к\s*(\d+)\s*" + damage_types, low)
            if match:
                effects["damage_dice"] = "%sк%s" % (match.group(1) or "1",
                                                    match.group(2))
                effects["damage_type"] = match.group(3)
            else:
                dice_only = re.search(r"урон:\s*(\d*)\s*к\s*(\d+)", low)
                if dice_only:
                    effects["damage_dice"] = "%sк%s" % (dice_only.group(1) or "1",
                                                        dice_only.group(2))
    groups = " ".join(str(group.get("name", ""))
                      for group in card.get("categoryGroups") or []).lower()
    if "дальнобойное" in groups or "огнестрельное" in groups:
        effects["weapon_stat"] = "dex"
    elif "фехтовальн" in text.lower():
        effects["weapon_stat"] = "finesse"
    else:
        effects["weapon_stat"] = "str"
    return effects


def parse_armor_text(card, text, category):
    effects = empty_effects()
    if category == "shield":
        effects["ac_bonus"] = 2
        return effects
    raw = card.get("armorClassRaw")
    if isinstance(raw, int):
        effects["ac_base"] = raw
        effects["dex_cap"] = dex_cap_of(card)
        return effects
    low = text.lower()
    match = re.search(r"(?:класс брони|кд):\s*(\d+)", low)
    if match:
        effects["ac_base"] = int(match.group(1))
        segment = low[match.end():match.end() + 120]
        if "модификатор" in segment:
            effects["dex_cap"] = 2 if "макс" in segment else None
        else:
            effects["dex_cap"] = 0
        return effects
    if "латный доспех" in low:
        effects["ac_base"] = 18
        effects["dex_cap"] = 0
    return effects


def derive_effects(section, card, category, text, base_weapons, base_armors):
    effects = empty_effects()
    if section == "items":
        if category == "weapon":
            return parse_weapon_text(card, text)
        if category in ("armor", "shield"):
            return parse_armor_text(card, text, category)
        return effects
    if section == "weapons":
        damage = card.get("damage") or {}
        effects["damage_dice"] = str(damage.get("dice", ""))
        effects["damage_type"] = str(damage.get("type", ""))
        effects["weapon_stat"] = weapon_stat_of(card)
        return effects
    if section == "armors":
        if category == "shield":
            effects["ac_bonus"] = 2
        else:
            raw = card.get("armorClassRaw")
            if isinstance(raw, int):
                effects["ac_base"] = raw
            effects["dex_cap"] = dex_cap_of(card)
        return effects
    if section != "magic":
        return effects

    effects = parse_effects_ru(text)
    base = detail_base(card, base_weapons, base_armors)
    type_raw = card.get("typeRaw")
    if base is not None:
        if type_raw in ("MELE_WEAPON", "RANGED_WEAPON", "WEAPON"):
            damage = base.get("damage") or {}
            effects["damage_dice"] = str(damage.get("dice", ""))
            effects["damage_type"] = str(damage.get("type", ""))
            effects["weapon_stat"] = weapon_stat_of(base)
        elif type_raw == "ARMOR":
            raw = base.get("armorClassRaw")
            if isinstance(raw, int):
                effects["ac_base"] = raw
            effects["dex_cap"] = dex_cap_of(base)
        elif type_raw == "SHIELD":
            effects["ac_bonus"] = max(effects["ac_bonus"], 2)
    elif type_raw == "SHIELD":
        effects["ac_bonus"] = max(effects["ac_bonus"], 2)

    bonus = card.get("bonus")
    if isinstance(bonus, int):
        if type_raw in ("MELE_WEAPON", "RANGED_WEAPON", "WEAPON", "AMMUNITION"):
            effects["attack_bonus"] = max(effects["attack_bonus"], bonus)
            effects["damage_bonus"] = max(effects["damage_bonus"], bonus)
        elif type_raw in ("ARMOR", "SHIELD"):
            effects["ac_bonus"] = max(effects["ac_bonus"], bonus)
        elif type_raw == "WAND" or (type_raw in ("ROD", "STAFF")
                                    and effects["spell_attack_bonus"]):
            effects["spell_attack_bonus"] = max(effects["spell_attack_bonus"], bonus)
            effects["attack_bonus"] = 0
            effects["damage_bonus"] = 0
        elif type_raw in ("ROD", "STAFF"):
            # Посохи и жезлы, которые бьют как оружие, сохраняют бонус оружия.
            effects["attack_bonus"] = max(effects["attack_bonus"], bonus)
            effects["damage_bonus"] = max(effects["damage_bonus"], bonus)
    return effects


def merge_legacy_effects(effects, legacy_entry):
    if not legacy_entry:
        return effects
    old = legacy_entry.get("effects")
    if not isinstance(old, dict):
        return effects
    for key in ("attack_bonus", "damage_bonus", "ac_bonus", "dc_bonus", "spell_attack_bonus"):
        effects[key] = max(int(effects.get(key) or 0), int(old.get(key) or 0))
    for key in ("damage_dice", "damage_type", "weapon_stat"):
        if not effects.get(key) and old.get(key):
            effects[key] = old[key]
    for key in ("ac_base", "dex_cap"):
        if effects.get(key) is None and old.get(key) is not None:
            effects[key] = old[key]
    return effects


def derive_attunement(text):
    low = text.lower().replace("не требует настройки", "")
    patterns = (
        "требуется настройка", "требуется настроиться", "требует настройки",
        "чтобы настроиться", "настроившись на", "пока вы настроены",
        "вы настроены на", "настройка на этот предмет", "настройки на этот предмет",
        "требующей настройки", "требующий настройки", "настроиться на этот предмет",
    )
    return any(pattern in low for pattern in patterns)


def derive_consumable(section, card, name):
    if section == "magic":
        return bool(card.get("consumed")) or card.get("typeRaw") in ("POTION", "SCROLL")
    if section == "items":
        raws = set(card.get("categoriesRaw") or [])
        if "EAT_DRINK" in raws:
            return True
        low = name.lower()
        words = ("яд", "противоядие", "святая вода", "кислота",
                 "алхимический огонь", "рационы", "масло (колба)", "зелье")
        return any(word in low for word in words)
    return False


def is_generic_bonus_template(name):
    """Родовые шаблоны +N больше не предметы: вариант выбирается в карточке."""
    low = name.strip().lower()
    return bool(re.match(r"^(?:оружие|боеприпас(?:ы)?|доспех|щит) \+\d+$", low))


_NOUN_ENDINGS = r"(?:а|я|у|ю|ом|ем|е|ы|и|ов|ев|ам|ям|ами|ями|ах|ях|ой|ей|ью|ия|ию|ии|ий|ье|ья)?"

# Конкретные базы: если они названы в имени, это самостоятельный предмет,
# а не улучшение. Родовые «оружие», «доспех», «щит», «клинок» сюда не входят:
# «Клинок удачи» и «Доспех Зефира» остаются улучшениями.
CONCRETE_BASES = [
    ("Топор", r"топор" + _NOUN_ENDINGS),
    ("Секира", r"секир" + _NOUN_ENDINGS),
    ("Меч", r"меч" + _NOUN_ENDINGS),
    ("Рапира", r"рапир" + _NOUN_ENDINGS),
    ("Кинжал", r"кинжал" + _NOUN_ENDINGS),
    ("Копьё", r"коп(?:ь[её]|ья|ью|ий|иям|иями|иях)" + _NOUN_ENDINGS),
    ("Молот", r"молот" + _NOUN_ENDINGS),
    ("Булава", r"булав" + _NOUN_ENDINGS),
    ("Палица", r"палиц" + _NOUN_ENDINGS),
    ("Дубина", r"дубин" + _NOUN_ENDINGS),
    ("Посох", r"посох" + _NOUN_ENDINGS),
    ("Лук", r"лук" + _NOUN_ENDINGS),
    ("Арбалет", r"арбалет" + _NOUN_ENDINGS),
    ("Кнут", r"кнут" + _NOUN_ENDINGS),
    ("Кастет", r"кастет" + _NOUN_ENDINGS),
    ("Катар", r"катар" + _NOUN_ENDINGS),
    ("Гарпун", r"гарпун" + _NOUN_ENDINGS),
    ("Глефа", r"глеф" + _NOUN_ENDINGS),
    ("Алебарда", r"алебард" + _NOUN_ENDINGS),
    ("Коса", r"кос[аыуеой]" ),
    ("Кирка", r"кирк" + _NOUN_ENDINGS),
    ("Весло", r"весл" + _NOUN_ENDINGS),
    ("Бумеранг", r"бумеранг" + _NOUN_ENDINGS),
    ("Бола", r"бол(?:а|ы|е|у|ой|ам|ами|ах)"),
    ("Дротик", r"дротик" + _NOUN_ENDINGS),
    ("Духовая трубка", r"трубк" + _NOUN_ENDINGS),
    ("Катана", r"катан" + _NOUN_ENDINGS),
    ("Джитте", r"джитте"),
    ("Дикама", r"дикама"),
    ("Когти", r"когт" + _NOUN_ENDINGS),
    ("Перчатка", r"перчатк" + _NOUN_ENDINGS),
    ("Аркебуза", r"аркебуз" + _NOUN_ENDINGS),
    ("Мушкет", r"мушкет" + _NOUN_ENDINGS),
    ("Пистолет", r"пистолет" + _NOUN_ENDINGS),
    ("Ружьё", r"руж(?:ь[её]|ья|ью|ей)"),
    ("Трезубец", r"трезуб" + _NOUN_ENDINGS),
    ("Цеп", r"цеп" + _NOUN_ENDINGS),
    ("Клевец", r"клевец" + _NOUN_ENDINGS),
    ("Серп", r"серп" + _NOUN_ENDINGS),
    ("Нож", r"нож" + _NOUN_ENDINGS),
    ("Шпага", r"шпаг" + _NOUN_ENDINGS),
    ("Сабля", r"сабл" + _NOUN_ENDINGS),
    ("Тесак", r"тесак" + _NOUN_ENDINGS),
    ("Палаш", r"палаш" + _NOUN_ENDINGS),
    ("Ятаган", r"ятаган" + _NOUN_ENDINGS),
    ("Скимитар", r"скимитар" + _NOUN_ENDINGS),
    ("Кольчуга", r"кольчуг" + _NOUN_ENDINGS),
    ("Латы", r"лат(?:ы|ам|ами|ах)"),
    ("Латный доспех", r"латн[а-я]*"),
    ("Кираса", r"кирас" + _NOUN_ENDINGS),
    ("Бригантина", r"бригантин" + _NOUN_ENDINGS),
    ("Полулаты", r"полулат" + _NOUN_ENDINGS),
    ("Маника", r"маник" + _NOUN_ENDINGS),
    ("Кольчужная рубаха", r"рубах" + _NOUN_ENDINGS),
    ("Панцирь", r"панцир" + _NOUN_ENDINGS),
    ("Чешуйчатый доспех", r"чешуй[а-я]*"),
    ("Кольчатый доспех", r"кольчат[а-я]*"),
    ("Шипованный доспех", r"шипован[а-я]*"),
    ("Наборный доспех", r"наборн[а-я]*"),
    ("Шкурный доспех", r"шкурн[а-я]*"),
    ("Стёганный доспех", r"ст[её]ган[а-я]*"),
    ("Проклёпанная кожа", r"прокл[её]пан[а-я]*"),
    ("Каплевидный щит", r"каплевидн[а-я]*"),
    ("Башенный щит", r"башенн[а-я]*"),
    ("Жезл", r"жезл" + _NOUN_ENDINGS),
    ("Палочка", r"палочк" + _NOUN_ENDINGS),
    ("Омела", r"омел" + _NOUN_ENDINGS),
    ("Тотем", r"тотем" + _NOUN_ENDINGS),
]


def concrete_base(name):
    low = name.strip().lower().replace("ё", "е")
    for label, pattern in CONCRETE_BASES:
        if re.search(r"(?<![а-я])" + pattern + r"(?![а-я])", low):
            return label
    return ""


def has_own_base_stats(tags, effects):
    """У предмета уже есть своя боевая база: кость урона или собственный КД."""
    if "Оружие" in tags and effects.get("damage_dice"):
        return True
    if "Доспех" in tags and effects.get("ac_base") is not None:
        return True
    return False


def derive_implicit_modifier(name, tags, effects, formula):
    """Магическое оружие без кости урона и доспех без своей базы КД —
    это улучшение поверх выбранной основы (v1.11)."""
    formula = formula or ""
    has_damage_dice = bool(effects.get("damage_dice")) or bool(re.search(r"к\s*\d+", formula, re.I))
    if "Оружие" in tags and not has_damage_dice:
        bonus = max(int(effects.get("attack_bonus") or 0),
                    int(effects.get("damage_bonus") or 0))
        return {"target": "weapon", "label": name, "bonus": bonus}
    if "Доспех" in tags and effects.get("ac_base") is None:
        bonus = int(effects.get("ac_bonus") or 0)
        return {"target": "armor", "label": name, "bonus": bonus}
    return {}


def derive_modifier(name):
    low = name.strip().lower()
    if is_generic_bonus_template(name):
        return {}
    # Только родовой шаблон. «Жестокое оружие +1» на сайте — конкретная рапира,
    # это самостоятельный предмет, а не улучшение любого оружия.
    if low == "жестокое оружие":
        return {"target": "weapon", "vicious": True}
    # «Волшебная палочка боевого мага +N» — конкретный предмет, не улучшение:
    # правило не нужно, запись остаётся самостоятельной.
    if low == "адамантиновый доспех":
        return {"target": "armor", "prefix_forms": {
            "m": "Адамантиновый", "f": "Адамантиновая",
            "n": "Адамантиновое", "pl": "Адамантиновые"}}
    if low == "мифрильный доспех":
        return {"target": "armor", "prefix_forms": {
            "m": "Мифрильный", "f": "Мифрильная",
            "n": "Мифрильное", "pl": "Мифрильные"}}
    if low in ("адамантовое оружие", "адамантиновое оружие"):
        return {"target": "weapon", "prefix_forms": {
            "m": "Адамантовый", "f": "Адамантовая",
            "n": "Адамантовое", "pl": "Адамантовые"}}
    if low == "доспех сопротивления":
        return {"target": "armor", "suffix": "сопротивления"}
    if low == "доспех уязвимости":
        return {"target": "armor", "suffix": "уязвимости"}
    return {}


def parse_desc_weight(text):
    match = re.search(r"(\d+(?:[.,]\d+)?)\s*фунт", text.lower())
    if match:
        return float(match.group(1).replace(",", "."))
    return None


def default_weight(section, card, category):
    if section == "magic":
        type_raw = card.get("typeRaw")
        if type_raw in ("POTION", "SCROLL"):
            return 0.25
        if type_raw == "AMMUNITION":
            return 0.1
        if type_raw == "RING":
            return 0.05
        if type_raw == "WAND":
            return 1.0
        if type_raw == "ROD":
            return 2.0
        if type_raw == "STAFF":
            return 4.0
        if type_raw == "ARMOR" or type_raw == "SHIELD":
            return 10.0 if category != "shield" else 6.0
        if type_raw in ("MELE_WEAPON", "RANGED_WEAPON", "WEAPON"):
            return 3.0
        return 1.0
    if section == "items":
        if category == "weapon":
            return 3.0
        if category == "armor":
            return 10.0
        if category == "shield":
            return 6.0
        raws = set(card.get("categoriesRaw") or [])
        if "EAT_DRINK" in raws:
            return 0.25
        if "AMMUNITION" in raws:
            return 1.0
        if "LIGHT" in raws:
            return 1.0
        if "CONTAINER" in raws:
            return 2.0
        return 1.0
    return None


def parse_price_text(raw):
    text = str(raw or "").replace("\xa0", " ").strip().lower()
    match = re.search(r"(\d[\d\s.,]*)", text)
    if not match:
        return None
    number = match.group(1).replace(" ", "").replace(",", "")
    try:
        value = float(number)
    except ValueError:
        return None
    unit = text[match.end():].strip()
    for prefix, rate in (("мм", 1), ("см", 10), ("зм", 100), ("эм", 50), ("пм", 1000)):
        if unit.startswith(prefix):
            return int(round(value * rate))
    return None


def price_of(section, card):
    price = card.get("price")
    if section == "magic":
        if isinstance(price, dict):
            for key in ("dmg", "xge"):
                value = price.get(key)
                if value is None:
                    continue
                try:
                    return int(round(float(value) * 100))
                except (TypeError, ValueError):
                    continue
        return parse_price_text(price)
    parsed = parse_price_text(price)
    if parsed is not None:
        return parsed
    cost = card.get("cost")
    if isinstance(cost, int):
        if section == "items":
            return cost
        return cost * CURRENCY_CP.get(str(card.get("currency", "GM")), 100)
    return None


def formula_of(section, card, category, effects):
    if category == "weapon":
        damage = card.get("damage") or {}
        dice = str(damage.get("dice", ""))
        dtype = str(damage.get("type", ""))
        parts = []
        if dice:
            parts.append("%s (%s)" % (dice, dtype) if dtype else dice)
        for prop in card.get("properties") or []:
            name = str(prop.get("name", "")).strip()
            if name:
                two_hand = prop.get("twoHandDice")
                parts.append("%s %s" % (name, two_hand) if two_hand else name)
        if not parts and effects["damage_dice"]:
            dtype = effects["damage_type"]
            parts.append("%s (%s)" % (effects["damage_dice"], dtype)
                         if dtype else effects["damage_dice"])
        return ", ".join(parts)
    if category == "armor":
        armor_class = str(card.get("armorClass", "")).strip()
        if armor_class:
            return "КД " + armor_class
        if effects["ac_base"] is not None:
            text = "КД %d" % effects["ac_base"]
            if effects["dex_cap"] is None:
                text += " + Лов"
            elif int(effects["dex_cap"]) > 0:
                text += " + Лов (макс. %d)" % effects["dex_cap"]
            return text
        return ""
    if category == "shield":
        return "КД +2"
    if category == "magic":
        if effects["attack_bonus"]:
            return "+%d к атаке и урону" % effects["attack_bonus"]
        if effects["ac_bonus"]:
            return "+%d к КД" % effects["ac_bonus"]
        if effects["ac_base"] is not None:
            return "КД %d" % effects["ac_base"]
        if effects["spell_attack_bonus"]:
            return "+%d к атаке заклинаний" % effects["spell_attack_bonus"]
        if effects["damage_dice"]:
            dtype = effects["damage_type"]
            return "%s (%s)" % (effects["damage_dice"], dtype) if dtype else effects["damage_dice"]
    return ""


def append_effect_bonuses(formula, effects):
    """Формула базы + бонусы артефакта: +N к атаке/урону, КД, заклинаниям."""
    parts = [part.strip() for part in str(formula).split(",") if part.strip()]
    bonus = max(int(effects.get("attack_bonus") or 0),
                int(effects.get("damage_bonus") or 0))
    if bonus > 0:
        text = "+%d к атаке и урону" % bonus
        if text not in parts:
            parts.append(text)
    ac_bonus = int(effects.get("ac_bonus") or 0)
    if ac_bonus > 0:
        text = "+%d к КД" % ac_bonus
        if text not in parts:
            parts.append(text)
    spell_bonus = int(effects.get("spell_attack_bonus") or 0)
    if spell_bonus > 0:
        text = "+%d к атаке заклинаний" % spell_bonus
        if text not in parts:
            parts.append(text)
    return ", ".join(parts)


def pack_name(name, text, category):
    if category != "ammo":
        return name
    match = re.search(r"(\d+)\s+штук", text)
    if match:
        count = int(match.group(1))
        if count > 1 and not name.endswith("(%d)" % count):
            return "%s (%d)" % (name, count)
    return name


# Ручные уточнения баз для конкретных артефактов (v1.12).
# base_filter проверяется в ItemInstance.modifier_accepts; base_note идёт в Excel.
ITEM_OVERRIDES = {
    "агония": {"standalone": True},
    "бедренная кость святой марковии": {
        "standalone": True, "base_note": "булава",
        "effects": {"damage_dice": "1к6", "damage_type": "дробящий",
                    "weapon_stat": "str"},
        "formula": "1к6 (дробящий)",
    },
    "вор девяти жизней": {
        "modifier": {"target": "weapon", "label": "Вор девяти жизней", "bonus": 2,
                     "base_filter": ["sword"], "base_label": "только мечи"}},
    "защитник": {
        "modifier": {"target": "weapon", "label": "Защитник", "bonus": 3,
                     "base_filter": ["sword"], "base_label": "только мечи"}},
    "боеприпасы кровавого искателя": {
        "standalone": True, "category": "ammo", "tags": ["Боеприпасы"],
        "replace_effects": True, "effects": {}, "formula": "",
        "base_note": "боеприпасы",
    },
    "железная сеть": {
        "standalone": True, "base_note": "сеть",
        "replace_effects": True,
        "effects": {"damage_type": "без урона", "weapon_stat": "dex"},
        "formula": "сеть",
    },
    "зловещий коготь": {
        "standalone": True, "base_note": "кинжал",
        "effects": {"damage_dice": "1к4", "damage_type": "колющий",
                    "weapon_stat": "finesse"},
        "formula": "1к4 (колющий)",
    },
    "колотушки кающегося": {
        "modifier": {"target": "weapon", "label": "Колотушки кающегося", "bonus": 1,
                     "base_filter": ["fist"],
                     "base_label": "кастеты, нож-кастеты, катар"}},
    "комета сокрушитель": {
        "modifier": {"target": "weapon", "label": "Комета Сокрушитель", "bonus": 0,
                     "base_filter": ["club"],
                     "base_label": "дубинка, цеп, палица, молот, булава, боевой посох"}},
    "костоломы": {
        "standalone": True, "base_note": "кастет",
        "effects": {"damage_dice": "1к4", "damage_type": "дробящий",
                    "weapon_stat": "str"},
        "formula": "1к4 (дробящий)",
    },
    "крушители магов": {
        "standalone": True, "base_note": "кастет",
        "effects": {"damage_dice": "1к4", "damage_type": "дробящий",
                    "weapon_stat": "str"},
        "formula": "1к4 (дробящий)",
    },
    "крыло дракона": {
        "modifier": {"target": "weapon", "label": "Крыло дракона", "bonus": 0,
                     "base_filter": ["bow"], "base_label": "любой лук"}},
    "крысиный укус": {
        "standalone": True, "base_note": "нож-кастет",
        "effects": {"damage_dice": "1к4", "damage_type": "колющий",
                    "weapon_stat": "finesse"},
        "formula": "1к4 (колющий)",
    },
    "масло остроты": {
        "standalone": True, "category": "consumable", "tags": ["Еда и напитки"],
        "replace_effects": True, "effects": {}, "formula": "", "consumable": True,
        "base_note": "зелье-расходник",
    },
    "осудитель": {
        "standalone": True, "base_note": "ручной арбалет",
        "effects": {"damage_dice": "1к6", "damage_type": "колющий",
                    "weapon_stat": "dex"},
        "formula": "1к6 (колющий)",
    },
    "панцирный доспех разума": {
        "modifier": {"target": "armor", "label": "Панцирный доспех разума",
                     "bonus": 0, "base_filter": ["heavy_armor"],
                     "base_label": "только тяжёлый доспех"}},
    "погибель вампиров": {
        "standalone": True, "base_note": "боевой хлыст",
        "effects": {"damage_dice": "1к4", "damage_type": "рубящий",
                    "weapon_stat": "finesse"},
        "formula": "1к4 (рубящий)",
    },
    "рука-клинок": {
        "standalone": True, "base_note": "кастет",
        "effects": {"damage_dice": "1к4", "damage_type": "дробящий",
                    "weapon_stat": "str"},
        "formula": "1к4 (дробящий)",
    },
    "святой мститель": {
        "modifier": {"target": "weapon", "label": "Святой мститель", "bonus": 3,
                     "base_filter": ["sword"], "base_label": "любой меч"}},
    "талисман чистого добра": {
        "standalone": True, "base_note": "фокусировка жреца (священный символ)",
        "tags": ["Магическая фокусировка", "Священный символ"],
        "replace_effects": True, "effects": {"spell_attack_bonus": 2},
        "formula": "+2 к атаке заклинаний", "focus": True,
    },
    "тинкертоп болтбластер 1000": {
        "standalone": True, "base_note": "тяжёлый арбалет",
        "effects": {"damage_dice": "1к10", "damage_type": "колющий",
                    "weapon_stat": "dex"},
        "formula": "1к10 (колющий)",
    },
    "топазовый аннигилятор": {
        "standalone": True, "base_note": "мушкет",
        "effects": {"damage_dice": "1к12", "damage_type": "колющий",
                    "weapon_stat": "dex"},
        "formula": "1к12 (колющий)",
    },
    "убийца великанов": {
        "modifier": {"target": "weapon", "label": "Убийца великанов", "bonus": 1,
                     "base_filter": ["sword", "axe"],
                     "base_label": "меч или топор"}},
    "убийца драконов": {
        "modifier": {"target": "weapon", "label": "Убийца драконов", "bonus": 1,
                     "base_filter": ["sword"], "base_label": "любой меч"}},
    "укус зимы": {
        "standalone": True, "base_note": "катар",
        "effects": {"damage_dice": "1к4", "damage_type": "колющий",
                    "weapon_stat": "finesse"},
        "formula": "1к4 (колющий)",
    },
    "язык пламени": {
        "modifier": {"target": "weapon", "label": "Язык пламени",
                     "base_filter": ["sword"], "base_label": "любой меч"}},
}


def apply_item_override(name, category, tags, effects, formula_text, modifier,
                        consumable):
    low = name.strip().lower().replace("ё", "е")
    override = ITEM_OVERRIDES.get(low)
    base_note = ""
    focus_override = None
    if override:
        if "category" in override:
            category = override["category"]
        if "tags" in override:
            tags = list(override["tags"])
        if override.get("replace_effects"):
            effects = dict(override.get("effects") or {})
        else:
            effects.update(override.get("effects") or {})
        if "formula" in override:
            formula_text = override["formula"]
        if override.get("standalone"):
            modifier = {}
        elif "modifier" in override:
            modifier = dict(override["modifier"])
        if "consumable" in override:
            consumable = override["consumable"]
        base_note = override.get("base_note", "")
        if "focus" in override:
            focus_override = bool(override["focus"])
    # Все предметы со словом «клинок» имеют в базе мечи.
    if "клинок" in low and not base_note:
        if modifier:
            modifier["base_filter"] = ["sword"]
            modifier["base_label"] = "мечи"
        else:
            base_note = "меч"
    return category, tags, effects, formula_text, modifier, consumable, base_note, focus_override


def make_record(section, slug, card, legacy, base_weapons, base_armors, alias_targets):
    text = card_text(card)
    excluded = is_excluded(section, slug, card, text)
    if excluded:
        return None, excluded

    name = str((card.get("name") or {}).get("rus", "")).strip()
    eng = str((card.get("name") or {}).get("eng", "")).strip()
    if not name:
        return None, "без имени"

    category = category_of(section, card)
    name = pack_name(name, text, category)
    if is_generic_bonus_template(name):
        return None, "generic_bonus_template"
    legacy_entry = legacy.get(norm(name)) or {}
    if not legacy_entry:
        # Переименованные сайтом записи ищем в старой базе по алиасам.
        for old_name in alias_targets.get(name, []):
            legacy_entry = legacy.get(norm(old_name)) or {}
            if legacy_entry:
                break
    effects = derive_effects(section, card, category, text, base_weapons, base_armors)
    effects = merge_legacy_effects(effects, legacy_entry)

    raw_weight = card.get("weight")
    weight = float(raw_weight) if isinstance(raw_weight, (int, float)) else None
    if weight is None and section == "magic":
        weight = legacy_entry.get("weight_lb")
    if weight is None:
        weight = parse_desc_weight(text)
    if weight is None:
        weight = default_weight(section, card, category)
    if weight is None:
        weight = 1.0

    charges = card.get("charge")
    charges_max = int(charges) if isinstance(charges, int) and charges > 0 else None
    if charges_max is None and legacy_entry.get("charges_max") is not None:
        charges_max = int(legacy_entry["charges_max"])

    attunement = bool(legacy_entry.get("attunement")) or derive_attunement(text)

    consumable = legacy_entry.get("consumable") if legacy_entry else None
    if consumable is None:
        consumable = derive_consumable(section, card, name)

    tags = tags_of(section, card, category)
    for tag in legacy_entry.get("tags") or []:
        tag = str(tag)
        if tag in VOCAB and tag not in tags:
            tags.append(tag)
    if not tags:
        tags = ["Снаряжение"]

    rarity = RARITY_BY_RAW.get(str(card.get("rarityRaw", "")))
    if rarity is None:
        rarity = (card.get("rarity") or {}).get("name")

    modifier = derive_modifier(name)
    if not modifier and legacy_entry.get("modifier"):
        modifier = dict(legacy_entry["modifier"])
    formula_text = formula_of(section, card, category, effects)
    if not modifier and section == "magic":
        modifier = derive_implicit_modifier(name, tags, effects, formula_text)
    ## Имя называет конкретную базу («Топор дровосека», «Булава кары») или
    ## у предмета уже есть свои кость урона/КД — это самостоятельный предмет.
    if modifier and (concrete_base(name) or has_own_base_stats(tags, effects)):
        modifier = {}
    category, tags, effects, formula_text, modifier, consumable, base_note, focus_override = \
        apply_item_override(name, category, tags, effects, formula_text, modifier,
                            consumable)
    ## У самостоятельного предмета с конкретной базой формула — формула базы,
    ## а бонусы артефакта остаются в формуле отдельными частями.
    if not modifier and base_note:
        if effects.get("damage_dice"):
            dice = str(effects.get("damage_dice", ""))
            dtype = str(effects.get("damage_type", ""))
            formula_text = "%s (%s)" % (dice, dtype) if dtype else dice
        formula_text = append_effect_bonuses(formula_text, effects)
    focus_value = bool(focus_of(section, card) or legacy_entry.get("focus"))
    if focus_override is not None:
        focus_value = focus_override

    old_id = legacy_entry.get("id") if legacy_entry else None
    item_id = str(old_id or slug)
    item_id = re.sub(r"[^a-zA-Z0-9_]+", "_", item_id).strip("_").lower() or "item"

    # Нулевые/пустые эффекты не храним: ItemInstance сам подставит значения
    # по умолчанию. Исключение — dex_cap = 0 (доспех без модификатора Ловкости).
    compact_effects = {
        key: value for key, value in effects.items()
        if value not in ("", None) and not (key != "dex_cap" and value == 0)
    }
    app = {
        "id": item_id,
        "name": name,
        "name_eng": eng,
        "category": category,
        "weight_lb": round(float(weight), 3),
        "price_cp": price_of(section, card),
        "rarity": rarity,
        "attunement": bool(attunement),
        "consumable": bool(consumable),
        "charges_max": charges_max,
        "description": text,
        "formula": formula_text,
        "effects": compact_effects,
        "tags": tags,
        "focus": focus_value,
        # Только для разрешения одинаковых имён при сборке; в файл не пишется.
        "source_short": str((card.get("source") or {}).get("shortName", "")),
    }
    if base_note:
        app["base_note"] = base_note
    if modifier:
        app["modifier"] = modifier
    override_for_formula = ITEM_OVERRIDES.get(name.strip().lower().replace("ё", "е"))
    if not app["formula"] and not (override_for_formula
                                   and "formula" in override_for_formula):
        app["formula"] = str(legacy_entry.get("formula", ""))

    aliases = alias_targets.get(name, [])
    if aliases:
        app["aliases"] = aliases

    return {"_section": section, "_app": app}, None


def dedupe_by_english(records):
    """Один и тот же предмет из /items и /weapons(/armors) — оставляем раздел-источник."""
    groups = {}
    for record in records:
        key = norm(record["_app"]["name_eng"])
        groups.setdefault(key, []).append(record)
    result = []
    for group in groups.values():
        sections = {record["_section"] for record in group}
        if len(group) > 1 and "magic" not in sections \
                and sections <= {"items", "weapons", "armors"}:
            group.sort(key=lambda item: SECTION_PRIORITY.get(item["_section"], 0),
                       reverse=True)
            result.append(group[0])
        else:
            result.extend(group)
    return result


def dedupe_records(records):
    """Уникальные имена: одинаковые английские имена оставляем в приоритетной секции."""
    by_name = {}
    for record in records:
        key = norm(record["_app"]["name"])
        by_name.setdefault(key, []).append(record)

    result = []
    for key, group in by_name.items():
        if len(group) == 1:
            result.extend(group)
            continue
        by_eng = {}
        for record in group:
            eng = norm(record["_app"]["name_eng"])
            by_eng.setdefault(eng, []).append(record)
        kept = []
        for eng, same in by_eng.items():
            same.sort(key=lambda item: SECTION_PRIORITY.get(item["_section"], 0),
                      reverse=True)
            kept.append(same[0])
        kept.sort(key=lambda item: (SECTIONS.index(item["_section"]),
                                    item["_app"]["name"]))
        for index, record in enumerate(kept):
            if index > 0:
                suffix = record["_app"].get("source_short") \
                    or record["_app"]["name_eng"]
                record["_app"]["name"] = "%s (%s)" % (record["_app"]["name"], suffix)
        result.extend(kept)
    return result


def ensure_unique_ids(records):
    used = set()
    for record in records:
        base = record["_app"]["id"]
        candidate = base
        counter = 2
        while candidate in used:
            candidate = "%s_%d" % (base, counter)
            counter += 1
        used.add(candidate)
        record["_app"]["id"] = candidate


BASE_DATA = {
    "dagger": ("кинжал", "1к4", "колющий", "finesse",
               "1к4 (колющий), Фехтовальное, Лёгкое, Метательное"),
    "spear": ("копьё", "1к6", "колющий", "str",
              "1к6 (колющий), Метательное, Досягаемость"),
    "sickle": ("серп", "1к4", "рубящий", "finesse", "1к4 (рубящий), Лёгкое"),
    "flail": ("цеп", "1к8", "дробящий", "str", "1к8 (дробящий)"),
    "battleaxe": ("боевой топор", "1к8", "рубящий", "str",
                  "1к8 (рубящий), Универсальное (1к10)"),
    "trident": ("трезубец", "1к6", "колющий", "str",
                "1к6 (колющий), Метательное, Универсальное (1к8)"),
    "whip": ("боевой кнут", "1к4", "рубящий", "finesse",
             "1к4 (рубящий), Фехтовальное, Досягаемость"),
    "knuckles": ("кастет", "1к4", "дробящий", "str", "1к4 (дробящий)"),
    "katar": ("катар", "1к4", "колющий", "finesse", "1к4 (колющий)"),
    "warhammer": ("боевой молот", "1к8", "дробящий", "str",
                  "1к8 (дробящий), Универсальное (1к10)"),
    "longsword": ("длинный меч", "1к8", "рубящий", "str",
                  "1к8 (рубящий), Универсальное (1к10)"),
    "greatsword": ("двуручный меч", "2к6", "рубящий", "str",
                   "2к6 (рубящий), Двуручное, Тяжёлое"),
    "shortsword": ("короткий меч", "1к6", "колющий", "finesse",
                   "1к6 (колющий), Фехтовальное, Лёгкое"),
    "rapier": ("рапира", "1к8", "колющий", "finesse",
               "1к8 (колющий), Фехтовальное"),
    "scimitar": ("скимитар", "1к6", "рубящий", "finesse",
                 "1к6 (рубящий), Фехтовальное, Лёгкое"),
    "mace": ("булава", "1к6", "дробящий", "str", "1к6 (дробящий)"),
    "morningstar": ("моргенштерн", "1к8", "колющий", "str", "1к8 (колющий)"),
    "pick": ("боевая кирка", "1к8", "колющий", "str", "1к8 (колющий)"),
    "sling": ("праща", "1к4", "дробящий", "dex",
              "1к4 (дробящий), Боеприпас, Дальнобойное"),
    "longbow": ("длинный лук", "1к8", "колющий", "dex",
                "1к8 (колющий), Боеприпас, Двуручное, Дальнобойное"),
    "shortbow": ("короткий лук", "1к6", "колющий", "dex",
                 "1к6 (колющий), Боеприпас, Двуручное, Дальнобойное"),
    "pistol": ("пистоль", "1к10", "колющий", "dex",
               "1к10 (колющий), Боеприпас, Перезарядка, Дальнобойное"),
    "musket": ("мушкет", "1к12", "колющий", "dex",
               "1к12 (колющий), Боеприпас, Перезарядка, Двуручное, Дальнобойное"),
    "crossbow_hand": ("ручной арбалет", "1к6", "колющий", "dex",
                      "1к6 (колющий), Боеприпас, Лёгкое, Перезарядка, Дальнобойное"),
    "crossbow_heavy": ("тяжёлый арбалет", "1к10", "колющий", "dex",
                       "1к10 (колющий), Боеприпас, Двуручное, Перезарядка, Тяжёлое, Дальнобойное"),
    "pike": ("пика", "1к10", "колющий", "str",
             "1к10 (колющий), Тяжёлое, Досягаемость, Двуручное"),
    "greataxe": ("секира", "1к12", "рубящий", "str",
                 "1к12 (рубящий), Двуручное, Тяжёлое"),
    "katana": ("катана", "1к6", "рубящий", "finesse",
               "1к6 (рубящий), Фехтовальное"),
    "club": ("дубина", "1к4", "дробящий", "str", "1к4 (дробящий), Лёгкое"),
    "dart": ("дротик", "1", "колющий", "finesse",
             "1 (колющий), Фехтовальное, Метательное"),
}

NAME_TO_KIND = {
    "агония": "flail",
    "акмон, молот пирфора": "warhammer",
    "бедренная кость святой марковии": "mace",
    "бич тени": "whip",
    "боб": "battleaxe",
    "высекающий искры": "dagger",
    "вэйз": "greatsword",
    "граз'чар, конец упадка": "longsword",
    "гроза свежевателей": "greataxe",
    "громовержец": "pistol",
    "дальний ветер": "longsword",
    "дварфский метатель": "warhammer",
    "двуручный серебряный меч": "greatsword",
    "двуручный топор гурта": "greataxe",
    "декелла, двузубец тассы": "trident",
    "длинный лук потерянных душ": "longbow",
    "длинный лук целительного очага": "longbow",
    "длинный меч чувствующий драконов": "longsword",
    "драконье копьё": "spear",
    "древоубийца": "battleaxe",
    "дротик": "dart",
    "дубина забвения": "club",
    "жезл величественной мощи": "mace",
    "железный клык": "pick",
    "закладка": "dagger",
    "звездная бритва": "longsword",
    "игла починки": "dagger",
    "кадило фанатика": "flail",
    "крик жнеца": "morningstar",
    "кровавая смерть": "morningstar",
    "лазурное лезвие": "battleaxe",
    "летний танец": "scimitar",
    "макуауитль": "longsword",
    "мастикс, кнут эреба": "whip",
    "маталоток": "warhammer",
    "молот рунного фокуса": "warhammer",
    "несущая ночь": "mace",
    "ни для чего непригодный кинжал +1": "dagger",
    "перст ветра": "spear",
    "погребальный молот": "warhammer",
    "ползучий молотильщик": "warhammer",
    "праща двух зайцев": "sling",
    "разрушитель мифов": "longsword",
    "рансер пыток": "pike",
    "рассекатель": "battleaxe",
    "рассекатель орков": "battleaxe",
    "реззур": "dagger",
    "ритуальный нож ракдосов": "dagger",
    "рогатина кании": "trident",
    "светоносная": "mace",
    "солнечный молот": "warhammer",
    "сталь": "longsword",
    "судья магов": "greatsword",
    "счетчик костей": "mace",
    "тесло аннама": "greataxe",
    "тиарулай": "longsword",
    "топитель": "trident",
    "тёмный укус зимы": "greatsword",
    "фентрас": "longbow",
    "хазирун": "greatsword",
    "храмовый пожиратель": "battleaxe",
    "шелковая ненависть": "rapier",
    "шиповник": "scimitar",
    "щупальце диррна": "whip",
    "шепот": "dagger",
    "эфиксис, лук нилеи": "shortbow",
}

NAME_TO_KIND = {key.replace("ё", "е"): value for key, value in NAME_TO_KIND.items()}

BONUS_OVERRIDES = {
    "боб": 1,
    "длинный меч чувствующий драконов": 1,
    "дубина забвения": 1,
    "закладка": 3,
    "ни для чего непригодный кинжал +1": 1,
    "счетчик костей": 2,
}

KEYWORD_KINDS = [
    ("кинжал", "dagger"),
    ("копь", "spear"),
    ("серп", "sickle"),
    ("цеп", "flail"),
    ("трезубец", "trident"),
    ("кнут", "whip"),
    ("плет", "whip"),
    ("секира", "greataxe"),
    ("топор", "battleaxe"),
    ("кастет", "knuckles"),
    ("нож-кастет", "knuckles"),
    ("катар", "katar"),
    ("катан", "katana"),
    ("меч", "longsword"),
    ("лук", "longbow"),
    ("арбалет", "crossbow_heavy"),
    ("пращ", "sling"),
    ("скимитар", "scimitar"),
    ("рапир", "rapier"),
    ("булав", "mace"),
    ("моргенштерн", "morningstar"),
    ("пик", "pike"),
    ("кирк", "pick"),
    ("клевец", "pick"),
    ("дубин", "club"),
    ("пистол", "pistol"),
    ("мушкет", "musket"),
    ("дротик", "dart"),
]


def set_weapon_base(app, kind):
    note, dice, dtype, stat, formula = BASE_DATA[kind]
    effects = app.setdefault("effects", {})
    effects["damage_dice"] = dice
    effects["damage_type"] = dtype
    effects["weapon_stat"] = stat
    app["base_note"] = note
    app["formula"] = append_effect_bonuses(formula, effects)


def add_weapon_bonus(app, bonus):
    effects = app.setdefault("effects", {})
    effects["attack_bonus"] = maxi_pair(int(effects.get("attack_bonus") or 0), bonus)
    effects["damage_bonus"] = maxi_pair(int(effects.get("damage_bonus") or 0), bonus)
    app["formula"] = append_effect_bonuses(app.get("formula", ""), effects)


def maxi_pair(a, b):
    return a if a > b else b


def make_sword_modifier(app, label, filters, base_label):
    effects = app.setdefault("effects", {})
    for key in ("damage_dice", "damage_type", "weapon_stat"):
        effects.pop(key, None)
    app["modifier"] = {"target": "weapon", "label": label, "bonus": 0,
                       "base_filter": filters, "base_label": base_label}
    app["formula"] = append_effect_bonuses("", effects)


def apply_weapon_rules(records):
    by_name = {str(rec["_app"].get("name", "")).lower().replace("ё", "е"): rec
               for rec in records}
    mace_desc = ""
    mace_rec = by_name.get("булава распада")
    if mace_rec:
        mace_desc = str(mace_rec["_app"].get("description", ""))

    result = []
    for rec in records:
        app = rec["_app"]
        name = str(app.get("name", ""))
        low = name.lower().replace("ё", "е")
        tags = set(app.get("tags") or [])

        if low == "осколки истинного льда":
            for kind, label in (("rapier", "рапира"), ("dagger", "кинжал")):
                clone = json.loads(json.dumps(app, ensure_ascii=False))
                clone["id"] = str(app.get("id", "shards")) + "_" + kind
                clone["name"] = "Осколок истинного льда (%s)" % label
                clone.pop("modifier", None)
                clone["effects"] = {"attack_bonus": 3, "damage_bonus": 3}
                clone["category"] = "magic"
                clone["tags"] = ["Оружие", "Рукопашное оружие"]
                clone["aliases"] = ["Осколок истинного льда(%s)" % label]
                set_weapon_base(clone, kind)
                clone["formula"] = append_effect_bonuses(
                    BASE_DATA[kind][4], clone["effects"])
                result.append({"_section": rec["_section"], "_app": clone})
            continue

        kind = NAME_TO_KIND.get(low)
        explicit = kind is not None
        if kind is None and not app.get("modifier") and (
                "Оружие" in tags or str(app.get("category")) == "weapon"):
            for word, candidate in KEYWORD_KINDS:
                if word in low:
                    kind = candidate
                    break
        if kind:
            if explicit:
                set_weapon_base(app, kind)
            else:
                # Ключевое слово: свою кость сайта не перезаписываем,
                # но подписываем базу и достраиваем формулу.
                note, dice, dtype, stat, base_formula = BASE_DATA[kind]
                effects = app.setdefault("effects", {})
                if not effects.get("damage_dice"):
                    set_weapon_base(app, kind)
                elif effects.get("damage_dice") == dice:
                    app["base_note"] = note
                    app["formula"] = append_effect_bonuses(base_formula, effects)
        if low in BONUS_OVERRIDES:
            add_weapon_bonus(app, BONUS_OVERRIDES[low])

        effects = app.setdefault("effects", {})
        if not app.get("modifier"):
            # Формула самостоятельного оружия обязана содержать свою кость.
            dice = str(effects.get("damage_dice") or "")
            if dice and dice not in str(app.get("formula", "")):
                dtype = str(effects.get("damage_type", ""))
                seed = "%s (%s)" % (dice, dtype) if dtype else dice
                app["formula"] = append_effect_bonuses(seed, effects)
            # Формула доспеха обязана содержать свой КД.
            ac_base = effects.get("ac_base")
            if ac_base is not None and ("КД %d" % int(ac_base)) not in                     str(app.get("formula", "")):
                text = "КД %d" % int(ac_base)
                cap = effects.get("dex_cap")
                if cap is None:
                    text += " + Лов"
                elif int(cap) > 0:
                    text += " + Лов (макс. %d)" % int(cap)
                app["formula"] = append_effect_bonuses(text, effects)

        if low == "эльфийская кольчуга":
            ## Кольчужная рубаха эльфов: средний доспех, Ловкость до +2.
            app["tags"] = ["Доспех", "Средний доспех"]
            app["effects"] = {"ac_base": 13, "dex_cap": 2, "ac_bonus": 1}
            app["formula"] = "КД 13 + Лов (макс. 2), +1 к КД"
        elif low == "демонический доспех":
            app["category"] = "magic"
            app["tags"] = ["Доспех"]
            app["effects"] = {"ac_bonus": 1}
            app["formula"] = "+1 к КД"
            app["modifier"] = {"target": "armor", "label": "Демонический доспех",
                               "bonus": 1}
        elif low == "еретик":
            make_sword_modifier(app, "Еретик", ["sword"], "только мечи")
        elif low == "непенф":
            make_sword_modifier(app, "Непенф", ["sword"], "любой меч")
            add_weapon_bonus(app, 3)
        elif low == "пронзатель":
            make_sword_modifier(app, "Пронзатель", ["sword"], "любой меч")
        elif low == "лук скрещенных звезд":
            make_sword_modifier(app, "Лук скрещенных звезд",
                                ["bow", "crossbow"], "лук или арбалет")
            app["modifier"]["target"] = "weapon"
        elif low == "убийца великанов":
            app.pop("modifier", None)
            app["effects"].pop("damage_dice", None)
            set_weapon_base(app, "greatsword")
            add_weapon_bonus(app, 1)
        elif low == "клинок красного волшебника":
            app.pop("modifier", None)
            set_weapon_base(app, "dagger")
        elif low == "дварфский метатель":
            set_weapon_base(app, "warhammer")
            app["formula"] = append_effect_bonuses(
                "1к8 (дробящий), Метательное (20 фт)", app["effects"])
        elif low in ("посох грома и молнии", "посох леса", "посох магов",
                     "посох силы", "посох ударов"):
            set_weapon_base(app, "warhammer")
            app["focus"] = True
            for tag in ("Магическая фокусировка", "Оружие",
                        "Рукопашное оружие"):
                if tag not in app["tags"]:
                    app["tags"].append(tag)
        elif low == "бедренная кость святой марковии" and mace_desc:
            app["description"] = (str(app.get("description", "")).rstrip()
                                  + "\n\nБулава распада: " + mace_desc)

        result.append(rec)
    return result


def main():
    legacy = load_legacy()
    base_weapons = {}
    base_armors = {}
    for section, slug, card in read_cards():
        if section == "weapons":
            base_weapons.setdefault(slug, card)
        elif section == "armors":
            base_armors.setdefault(slug, card)

    alias_targets = {}
    for old_name, target in NAME_ALIASES.items():
        alias_targets.setdefault(target, []).append(old_name)

    records = []
    excluded = {}
    total = 0
    for section, slug, card in read_cards():
        total += 1
        record, reason = make_record(section, slug, card, legacy, base_weapons,
                                     base_armors, alias_targets)
        if record is None:
            excluded[reason] = excluded.get(reason, 0) + 1
            continue
        records.append(record)

    records = dedupe_by_english(records)
    records = dedupe_records(records)
    records = apply_weapon_rules(records)
    ensure_unique_ids(records)
    records.sort(key=lambda item: (SECTIONS.index(item["_section"]),
                                   item["_app"]["name"].lower()))

    if not records:
        raise SystemExit("нет записей: сначала выполните python -I tools/ttg_fetch.py")

    output = []
    for record in records:
        app = record["_app"]
        app.pop("source_short", None)
        output.append(app)
    os.makedirs(os.path.dirname(OUT_PATH), exist_ok=True)
    with io.open(OUT_PATH, "w", encoding="utf-8", newline="\n") as handle:
        json.dump(output, handle, ensure_ascii=False, separators=(",", ":"))
        handle.write("\n")

    by_section = {}
    by_category = {}
    no_tags = 0
    no_weight = 0
    modifiers = 0
    legacy_hits = 0
    for record in records:
        app = record["_app"]
        by_section[record["_section"]] = by_section.get(record["_section"], 0) + 1
        by_category[app["category"]] = by_category.get(app["category"], 0) + 1
        if not app.get("tags"):
            no_tags += 1
        if app.get("weight_lb") is None:
            no_weight += 1
        if app.get("modifier"):
            modifiers += 1
        if norm(app["name"]) in legacy:
            legacy_hits += 1

    print("прочитано карточек:", total)
    print("исключено:", excluded)
    print("записано:", len(records), OUT_PATH)
    print("по секциям:", by_section)
    print("по категориям:", by_category)
    print("без тегов:", no_tags, "| без массы:", no_weight)
    print("модификаторов:", modifiers, "| совпало со старой базой:", legacy_hits)


if __name__ == "__main__":
    main()
