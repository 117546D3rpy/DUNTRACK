class_name Rules
extends RefCounted
## Вся математика D&D 5e приложения. Функции статические, состояние
## персонажа не хранится — только кэш таблиц из data/.

const SIZE_MULTIPLIERS := {
	"tiny": 0.5,
	"small": 1.0,
	"medium": 1.0,
	"large": 2.0,
	"huge": 4.0,
	"gargantuan": 8.0,
}

const SIZE_NAMES := {
	"tiny": "Крошечный",
	"small": "Маленький",
	"medium": "Средний",
	"large": "Крупный",
	"huge": "Огромный",
	"gargantuan": "Громадный",
}

const STAT_NAMES := {
	"str": "Сила",
	"dex": "Ловкость",
	"con": "Телосложение",
	"int": "Интеллект",
	"wis": "Мудрость",
	"cha": "Харизма",
}

const FULL_CASTERS := ["bard", "cleric", "druid", "sorcerer", "wizard"]
const HALF_CASTERS := ["paladin", "ranger", "artificer"]
const PACT_CASTER := "warlock"

## Кости хитов классов, §8.13.
const CLASS_HIT_DIE := {
	"barbarian": "d12",
	"bard": "d8",
	"wizard": "d6",
	"cleric": "d8",
	"druid": "d8",
	"fighter": "d10",
	"monk": "d8",
	"paladin": "d10",
	"ranger": "d10",
	"artificer": "d8",
	"rogue": "d8",
	"sorcerer": "d6",
	"warlock": "d8",
}
const HIT_DIE_KEYS := ["d6", "d8", "d10", "d12"]

const CURRENCY_NAMES := {
	"pp": "пм",
	"gp": "зм",
	"ep": "эм",
	"sp": "см",
	"cp": "мм",
}
## Курс в медяках (SRD): 1 пм = 10 зм, 1 зм = 10 см, 1 эм = 5 см, 1 см = 10 мм.
const CURRENCY_RATES := {
	"pp": 1000,
	"gp": 100,
	"ep": 50,
	"sp": 10,
	"cp": 1,
}


## Сколько целевых монет даст amount исходных. Только целые целевые монеты:
## 15 зм в платину дают 0 (1,5 пм не существует), а не 1 и не 2.
static func exchange_amount(amount: int, from_currency: String,
		to_currency: String) -> int:
	var from_rate := int(CURRENCY_RATES.get(from_currency, 0))
	var to_rate := int(CURRENCY_RATES.get(to_currency, 0))
	if amount <= 0 or from_rate <= 0 or to_rate <= 0:
		return 0
	var total := amount * from_rate
	if total % to_rate != 0:
		return 0
	return total / to_rate


## Сколько исходных монет нужно списать за produced целевых.
static func exchange_cost(produced: int, from_currency: String,
		to_currency: String) -> int:
	return exchange_amount(produced, to_currency, from_currency)


## Шаг кнопок «−/+» в поле результата: сколько даёт одна единица исходной
## валюты, но не меньше единицы.
static func exchange_step(from_currency: String, to_currency: String) -> int:
	return maxi(1, exchange_amount(1, from_currency, to_currency))

static var _classes_cache: Dictionary = {}
static var _slots_cache: Array = []


# --- Модификаторы и мастерство ---------------------------------------------

static func modifier(score: int) -> int:
	return floori((float(score) - 10.0) / 2.0)


static func proficiency(level: int) -> int:
	var clamped := clampi(level, 1, 20)
	return 2 + (clamped - 1) / 4


static func total_level(classes: Dictionary) -> int:
	var total := 0
	for value in classes.values():
		total += int(value)
	return clampi(total, 0, 20)


# --- Заклинатели и ячейки ---------------------------------------------------

static func caster_level(classes: Dictionary, third_caster: Dictionary = {}) -> int:
	var full := 0
	for class_id in FULL_CASTERS:
		full += int(classes.get(class_id, 0))
	var half := 0
	for class_id in HALF_CASTERS:
		half += int(classes.get(class_id, 0))
	var third := int(third_caster.get("eldritch_knight", 0))
	third += int(third_caster.get("arcane_trickster", 0))
	return clampi(full + half / 2 + third / 3, 0, 20)


static func slots_table() -> Array:
	if _slots_cache.is_empty():
		var parsed: Variant = _read_json("res://data/spell_slots.json")
		if parsed is Dictionary:
			var slots: Variant = parsed.get("slots", [])
			if slots is Array:
				_slots_cache = slots
	return _slots_cache


