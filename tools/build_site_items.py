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
import hashlib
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
REPORT_PATH = os.path.join(ROOT, "tools", "base_check_report.md")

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
    "Боеприпасы", "Метательное", "Воинское оружие", "Дальнобойное оружие",
    "Доспех", "Еда и напитки", "Ездовое животное", "Игровой набор",
    "Инструменты", "Инструменты ремесленников", "Контейнеры", "Лёгкий доспех",
    "Магическая фокусировка", "Муз. инструменты", "Наборы", "Огнестрельное оружие",
    "Одежда", "Оружие", "Осадное снаряжение", "Освещение", "Простое оружие",
    "Рукопашное оружие", "Священный символ", "Снаряжение", "Средний доспех",
    "Товары", "Транспорт (водный)", "Транспорт (воздушный)",
    "Транспорт (космический)", "Транспорт (наземный)", "Тяжёлый доспех",
    "Фокусировка друидов", "Щит", "Экзотическое оружие", "Яды и противоядия",
]

## Старые названия тегов API → словарь приложения.
TAG_ALIASES = {"бросаемое": "метательное"}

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

## Переименование карточек сайта под принятые в приложении названия.
NAME_OVERRIDES = {
    "powered armor": "Силовой доспех",
}
## Редкости, не заданные сайтом для конкретных карточек (DMG/XGE).
RARITY_OVERRIDES = {
    "адамантовое оружие": "необычный",
    "адамантиновое оружие": "необычный",
}
## Дополнительные синонимы для поиска помимо altName.
SYNONYM_EXTRA = {
    "powered armor": ["Силовая броня", "Powered Armor"],
}


def norm(text):
    text = str(text or "").lower().replace("ё", "е")
    text = re.sub(r"[^a-zа-я0-9]+", " ", text)
    return re.sub(r"\s+", " ", text).strip()


def lower_first(value):
    text = str(value or "").strip()
    if not text:
        return ""
    return text[0].lower() + text[1:]


# Порядок книг для вариантов одного предмета из разных книг (v1.13).
# Чем меньше число, тем «основнее» книга: её запись остаётся без суффикса.
BOOK_PRIORITY = {"PHB": 0, "DMG": 1, "XGE": 2, "TCE": 3, "VGM": 4, "MTF": 5}
BOOK_PRIORITY_DEFAULT = 10
BOOK_PRIORITY_LAST = {"UA": 100}

# Ошибки основы сайта, где правила сборки знают базу точнее.
DETAIL_BASE_EXCEPTIONS = {
    "gurt's_greataxe": "в названии двуручный топор (секира), сайт указывает боевой топор",
}


def book_rank(abbr):
    abbr = str(abbr or "")
    if abbr in BOOK_PRIORITY:
        return BOOK_PRIORITY[abbr]
    return BOOK_PRIORITY_LAST.get(abbr, BOOK_PRIORITY_DEFAULT)


_FORM_STEMS = {
    "камень": "камн", "камни": "камн", "камня": "камн",
    "монета": "монет", "монеты": "монет", "монет": "монет",
    "свиток": "свитк", "свитки": "свитк",
}


def word_stem(word):
    """Основа слова для склейки ед./мн. форм («камни» = «камень»)."""
    if word in _FORM_STEMS:
        return _FORM_STEMS[word]
    if len(word) > 4:
        for suffix in ("ами", "ями", "ах", "ях", "ов", "ев", "ей", "ам", "ям",
                       "ой", "ый", "ий", "ая", "яя", "ые", "ие", "ы", "и",
                       "а", "я", "у", "ю", "о", "е", "ь"):
            if word.endswith(suffix) and len(word) - len(suffix) >= 3:
                return word[:-len(suffix)]
    return word


def variant_key(name):
    """Ключ вариантов: пунктуация и ед./мн. число не различаются."""
    return " ".join(word_stem(word) for word in norm(name).split())


# Виды баз совпадают с ItemInstance._base_kinds: sword, axe, fist, club,
# bow, crossbow, heavy_armor, medium_armor, hide_armor, cleric_focus.
SPECIAL_KIND_WORDS = (
    ("sword", ("меч", "клинок", "рапир", "шпаг", "сабл", "скимитар", "катан",
               "палаш", "тесак", "ятаган")),
    ("axe", ("топор", "секир")),
    ("fist", ("кастет", "катар", "когт")),
    ("club", ("дубин", "палиц", "булав", "молот", "посох", "цеп")),
    ("bow", ("лук",)),
    ("crossbow", ("арбалет",)),
)
GENERIC_SPECIALS = {"любой", "любое", "любая", "любые"}


def special_kinds(special):
    low = norm(special)
    kinds = []

    def add(kind):
        if kind not in kinds:
            kinds.append(kind)

    for kind, words in SPECIAL_KIND_WORDS:
        if any(word in low for word in words):
            add(kind)
    # «лёгкий, средний или тяжёлый» — любой доспех, фильтр не нужен.
    if "тяж" in low and "легк" not in low:
        add("heavy_armor")
    if "средн" in low and "легк" not in low:
        add("medium_armor")
    if "священн" in low and "символ" in low:
        add("cleric_focus")
    return kinds


def special_excludes(special):
    """Исключения из допустимых баз: «но не доспех из шкур»."""
    low = norm(special)
    excludes = []
    if "шкур" in low and ("не " in low or "но не" in low):
        excludes.append("hide_armor")
    return excludes


def apply_api_base_fields(type_name, special, modifier):
    type_name = str(type_name or "").strip()
    special = str(special or "").strip()
    if special:
        label = type_name if norm(special) in GENERIC_SPECIALS else special
        kinds = special_kinds(special)
        excludes = special_excludes(special)
        if label:
            modifier["base_label"] = label
        if kinds:
            modifier["base_filter"] = kinds
        else:
            modifier.pop("base_filter", None)
        if excludes:
            modifier["base_exclude"] = excludes
    elif type_name and not modifier.get("base_label"):
        modifier["base_label"] = type_name
    return modifier


def apply_api_base_rules(records):
    """base_label/base_filter улучшений из API — после всех ручных правил.

    API главнее ITEM_OVERRIDES и эвристик; ручные значения остаются только
    там, где special в карточке отсутствует (см. отчёт).
    """
    for record in records:
        app = record["_app"]
        modifier = app.get("modifier")
        if not isinstance(modifier, dict) or not modifier:
            app["_api_base"] = None
            continue
        if record["_section"] != "magic":
            if not modifier.get("base_label"):
                label = TARGET_LABELS.get(str(modifier.get("target", "")))
                if label:
                    modifier["base_label"] = label
            continue
        info = app.get("_api_info") or {}
        before = {key: modifier.get(key)
                  for key in ("base_label", "base_filter")
                  if modifier.get(key) is not None}
        apply_api_base_fields(info.get("type", ""), info.get("special", ""),
                              modifier)
        app["modifier"] = modifier
        app["_api_base"] = {
            "special": info.get("special", ""),
            "type": info.get("type", ""),
            "before": before,
            "after": {key: modifier.get(key)
                      for key in ("base_label", "base_filter")
                      if modifier.get(key) is not None},
        }


def detail_base_entry(card, base_weapons, base_armors):
    for detail in card.get("detailType") or []:
        url = str(detail.get("url", ""))
        slug = url.rsplit("/", 1)[-1]
        if url.startswith("/weapons/") and slug in base_weapons:
            return "weapons", slug, base_weapons[slug]
        if url.startswith("/armors/") and slug in base_armors:
            return "armors", slug, base_armors[slug]
    return "", "", None


def detail_formula(base_section, base, effects):
    if base_section == "weapons":
        base_formula = formula_of("weapons", base, "weapon", effects)
        # Как в BASE_DATA: «Универсальное (1к10)», а не «Универсальное 1к10».
        base_formula = re.sub(r"(Универсальное|Двойное оружие) (\d+к\d+)",
                              r"\1 (\2)", base_formula)
    elif category_of("armors", base) == "shield":
        base_formula = "КД +2"
    else:
        base_formula = ""
        if effects.get("ac_base") is not None:
            base_formula = "КД %d" % int(effects["ac_base"])
            cap = effects.get("dex_cap")
            if cap is None:
                base_formula += " + Лов"
            elif int(cap) > 0:
                base_formula += " + Лов (макс. %d)" % int(cap)
    return append_effect_bonuses(base_formula, effects)


