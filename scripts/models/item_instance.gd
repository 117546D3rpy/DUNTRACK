class_name ItemInstance
extends RefCounted
## Экземпляр предмета в инвентаре. Отдельный от словаря: у него есть
## количество, заряды и состояние экипировки.

static var _sequence: int = 0

var id: String = ""
var name: String = ""
var db_id: String = ""
var category: String = "gear"
## Подробный тип предмета («лёгкий доспех», «воинское оружие», «кольцо»).
var item_type: String = ""
var rarity: Variant = null
var weight_lb: Variant = null
var count: int = 1
var price_cp: Variant = null
var description: String = ""
var formula: String = ""
var attunement: bool = false
var consumable: bool = false
var charges: Variant = null
var equipped: bool = false
## Настроен ли персонаж на предмет (отдельно от экипировки).
var attuned: bool = false
## Контейнер и его содержимое (сумка, набор, инструменты).
var container: bool = false
var fixed_weight: bool = false
var weight_includes_contents: bool = false
## Предмет уже учтён в весе контейнера (описанное содержимое набора).
var included_in_weight: bool = false
var contents: Array = []
## Базовый заклинательный фокус (кристалл, посох, палочка…) — цель для «фокуса +N».
var focus: bool = false
## Теги предмета (оружие, доспех, контейнеры…): карточка и фильтры словаря.
var tags: Array = []
var effects: Dictionary = {}
## Магический вариант +N (v1.10): 0 — обычный, 1–3 — улучшенный.
var magic_bonus: int = 0

const MAX_MAGIC_BONUS := 3


## Словарь тегов (порядок чипов в фильтрах словаря).
const TAG_VOCABULARY := ["Боеприпасы", "Метательное", "Воинское оружие",
		"Дальнобойное оружие", "Доспех", "Еда и напитки", "Ездовое животное",
		"Игровой набор", "Инструменты", "Инструменты ремесленников", "Контейнеры",
		"Лёгкий доспех", "Магическая фокусировка", "Муз. инструменты", "Наборы",
		"Огнестрельное оружие", "Одежда", "Оружие", "Осадное снаряжение",
		"Освещение", "Простое оружие", "Рукопашное оружие", "Священный символ",
		"Снаряжение", "Средний доспех", "Товары", "Транспорт (водный)",
		"Транспорт (воздушный)", "Транспорт (космический)", "Транспорт (наземный)",
		"Тяжёлый доспех", "Фокусировка друидов", "Щит", "Экзотическое оружие",
		"Яды и противоядия"]


static func new_id() -> String:
	_sequence += 1
	return "i%d_%d" % [Time.get_ticks_usec(), _sequence]


static func default_effects() -> Dictionary:
	return {
		"damage_dice": "",
		"damage_type": "",
		"weapon_stat": "",
		"attack_bonus": 0,
		"damage_bonus": 0,
		"ac_base": null,
		"dex_cap": null,
		"ac_bonus": 0,
		"dc_bonus": 0,
		"spell_attack_bonus": 0,
	}


## Упаковка «(20)» в конце названия: словарная запись означает 20 штук (§5).
## Разбираются только чистые числа: «Рационы (1 день)» остаётся как есть.
static func split_pack(raw_name: String) -> Dictionary:
	var name := raw_name.strip_edges()
	if not name.ends_with(")"):
		return {"name": name, "count": 1}
	var open_index := name.rfind("(")
	if open_index < 0:
		return {"name": name, "count": 1}
	var inner := name.substr(open_index + 1, name.length() - open_index - 2).strip_edges()
	if not inner.is_valid_int():
		return {"name": name, "count": 1}
	var pack := inner.to_int()
	if pack <= 1:
		return {"name": name, "count": 1}
	return {"name": name.substr(0, open_index).strip_edges(), "count": pack}


## Цена/вес упаковки пересчитываются на одну штуку, чтобы итог не менялся.
static func _per_unit(value: Variant, pack: int) -> Variant:
	if value == null or pack <= 1:
		return value
	return float(value) / float(pack)


