class_name CharacterState
extends RefCounted
## Состояние персонажа: классы, характеристики, HP, ресурсы, персонализация.
## Только данные и простые мутации; вся математика — в Rules.

const STAT_KEYS := ["str", "dex", "con", "int", "wis", "cha"]
const SIZE_KEYS := ["tiny", "small", "medium", "large", "huge", "gargantuan"]
const CAST_STAT_KEYS := ["", "int", "wis", "cha"]
const THIRD_CASTER_KEYS := ["eldritch_knight", "arcane_trickster"]
const HIT_DIE_KEYS := ["d6", "d8", "d10", "d12"]
const RECHARGE_KEYS := ["short", "long", "none"]
const TEMP_HP_MAX := 99
const CONCENTRATION_MAX := 1
const EXHAUSTION_MAX := 5
const DEATH_SAVE_MAX := 3
const HP_CUR_MAX := 999

var char_name: String = ""
var classes: Dictionary = {}
## Уровни подклассов-кастеров (Мистический рыцарь, Мистический трикстер), §8.3.
var third_caster: Dictionary = {"eldritch_knight": 0, "arcane_trickster": 0}
var stats: Dictionary = {"str": 10, "dex": 10, "con": 10, "int": 10, "wis": 10, "cha": 10}
var size: String = "medium"
var hp_max: int = 10
var hp_cur: int = 10
var temp_hp: int = 0
## Остатки костей хитов по размерам, §8.13.
var hit_dice: Dictionary = {"d6": 0, "d8": 0, "d10": 0, "d12": 0}
var concentration: int = 0
var exhaustion: int = 0
var death_success: int = 0
var death_fail: int = 0
var attunement_limit: int = 3
var cast_stat: String = ""
var carry_override: Variant = null
var resources: Array = []
## Потраченные ячейки по уровням 1–9 (остаток = максимум − потрачено).
var slots_used: Array = [0, 0, 0, 0, 0, 0, 0, 0, 0]
var pact_used: int = 0


func class_level(class_id: String) -> int:
	return maxi(0, int(classes.get(class_id, 0)))


func set_class_level(class_id: String, level: int) -> void:
	var clamped := clampi(level, 0, 20)
	if clamped <= 0:
		classes.erase(class_id)
	else:
		classes[class_id] = clamped


## Уровень подкласса-кастера ограничен уровнем своего класса (§6).
func third_caster_host_level(subclass_id: String) -> int:
	if subclass_id == "eldritch_knight":
		return class_level("fighter")
	if subclass_id == "arcane_trickster":
		return class_level("rogue")
	return 0


func set_third_caster(subclass_id: String, level: int) -> void:
	if not (subclass_id in THIRD_CASTER_KEYS):
		return
	third_caster[subclass_id] = clampi(level, 0, third_caster_host_level(subclass_id))


func third_caster_level(subclass_id: String) -> int:
	return maxi(0, int(third_caster.get(subclass_id, 0)))


func hit_die_remaining(key: String) -> int:
	return maxi(0, int(hit_dice.get(key, 0)))


func set_hit_die(key: String, value: int) -> void:
	if not (key in HIT_DIE_KEYS):
		return
	var maximum := int(Rules.hit_dice_max(classes).get(key, 0))
	hit_dice[key] = clampi(value, 0, maximum)


func total_level() -> int:
	var total := 0
	for value in classes.values():
		total += int(value)
	return clampi(total, 0, 20)


func stat(stat_key: String) -> int:
	return int(stats.get(stat_key, 10))


func set_stat(stat_key: String, value: int) -> void:
	if stat_key in STAT_KEYS:
		stats[stat_key] = clampi(value, 1, 30)


func set_size(size_key: String) -> void:
	if size_key in SIZE_KEYS:
		size = size_key


func set_hp_max(value: int) -> void:
	hp_max = maxi(1, value)
	hp_cur = clampi(hp_cur, 0, mini(hp_max, HP_CUR_MAX))


## Прямая установка HP с рельс: максимум только подсказка, как на доске.
func set_hp_cur(value: int) -> void:
	hp_cur = clampi(value, 0, HP_CUR_MAX)