# Синонимы поиска: пары ед./мн. и общие термины D&D (скрытое поле synonyms).
NOUN_FORM_PAIRS = {
    "камень": "камни", "камни": "камень",
    "монета": "монеты", "монеты": "монета",
    "сапог": "сапоги", "сапоги": "сапог",
    "кольцо": "кольца", "кольца": "кольцо",
    "плащ": "плащи", "плащи": "плащ",
    "перчатка": "перчатки", "перчатки": "перчатка",
    "сумка": "сумки", "сумки": "сумка",
    "веревка": "веревки", "веревки": "веревка",
    "фонарь": "фонари", "фонари": "фонарь",
    "зелье": "зелья", "зелья": "зелье",
    "свиток": "свитки", "свитки": "свиток",
    "доспех": "доспехи", "доспехи": "доспех",
    "щит": "щиты", "щиты": "щит",
    "шлем": "шлемы", "шлемы": "шлем",
    "меч": "мечи", "мечи": "меч",
    "лук": "луки", "луки": "лук",
    "стрела": "стрелы", "стрелы": "стрела",
    "боеприпас": "боеприпасы", "боеприпасы": "боеприпас",
    "амулет": "амулеты", "амулеты": "амулет",
    "жезл": "жезлы", "жезлы": "жезл",
    "посох": "посохи", "посохи": "посох",
    "палочка": "палочки", "палочки": "палочка",
    "кинжал": "кинжалы", "кинжалы": "кинжал",
    "клинок": "клинки", "клинки": "клинок",
    "татуировка": "татуировки", "татуировки": "татуировка",
    "сфера": "сферы", "сферы": "сфера",
    "статуэтка": "статуэтки", "статуэтки": "статуэтка",
    "фляга": "фляги", "фляги": "фляга",
    "маска": "маски", "маски": "маска",
    "чаша": "чаши", "чаши": "чаша",
    "ящик": "ящики", "ящики": "ящик",
    "сундук": "сундуки", "сундуки": "сундук",
    "свеча": "свечи", "свечи": "свеча",
}
TERM_SYNONYMS = {
    "доспех": ("броня",), "броня": ("доспех",),
    "зелье": ("эликсир", "отвар"), "эликсир": ("зелье",),
    "кольцо": ("перстень",), "перстень": ("кольцо",),
    "плащ": ("мантия",), "мантия": ("плащ",),
    "сапоги": ("ботинки",), "ботинки": ("сапоги",),
    "шлем": ("каска",), "каска": ("шлем",),
    "перчатки": ("рукавицы",), "рукавицы": ("перчатки",),
    "перчатка": ("рукавица",), "рукавица": ("перчатка",),
    "сумка": ("мешок",), "мешок": ("сумка",),
    "веревка": ("канат",), "канат": ("веревка",),
    "фонарь": ("светильник",), "светильник": ("фонарь",),
    "кинжал": ("нож",), "нож": ("кинжал",),
    "меч": ("клинок",), "клинок": ("меч",),
    "амулет": ("талисман",), "талисман": ("амулет",),
    "жезл": ("скипетр",), "скипетр": ("жезл",),
}
CLASS_WORDS = {
    "жрец", "жрица", "волшебник", "волшебница", "изобретатель", "колдун",
    "чародей", "бард", "паладин", "следопыт", "воин", "плут", "монах",
    "друид", "варвар", "cleric", "wizard", "druid", "sorcerer", "warlock",
    "bard", "paladin", "ranger", "fighter", "rogue", "monk", "barbarian",
    "artificer",
}
CATEGORY_SYNONYMS = {
    "magic": "магический предмет", "weapon": "оружие", "armor": "доспех",
    "shield": "щит", "gear": "снаряжение", "ammo": "боеприпасы",
    "tool": "инструмент",
}
# Род базы по цели улучшения — для немагических записей без type.name.
TARGET_LABELS = {"weapon": "оружие", "armor": "доспех", "shield": "щит",
                 "ammo": "боеприпасы", "focus": "фокусировка"}
STOP_WORDS = {"для", "под", "над", "без", "или", "как", "при", "это", "все",
              "любой", "любая", "любое", "его", "его", "чем", "что", "the",
              "and", "for", "with"}
_CYR_RUN = re.compile(r"[А-Яа-яЁё][А-Яа-яЁё\-\s]{2,}")
_LAT_RUN = re.compile(r"[A-Za-z][A-Za-z0-9+\- ]{1,}")


def split_alt_name(raw):
    """altName сайта: транслит и альтернативные русские названия по частям."""
    text = str(raw or "")
    parts = []
    for run in _CYR_RUN.findall(text):
        clean = re.sub(r"\s+", " ", run).strip(" -")
        key = norm(clean)
        if len(key) >= 3 and key not in CLASS_WORDS:
            parts.append(clean)
    latin = " ".join(_LAT_RUN.findall(text))
    latin = re.sub(r"\s+", " ", latin).strip(" -")
    if latin:
        parts.append(latin)
    return parts


def name_form_variants(name):
    """Ед./мн. форма первого слова: «Камни послания» → «камень послания»."""
    words = str(name).split()
    result = []
    if not words:
        return result
    alternate = NOUN_FORM_PAIRS.get(norm(words[0]))
    if alternate:
        copy = list(words)
        copy[0] = alternate
        result.append(" ".join(copy))
    return result


def term_variants(name):
    result = []
    for word in re.findall(r"[А-Яа-яЁё]+", str(name)):
        for alternate in TERM_SYNONYMS.get(norm(word), ()):
            phrase = re.sub(r"(?<![а-яё])" + re.escape(word) + r"(?![а-яё])",
                            alternate, str(name), flags=re.I)
            result.append((phrase, alternate))
    return result


def strip_source_suffix(name):
    return re.sub(r"\s+\([A-Za-z][A-Za-z0-9'&.\-]*\)\s*$", "",
                  str(name)).strip()


def strip_parenthetical(name):
    text = re.sub(r"\([^)]*\)", " ", str(name))
    return re.sub(r"\s+", " ", text).strip()


def build_synonyms(app):
    name = str(app.get("name", "")).strip()
    raw = app.get("_syn_raw") or {}
    result = []
    seen = set()

    def add(value):
        text = re.sub(r"\s+", " ", str(value or "")).strip()
        key = norm(text)
        if not key or key == norm(name) or key in seen:
            return
        seen.add(key)
        result.append(text)

    base_name = strip_source_suffix(name)
    add(base_name)
    add(strip_parenthetical(base_name))
    for other in app.get("_variant_names") or []:
        add(other)
    for form in name_form_variants(base_name):
        add(form)
    for alternate in raw.get("alt") or []:
        add(alternate)
    for alternate in raw.get("extra") or []:
        add(alternate)
    add(raw.get("eng"))
    slug = str(raw.get("slug") or "")
    if slug:
        slug_text = re.sub(r"[^A-Za-z0-9]+", " ", slug).strip()
        add(slug_text)
        for word in slug_text.split():
            if len(word) >= 3:
                add(word)
    for phrase, word in term_variants(base_name):
        add(phrase)
        add(word)
    # Слова имени, английского названия и тегов — из самого источника.
    for word in re.findall(r"[А-Яа-яЁёA-Za-z]{3,}", base_name):
        if norm(word) not in STOP_WORDS:
            add(word)
    for word in re.findall(r"[A-Za-z0-9]{3,}", str(raw.get("eng") or "")):
        add(word)
    for tag in app.get("tags") or []:
        add(tag)
        for word in re.findall(r"[А-Яа-яЁёA-Za-z]{3,}", str(tag)):
            if norm(word) not in STOP_WORDS:
                add(word)
    add(CATEGORY_SYNONYMS.get(str(app.get("category", ""))))
    return result[:12]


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


ARMOR_SUBTYPE_TAGS = (
    ("Лёгкий доспех", "лёгкий доспех"),
    ("Средний доспех", "средний доспех"),
    ("Тяжёлый доспех", "тяжёлый доспех"),
)

## Обычные фокусировки: тип для фильтра по размещённому в base-карточке.
FOCUS_TYPE_WORDS = (
    (("волшебная палочка", "палочка", "wand"), "волшебная палочка"),
    (("жезл", "rod"), "жезл"),
    (("посох", "staff"), "посох"),
    (("кристалл", "crystal"), "кристалл"),
    (("сфера", "orb"), "сфера"),
    (("амулет", "эмблема", "реликварий", "amulet", "emblem", "reliquary"),
     "священный символ"),
)


def _normalized_type(text):
    return str(text or "").lower().replace("ё", "е").strip()


