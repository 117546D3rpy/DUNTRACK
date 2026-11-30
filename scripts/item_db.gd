class_name ItemDB
extends RefCounted
## Словарь предметов (data/items.json): карточки 5e14.ttg.club в формате API
## плюс вычисленный блок "_app". Загрузка, поиск с подсказками и валидация.

const DEFAULT_PATH := "res://data/items.json"

var items: Array = []
var load_error: String = ""

var _by_id: Dictionary = {}
var _by_norm: Dictionary = {}


static func normalize(text: String) -> String:
	var lowered := text.to_lower().replace("ё", "е")
	var result := ""
	for index in lowered.length():
		var symbol := lowered[index]
		var is_letter := (symbol >= "а" and symbol <= "я") or (symbol >= "a" and symbol <= "z")
		var is_digit := symbol >= "0" and symbol <= "9"
		if is_letter or is_digit or symbol == " ":
			result += symbol
		else:
			result += " "
	while result.contains("  "):
		result = result.replace("  ", " ")
	return result.strip_edges()


func load_file(path: String = DEFAULT_PATH) -> bool:
	load_error = ""
	items = []
	_by_id.clear()
	_by_norm.clear()
	if not FileAccess.file_exists(path):
		load_error = "нет файла " + path
		push_error("ItemDB: " + load_error)
		return false
	var text := FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Array):
		load_error = "ожидался JSON-массив"
		push_error("ItemDB: " + load_error)
		return false
	for raw in parsed:
		if not (raw is Dictionary):
			continue
		var entry := _entry_of(raw)
		if entry.is_empty():
			continue
		items.append(entry)
		var item_id := str(entry.get("id", ""))
		if not item_id.is_empty():
			_by_id[item_id] = entry
		_index_name(str(entry.get("name", "")), entry)
		_index_name(str(entry.get("name_eng", "")), entry)
		var aliases: Variant = entry.get("aliases")
		if aliases is Array:
			for alias in aliases:
				_index_name(str(alias), entry)
	return true


## Карточка сайта: берём вычисленный блок "_app", служебные поля — снаружи.
## Старый формат (плоский словарь с "name": String) тоже поддерживается.
func _entry_of(raw: Dictionary) -> Dictionary:
	var app: Variant = raw.get("_app")
	if app is Dictionary:
		var entry: Dictionary = (app as Dictionary).duplicate(true)
		entry["section"] = str(raw.get("_section", ""))
		entry["slug"] = str(raw.get("_slug", ""))
		entry["homebrew"] = bool(raw.get("homebrew", false))
		return entry
	if raw.get("name") is String:
		return raw
	return {}


func _index_name(value: String, entry: Dictionary) -> void:
	var normalized := normalize(value)
	if normalized.is_empty() or _by_norm.has(normalized):
		return
	_by_norm[normalized] = entry


func count() -> int:
	return items.size()


func get_by_id(item_id: String) -> Dictionary:
	var found: Variant = _by_id.get(item_id, {})
	return found if found is Dictionary else {}


func find_exact(query: String) -> Dictionary:
	var normalized := normalize(query)
	if normalized.is_empty():
		return {}
	var found: Variant = _by_norm.get(normalized, {})
	return found if found is Dictionary else {}


func search(query: String, limit: int = 8) -> Array:
	var normalized := normalize(query)
	if normalized.is_empty():
		return []
	var prefix: Array = []
	var contains: Array = []
	for raw in items:
		if not (raw is Dictionary):
			continue
		var starts := false
		var inside := false
		for candidate in _candidates(raw):
			var value := normalize(candidate)
			if value.is_empty():
				continue
			if value.begins_with(normalized):
				starts = true
				break
			if value.contains(normalized):
				inside = true
		if starts:
			prefix.append(raw)
		elif inside:
			contains.append(raw)
	prefix.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var left := str(a.get("name", ""))
		var right := str(b.get("name", ""))
		if left.length() == right.length():
			return left < right
		return left.length() < right.length()
	)
	var result: Array = []
	for raw in prefix:
		if result.size() >= limit:
			return result
		result.append(raw)
	for raw in contains:
		if result.size() >= limit:
			return result
		result.append(raw)
	return result


func _candidates(entry: Dictionary) -> Array:
	var result: Array = [str(entry.get("name", "")), str(entry.get("name_eng", ""))]
	var aliases: Variant = entry.get("aliases")
	if aliases is Array:
		for alias in aliases:
			result.append(str(alias))
	return result


func count_category(category: String) -> int:
	var total := 0
	for raw in items:
		if raw is Dictionary and str(raw.get("category", "")) == category:
			total += 1
	return total


func validate() -> Array:
	var issues: Array = []
	if items.is_empty():
		issues.append("словарь пуст")
		return issues
	var names := {}
	var ids := {}
	var normal_count := 0
	var magic_count := 0
	for raw in items:
		if not (raw is Dictionary):
			issues.append("элемент словаря не объект")
			continue
		var name := str(raw.get("name", "")).strip_edges()
		var item_id := str(raw.get("id", "")).strip_edges()
		var category := str(raw.get("category", ""))
		if name.is_empty():
			issues.append("пустое имя у предмета " + item_id)
		elif names.has(name.to_lower()):
			issues.append("дубликат имени: " + name)
		else:
			names[name.to_lower()] = true
		if item_id.is_empty():
			issues.append("пустой id у предмета " + name)
		elif ids.has(item_id):
			issues.append("дубликат id: " + item_id)
		else:
			ids[item_id] = true
		if category.is_empty():
			issues.append("пустая категория: " + name)
		var tags: Variant = raw.get("tags")
		if not (tags is Array) or (tags as Array).is_empty():
			issues.append("нет тегов: " + name)
		if category == "magic":
			magic_count += 1
		else:
			normal_count += 1
	if normal_count < 100:
		issues.append("обычных предметов меньше 100: %d" % normal_count)
	if magic_count < 150:
		issues.append("магических предметов меньше 150: %d" % magic_count)
	return issues