func adjust_hp(delta: int) -> void:
	hp_cur = clampi(hp_cur + delta, 0, hp_max)


func set_temp_hp(value: int) -> void:
	temp_hp = clampi(value, 0, TEMP_HP_MAX)


func set_concentration(value: int) -> void:
	concentration = clampi(value, 0, CONCENTRATION_MAX)


func set_exhaustion(value: int) -> void:
	exhaustion = clampi(value, 0, EXHAUSTION_MAX)


func set_death_success(value: int) -> void:
	death_success = clampi(value, 0, DEATH_SAVE_MAX)


func set_death_fail(value: int) -> void:
	death_fail = clampi(value, 0, DEATH_SAVE_MAX)


func slot_remaining(level_index: int, maximum: int) -> int:
	var used := 0
	if level_index >= 0 and level_index < slots_used.size():
		used = int(slots_used[level_index])
	return maxi(0, maximum - used)


func set_slot_remaining(level_index: int, maximum: int, remaining: int) -> void:
	if level_index < 0 or level_index >= slots_used.size():
		return
	slots_used[level_index] = clampi(maximum - remaining, 0, maximum)


func pact_remaining(pact_count: int) -> int:
	return maxi(0, pact_count - pact_used)


func set_pact_remaining(pact_count: int, remaining: int) -> void:
	pact_used = clampi(pact_count - remaining, 0, pact_count)


func find_resource(resource_id: String) -> Dictionary:
	for resource in resources:
		if str(resource.get("id", "")) == resource_id:
			return resource
	return {}


func add_resource(resource_name: String, maximum: int,
		recharge: String = "long") -> Dictionary:
	var entry := {
		"id": "u%d" % (resources.size() + 1),
		"name": resource_name if not resource_name.is_empty() else "Ресурс",
		"max": maxi(0, maximum),
		"cur": maxi(0, maximum),
		"recharge": recharge if recharge in RECHARGE_KEYS else "long",
	}
	while not find_resource(entry["id"]).is_empty():
		entry["id"] = str(entry["id"]) + "x"
	resources.append(entry)
	return entry


func remove_resource(resource_id: String) -> void:
	for index in range(resources.size()):
		if str(resources[index].get("id", "")) == resource_id:
			resources.remove_at(index)
			return


func set_resource_max(resource_id: String, maximum: int) -> void:
	var resource := find_resource(resource_id)
	if resource.is_empty():
		return
	resource["max"] = maxi(0, maximum)
	resource["cur"] = clampi(int(resource.get("cur", 0)), 0, int(resource["max"]))


func set_resource_cur(resource_id: String, current: int) -> void:
	var resource := find_resource(resource_id)
	if resource.is_empty():
		return
	resource["cur"] = clampi(current, 0, int(resource.get("max", 0)))


func rename_resource(resource_id: String, new_name: String) -> void:
	var resource := find_resource(resource_id)
	if resource.is_empty():
		return
	resource["name"] = new_name if not new_name.strip_edges().is_empty() else "Ресурс"


func resource_recharge(resource_id: String) -> String:
	var resource := find_resource(resource_id)
	if resource.is_empty():
		return "long"
	var recharge := str(resource.get("recharge", "long"))
	return recharge if recharge in RECHARGE_KEYS else "long"


func set_resource_recharge(resource_id: String, recharge: String) -> void:
	var resource := find_resource(resource_id)
	if resource.is_empty():
		return
	resource["recharge"] = recharge if recharge in RECHARGE_KEYS else "long"


func to_dict() -> Dictionary:
	return {
		"name": char_name,
		"classes": classes.duplicate(),
		"third_caster": third_caster.duplicate(),
		"stats": stats.duplicate(),
		"size": size,
		"hp_max": hp_max,
		"hp_cur": hp_cur,
		"temp_hp": temp_hp,
		"concentration": concentration,
		"exhaustion": exhaustion,
		"death_success": death_success,
		"death_fail": death_fail,
		"hit_dice": hit_dice.duplicate(),
		"attunement_limit": attunement_limit,
		"cast_stat": cast_stat,
		"carry_override": carry_override,
		"resources": resources.duplicate(true),
		"slots_used": slots_used.duplicate(),
		"pact_used": pact_used,
	}