def _weapon_type_from(card, tags, type_name=""):
    """Подробный тип оружия: «воинское рукопашное оружие» и т.п."""
    raws = set(card.get("categoriesRaw") or [])
    low = _normalized_type(type_name)
    tag_set = {str(tag) for tag in tags}
    simple = "SIMPLE_WEAPON" in raws or "простое" in low
    martial = "MARTIAL_WEAPON" in raws or "воинское" in low
    exotic = "EXOTIC_WEAPON" in raws or "экзотическое" in low
    melee = bool(raws & {"MELE_WAPON", "MELE_WEAPON"}) or "рукопашное" in low \
        or "Рукопашное оружие" in tag_set
    ranged = bool(raws & {"RANGE_WAPON", "RANGE_WEAPON"}) or "дальнобойное" in low \
        or "Дальнобойное оружие" in tag_set
    fire = "FIRE_WEAPON" in raws or "огнестрельное" in low \
        or "Огнестрельное оружие" in tag_set
    prefix = "воинское" if martial else "простое" if simple \
        else "экзотическое" if exotic else ""
    kind = "рукопашное" if melee else "дальнобойное" if ranged \
        else "огнестрельное" if fire else ""
    text = " ".join(part for part in (prefix, kind) if part)
    return (text + " оружие").strip() if text else "оружие"


def item_type_of(section, card, category, tags):
    """Подробный тип предмета для карточки и фильтров."""
    name = card.get("name") or {}
    rus = _normalized_type(name.get("rus"))
    eng = _normalized_type(name.get("eng"))
    tag_set = {str(tag) for tag in tags}
    raws = set(card.get("categoriesRaw") or [])
    if section == "magic":
        type_name = str((card.get("type") or {}).get("name", "")).strip()
        if _normalized_type(type_name) == "доспех":
            for tag, subtype in ARMOR_SUBTYPE_TAGS:
                if tag in tag_set:
                    return subtype
        if _normalized_type(type_name) in ("аммуниция", "боеприпасы"):
            return "боеприпасы"
        return type_name or "магический предмет"
    if category == "weapon":
        ## Алхимические фляги и бомбы: метательные расходники, не оружие.
        if "Метательное" in tag_set \
                and not tag_set & {"Рукопашное оружие", "Дальнобойное оружие",
                                   "Огнестрельное оружие"}:
            return "метательное"
        type_name = str((card.get("type") or {}).get("name", ""))
        return _weapon_type_from(card, tags, type_name)
    if category == "armor":
        for tag, subtype in ARMOR_SUBTYPE_TAGS:
            if tag in tag_set:
                return subtype
        return "доспех"
    if category == "shield":
        return "щит"
    if category == "ammo":
        return "боеприпасы"
    ## Фокусировки (палочка, жезл, посох, кристалл) — до категории снаряжения.
    if section == "items" and raws & {"FOCUSING", "DRUID_FOCUS", "HOLY_SYMBOL"}:
        if "DRUID_FOCUS" in raws and "FOCUSING" not in raws:
            if "омел" in rus:
                return "веточка омелы"
            if "тотем" in rus:
                return "тотем"
            if "посох" in rus or "staff" in eng:
                return "посох"
            if "палочк" in rus or "wand" in eng:
                return "тисовая палочка"
            return "фокусировка друида"
        if "амулет" in rus or "amulet" in eng:
            return "амулет"
        if "эмблем" in rus or "emblem" in eng:
            return "эмблема"
        if "реликвар" in rus or "reliquary" in eng:
            return "реликварий"
        for words, focus_type in FOCUS_TYPE_WORDS:
            for word in words:
                if word in rus or word == eng:
                    return focus_type
        return "магическая фокусировка"
    if section == "items" and rus.startswith("кольцо"):
        return "кольцо"
    if category == "tool":
        return "инструмент"
    if category == "consumable":
        return "расходуемый предмет"
    return "снаряжение"


## Вложенность типов: родитель включает все подтипы (выбор в фильтре).
TYPE_PATHS = {
    "оружие": ["оружие"],
    "рукопашное оружие": ["оружие", "рукопашное оружие"],
    "простое рукопашное оружие": [
        "оружие", "рукопашное оружие", "простое рукопашное оружие"],
    "воинское рукопашное оружие": [
        "оружие", "рукопашное оружие", "воинское рукопашное оружие"],
    "экзотическое рукопашное оружие": [
        "оружие", "рукопашное оружие", "экзотическое рукопашное оружие"],
    "дальнобойное оружие": ["оружие", "дальнобойное оружие"],
    "простое дальнобойное оружие": [
        "оружие", "дальнобойное оружие", "простое дальнобойное оружие"],
    "воинское дальнобойное оружие": [
        "оружие", "дальнобойное оружие", "воинское дальнобойное оружие"],
    "экзотическое дальнобойное оружие": [
        "оружие", "дальнобойное оружие", "экзотическое дальнобойное оружие"],
    "огнестрельное оружие": [
        "оружие", "дальнобойное оружие", "огнестрельное оружие"],
    "доспех": ["доспех"],
    "лёгкий доспех": ["доспех", "лёгкий доспех"],
    "средний доспех": ["доспех", "средний доспех"],
    "тяжёлый доспех": ["доспех", "тяжёлый доспех"],
    "щит": ["щит"],
    "фокусировка": ["фокусировка"],
    "магическая фокусировка": ["фокусировка", "магическая фокусировка"],
    "волшебная палочка": [
        "фокусировка", "магическая фокусировка", "волшебная палочка"],
    "жезл": ["фокусировка", "магическая фокусировка", "жезл"],
    "посох": ["фокусировка", "магическая фокусировка", "посох"],
    "кристалл": ["фокусировка", "магическая фокусировка", "кристалл"],
    "сфера": ["фокусировка", "магическая фокусировка", "сфера"],
    "священный символ": ["фокусировка", "священный символ"],
    "амулет": ["фокусировка", "священный символ", "амулет"],
    "эмблема": ["фокусировка", "священный символ", "эмблема"],
    "реликварий": ["фокусировка", "священный символ", "реликварий"],
    "фокусировка друида": ["фокусировка", "фокусировка друида"],
    "веточка омелы": ["фокусировка", "фокусировка друида", "веточка омелы"],
    "тотем": ["фокусировка", "фокусировка друида", "тотем"],
    "тисовая палочка": [
        "фокусировка", "фокусировка друида", "тисовая палочка"],
    "кольцо": ["кольцо"],
    "свиток": ["свиток"],
    "зелье": ["зелье"],
    "боеприпасы": ["боеприпасы"],
    "чудесный предмет": ["чудесный предмет"],
    "снаряжение": ["снаряжение"],
    "метательное": ["снаряжение", "метательное"],
    "инструмент": ["снаряжение", "инструмент"],
    "расходуемый предмет": ["снаряжение", "расходуемый предмет"],
    "магический предмет": ["магический предмет"],
}
SIMPLE_WEAPON_PATH = [
    "оружие", "рукопашное оружие", "простое рукопашное оружие"]
MELEE_WEAPON_PATH = ["оружие", "рукопашное оружие"]


def type_path_of(item_type, tags):
    """Полный путь типа: у посоха и палочек бывает две ветки сразу."""
    text = str(item_type or "").strip()
    path = list(TYPE_PATHS.get(text, [text] if text else []))
    tag_set = {str(tag) for tag in tags or []}
    weapon_path = []
    if text == "посох":
        if "Простое оружие" in tag_set:
            weapon_path = SIMPLE_WEAPON_PATH
        elif "Рукопашное оружие" in tag_set or "Оружие" in tag_set:
            weapon_path = MELEE_WEAPON_PATH
    elif text in ("жезл", "волшебная палочка", "тисовая палочка",
                  "кристалл", "сфера"):
        if "Рукопашное оружие" in tag_set or "Оружие" in tag_set:
            weapon_path = MELEE_WEAPON_PATH
    for parent in reversed(weapon_path):
        if parent not in path:
            path.insert(0, parent)
    ## Друидский посох остаётся посохом, но и в ветке друидов тоже.
    if text == "посох" and "Фокусировка друидов" in tag_set:
        for node in ("фокусировка", "фокусировка друида"):
            if node not in path:
                path.append(node)
    return path