static func spell_slots_for_caster_level(level: int) -> Array:
	var empty := [0, 0, 0, 0, 0, 0, 0, 0, 0]
	var table := slots_table()
	var clamped := clampi(level, 0, 20)
	if clamped <= 0 or table.size() < clamped:
		return empty
	var row: Variant = table[clamped - 1]
	if not (row is Array):
		return empty
	var result: Array = []
	for index in 9:
		result.append(int(row[index]) if index < row.size() else 0)
	return result


static func spell_slots(classes: Dictionary, third_caster: Dictionary = {}) -> Array:
	return spell_slots_for_caster_level(caster_level(classes, third_caster))


static func hit_dice_max(classes: Dictionary) -> Dictionary:
	## Максимум костей по размеру = сумма уровней классов с этой костью.
	var result := {"d6": 0, "d8": 0, "d10": 0, "d12": 0}
	for class_id in classes.keys():
		var level := int(classes[class_id])
		if level <= 0:
			continue
		var die := str(CLASS_HIT_DIE.get(str(class_id), ""))
		if result.has(die):
			result[die] = int(result[die]) + level
	return result


static func hit_dice_total(classes: Dictionary) -> int:
	var total := 0
	for value in hit_dice_max(classes).values():
		total += int(value)
	return total


static func pact_magic(warlock_level: int) -> Dictionary:
	var level := clampi(warlock_level, 0, 20)
	if level <= 0:
		return {"level": 0, "count": 0}
	var slot_level := mini(5, ceili(level / 2.0))
	var count := 1
	if level >= 17:
		count = 4
	elif level >= 11:
		count = 3
	elif level >= 2:
		count = 2
	return {"level": slot_level, "count": count}


# --- Боевые производные -----------------------------------------------------

static func magic_stat(character: CharacterState) -> String:
	if character.cast_stat in ["int", "wis", "cha"]:
		return character.cast_stat
	for class_id in classes_order():
		if character.class_level(class_id) > 0:
			var info := class_info(class_id)
			var caster := str(info.get("caster", "none"))
			if caster in ["full", "half", "pact"]:
				return str(info.get("cast_stat", ""))
	return ""


static func armor_class(character: CharacterState, items: Array) -> int:
	var dex := modifier(character.stat("dex"))
	var has_armor := false
	var best_armor := 0
	var has_shield := false
	var extra := 0
	for item in items:
		if not (item is ItemInstance) or not item.equipped:
			continue
		if item.category == "shield":
			has_shield = true
			## Базовые +2 щита учтены отдельной строкой; здесь только
			## магический бонус поверх них (2 + N → extra = N).
			extra += maxi(0, int(item.effects.get("ac_bonus", 0)) - 2)
			continue
		if item.category == "armor" or item.has_tag("Доспех"):
			var base: Variant = item.effects.get("ac_base")
			if base == null:
				continue
			has_armor = true
			var cap: Variant = item.effects.get("dex_cap")
			var dex_part := dex if cap == null else mini(dex, int(cap))
			best_armor = maxi(best_armor, int(base) + dex_part
					+ int(item.effects.get("ac_bonus", 0)))
			continue
		extra += int(item.effects.get("ac_bonus", 0))

	var result := 0
	if has_armor:
		result = best_armor
	else:
		result = 10 + dex
		if character.class_level("barbarian") > 0:
			result = maxi(result, 10 + dex + modifier(character.stat("con")))
		if character.class_level("monk") > 0:
			result = maxi(result, 10 + dex + modifier(character.stat("wis")))
	if has_shield:
		result += 2
	result += extra
	return result


static func spell_dc(character: CharacterState, items: Array) -> int:
	var stat := magic_stat(character)
	if stat.is_empty():
		return 0
	var total := 8 + proficiency(total_level(character.classes))
	total += modifier(character.stat(stat))
	for item in items:
		if item is ItemInstance and item.equipped:
			total += int(item.effects.get("dc_bonus", 0))
	return total


## Атака заклинанием: мастерство + характеристика + бонусы фокусов (+1/+2).
static func spell_attack(character: CharacterState, items: Array) -> int:
	var stat := magic_stat(character)
	if stat.is_empty():
		return 0
	var total := proficiency(total_level(character.classes))
	total += modifier(character.stat(stat))
	for item in items:
		if item is ItemInstance and item.equipped:
			total += int(item.effects.get("spell_attack_bonus", 0))
	return total


