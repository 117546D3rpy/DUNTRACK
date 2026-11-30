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
var effects: Dictionary = {}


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
		"effects": effects.duplicate(true),
	}


func is_weapon() -> bool:
	if category == "weapon":
		return true
	if str(effects.get("damage_dice", "")) != "":
		return true
	return int(effects.get("attack_bonus", 0)) != 0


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
	effects = _merged_effects(db_item.get("effects", {}))