def tags_of(section, card, category):
    tags = []

    def add(tag):
        # Сайт пишет «Тяжелый/Легкий» без ё и «Бросаемое» вместо «Метательное».
        key = TAG_ALIASES.get(norm(str(tag)), norm(str(tag)))
        for vocab_tag in VOCAB:
            if norm(vocab_tag) == key:
                if vocab_tag not in tags:
                    tags.append(vocab_tag)
                return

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
                add("Метательное")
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
    if section == "magic" and eng.lower() in NAME_OVERRIDES:
        name = NAME_OVERRIDES[eng.lower()]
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

    old_attunement = bool(legacy_entry.get("attunement")) or derive_attunement(text)
    ## Для магии настройку определяет API (card.customization); текст описания
    ## используется только когда поля нет (v1.13).
    if section == "magic" and card.get("customization") is not None:
        attunement = bool(card.get("customization"))
    else:
        attunement = old_attunement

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
    rarity_override = RARITY_OVERRIDES.get(norm(name))
    if rarity_override:
        rarity = rarity_override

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

    ## detailType API — точная база предмета (v1.13): кость/КД, характеристика
    ## и подпись базы берутся из карточки секции weapons/armors.
    detail_info = None
    if section == "magic":
        detail_section, detail_slug, detail_card = detail_base_entry(
            card, base_weapons, base_armors)
        if detail_card is not None:
            base_name = str((detail_card.get("name") or {}).get("rus", "")).strip()
            detail_info = {"slug": detail_slug, "base": base_name,
                           "section": detail_section}
            if detail_slug in DETAIL_BASE_EXCEPTIONS:
                detail_info["skipped"] = DETAIL_BASE_EXCEPTIONS[detail_slug]
            else:
                applied = False
                if detail_section == "weapons":
                    damage = detail_card.get("damage") or {}
                    if str(damage.get("dice", "")):
                        effects["damage_dice"] = str(damage.get("dice", ""))
                        effects["damage_type"] = str(damage.get("type", ""))
                        effects["weapon_stat"] = weapon_stat_of(detail_card)
                        applied = True
                elif category_of("armors", detail_card) == "shield":
                    effects["ac_bonus"] = max(
                        int(effects.get("ac_bonus") or 0), 2)
                    applied = True
                else:
                    raw_armor = detail_card.get("armorClassRaw")
                    if isinstance(raw_armor, int):
                        effects["ac_base"] = raw_armor
                        effects["dex_cap"] = dex_cap_of(detail_card)
                        applied = True
                base_note = lower_first(base_name)
                if applied:
                    modifier = {}
                    if not (detail_section == "armors"
                            and category_of("armors", detail_card) == "shield"):
                        formula_text = detail_formula(
                            detail_section, detail_card, effects)

    ## Основа улучшения из API применится после всех ручных правил
    ## (apply_api_base_rules), чтобы API было главным источником.
    api_info = None
    if section == "magic":
        api_info = {
            "type": str((card.get("type") or {}).get("name", "")).strip(),
            "special": str((card.get("special") or [""])[0] or "").strip(),
        }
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
        "item_type": item_type_of(section, card, category, tags),
        # Только для разрешения одинаковых имён при сборке; в файл не пишется.
        "source_short": str((card.get("source") or {}).get("shortName", "")),
        "_old_attunement": bool(old_attunement),
        "_customization": card.get("customization"),
        "_rarity_raw": str(card.get("rarityRaw", "")),
        "_rarity_name": str((card.get("rarity") or {}).get("name", "")),
        "_detail": detail_info,
        "_api_info": api_info,
        "_api_base": None,
        "_syn_raw": {
            "alt": split_alt_name(card.get("altName")),
            "extra": SYNONYM_EXTRA.get(eng.lower(), []),
            "eng": eng,
            "slug": slug,
        },
    }
    if base_note:
        app["base_note"] = base_note
    if modifier:
        app["modifier"] = modifier
    ## Проклятие — из API: отдельный флаг для фильтра словаря.
    if section == "magic" and card.get("curse") is True:
        app["cursed"] = True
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


def dedupe_records(records, variant_report=None):
    """Уникальные имена и варианты одного предмета из разных книг.

    Магия: записи одного предмета (имена совпадают после унификации числа и
    пунктуации) не сливаются: запись из более основной книги сохраняет имя,
    остальные получают суффикс « (<ABBR>)» (v1.13).
    Прочие секции: прежнее правило — одинаковые английские имена остаются
    в приоритетной секции.
    """
    magic = []
    by_name = {}
    for record in records:
        by_name.setdefault(norm(record["_app"]["name"]), []).append(record)

    result = []
    for key, group in by_name.items():
        if len(group) == 1:
            if group[0]["_section"] == "magic":
                magic.append(group[0])
            else:
                result.append(group[0])
            continue
        has_magic = any(item["_section"] == "magic" for item in group)
        has_other = any(item["_section"] != "magic" for item in group)
        if has_magic and not has_other:
            magic.extend(group)
            continue
        ## Один и тот же предмет из разных секций сайта. Если у него есть
        ## магическая версия (редкость, цена, описание) — она главная:
        ## немагический дубль сливается в неё, теги переносятся.
        by_eng = {}
        for record in group:
            eng = norm(record["_app"]["name_eng"])
            by_eng.setdefault(eng, []).append(record)
        kept = []
        for eng, same in by_eng.items():
            magic_same = [item for item in same if item["_section"] == "magic"]
            others = [item for item in same if item["_section"] != "magic"]
            if magic_same and others:
                target = magic_same[0]
                for other in others:
                    other_app = other["_app"]
                    for tag in other_app.get("tags") or []:
                        if tag not in target["_app"]["tags"]:
                            target["_app"]["tags"].append(tag)
                    if not target["_app"].get("base_note") \
                            and other_app.get("base_note"):
                        target["_app"]["base_note"] = other_app["base_note"]
                kept.append(target)
                continue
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

    groups = {}
    for record in magic:
        groups.setdefault(variant_key(record["_app"]["name"]), []).append(record)
    for key, group in groups.items():
        if len(group) > 1:
            group.sort(key=lambda item: (
                book_rank(item["_app"].get("source_short")),
                str((item["_app"].get("_syn_raw") or {}).get("slug", "")),
                item["_app"].get("id", ""),
            ))
            names = [strip_source_suffix(item["_app"]["name"]) for item in group]
            for record in group:
                record["_app"]["_variant_names"] = [
                    value for value in names
                    if norm(value) != norm(record["_app"]["name"])
                ]
            used = {norm(group[0]["_app"]["name"])}
            decisions = []
            for index, record in enumerate(group):
                if index > 0:
                    suffix = record["_app"].get("source_short") \
                        or record["_app"]["name_eng"] or "вариант"
                    candidate = "%s (%s)" % (record["_app"]["name"], suffix)
                    counter = 2
                    while norm(candidate) in used:
                        candidate = "%s (%s %d)" % (
                            record["_app"]["name"], suffix, counter)
                        counter += 1
                    record["_app"]["name"] = candidate
                    used.add(norm(candidate))
                decisions.append({
                    "name": record["_app"]["name"],
                    "book": record["_app"].get("source_short", ""),
                    "id": record["_app"].get("id", ""),
                    "suffixed": index > 0,
                })
            if variant_report is not None:
                variant_report.append({
                    "key": " / ".join(names),
                    "main": group[0]["_app"]["name"],
                    "decisions": decisions,
                })
        result.extend(group)
    return result


def refine_item_types(records):
    """Подтип доспеха из тегов после слияния дублей (легкий/средний/тяжелый)."""
    for record in records:
        app = record["_app"]
        if app.get("item_type") != "доспех":
            continue
        tags = set(app.get("tags") or [])
        for tag, subtype in ARMOR_SUBTYPE_TAGS:
            if tag in tags:
                app["item_type"] = subtype
                break


## Наборы и инструменты — контейнеры с описанным содержимым.
CONTENT_OVERRIDES = {
    "набор для грима": [(1, "Косметика", ""), (1, "Краска для волос", ""),
                         (1, "Реквизит", ""), (1, "Наряд", "")],
    "набор игровых костей": [(1, "Колода карт", ""), (1, "Игровая доска", ""),
                              (1, "Игровые фигуры", "")],
    "набор для голосования": [],
    "инструменты пчеловода": [(1, "Дымарь", ""), (1, "Скребок", ""),
                               (1, "Щипцы", ""), (1, "Защитная сетка", "")],
    "инструменты садовода": [(1, "Лопата", ""), (1, "Мотыга", ""),
                              (1, "Грабли", ""), (1, "Секатор", "")],
    "инструменты свечника": [(1, "Котёл для воска", ""),
                              (1, "Формы для свечей", ""), (1, "Фитиль", "")],
    "инструменты навигатора": [(1, "Компас", ""), (1, "Астролябия", ""),
                                (1, "Морские карты", "")],
}