static func weapon_stat_modifier(item: ItemInstance, character: CharacterState) -> int:
	var stat_key := str(item.effects.get("weapon_stat", "str"))
	var strength := modifier(character.stat("str"))
	var dexterity := modifier(character.stat("dex"))
	if stat_key == "finesse":
		return maxi(strength, dexterity)
	if stat_key == "dex":
		return dexterity
	return strength


static func weapon_attack(item: ItemInstance, character: CharacterState) -> int:
	var total := proficiency(total_level(character.classes))
	total += weapon_stat_modifier(item, character)
	total += int(item.effects.get("attack_bonus", 0))
	return total


static func weapon_damage_text(item: ItemInstance, character: CharacterState) -> String:
	var bonus := weapon_stat_modifier(item, character) + int(item.effects.get("damage_bonus", 0))
	var dice := str(item.effects.get("damage_dice", ""))
	if dice.is_empty():
		return signed_number(bonus)
	return dice + signed_number(bonus)


static func signed_number(value: int) -> String:
	if value >= 0:
		return "+%d" % value
	return "%d" % value


# --- Здоровье: разряды рельсы HP ---------------------------------------------

## Максимумы трёх рельс HP (сотни, десятки, единицы) под hp_max.
## 0 означает, что разряд не нужен и рельса скрывается.
static func hp_digit_maxes(hp_max: int) -> Array:
	var maximum := clampi(hp_max, 1, 999)
	var hundreds := 0
	var tens := 0
	var units := 9
	if maximum >= 100:
		hundreds = maximum / 100
		tens = 9
		units = 9
	elif maximum >= 10:
		tens = maximum / 10
		units = 9
	else:
		units = maximum
	return [hundreds, tens, units]


# --- Точный ввод и вибрация (v1.3, §5/§6) -----------------------------------

## Нормализация точного ввода: оставить только цифры, пусто = 0,
## результат клампится в [lo, hi]. Чистая функция, тестируется.
static func normalize_count(text: String, lo: int, hi: int) -> int:
	var low := mini(lo, hi)
	var high := maxi(lo, hi)
	var digits := ""
	for index in text.length():
		var code := text.unicode_at(index)
		if code < 48 or code > 57:
			continue
		digits += text[index]
		if digits.length() >= 9:
			break
	if digits.is_empty():
		return clampi(0, low, high)
	var value := 0
	for index in digits.length():
		value = value * 10 + (digits.unicode_at(index) - 48)
		if value >= high:
			return high
	return clampi(value, low, high)


## Длительность вибрации на смену лунки: сила 0–100 × 2 мс (0 — выключено).
## Шаг силы 5 → шаг вибрации 10 мс; дефолт 40 → 80 мс, как раньше при силе 2.
static func vibration_ms(strength: float) -> int:
	return roundi(maxf(0.0, strength) * 2.0)


# --- Вес и настройки --------------------------------------------------------

static func carry_capacity(character: CharacterState) -> float:
	if character.carry_override != null:
		return float(character.carry_override)
	var multiplier := float(SIZE_MULTIPLIERS.get(character.size, 1.0))
	return 15.0 * character.stat("str") * multiplier


static func attunement_allowed(attunement_used: int, limit: int) -> bool:
	return attunement_used < limit


# --- Формулы предметов ------------------------------------------------------

static func parse_formula(text: String) -> Dictionary:
	## Возвращает null для нераспознанных полей — вызывающий решает, что менять.
	var result := {
		"damage_dice": null,
		"attack_bonus": null,
		"ac_bonus": null,
		"ac_base": null,
		"dex_cap": null,
	}

	var dice := RegEx.create_from_string(r"(\d+)\s*к\s*(\d+)")
	var dice_match := dice.search(text)
	if dice_match != null:
		result["damage_dice"] = "%sк%s" % [dice_match.get_string(1), dice_match.get_string(2)]

	var attack := RegEx.create_from_string(r"\+(\d+)\s*к\s*атак")
	var attack_match := attack.search(text)
	if attack_match != null:
		result["attack_bonus"] = int(attack_match.get_string(1))

	var ac_bonus := RegEx.create_from_string(r"\+(\d+)\s*к\s*(?:КД|УЗ)")
	var ac_bonus_match := ac_bonus.search(text)
	if ac_bonus_match != null:
		result["ac_bonus"] = int(ac_bonus_match.get_string(1))

	var ac_base := RegEx.create_from_string(r"(?:КД|УЗ)\s*(\d+)")
	var ac_base_match := ac_base.search(text)
	if ac_base_match != null:
		result["ac_base"] = int(ac_base_match.get_string(1))

	var dex_cap := RegEx.create_from_string(r"макс\.?\s*(\d+)")
	var dex_cap_match := dex_cap.search(text)
	if dex_cap_match != null:
		result["dex_cap"] = int(dex_cap_match.get_string(1))

	return result