static func from_db(db_item: Dictionary) -> ItemInstance:
	var item := ItemInstance.new()
	item.id = new_id()
	var pack := split_pack(str(db_item.get("name", "")))
	item.name = str(pack["name"])
	item.db_id = str(db_item.get("id", ""))
	item.category = str(db_item.get("category", "gear"))
	item.item_type = str(db_item.get("item_type", ""))
	item.rarity = db_item.get("rarity")
	item.count = int(pack["count"])
	item.weight_lb = _per_unit(db_item.get("weight_lb"), item.count)
	item.price_cp = _per_unit(db_item.get("price_cp"), item.count)
	item.description = str(db_item.get("description", ""))
	item.formula = str(db_item.get("formula", ""))
	item.attunement = bool(db_item.get("attunement", false))
	item.consumable = bool(db_item.get("consumable", false))
	item.focus = bool(db_item.get("focus", false))
	item.tags = _string_list(db_item.get("tags"))
	item.effects = _merged_effects(db_item.get("effects", {}))
	item.container = bool(db_item.get("container", false))
	item.fixed_weight = bool(db_item.get("fixed_weight", false))
	item.weight_includes_contents = bool(
			db_item.get("weight_includes_contents", false))
	## Заряды — только если словарь явно задаёт их максимум (жезлы, палочки).
	var charges_max: Variant = db_item.get("charges_max")
	if charges_max != null and int(charges_max) > 0:
		var maximum := int(charges_max)
		item.charges = {"cur": maximum, "max": maximum}
	return item


static func from_dict(data: Dictionary) -> ItemInstance:
	var item := ItemInstance.new()
	item.id = str(data.get("id", ""))
	if item.id.is_empty():
		item.id = new_id()
	item.name = str(data.get("name", ""))
	item.db_id = str(data.get("db_id", ""))
	item.category = str(data.get("category", "gear"))
	item.item_type = str(data.get("item_type", ""))
	item.rarity = data.get("rarity")
	item.weight_lb = data.get("weight_lb")
	item.count = maxi(0, int(data.get("count", 1)))
	item.price_cp = data.get("price_cp")
	item.description = str(data.get("description", ""))
	item.formula = str(data.get("formula", ""))
	item.attunement = bool(data.get("attunement", false))
	item.consumable = bool(data.get("consumable", false))
	item.focus = bool(data.get("focus", false))
	item.tags = _string_list(data.get("tags"))
	item.container = bool(data.get("container", false))
	item.fixed_weight = bool(data.get("fixed_weight", false))
	item.weight_includes_contents = bool(
			data.get("weight_includes_contents", false))
	item.included_in_weight = bool(data.get("included_in_weight", false))
	var raw_contents: Variant = data.get("contents")
	if raw_contents is Array:
		for raw in raw_contents:
			if raw is Dictionary:
				item.contents.append(ItemInstance.from_dict(raw))
	if not item.focus and not item.db_id.is_empty():
		item.focus = item.db_id in FOCUS_BASE_IDS
	var raw_charges: Variant = data.get("charges")
	if raw_charges is Dictionary:
		var max_charges := maxi(0, int(raw_charges.get("max", 0)))
		item.charges = {"cur": clampi(int(raw_charges.get("cur", max_charges)), 0, max_charges), "max": max_charges}
	else:
		item.charges = null
	## Миграция: раньше расходники получали искусственные заряды 1/1.
	## Одноразовый предмет считается количеством, а не зарядом.
	if item.consumable and item.charges is Dictionary \
			and int(item.charges.get("max", 0)) <= 1:
		item.charges = null
	item.equipped = bool(data.get("equipped", false))
	## Старые сохранения не знали отдельной настройки: считаем её
	## действующей у экипированных предметов с требованием настройки.
	if data.has("attuned"):
		item.attuned = bool(data.get("attuned", false))
	else:
		item.attuned = item.equipped and item.attunement
	item.effects = _merged_effects(data.get("effects", {}))
	item.magic_bonus = clampi(int(data.get("magic_bonus", 0)), 0, MAX_MAGIC_BONUS)
	item.sync_magic_bonus()
	## Миграция: предмет из словаря был добавлен старой версией как одна запись
	## «Стрелы (20)». Разбираем упаковку так же, как при новом добавлении.
	if item.count == 1 and not item.db_id.is_empty():
		var pack := split_pack(item.name)
		if int(pack["count"]) > 1:
			item.name = str(pack["name"])
			item.count = int(pack["count"])
			item.weight_lb = _per_unit(item.weight_lb, item.count)
			item.price_cp = _per_unit(item.price_cp, item.count)
	return item