## Названия из описаний → записи библиотеки (ключи нормализуются).
CONTENT_ALIASES = {norm(key): value for key, value in {
    "backpack": "Рюкзак",
    "рюкзак": "Рюкзак",
    "bedroll": "Спальник (спальный мешок)",
    "спальник": "Спальник (спальный мешок)",
    "candle": "Свеча",
    "свечка": "Свеча",
    "свечек": "Свеча",
    "hooded lantern": "Фонарь, закрытый",
    "закрытый фонарь": "Фонарь, закрытый",
    "oil flask": "Масло (фляга)",
    "фляга масла": "Масло (фляга)",
    "масло": "Масло (фляга)",
    "oil": "Масло (фляга)",
    "rations": "Рационы (1 день)",
    "рационы": "Рационы (1 день)",
    "tinderbox": "Трутница",
    "трутница": "Трутница",
    "waterskin": "Бурдюк",
    "бурдюк": "Бурдюк",
    "torch": "Факел",
    "факел": "Факел",
    "mess kit": "Столовый набор",
    "столовый набор": "Столовый набор",
    "blanket": "Одеяло",
    "одеяло": "Одеяло",
    "ink": "Чернила",
    "чернила": "Чернила",
    "бутылочка чернил": "Чернила",
    "ink pen": "Писчее перо",
    "писчее перо": "Писчее перо",
    "parchment": "Пергамент (один лист)",
    "пергамент": "Пергамент (один лист)",
    "paper": "Бумага (один лист)",
    "бумага": "Бумага (один лист)",
    "chest": "Сундук",
    "сундук": "Сундук",
    "manacles": "Кандалы",
    "кандалы": "Кандалы",
    "holy water": "Святая вода",
    "святая вода": "Святая вода",
    "костюм": "Комплект одежды (костюм)",
    "costume clothes": "Комплект одежды (костюм)",
    "набор для грима": "Набор для грима",
    "disguise kit": "Набор для грима",
    "book": "Книга",
    "книга": "Книга",
    "научная книга": "Книга",
    "soap": "Мыло",
    "мыло": "Мыло",
    "perfume": "Духи (флакон)",
    "духи": "Духи (флакон)",
    "флакон духов": "Духи (флакон)",
    "lamp": "Лампа",
    "лампа": "Лампа",
    "steel mirror": "Зеркало, стальное",
    "стальное зеркало": "Зеркало, стальное",
    "bell": "Колокольчик",
    "колокольчик": "Колокольчик",
    "metal balls": "Металлические шарики",
    "металлические шарики": "Металлические шарики",
    "piton": "Шлямбур (колышек)",
    "шлямбур": "Шлямбур (колышек)",
    "crowbar": "Ломик",
    "ломик": "Ломик",
    "hammer": "Молоток",
    "молоток": "Молоток",
    "hempen rope": "Верёвка пеньковая",
    "пеньковая верёвка": "Верёвка пеньковая",
    "case map or scroll": "Контейнер для карт и свитков",
    "контейнера для карт и свитков": "Контейнер для карт и свитков",
    "контейнер для карт и свитков": "Контейнер для карт и свитков",
    "комплект отличной одежды": "Одежда  (отличная, парадная)",
    "одежда": "Одежда  (отличная, парадная)",
    "компас": "Компас",
}.items()}

COUNT_WORDS = {
    "два": 2, "две": 2, "пара": 2, "пару": 2, "три": 3, "четыре": 4,
    "пять": 5, "шесть": 6, "семь": 7, "восемь": 8, "девять": 9, "десять": 10,
}


def _content_segments(text):
    """Куски перечисления содержимого из описания набора/инструментов."""
    if not text:
        return []
    text = str(text).replace("\xa0", " ")
    low = text.lower()
    body = ""
    if "включает в себя:" in low or "включают в себя:" in low:
        start = low.find(":", low.find("включа")) + 1
        paragraphs = [part for part in text[start:].split("\n\n") if part.strip()]
        body = paragraphs[0] if paragraphs else ""
        for paragraph in paragraphs[1:3]:
            if "также входит" in paragraph.lower():
                body += ", " + paragraph
    else:
        match = re.search(r"Компоненты\.\s*(.*?)(?:\n\n|$)", text, re.S | re.I)
        if match:
            body = match.group(1)
            for marker in ("включают в себя", "включает в себя", "включают",
                           "включает", "содержит"):
                index = body.lower().find(marker)
                if index >= 0:
                    body = body[index + len(marker):]
                    break
            body = body.split(". ")[0]
        else:
            index = low.find("включает в себя")
            if index < 0:
                index = low.find("содержит")
            if index < 0:
                return []
            body = text[index:].split("\n\n")[0].split(". ")[0]
    body = body.replace("•", ",").replace(";", ",")
    body = re.sub(r"\([^)]*\)", "", body)
    return [part.strip(" .") for part in body.split(",") if part.strip(" .")]


def _clean_content(segment):
    """Счётчик и название предмета из куска перечисления."""
    eng_match = re.search(r"\[([^\]]+)\]", segment)
    eng = eng_match.group(1) if eng_match else ""
    seg = re.sub(r"\[[^\]]*\]", "", segment).replace("\xa0", " ").strip(" .;")
    seg = re.sub(r"^(?:и|а также|также)\s+", "", seg, flags=re.I)
    for prefix in ("небольшие ", "небольшую ", "небольшой ", "маленькие ",
                   "маленькую ", "несколько ", "немного ", "различные ",
                   "различную ", "разную ", "разные ", "разный ",
                   "некоторое количество ", "мелкие "):
        while seg.lower().startswith(prefix):
            seg = seg[len(prefix):]
    low_seg = seg.lower().strip()
    if not low_seg or low_seg.startswith(
            ("включа", "поддержива", "содержа", "закрепл", "относящ",
             "увы", "не ")):
        return None
    seg = re.sub(r"^в\s+себя\s+", "", seg, flags=re.I)
    seg = re.sub(r"^(?:\d+[- ])?футов\w*\s+", "", seg, flags=re.I)
    count = 1
    match = re.match(r"^(\d[\d\s]*)\s+(.+)$", seg)
    if match:
        count = int(re.sub(r"\s+", "", match.group(1)))
        seg = match.group(2)
    else:
        match = re.match(r"^([А-Яа-яЁё]+)\s+(.+)$", seg)
        if match and match.group(1).lower() in COUNT_WORDS:
            count = COUNT_WORDS[match.group(1).lower()]
            seg = match.group(2)
    match = re.match(r"^сумк\w*\s+с\s+(\d[\d\s]*)\s+(.+)$", seg, re.I)
    if match:
        count = int(re.sub(r"\s+", "", match.group(1)))
        seg = match.group(2)
    match = re.match(r"^\d+\s+фут\w*\s+(.+)$", seg, re.I)
    if match:
        seg = match.group(1)
        count = 1
    match = re.search(r"\s+на\s+(\d+)\s+дн\w*", seg, re.I)
    if match and "рацион" in seg.lower():
        count = int(match.group(1))
        seg = re.sub(r"\s+на\s+\d+\s+дн\w*", "", seg, flags=re.I)
    seg = re.sub(r"\s+закрепл\w*.*$", "", seg, flags=re.I)
    for prefix in ("небольшие ", "небольшую ", "небольшой ", "маленькие ",
                   "маленькую ", "несколько ", "немного ", "различные ",
                   "различную ", "разную ", "мелкие "):
        if seg.lower().startswith(prefix):
            seg = seg[len(prefix):]
    seg = seg.strip(" .;")
    seg = re.sub(r"^в\s+себя\s+", "", seg, flags=re.I).strip()
    low = seg.lower()
    if len(seg) < 3 or low.startswith("всё необходимое") \
            or low.startswith("все необходимое"):
        return None
    return count, seg, eng


def _build_content_index(records):
    index = {}
    for record in records:
        app = record["_app"]
        for key in (norm(app.get("name")), norm(app.get("name_eng"))):
            if key:
                index.setdefault(key, app)
        for alias in app.get("aliases") or []:
            key = norm(alias)
            if key:
                index.setdefault(key, app)
    return index


