class_name ItemDB
extends RefCounted
## Словарь предметов SRD 5.1 (data/items_ru.json): загрузка, нормализация,
## поиск с подсказками и валидация состава.

const DEFAULT_PATH := "res://data/items_ru.json"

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
	items = parsed
	for raw in items:
		if not (raw is Dictionary):
			continue
		var item_id := str(raw.get("id", ""))
		if not item_id.is_empty():
			_by_id[item_id] = raw
		var normalized := normalize(str(raw.get("name", "")))
		if not normalized.is_empty():
			_by_norm[normalized] = raw
	return true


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
		var candidate := normalize(str(raw.get("name", "")))
		if candidate.is_empty():
			continue
		if candidate.begins_with(normalized):
			prefix.append(raw)
		elif candidate.contains(normalized):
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
		if category == "magic":
			magic_count += 1
			if raw.get("attunement") == null:
				issues.append("нет флага настройки: " + name)
		else:
			normal_count += 1
			if raw.get("weight_lb") == null:
				issues.append("нет веса: " + name)
			if raw.get("price_cp") == null:
				issues.append("нет цены: " + name)
	if normal_count < 100:
		issues.append("обычных предметов меньше 100: %d" % normal_count)
	if magic_count < 150:
		issues.append("магических предметов меньше 150: %d" % magic_count)
	return issues