static func _merged_effects(raw: Variant) -> Dictionary:
	var result := default_effects()
	if raw is Dictionary:
		for key in result.keys():
			if raw.has(key):
				result[key] = raw[key]
	return result


static func _string_list(raw: Variant) -> Array:
	var result: Array = []
	if raw is Array:
		for value in raw:
			var text := str(value).strip_edges()
			if not text.is_empty() and not result.has(text):
				result.append(text)
	return result


func to_dict() -> Dictionary:
	return {
		"id": id,
		"name": name,
		"db_id": db_id,
		"category": category,
		"item_type": item_type,
		"rarity": rarity,
		"weight_lb": weight_lb,
		"count": count,
		"price_cp": price_cp,
		"description": description,
		"formula": formula,
		"attunement": attunement,
		"consumable": consumable,
		"charges": charges,
		"equipped": equipped,
		"attuned": attuned,
		"container": container,
		"fixed_weight": fixed_weight,
		"weight_includes_contents": weight_includes_contents,
		"included_in_weight": included_in_weight,
		"contents": _contents_to_dict(),
		"focus": focus,
		"tags": tags.duplicate(),
		"effects": effects.duplicate(true),
		"magic_bonus": magic_bonus,
	}


func is_weapon() -> bool:
	if category == "weapon":
		return true
	if str(effects.get("damage_dice", "")) != "":
		return true
	return int(effects.get("attack_bonus", 0)) != 0


func is_focus() -> bool:
	return focus


func has_tag(tag: String) -> bool:
	return tags.has(tag)


func total_weight() -> float:
	if weight_lb == null:
		return 0.0
	return float(weight_lb) * maxi(0, count)


## Вес в инвентаре: содержимое вложено; «включает содержимое» и сумка
## хранения сохраняют собственный вес, обычный контейнер тяжелеет.
func inventory_weight() -> float:
	var total := total_weight()
	if not container:
		return total
	if fixed_weight:
		return total
	if weight_includes_contents:
		return total + extra_contents_weight()
	for child in contents:
		if child is ItemInstance:
			total += (child as ItemInstance).inventory_weight()
	return total


## Вес того, что добавлено сверх описанного содержимого набора.
func extra_contents_weight() -> float:
	var total := 0.0
	for child in contents:
		if not (child is ItemInstance):
			continue
		var item := child as ItemInstance
		if item.included_in_weight:
			total += item.extra_contents_weight()
		else:
			total += item.inventory_weight()
	return total


func contents_weight() -> float:
	var total := 0.0
	for child in contents:
		if child is ItemInstance:
			total += (child as ItemInstance).inventory_weight()
	return total


func has_contents() -> bool:
	return not contents.is_empty()


func _contents_to_dict() -> Array:
	var result: Array = []
	for child in contents:
		if child is ItemInstance:
			result.append((child as ItemInstance).to_dict())
	return result


func has_charges() -> bool:
	return charges is Dictionary and int(charges.get("max", 0)) > 0


## Расходник со счётчиком количества (§5): боеприпасы и одноразовые предметы.
func is_counted() -> bool:
	return category == "ammo" or consumable


func charges_text() -> String:
	if not has_charges():
		return ""
	return "%d/%d" % [int(charges.get("cur", 0)), int(charges.get("max", 0))]


func adjust_charge(delta: int) -> void:
	if not has_charges():
		return
	var max_charges := int(charges.get("max", 0))
	charges["cur"] = clampi(int(charges.get("cur", 0)) + delta, 0, max_charges)