CONTENT_NAME_FIXES = {
    "деревянных колка": "Деревянный кол",
    "упаковки благовоний": "Упаковка благовоний",
    "коробку для пожертвований": "Коробка для пожертвований",
    "стеклянные мензурки": "Стеклянная мензурка",
    "стеклянную палочку для размешивания":
        "Стеклянная палочка для размешивания",
    "нарядов": "Наряд",
    "трубок": "Трубка",
    "скребки": "Скребок",
    "большая стеклянную бутыль": "Большая стеклянная бутыль",
    "дистиллированную воду": "Дистиллированная вода",
    "хмеля": "Хмель",
    "реквизита": "Реквизит",
    "большую стеклянную бутыль": "Большая стеклянная бутыль",
    "напильника": "Напильник",
    "молотка": "Молоток",
    "обувная колодку": "Обувная колодка",
    "стеклодувная обкатку": "Стеклодувная обкатка",
    "ножница": "Ножницы",
    "мешочка для хранения трав": "Мешочек для хранения трав",
    "стеклянных банок": "Стеклянная банка",
    "писчих перьев": "Писчее перо",
    "напильники": "Напильник",
    "молотки": "Молоток",
    "обувную колодку": "Обувная колодка",
    "ножницы": "Ножницы",
    "куска ткани и кожи": "Куски ткани и кожи",
    "куска кожи": "Кусок кожи",
    "куска ткани": "Кусок ткани",
    "щипцы": "Щипцы",
    "палитру": "Палитра",
    "пилу": "Пила",
    "плоскогубцев": "Плоскогубцы",
    "бумагу различных видов": "Бумага",
    "стеклянные склянки": "Стеклянная склянка",
}


def _component_display(display):
    text = str(display or "").strip()
    fixed = CONTENT_NAME_FIXES.get(norm(text))
    if fixed:
        return fixed
    words = text.split()
    if words:
        first = words[0]
        if first.endswith("ку"):
            first = first[:-2] + "ка"
        elif first.endswith("ки"):
            first = first[:-2] + "ка"
        elif first.endswith("цы"):
            first = first[:-2] + "ца"
        elif first.endswith("ую"):
            first = first[:-2] + "ая"
        words[0] = first
        text = " ".join(words)
    return text[:1].upper() + text[1:] if text else text


def _make_component(display, eng, container_name):
    cid = "component_" + hashlib.md5(norm(display).encode("utf-8")).hexdigest()[:10]
    return {
        "id": cid,
        "name": _component_display(display),
        "name_eng": eng[:1].upper() + eng[1:] if eng else "",
        "category": "gear",
        "item_type": "снаряжение",
        "weight_lb": 0.1,
        "price_cp": None,
        "rarity": None,
        "attunement": False,
        "consumable": False,
        "charges_max": None,
        "description": "Компонент набора «%s»." % container_name,
        "formula": "",
        "effects": {},
        "tags": ["Снаряжение"],
        "focus": False,
        "source_short": "комплект",
        "_syn_raw": {"alt": [], "extra": [], "eng": eng, "slug": ""},
    }


def _lookup_display(display, index):
    candidate = norm(display)
    if not candidate:
        return ""
    alias = CONTENT_ALIASES.get(candidate)
    if alias:
        target = index.get(norm(alias))
        if target:
            return target["id"]
    if candidate in index:
        return index[candidate]["id"]
    return ""


def _lookup_content(display, eng, index):
    """Существующая запись по названию/английскому алиасу, иначе пустая строка."""
    found = _lookup_display(display, index)
    if found:
        return found
    if eng:
        candidate = norm(eng)
        alias = CONTENT_ALIASES.get(candidate)
        if alias:
            target = index.get(norm(alias))
            if target:
                return target["id"]
        if candidate in index:
            return index[candidate]["id"]
    return ""


def _resolve_content(count, display, eng, index, components, container_name):
    found = _lookup_content(display, eng, index)
    if found:
        return found
    fixed_name = _component_display(display)
    existing = index.get(norm(fixed_name))
    if existing:
        return existing["id"]
    component = _make_component(display, eng, container_name)
    components.append(component)
    index[norm(component["name"])] = component
    if eng:
        index.setdefault(norm(eng), component)
    return component["id"]


CONTENT_KEEP_TOGETHER = {
    "куски ткани и кожи",
    "запас кожи и ниток",
    "золотой и серебряный листы",
    "печати и сургуч",
}


def _split_segment(segment, cleaned, index):
    """«Ступка и пестик» — два предмета, «карт и свитков» — одно название."""
    count, display, eng = cleaned
    if " и " not in segment or norm(display) in CONTENT_KEEP_TOGETHER:
        return [cleaned]
    if _lookup_display(display, index):
        return [cleaned]
    parts = []
    for raw_part in re.split(r"\s+и\s+", segment):
        part = _clean_content(raw_part)
        if part:
            parts.append(part)
    return parts or [cleaned]


## Ёмкости для жидкостей: это не контейнеры инвентаря, а сосуды.
LIQUID_CONTAINER_WORDS = (
    "фляг", "бутыл", "бурдюк", "кувшин", "графин", "флакон", "пузыр",
)


def is_liquid_container(app):
    low = str(app.get("name", "")).lower()
    return any(word in low for word in LIQUID_CONTAINER_WORDS)


def apply_container_contents(records):
    """Контейнеры получают содержимое; недостающие компоненты создаются."""
    components = []
    index = _build_content_index(records)
    app_by_id = {record["_app"].get("id", ""): record["_app"]
                 for record in records}
    for record in list(records):
        app = record["_app"]
        low_name = str(app.get("name", "")).lower()
        tags = set(app.get("tags") or [])
        ## Игровые наборы — самостоятельные предметы, не контейнеры.
        if "Игровой набор" in tags:
            app["tags"] = [tag for tag in app.get("tags") or []
                           if tag != "Контейнеры"]
            app.pop("container", None)
            app.pop("fixed_weight", None)
            app.pop("contents", None)
            app.pop("weight_includes_contents", None)
            continue
        if "Контейнеры" in tags:
            if is_liquid_container(app):
                app["tags"] = [tag for tag in app.get("tags") or []
                               if tag != "Контейнеры"]
                app.pop("container", None)
                app.pop("fixed_weight", None)
                app.pop("contents", None)
                app.pop("weight_includes_contents", None)
            else:
                app["container"] = True
                if norm(app.get("name")) == "сумка хранения":
                    app["fixed_weight"] = True
        is_kit = low_name.startswith(("инструменты", "набор"))
        if not is_kit or "доспех" in low_name:
            continue
        app["container"] = True
        parsed = CONTENT_OVERRIDES.get(norm(app.get("name")))
        if parsed is None:
            parsed = []
            for segment in _content_segments(app.get("description") or ""):
                cleaned = _clean_content(segment)
                if not cleaned:
                    continue
                parsed.extend(_split_segment(segment, cleaned, index))
        counts = {}
        order = []
        for count, display, eng in parsed:
            content_id = _resolve_content(
                count, display, eng, index, components, app["name"])
            if content_id not in counts:
                counts[content_id] = 0
                order.append(content_id)
            counts[content_id] += max(1, int(count))
        if order:
            refs = [{"id": item_id, "count": counts[item_id]}
                    for item_id in order]
            ## В наборах рюкзак/сундук — сама упаковка: остальное лежит в нём.
            if low_name.startswith("набор"):
                base_ref = None
                for reference in refs:
                    base_app = app_by_id.get(reference["id"])
                    if base_app is None or not base_app.get("container"):
                        continue
                    base_name = str(base_app.get("name", "")).lower()
                    if base_name.startswith(("набор", "инструменты")):
                        continue
                    base_ref = reference
                    break
                if base_ref is not None:
                    nested = [reference for reference in refs
                              if reference is not base_ref]
                    base_ref["contents"] = nested
                    refs = [base_ref]
            app["contents"] = refs
            app["weight_includes_contents"] = True
    for component in components:
        records.append({"_section": "items", "_app": component})
    ## Откат игровых наборов оставляет компоненты без ссылок — убираем их.
    referenced = set()

    def collect(refs):
        for reference in refs or []:
            referenced.add(str(reference.get("id", "")))
            collect(reference.get("contents"))

    for record in records:
        collect(record["_app"].get("contents"))
    records[:] = [
        record for record in records
        if not (str(record["_app"].get("id", "")).startswith("component_")
                and str(record["_app"].get("id", "")) not in referenced)]


def apply_type_paths(records):
    """Путь типа для фильтров: «оружие → рукопашное → простое» и т.д."""
    for record in records:
        app = record["_app"]
        app["type_path"] = type_path_of(str(app.get("item_type", "")),
                                        app.get("tags") or [])