static func from_dict(data: Dictionary) -> CharacterState:
	var champion := CharacterState.new()
	champion.char_name = str(data.get("name", ""))
	var raw_classes: Variant = data.get("classes")
	if raw_classes is Dictionary:
		for key in raw_classes.keys():
			var level := clampi(int(raw_classes[key]), 0, 20)
			if level > 0:
				champion.classes[str(key)] = level
	var raw_stats: Variant = data.get("stats")
	if raw_stats is Dictionary:
		for key in STAT_KEYS:
			if raw_stats.has(key):
				champion.stats[key] = clampi(int(raw_stats[key]), 1, 30)
	var raw_size := str(data.get("size", "medium"))
	champion.size = raw_size if raw_size in SIZE_KEYS else "medium"
	champion.hp_max = maxi(1, int(data.get("hp_max", 10)))
	champion.hp_cur = clampi(int(data.get("hp_cur", champion.hp_max)), 0, HP_CUR_MAX)
	## Сейв v1 не содержит полей v1.1 — отсутствующие получают дефолты.
	## v1.2 (сейв v3): third_caster, hit_dice (дефолт — максимум по классам)
	## и recharge у ресурсов (по имени из classes.json, иначе «долгий»).
	champion.temp_hp = clampi(int(data.get("temp_hp", 0)), 0, TEMP_HP_MAX)
	champion.concentration = clampi(int(data.get("concentration", 0)), 0, CONCENTRATION_MAX)
	champion.exhaustion = clampi(int(data.get("exhaustion", 0)), 0, EXHAUSTION_MAX)
	champion.death_success = clampi(int(data.get("death_success", 0)), 0, DEATH_SAVE_MAX)
	champion.death_fail = clampi(int(data.get("death_fail", 0)), 0, DEATH_SAVE_MAX)

	var raw_third: Variant = data.get("third_caster")
	for key in THIRD_CASTER_KEYS:
		var level := 0
		if raw_third is Dictionary:
			level = int(raw_third.get(key, 0))
		champion.third_caster[key] = clampi(level, 0, champion.third_caster_host_level(key))

	var hd_maximums := Rules.hit_dice_max(champion.classes)
	var raw_hit_dice: Variant = data.get("hit_dice")
	for key in HIT_DIE_KEYS:
		var maximum := int(hd_maximums.get(key, 0))
		var value := maximum
		if raw_hit_dice is Dictionary:
			value = int(raw_hit_dice.get(key, maximum))
		champion.hit_dice[key] = clampi(value, 0, maximum)

	champion.attunement_limit = maxi(0, int(data.get("attunement_limit", 3)))
	var raw_cast := str(data.get("cast_stat", ""))
	champion.cast_stat = raw_cast if raw_cast in CAST_STAT_KEYS else ""
	var raw_carry: Variant = data.get("carry_override")
	if raw_carry == null:
		champion.carry_override = null
	else:
		champion.carry_override = maxf(0.0, float(raw_carry))
	var raw_resources: Variant = data.get("resources")
	if raw_resources is Array:
		for raw in raw_resources:
			if not (raw is Dictionary):
				continue
			var maximum := maxi(0, int(raw.get("max", 0)))
			var resource_name := str(raw.get("name", "Ресурс"))
			var recharge := str(raw.get("recharge", ""))
			if not (recharge in RECHARGE_KEYS):
				recharge = Rules.resource_recharge_default(resource_name)
			var entry := {
				"id": str(raw.get("id", "r%d" % champion.resources.size())),
				"name": resource_name,
				"max": maximum,
				"cur": clampi(int(raw.get("cur", maximum)), 0, maximum),
				"recharge": recharge,
			}
			champion.resources.append(entry)
	var raw_slots: Variant = data.get("slots_used")
	if raw_slots is Array:
		for index in mini(9, raw_slots.size()):
			champion.slots_used[index] = maxi(0, int(raw_slots[index]))
	champion.pact_used = maxi(0, int(data.get("pact_used", 0)))
	return champion
