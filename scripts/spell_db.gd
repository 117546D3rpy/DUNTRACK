class_name SpellDB
extends RefCounted
## Компактный словарь заклинаний (data/spells.json): загрузка, поиск по
## названию и синонимам, доступ по id. Нормализация — как у предметов.

const DEFAULT_PATH := "res://data/spells.json"

var spells: Array = []
var load_error: String = ""

var _by_id: Dictionary = {}
## Нормализованные синонимы каждой записи, параллельно spells.
var _syn_cache: Array = []


static func normalized_synonyms(entry: Dictionary) -> PackedStringArray:
	var result := PackedStringArray()
	var raw: Variant = entry.get("synonyms")
	if raw is Array:
		for value in raw:
			var normalized := ItemDB.normalize(str(value))
			if not normalized.is_empty() and not result.has(normalized):
				result.append(normalized)
	return result


func load_file(path: String = DEFAULT_PATH) -> bool:
	load_error = ""
	spells = []
	_by_id.clear()
	_syn_cache.clear()
	if not FileAccess.file_exists(path):
		load_error = "нет файла " + path
		push_error("SpellDB: " + load_error)
		return false
	var text := FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Array):
		load_error = "ожидался JSON-массив"
		push_error("SpellDB: " + load_error)
		return false
	for raw in parsed:
		if not (raw is Dictionary):
			continue
		spells.append(raw)
		var spell_id := str(raw.get("id", ""))
		if not spell_id.is_empty():
			_by_id[spell_id] = raw
		_syn_cache.append(normalized_synonyms(raw))
	return true


func count() -> int:
	return spells.size()


func get_by_id(spell_id: String) -> Dictionary:
	var found: Variant = _by_id.get(spell_id, {})
	return found if found is Dictionary else {}


## Поиск: сначала совпадения по названию, затем по синонимам.
func search(query: String, limit: int = 40) -> Array:
	var normalized := ItemDB.normalize(query)
	if normalized.is_empty():
		return []
	var prefix: Array = []
	var contains: Array = []
	var synonym: Array = []
	for index in spells.size():
		var raw: Variant = spells[index]
		if not (raw is Dictionary):
			continue
		var starts := false
		var inside := false
		for candidate in [str(raw.get("name", "")), str(raw.get("name_eng", ""))]:
			var value := ItemDB.normalize(candidate)
			if value.is_empty():
				continue
			if value.begins_with(normalized):
				starts = true
				break
			if value.contains(normalized):
				inside = true
		if starts:
			prefix.append(raw)
			continue
		if inside:
			contains.append(raw)
			continue
		if _synonym_matches(index, normalized):
			synonym.append(raw)
	var result: Array = []
	for group in [prefix, contains, synonym]:
		for raw in group:
			if result.size() >= limit:
				return result
			result.append(raw)
	return result


func _synonym_matches(index: int, normalized: String) -> bool:
	if index < 0 or index >= _syn_cache.size():
		return false
	var cached: Variant = _syn_cache[index]
	if not (cached is PackedStringArray):
		return false
	for candidate in cached:
		if candidate.contains(normalized):
			return true
	return false


func validate() -> Array:
	var issues: Array = []
	if spells.is_empty():
		issues.append("словарь пуст")
		return issues
	var ids := {}
	for raw in spells:
		if not (raw is Dictionary):
			issues.append("запись словаря не объект")
			continue
		var spell_id := str(raw.get("id", "")).strip_edges()
		if spell_id.is_empty():
			issues.append("пустой id у заклинания " + str(raw.get("name", "")))
		elif ids.has(spell_id):
			issues.append("дубликат id: " + spell_id)
		else:
			ids[spell_id] = true
		if str(raw.get("name", "")).strip_edges().is_empty():
			issues.append("пустое имя у заклинания " + spell_id)
		var level := int(raw.get("level", -1))
		if level < 0 or level > 9:
			issues.append("неверный уровень: " + spell_id)
	return issues