## Точный ввод зарядов долгим нажатием (§5): кламп 0..max.
func set_charge(value: int) -> void:
	if not has_charges():
		return
	var max_charges := int(charges.get("max", 0))
	charges["cur"] = clampi(value, 0, max_charges)


func copy_params_from(db_item: Dictionary) -> void:
	## «Взять параметры из»: описание, формула, настройка, вес, цена, эффекты.
	description = str(db_item.get("description", ""))
	formula = str(db_item.get("formula", ""))
	attunement = bool(db_item.get("attunement", false))
	weight_lb = db_item.get("weight_lb")
	price_cp = db_item.get("price_cp")
	category = str(db_item.get("category", category))
	item_type = str(db_item.get("item_type", ""))
	focus = bool(db_item.get("focus", false))
	tags = _string_list(db_item.get("tags"))
	effects = _merged_effects(db_item.get("effects", {}))
	magic_bonus = 0


# --- Магический вариант +N (v1.10) -----------------------------------------

## Поддерживает ли предмет выбор «+1 / +2 / +3».
func magic_bonus_target() -> String:
	if category == "ammo":
		return ""
	if focus:
		return "focus"
	if category == "shield":
		return "shield"
	if category == "armor" or effects.get("ac_base") != null:
		return "armor"
	if category == "weapon" or is_weapon():
		return "weapon"
	return ""


func supports_magic_bonus() -> bool:
	return not magic_bonus_target().is_empty()


## Вариант +N доступен всем базовым категориям и фокусам, в том числе
## после именованного улучшения.
func can_select_magic_bonus() -> bool:
	return supports_magic_bonus()


## Привести magic_bonus к числу из имени (после загрузки/именованного улучшения).
func sync_magic_bonus() -> void:
	magic_bonus = numeric_bonus_in_name(name) if supports_magic_bonus() else 0


static func numeric_bonus_in_name(value: String) -> int:
	for part in value.split(" ", false):
		var token := part.strip_edges().trim_prefix("(").trim_suffix(")")
		if not token.begins_with("+"):
			continue
		var number_text := token.substr(1)
		if number_text.is_valid_int():
			var number := number_text.to_int()
			if number >= 1 and number <= MAX_MAGIC_BONUS:
				return number
	return 0


static func bonus_from_name(value: String) -> int:
	return numeric_bonus_in_name(value)


## Убрать существующий «+N» из имени, сохранив метку в скобках.
static func _strip_numeric_variant(value: String) -> String:
	var parts := value.split(" ", false)
	var kept: Array = []
	var removed := false
	for part in parts:
		if not removed and part.begins_with("+") and part.substr(1).is_valid_int():
			removed = true
			continue
		kept.append(part)
	return " ".join(kept)


static func _variant_name(value: String, level: int) -> String:
	var core := _strip_numeric_variant(value)
	if level <= 0:
		return core
	var suffix := " +%d" % clampi(level, 0, MAX_MAGIC_BONUS)
	if core.ends_with(")"):
		var bracket := core.rfind(" (")
		if bracket > 0:
			return core.substr(0, bracket) + suffix + core.substr(bracket)
	return core + suffix


## Выбрать вариант +N. Бонус накладывается слоем поверх текущих эффектов:
## +1 → +2 прибавляет ровно 1, +2 → +1 снимает 1, «—» убирает бонус.
## Именованные улучшения в имени и эффектах сохраняются.
func set_magic_bonus(level: int) -> void:
	var next := clampi(level, 0, MAX_MAGIC_BONUS)
	var delta := next - magic_bonus
	var target := magic_bonus_target()
	if delta == 0:
		## Имя могли переписать вручную — возвращаем суффикс варианта.
		if magic_bonus > 0:
			var same_core := _strip_numeric_variant(name)
			if target == "armor" and same_core.to_lower() in ARMOR_ADJECTIVES:
				same_core += " доспех"
			name = _variant_name(same_core, magic_bonus)
		return
	magic_bonus = next
	var core := _strip_numeric_variant(name)
	if target == "armor" and core.to_lower() in ARMOR_ADJECTIVES:
		core += " доспех"
	name = _variant_name(core, next)
	if target == "weapon":
		effects["attack_bonus"] = int(effects.get("attack_bonus", 0)) + delta
		effects["damage_bonus"] = int(effects.get("damage_bonus", 0)) + delta
	elif target == "armor" or target == "shield":
		effects["ac_bonus"] = int(effects.get("ac_bonus", 0)) + delta
	elif target == "focus":
		effects["spell_attack_bonus"] = int(effects.get("spell_attack_bonus", 0)) + delta