# --- Данные классов ---------------------------------------------------------

static func classes_root() -> Dictionary:
	if _classes_cache.is_empty():
		var parsed: Variant = _read_json("res://data/classes.json")
		if parsed is Dictionary:
			_classes_cache = parsed
	return _classes_cache


static func classes_order() -> Array:
	var root := classes_root()
	var order: Variant = root.get("order", [])
	if order is Array:
		return order
	return []


static func class_info(class_id: String) -> Dictionary:
	var root := classes_root()
	var classes: Variant = root.get("classes", {})
	if classes is Dictionary:
		var info: Variant = classes.get(class_id, {})
		if info is Dictionary:
			return info
	return {}


static func class_name_ru(class_id: String) -> String:
	return str(class_info(class_id).get("name", class_id))


static func resource_max(def: Dictionary, level: int, stats: Dictionary) -> int:
	var maximum := 0
	var by_level: Variant = def.get("by_level")
	if by_level is Array and not by_level.is_empty():
		for pair in by_level:
			if pair is Array and pair.size() >= 2 and level >= int(pair[0]):
				maximum = int(pair[1])
		if maximum > 0:
			maximum = maxi(maximum, int(def.get("min", 0)))
	elif def.has("per_level"):
		maximum = int(def.get("per_level", 0)) * level
	elif def.has("stat"):
		var score := int(stats.get(str(def.get("stat", "")), 10))
		maximum = maxi(int(def.get("min", 1)), modifier(score))
	elif def.has("base"):
		maximum = int(def.get("base", 0))
	return maximum


static func default_resources(classes: Dictionary, stats: Dictionary) -> Array:
	var result: Array = []
	for class_id in classes_order():
		var level := int(classes.get(class_id, 0))
		if level <= 0:
			continue
		var definitions: Variant = class_info(class_id).get("resources", [])
		if not (definitions is Array):
			continue
		for raw in definitions:
			if not (raw is Dictionary):
				continue
			var maximum := resource_max(raw, level, stats)
			if maximum <= 0:
				continue
			result.append({
				"id": "cls:%s:%s" % [class_id, str(raw.get("key", ""))],
				"name": str(raw.get("name", "Ресурс")),
				"max": maximum,
				"cur": maximum,
				"recharge": str(raw.get("recharge", "long")),
			})
	return result


## Перезарядка по имени ресурса из classes.json; неизвестное — «долгий».
static func resource_recharge_default(resource_name: String) -> String:
	for class_id in classes_order():
		var definitions: Variant = class_info(class_id).get("resources", [])
		if not (definitions is Array):
			continue
		for raw in definitions:
			if raw is Dictionary and str(raw.get("name", "")) == resource_name:
				var recharge := str(raw.get("recharge", "long"))
				return recharge if recharge in ["short", "long", "none"] else "long"
	return "long"