def ensure_unique_names(records):
    """Страховка от дубликатов имён после суффиксов вариантов."""
    used = set()
    renamed = []
    for record in records:
        app = record["_app"]
        name = str(app.get("name", ""))
        candidate = name
        counter = 2
        while candidate.lower() in used:
            candidate = "%s (%d)" % (name, counter)
            counter += 1
        if candidate != name:
            app["name"] = candidate
            renamed.append((name, candidate))
        used.add(candidate.lower())
    return renamed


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

        ## detailType API уже задал точную базу — эвристики по имени не нужны.
        detail = app.get("_detail") or {}
        detail_bound = bool(detail) and not detail.get("skipped")
        kind = None if detail_bound else NAME_TO_KIND.get(low)
        explicit = kind is not None
        if kind is None and not detail_bound and not app.get("modifier") and (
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
        elif low == "еретик" and not detail_bound:
            make_sword_modifier(app, "Еретик", ["sword"], "только мечи")
        elif low == "непенф" and not detail_bound:
            make_sword_modifier(app, "Непенф", ["sword"], "любой меч")
            add_weapon_bonus(app, 3)
        elif low == "пронзатель" and not detail_bound:
            make_sword_modifier(app, "Пронзатель", ["sword"], "любой меч")
        elif low == "лук скрещенных звезд" and not detail_bound:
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


def detail_problems(effects, base_note, has_modifier, base_section, base):
    """Расхождения записи с базой detailType (для отчёта)."""
    eff = effects if isinstance(effects, dict) else {}
    problems = []
    if base_section == "weapons":
        damage = base.get("damage") or {}
        if damage.get("dice"):
            if str(eff.get("damage_dice", "")) != str(damage.get("dice")):
                problems.append("кость %s вместо %s" % (
                    eff.get("damage_dice", ""), damage.get("dice")))
            if str(eff.get("damage_type", "")) != str(damage.get("type", "")):
                problems.append("тип урона %s вместо %s" % (
                    eff.get("damage_type", ""), damage.get("type")))
            stat = weapon_stat_of(base)
            if str(eff.get("weapon_stat", "")) != stat:
                problems.append("характеристика %s вместо %s" % (
                    eff.get("weapon_stat", ""), stat))
    elif category_of("armors", base) == "shield":
        if int(eff.get("ac_bonus") or 0) < 2:
            problems.append("щит не даёт +2 к КД")
    else:
        raw = base.get("armorClassRaw")
        if isinstance(raw, int) and eff.get("ac_base") != raw:
            problems.append("КД %s вместо %d" % (eff.get("ac_base"), raw))
        cap = dex_cap_of(base)
        if eff.get("dex_cap") != cap:
            problems.append("лимит Ловкости %s вместо %s" % (
                eff.get("dex_cap"), cap))
    expected = lower_first((base.get("name") or {}).get("rus", ""))
    if norm(base_note) != norm(expected):
        problems.append("base_note «%s» вместо «%s»" % (base_note, expected))
    if has_modifier:
        problems.append("остался улучшением, а не самостоятельной базой")
    return problems


def rarity_stem(value):
    text = norm(value)
    for suffix in ("ый", "ий", "ой", "ая", "яя", "ое", "ее", "ые", "ие"):
        if text.endswith(suffix):
            return text[:-2]
    return text


def collect_report(records, old_items, base_weapons, base_armors,
                   variants, renamed, baseline_available=True):
    report = {
        "baseline_available": bool(baseline_available),
        "variants": variants,
        "renamed": renamed,
        "attunement": {"compared": 0, "diff": 0, "false_to_true": 0,
                       "true_to_false": 0, "no_text": [], "text_no_api": []},
        "detail": {"total": 0, "before_issues": 0, "after_issues": 0,
                   "fixed": 0, "rows": []},
        "special": {"modifier_count": 0, "api_label": 0, "deviations": [],
                    "kept_manual": [], "unexpressible": [], "all": [],
                    "medium_as_heavy": []},
        "rarity": {"mismatch": [], "varies": 0, "unknown": 0},
        "synonyms": {"records": 0, "average": 0.0, "minimum": 0,
                     "maximum": 0, "below_five": 0, "examples": []},
    }
    att = report["attunement"]
    detail = report["detail"]
    special = report["special"]
    rarity = report["rarity"]
    syn_lens = []

    for record in records:
        app = record["_app"]
        name = str(app.get("name", ""))
        book = app.get("source_short", "")
        item_id = str(app.get("id", ""))
        description = str(app.get("description", ""))
        low_text = description.lower().replace("ё", "е")
        new_att = bool(app.get("attunement", False))
        old_att = bool(app.get("_old_attunement", False))

        if record["_section"] == "magic":
            att["compared"] += 1
            if old_att != new_att:
                att["diff"] += 1
                if new_att:
                    att["false_to_true"] += 1
                else:
                    att["true_to_false"] += 1
            if new_att and "настро" not in low_text:
                att["no_text"].append((name, item_id, book))
            if app.get("_customization") is None and derive_attunement(description):
                att["text_no_api"].append((name, item_id, book))

        info = app.get("_detail")
        if info:
            detail["total"] += 1
            base = None
            if info.get("section") == "weapons":
                base = base_weapons.get(info["slug"])
            elif info.get("section") == "armors":
                base = base_armors.get(info["slug"])
            if base is not None:
                after = detail_problems(app.get("effects"), app.get("base_note"),
                                        bool(app.get("modifier")),
                                        info["section"], base)
                before = []
                old = old_items.get(item_id) if baseline_available else None
                if old is not None:
                    before = detail_problems(old.get("effects"),
                                             old.get("base_note"),
                                             bool(old.get("modifier")),
                                             info["section"], base)
                if before:
                    detail["before_issues"] += 1
                if after:
                    detail["after_issues"] += 1
                elif before:
                    detail["fixed"] += 1
                if before or after or info.get("skipped"):
                    detail["rows"].append({
                        "name": name, "id": item_id, "book": book,
                        "base": info.get("base", ""), "before": before,
                        "after": after, "skipped": info.get("skipped", ""),
                    })

        meta = app.get("_api_base")
        if record["_section"] == "magic" and meta:
            special["modifier_count"] += 1
            sp = str(meta.get("special", ""))
            before_meta = meta.get("before") or {}
            after_meta = meta.get("after") or {}
            special["all"].append({
                "name": name, "book": book, "special": sp,
                "type": meta.get("type", ""), "label": after_meta.get("base_label", ""),
                "filters": after_meta.get("base_filter") or [],
            })
            if after_meta.get("base_label"):
                special["api_label"] += 1
            if sp:
                if before_meta and (before_meta.get("base_label")
                                    != after_meta.get("base_label")
                                    or before_meta.get("base_filter")
                                    != after_meta.get("base_filter")):
                    special["deviations"].append({
                        "name": name, "book": book, "special": sp,
                        "type": meta.get("type", ""),
                        "before": before_meta, "after": after_meta,
                    })
                if not after_meta.get("base_filter"):
                    special["unexpressible"].append({
                        "name": name, "book": book, "special": sp,
                        "label": after_meta.get("base_label", ""),
                    })
                elif ("heavy_armor" in after_meta.get("base_filter")
                      and "средн" in norm(sp)
                      and "medium_armor" not in after_meta.get("base_filter")):
                    special["medium_as_heavy"].append({
                        "name": name, "book": book, "special": sp,
                    })
            elif before_meta:
                special["kept_manual"].append({
                    "name": name, "book": book, "type": meta.get("type", ""),
                    "meta": before_meta,
                })

        if record["_section"] == "magic":
            raw = str(app.get("_rarity_raw", ""))
            rarity_name = str(app.get("_rarity_name", ""))
            if raw == "VARIES":
                rarity["varies"] += 1
            elif raw in ("", "UNKNOWN") or raw not in RARITY_BY_RAW:
                rarity["unknown"] += 1
            elif rarity_stem(RARITY_BY_RAW[raw]) != rarity_stem(rarity_name):
                rarity["mismatch"].append(
                    (name, book, raw, RARITY_BY_RAW[raw], rarity_name))

        syn_lens.append(len(app.get("synonyms") or []))

    syn = report["synonyms"]
    syn["records"] = len(syn_lens)
    if syn_lens:
        syn["average"] = round(float(sum(syn_lens)) / len(syn_lens), 2)
        syn["minimum"] = min(syn_lens)
        syn["maximum"] = max(syn_lens)
        syn["below_five"] = sum(1 for value in syn_lens if value < 5)
    for record in records:
        app = record["_app"]
        if len(syn["examples"]) >= 10:
            break
        if len(app.get("synonyms") or []) >= 6:
            syn["examples"].append((app.get("name", ""),
                                    list(app.get("synonyms") or [])[:8]))
    return report


def _fmt_meta(meta):
    label = meta.get("base_label", "")
    filters = meta.get("base_filter")
    filter_text = ",".join(str(value) for value in filters) if filters else "—"
    return "«%s» / %s" % (label, filter_text)


def write_base_report(report, path):
    lines = ["# Проверка баз и сборки предметов (v1.13)", ""]
    att = report["attunement"]
    lines += [
        "## 1. Настройка (attunement) по API",
        "",
        "Всего магических записей: %d. Расхождений «до → после»: %d "
        "(ложных настройки исправлено: %d, снято: %d)."
        % (att["compared"], att["diff"], att["false_to_true"],
           att["true_to_false"]),
        "",
        "### customization=True, но в описании нет слова «настрой» (%d)"
        % len(att["no_text"]),
        "",
    ]
    for name, item_id, book in att["no_text"]:
        lines.append("- %s (%s, %s)" % (name, item_id, book or "без книги"))
    lines += ["", "### Текст описания требует настройки, а API — нет (%d)"
              % len(att["text_no_api"]), ""]
    for name, item_id, book in att["text_no_api"]:
        lines.append("- %s (%s, %s)" % (name, item_id, book or "без книги"))

    lines += ["", "## 2. Варианты одного предмета из разных книг", ""]
    if not report["variants"]:
        lines.append("Групп вариантов не найдено.")
    for group in report["variants"]:
        lines.append("- Группа «%s»:" % group["key"])
        for decision in group["decisions"]:
            marker = "суффикс" if decision["suffixed"] else "без суффикса"
            lines.append("  - %s (%s, %s) — %s" % (
                decision["name"], decision["book"] or "без книги",
                decision["id"], marker))

    detail = report["detail"]
    lines += [
        "", "## 3. Сверка баз по detailType и special", "",
        "### detailType", "",
        "Карточек с detailType: %d. Расхождений до правки: %d, "
        "исправлено: %d, осталось: %d." % (
            detail["total"], detail["before_issues"], detail["fixed"],
            detail["after_issues"]), "",
    ]
    if not report.get("baseline_available", True):
        lines.append("Базовая версия data/items.json не найдена или уже "
                     "пересобрана — сравнение «до» недоступно.")
    for row in detail["rows"]:
        before = "; ".join(row["before"]) or "—"
        after = "; ".join(row["after"]) or "—"
        if row["skipped"]:
            lines.append("- %s (%s): оставлено вручную — %s. Было: %s; "
                         "сейчас: %s." % (row["name"], row["base"],
                                          row["skipped"], before, after))
        elif row["after"]:
            lines.append("- %s (%s): ОСТАЛОСЬ — %s" % (
                row["name"], row["base"], after))
        else:
            lines.append("- %s → база «%s»: исправлено (было: %s)."
                         % (row["name"], row["base"], before))

    special = report["special"]
    lines += [
        "", "### special (основа улучшения)", "",
        "Улучшений с данными API: %d, base_label заполнен у %d."
        % (special["modifier_count"], special["api_label"]), "",
        "Для special «любой/любое» base_label взят из type.name "
        "(«доспех»/«оружие»), остальные строки special сохранены как есть.",
        "",
        "Все улучшения (special → base_label / base_filter):", "",
    ]
    for item in special["all"]:
        filters = ",".join(str(value) for value in item["filters"]) or "—"
        lines.append("- %s (%s): type «%s», special «%s» → «%s» / %s."
                     % (item["name"], item["book"] or "без книги",
                        item["type"], item["special"] or "—",
                        item["label"], filters))
    lines += ["", "Отступления от ручных правил:", ""]
    lines.append("Контроль «Доспех моряка»: base_label «лёгкий, средний или "
                 "тяжёлый доспех», base_filter нет (любой доспех).")
    lines.append("«Убийца великанов»: special «любой меч или топор», но "
                 "тест test_concrete_base_filters_and_formulas требует "
                 "самостоятельный двуручный меч — улучшение не создаётся.")
    lines.append("Точные виды, которых нет в _base_kinds, сведены к ближайшему "
                 "виду: «рапира» → sword, «дубина»/«цеп» → club.")
    for deviation in special["deviations"]:
        lines.append("- %s (%s): special «%s», type «%s»; было %s, стало %s."
                     % (deviation["name"], deviation["book"] or "без книги",
                        deviation["special"], deviation["type"],
                        _fmt_meta(deviation["before"]),
                        _fmt_meta(deviation["after"])))
    for manual in special["kept_manual"]:
        lines.append("- %s (%s): special отсутствует, оставлено ручное правило %s."
                     % (manual["name"], manual["book"] or "без книги",
                        _fmt_meta(manual["meta"])))
    lines += ["", "Строки special без точного вида базы (base_filter пуст, "
              "base_label сохранён):", ""]
    for item in special["unexpressible"]:
        lines.append("- %s: «%s» → «%s»" % (
            item["name"], item["special"], item["label"]))
    if special["medium_as_heavy"]:
        lines += ["", "Средний доспех сведён к heavy_armor (medium_armor не "
                  "разобран):", ""]
        for item in special["medium_as_heavy"]:
            lines.append("- %s: «%s»" % (item["name"], item["special"]))

    rarity = report["rarity"]
    lines += [
        "", "### Редкость", "",
        "Совпадает с rarityRaw: да (кроме VARIES и UNKNOWN). "
        "VARIES: %d, UNKNOWN/пусто: %d, прочих расхождений: %d."
        % (rarity["varies"], rarity["unknown"], len(rarity["mismatch"])), "",
    ]
    for name, book, raw, mapped, real in rarity["mismatch"]:
        lines.append("- %s (%s): raw %s = «%s», в карточке «%s»."
                     % (name, book or "без книги", raw, mapped, real))

    syn = report["synonyms"]
    lines += [
        "", "## 4. Синонимы поиска", "",
        "Записей: %d, средняя длина: %.2f, минимум: %d, максимум: %d, "
        "меньше 5: %d." % (syn["records"], syn["average"], syn["minimum"],
                           syn["maximum"], syn["below_five"]), "",
        "Примеры:", "",
    ]
    for name, values in syn["examples"]:
        lines.append("- %s: %s" % (name, "; ".join(values)))
    if report["renamed"]:
        lines += ["", "## Страховочные переименования", ""]
        for old, new in report["renamed"]:
            lines.append("- %s → %s" % (old, new))
    lines.append("")
    with io.open(path, "w", encoding="utf-8", newline="\n") as handle:
        handle.write("\n".join(lines))


def main():
    legacy = load_legacy()
    old_items = {}
    baseline_available = False
    if os.path.exists(OUT_PATH):
        try:
            with io.open(OUT_PATH, encoding="utf-8") as handle:
                loaded = json.load(handle)
            # Новая база уже содержит synonyms/source — это не «до правки».
            baseline_available = bool(loaded) and not any(
                isinstance(item, dict) and "synonyms" in item and "source" in item
                for item in loaded)
            if baseline_available:
                old_items = {str(item.get("id", "")): item
                             for item in loaded if isinstance(item, dict)}
        except (OSError, ValueError):
            baseline_available = False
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

    variants = []
    records = dedupe_by_english(records)
    records = dedupe_records(records, variants)
    records = apply_weapon_rules(records)
    apply_api_base_rules(records)
    refine_item_types(records)
    apply_container_contents(records)
    apply_type_paths(records)
    renamed = ensure_unique_names(records)
    ensure_unique_ids(records)
    records.sort(key=lambda item: (SECTIONS.index(item["_section"]),
                                   item["_app"]["name"].lower()))

    if not records:
        raise SystemExit("нет записей: сначала выполните python -I tools/ttg_fetch.py")

    for record in records:
        app = record["_app"]
        app["synonyms"] = build_synonyms(app)

    report = collect_report(records, old_items, base_weapons, base_armors,
                            variants, renamed, baseline_available)

    output = []
    for record in records:
        app = record["_app"]
        for key in list(app.keys()):
            if key.startswith("_"):
                del app[key]
        source = app.pop("source_short", "")
        if source:
            app["source"] = source
        output.append(app)
    os.makedirs(os.path.dirname(OUT_PATH), exist_ok=True)
    with io.open(OUT_PATH, "w", encoding="utf-8", newline="\n") as handle:
        json.dump(output, handle, ensure_ascii=False, separators=(",", ":"))
        handle.write("\n")
    write_base_report(report, REPORT_PATH)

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