# --- Модификаторы «+N» и «жестокое оружие» (v1.5) ---------------------------

const WEAPON_WORDS := ["меч", "рапир", "сабл", "топор", "молот", "булав", "копь",
		"копьё", "лук", "арбалет", "кинжал", "палиц", "клинок", "алебард",
		"секир", "гарпун", "пращ", "дубин", "шпаг", "тесак", "дротик", "цест"]
const ARMOR_WORDS := ["доспех", "кольчуг", "латы", "нагрудник", "кирас", "полулат",
		"кожаный", "чешуйчат", "панцир", "бригантин", "рубаха"]
## Названия доспехов-прилагательных: при слиянии добавляем слово «доспех».
const ARMOR_ADJECTIVES := ["чешуйчатый", "колечный"]
## Базовые фокусы словаря — для миграции старых сейвов без поля focus.
const FOCUS_BASE_IDS := ["kristall", "shar", "zhezl", "posokh", "palochka",
		"vetochka_omely", "totem", "derevyannyy_posokh", "tisovaya_palochka",
		"amulet", "relikvariy"]


## Метаданные модификатора из словаря (§5): цель, бонус, «жестокость».
static func modifier_of(db_item: Dictionary) -> Dictionary:
	var raw: Variant = db_item.get("modifier")
	return raw if raw is Dictionary else {}


static func _name_has_any(value: String, words: Array) -> bool:
	var lower := value.to_lower()
	for word in words:
		if lower.contains(str(word)):
			return true
	return false


## Отдельное слово в названии: «щит» есть, «защиты» — нет.
static func _name_has_word(value: String, word: String) -> bool:
	for part in value.to_lower().split(" ", false):
		var token := part.strip_edges().trim_prefix("(").trim_suffix(")")
		if token == word:
			return true
	return false


## Виды баз, на которые можно накладывать улучшение с base_filter.
static func _base_kinds(base_name: String, tags: Array) -> Array:
	var low := base_name.to_lower().replace("ё", "е")
	var kinds: Array = []
	var words := {
		"sword": ["меч", "клинок", "рапир", "шпаг", "сабл", "скимитар", "катан",
				"палаш", "тесак", "ятаган"],
		"axe": ["топор", "секир"],
		"fist": ["кастет", "катар", "когт"],
		"club": ["дубин", "палиц", "булав", "молот", "посох", "цеп"],
		"bow": ["лук"],
		"crossbow": ["арбалет"],
	}
	for kind in words.keys():
		for word in words[kind]:
			if low.contains(str(word)):
				kinds.append(kind)
				break
	if tags.has("Тяжёлый доспех"):
		kinds.append("heavy_armor")
	if tags.has("Средний доспех"):
		kinds.append("medium_armor")
	if low.contains("шкур"):
		kinds.append("hide_armor")
	if tags.has("Священный символ"):
		kinds.append("cleric_focus")
	return kinds


static func _base_filter_allows(modifier: Dictionary, base_name: String,
		tags: Array) -> bool:
	var raw: Variant = modifier.get("base_filter")
	if raw == null:
		return true
	var filters: Array = raw if raw is Array else [raw]
	if filters.is_empty():
		return true
	var kinds := _base_kinds(base_name, tags)
	## Исключение из правил базы: например, адамант без шкурного доспеха.
	var excluded: Variant = modifier.get("base_exclude")
	if excluded is Array:
		for kind in excluded:
			if kinds.has(str(kind)):
				return false
	for kind in filters:
		if kinds.has(str(kind)):
			return true
	return false