static func sync_character(character: CharacterState) -> bool:
	## Подтягивает дефолтные ресурсы и ограничивает потраченное по максимумам.
	var changed := false
	var defaults := default_resources(character.classes, character.stats)
	var wanted := {}
	for entry in defaults:
		wanted[str(entry["id"])] = entry

	for index in range(character.resources.size() - 1, -1, -1):
		var resource: Dictionary = character.resources[index]
		var resource_id := str(resource.get("id", ""))
		if not resource_id.begins_with("cls:"):
			continue
		if wanted.has(resource_id):
			var definition: Dictionary = wanted[resource_id]
			wanted.erase(resource_id)
			var old_max := int(resource.get("max", 0))
			var new_max := int(definition["max"])
			if old_max != new_max:
				var old_cur := int(resource.get("cur", 0))
				var next_cur := old_cur
				if new_max > old_max:
					## Новые применения добавляются к текущим.
					next_cur = mini(old_cur + (new_max - old_max), new_max)
				else:
					next_cur = mini(old_cur, new_max)
				resource["max"] = new_max
				resource["cur"] = next_cur
				changed = true
		else:
			character.resources.remove_at(index)
			changed = true

	for entry in defaults:
		if wanted.has(str(entry["id"])):
			character.resources.append(entry.duplicate())
			changed = true

	for key in character.third_caster.keys():
		var clamped := clampi(int(character.third_caster[key]), 0,
				character.third_caster_host_level(str(key)))
		if clamped != int(character.third_caster[key]):
			character.third_caster[key] = clamped
			changed = true

	var maximums := spell_slots(character.classes, character.third_caster)
	for index in 9:
		var maximum := int(maximums[index])
		var used := int(character.slots_used[index])
		var next_used := mini(used, maximum)
		if next_used != used:
			character.slots_used[index] = next_used
			changed = true

	var pact := pact_magic(character.class_level(PACT_CASTER))
	var pact_count := int(pact["count"])
	if character.pact_used > pact_count:
		character.pact_used = pact_count
		changed = true

	var hd_maximums := hit_dice_max(character.classes)
	for key in HIT_DIE_KEYS:
		var maximum := int(hd_maximums[key])
		if not character.hit_dice.has(key):
			character.hit_dice[key] = maximum
			changed = true
			continue
		var remaining := int(character.hit_dice[key])
		var next_remaining := clampi(remaining, 0, maximum)
		if next_remaining != remaining:
			character.hit_dice[key] = next_remaining
			changed = true

	return changed


# --- Отдых §8.14 ------------------------------------------------------------

static func apply_short_rest(character: CharacterState) -> Dictionary:
	## Договор → максимум; ресурсы «короткий» → максимум.
	## HP, кости хитов и ячейки не трогаются.
	var pact := pact_magic(character.class_level(PACT_CASTER))
	var pact_count := int(pact["count"])
	var pact_restored := mini(character.pact_used, pact_count)
	character.pact_used = 0

	var restored: Array = []
	for resource in character.resources:
		if str(resource.get("recharge", "long")) != "short":
			continue
		var maximum := int(resource.get("max", 0))
		if int(resource.get("cur", 0)) < maximum:
			resource["cur"] = maximum
			restored.append(str(resource.get("name", "Ресурс")))

	return {"pact_restored": pact_restored, "resources": restored}


static func apply_long_rest(character: CharacterState) -> Dictionary:
	## HP → максимум, temp 0, все ячейки и договор → максимум, все ресурсы →
	## максимум, кости хитов floor(суммы максимумов / 2) минимум 1, крупными первыми.
	var pact := pact_magic(character.class_level(PACT_CASTER))
	var pact_count := int(pact["count"])
	var pact_restored := mini(character.pact_used, pact_count)
	character.pact_used = 0

	character.hp_cur = character.hp_max
	character.temp_hp = 0
	for index in 9:
		character.slots_used[index] = 0

	var restored: Array = []
	for resource in character.resources:
		## «none» — ручной ресурс (инфузии): отдых его не восстанавливает.
		if str(resource.get("recharge", "long")) == "none":
			continue
		var maximum := int(resource.get("max", 0))
		if int(resource.get("cur", 0)) < maximum:
			resource["cur"] = maximum
			restored.append(str(resource.get("name", "Ресурс")))

	var maxima := hit_dice_max(character.classes)
	var total_max := 0
	for key in HIT_DIE_KEYS:
		total_max += int(maxima[key])
	var budget := 0
	if total_max > 0:
		budget = maxi(1, total_max / 2)
	var gained := {}
	for key in ["d12", "d10", "d8", "d6"]:
		if budget <= 0:
			break
		var maximum := int(maxima[key])
		if maximum <= 0:
			continue
		var current := clampi(int(character.hit_dice.get(key, 0)), 0, maximum)
		var added := mini(maximum - current, budget)
		if added > 0:
			character.hit_dice[key] = current + added
			gained[key] = added
			budget -= added

	return {
		"hp": character.hp_cur,
		"pact_restored": pact_restored,
		"resources": restored,
		"hit_dice": gained,
	}


# --- Служебное --------------------------------------------------------------

static func _read_json(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		push_error("Rules: нет файла " + path)
		return null
	var text := FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(text)
	if parsed == null:
		push_error("Rules: не удалось прочитать JSON " + path)
	return parsed
