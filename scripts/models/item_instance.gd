class_name ItemInstance
extends RefCounted
## Экземпляр предмета в инвентаре. Отдельный от словаря: у него есть
## количество, заряды и состояние экипировки.

static var _sequence: int = 0

var id: String = ""
var name: String = ""
var db_id: String = ""
var category: String = "gear"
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
## Базовый заклинательный фокус (кристалл, посох, палочка…) — цель для «фокуса +N».
var focus: bool = false
## Теги предмета (оружие, доспех, контейнеры…): карточка и фильтры словаря.
var tags: Array = []
var effects: Dictionary = {}
## Магический вариант +N (v1.10): 0 — обычный, 1–3 — улучшенный.
## base_* хранят исходные имя/эффекты, чтобы при смене варианта не суммировать.
var magic_bonus: int = 0
var base_name: String = ""
var base_effects: Dictionary = {}

const MAX_MAGIC_BONUS := 3


## Словарь тегов (порядок чипов в фильтрах словаря).
const TAG_VOCABULARY := ["Боеприпасы", "Бросаемое", "Воинское оружие",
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
	item.effects = _merged_effects(data.get("effects", {}))
	item.magic_bonus = clampi(int(data.get("magic_bonus", 0)), 0, MAX_MAGIC_BONUS)
	item.base_name = str(data.get("base_name", ""))
	var raw_base: Variant = data.get("base_effects")
	if raw_base is Dictionary and not (raw_base as Dictionary).is_empty():
		item.base_effects = _merged_effects(raw_base)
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
		"focus": focus,
		"tags": tags.duplicate(),
		"effects": effects.duplicate(true),
		"magic_bonus": magic_bonus,
		"base_name": base_name,
		"base_effects": base_effects.duplicate(true),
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
	focus = bool(db_item.get("focus", false))
	tags = _string_list(db_item.get("tags"))
	effects = _merged_effects(db_item.get("effects", {}))
	magic_bonus = 0
	base_name = ""
	base_effects = {}


# --- Магический вариант +N (v1.10) -----------------------------------------

## Поддерживает ли предмет выбор «+1 / +2 / +3».
func supports_magic_bonus() -> bool:
	if category in ["weapon", "armor", "shield"]:
		return true
	return focus


## Можно ли менять вариант: обычный предмет, свой предмет или уже выбранный +N.
## Именованные улучшения/старые «+N»-предметы сюда не попадают.
func can_select_magic_bonus() -> bool:
	if not supports_magic_bonus():
		return false
	if magic_bonus > 0:
		return not base_name.is_empty() and name == _variant_name(base_name, magic_bonus)
	if bonus_from_name(name) > 0:
		return false
	return base_name.is_empty() or name == base_name


static func bonus_from_name(value: String) -> int:
	var trimmed := value.strip_edges()
	var plus := trimmed.rfind(" +")
	if plus < 0:
		return 0
	var tail := trimmed.substr(plus + 2).strip_edges()
	if not tail.is_valid_int():
		return 0
	return clampi(tail.to_int(), 0, MAX_MAGIC_BONUS)


static func _variant_name(value: String, level: int) -> String:
	var core := _strip_bonus_suffix(value)
	if level <= 0:
		return core
	return core + " +%d" % clampi(level, 0, MAX_MAGIC_BONUS)


## Выбрать вариант +N. При смене варианта берётся исходное имя/эффекты,
## поэтому +1 → +2 → +3 заменяет бонус, а не суммирует.
func set_magic_bonus(level: int, base_entry: Dictionary = {}) -> void:
	var next := clampi(level, 0, MAX_MAGIC_BONUS)
	if next == magic_bonus:
		return
	if base_name.is_empty():
		if not base_entry.is_empty():
			base_name = _normalized_base_name(str(base_entry.get("name", name)))
			base_effects = _merged_effects(base_entry.get("effects", {}))
		else:
			base_name = _normalized_base_name(name)
			base_effects = effects.duplicate(true)
	var restore_name := base_name if not base_name.is_empty() else name
	var restore_effects: Dictionary = base_effects.duplicate(true) \
			if not base_effects.is_empty() else effects.duplicate(true)
	magic_bonus = next
	name = restore_name
	effects = restore_effects
	if next <= 0:
		return
	name = _variant_name(restore_name, next)
	if category == "weapon":
		effects["attack_bonus"] = int(effects.get("attack_bonus", 0)) + next
		effects["damage_bonus"] = int(effects.get("damage_bonus", 0)) + next
	elif category in ["armor", "shield"]:
		effects["ac_bonus"] = int(effects.get("ac_bonus", 0)) + next
	if focus:
		effects["spell_attack_bonus"] = int(effects.get("spell_attack_bonus", 0)) + next


## «Чешуйчатый» — прилагательное; в варианте пишем «Чешуйчатый доспех +N».
func _normalized_base_name(value: String) -> String:
	var base := value.strip_edges()
	if category == "armor" and base.to_lower() in ARMOR_ADJECTIVES:
		base += " доспех"
	return base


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


## Подходит ли базовый предмет под модификатор (оружие/доспех/фокус/боеприпасы).
static func modifier_accepts(modifier: Dictionary, base: ItemInstance) -> bool:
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
	var core := _strip_bonus_suffix(name)
	if not core.to_lower().begins_with("жесток"):
		var suffix := name.substr(core.length())
		var lower := core.substr(0, 1).to_lower() + core.substr(1)
		name = _vicious_prefix(core) + " " + lower + suffix
	if rarity == null:
		rarity = source.get("rarity")
	_append_description(str(source.get("description", "")))
	_append_formula(str(source.get("formula", "")))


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