## Подходит ли базовый предмет под модификатор (оружие/доспех/фокус/боеприпасы).
static func modifier_accepts(modifier: Dictionary, base: ItemInstance) -> bool:
	if base == null or base.category == "magic":
		return false
	if not _base_filter_allows(modifier, base.name, base.tags):
		return false
	match str(modifier.get("target", "")):
		"weapon":
			return base.category == "weapon" or base.is_weapon() \
					or _name_has_any(base.name, WEAPON_WORDS)
		"armor":
			return base.category == "armor" \
					or int(base.effects.get("ac_bonus", 0)) != 0 \
					or base.effects.get("ac_base") != null \
					or _name_has_any(base.name, ARMOR_WORDS)
		"ammo":
			return base.category == "ammo"
		"focus":
			return base.focus
		"shield":
			return base.category == "shield" or _name_has_word(base.name, "щит")
	return false


## То же для записи словаря — без создания экземпляра предмета.
static func modifier_accepts_db(modifier: Dictionary, entry: Dictionary) -> bool:
	var category := str(entry.get("category", ""))
	## Основой может быть только немагическая база, не другой артефакт.
	if category == "magic":
		return false
	var tags: Array = entry.get("tags") if entry.get("tags") is Array else []
	if not _base_filter_allows(modifier, str(entry.get("name", "")), tags):
		return false
	match str(modifier.get("target", "")):
		"weapon":
			return category == "weapon"
		"armor":
			return category == "armor"
		"ammo":
			return category == "ammo"
		"focus":
			return bool(entry.get("focus", false))
		"shield":
			return category == "shield"
	return false


## Значение бонуса, уже записанное в предмете для этой цели.
static func _effect_bonus(item: ItemInstance, target: String) -> int:
	match target:
		"weapon", "ammo":
			return maxi(int(item.effects.get("attack_bonus", 0)),
					int(item.effects.get("damage_bonus", 0)))
		"armor":
			return int(item.effects.get("ac_bonus", 0))
		"shield":
			## У щита уже есть собственный +2 к КД; улучшение считается сверх него.
			return maxi(0, int(item.effects.get("ac_bonus", 0)) - 2)
		"focus":
			return int(item.effects.get("spell_attack_bonus", 0))
	return 0


static func _strip_bonus_suffix(value: String) -> String:
	var trimmed := value.strip_edges()
	var plus := trimmed.rfind(" +")
	if plus < 0:
		return trimmed
	var tail := trimmed.substr(plus + 2).strip_edges()
	if not tail.is_valid_int():
		return trimmed
	return trimmed.substr(0, plus).strip_edges()


static func _lower_first(value: String) -> String:
	if value.is_empty():
		return value
	return value.substr(0, 1).to_lower() + value.substr(1)


## Форма прилагательного по роду последнего слова основы.
static func _last_word(core: String) -> String:
	var parts := core.strip_edges().split(" ", false)
	if parts.is_empty():
		return ""
	return str(parts[parts.size() - 1]).to_lower()


static func _prefix_form(core: String, forms: Dictionary) -> String:
	var last := _last_word(core)
	if last.ends_with("ы") or last.ends_with("и"):
		return str(forms.get("pl", forms.get("m", "")))
	if last.ends_with("а") or last.ends_with("я"):
		return str(forms.get("f", forms.get("m", "")))
	if last.ends_with("о") or last.ends_with("е") or last.ends_with("ё"):
		return str(forms.get("n", forms.get("m", "")))
	return str(forms.get("m", ""))


static func _vicious_prefix(base_name: String) -> String:
	var core := _strip_bonus_suffix(base_name)
	var last := _last_word(core)
	if last.ends_with("а") or last.ends_with("я"):
		return "Жестокая"
	if last.ends_with("о") or last.ends_with("е") or last.ends_with("ё"):
		return "Жестокое"
	return "Жестокий"


## Наложить модификатор на предмет: имя, эффекты, описание, формула.
func apply_modifier(modifier: Dictionary, source: Dictionary = {}) -> void:
	if not modifier_accepts(modifier, self):
		return
	## Масса собранного предмета: улучшение не добавляет вес — берётся
	## наибольшая из масс базы и улучшения (v1.12).
	_merge_weight_from(source)
	if not source.is_empty() and bool(source.get("attunement", false)):
		attunement = true
	if bool(modifier.get("vicious", false)):
		_apply_vicious(source)
		return
	var target := str(modifier.get("target", ""))
	var bonus := int(modifier.get("bonus", 0))
	var label := str(modifier.get("label", "")).strip_edges()
	if bonus <= 0 and not (modifier.get("prefix_forms") is Dictionary) \
			and str(modifier.get("suffix", "")).strip_edges().is_empty() \
			and label.is_empty():
		return
	var core := _strip_bonus_suffix(name)
	if target == "armor" and core.to_lower() in ARMOR_ADJECTIVES:
		core += " доспех"
	var bonus_suffix := name.substr(_strip_bonus_suffix(name).length())
	var extra := str(modifier.get("suffix", "")).strip_edges()
	var suffix_text := ""
	if not extra.is_empty() and not core.to_lower().ends_with(extra.to_lower()):
		suffix_text = " " + extra
	var bonus_text := ""
	if bonus > 0:
		var effective := maxi(bonus, _effect_bonus(self, target))
		match target:
			"weapon", "ammo":
				effects["attack_bonus"] = effective
				effects["damage_bonus"] = effective
			"armor":
				effects["ac_bonus"] = effective
			"shield":
				## Базовый щит даёт +2; магический бонус добавляется к нему.
				effects["ac_bonus"] = 2 + effective
			"focus":
				effects["spell_attack_bonus"] = effective
		bonus_text = " +%d" % effective
		## Новый бонус заменяет старый, а не добавляется к нему.
		bonus_suffix = ""
	## Заряды улучшения (молот грома и т.п.) переходят к собранному предмету.
	if charges == null and not source.is_empty():
		var source_charges: Variant = source.get("charges_max")
		if source_charges != null and int(source_charges) > 0:
			charges = {"cur": int(source_charges), "max": int(source_charges)}
	var forms: Variant = modifier.get("prefix_forms")
	if not label.is_empty():
		name = core + bonus_text + suffix_text + " (" + label + ")" + bonus_suffix
	elif forms is Dictionary:
		var form := _prefix_form(core, forms)
		if not core.to_lower().begins_with(form.to_lower()):
			name = form + " " + _lower_first(core) + suffix_text + bonus_text + bonus_suffix
		elif not suffix_text.is_empty() or not bonus_text.is_empty():
			name = core + suffix_text + bonus_text + bonus_suffix
	else:
		name = core + suffix_text + bonus_text + bonus_suffix
	if rarity == null:
		rarity = source.get("rarity")
	_append_description(str(source.get("description", "")))
	_append_formula(str(source.get("formula", "")))


func _apply_vicious(source: Dictionary) -> void:
	_merge_weight_from(source)
	var core := _strip_bonus_suffix(name)
	if not core.to_lower().begins_with("жесток"):
		var suffix := name.substr(core.length())
		var lower := core.substr(0, 1).to_lower() + core.substr(1)
		name = _vicious_prefix(core) + " " + lower + suffix
	if rarity == null:
		rarity = source.get("rarity")
	_append_description(str(source.get("description", "")))
	_append_formula(str(source.get("formula", "")))


## Масса улучшения не прибавляется к базе: собранный предмет весит
## столько, сколько тяжелее — база или улучшение.
func _merge_weight_from(source: Dictionary) -> void:
	var source_weight: Variant = source.get("weight_lb")
	if source_weight == null:
		return
	if weight_lb == null or float(source_weight) > float(weight_lb):
		weight_lb = source_weight


func _append_description(text: String) -> void:
	var clean := text.strip_edges()
	if clean.is_empty() or description.contains(clean):
		return
	if description.strip_edges().is_empty():
		description = clean
	else:
		description = description.strip_edges() + "\n" + clean


func _append_formula(text: String) -> void:
	var clean := text.strip_edges()
	if clean.is_empty() or formula.contains(clean):
		return
	if formula.strip_edges().is_empty():
		formula = clean
	else:
		formula = formula.strip_edges() + ", " + clean
