extends Node
## Глобальное состояние приложения: персонаж, инвентарь, словарь.
## Любое изменение уведомляет UI и ставит отложенный автосейв (0.5 с).

const SAVE_PATH := "user://save.json"
const SAVE_VERSION := 6
const SAVE_DELAY := 0.5

## Настройки приложения (v1.3, §6/§7): хранятся в том же файле, ключ «settings».
const RAIL_THICKNESS_MIN := 12
const RAIL_THICKNESS_MAX := 48
const DEFAULT_RAIL_THICKNESS := 28
## Базовый отступ между рельсами/колонками, px (v1.10).
const RAIL_SPACING_MIN := 0
const RAIL_SPACING_MAX := 48
const DEFAULT_RAIL_SPACING := 4
## Единая высота строк списков (заклинания, подклассы, предметы), px.
const UI_ROW_HEIGHT_MIN := 48
const UI_ROW_HEIGHT_MAX := 120
const DEFAULT_UI_ROW_HEIGHT := 72
## Сила вибрации v1.9: 0–100 с шагом 5; 40 равно прежней силе 2.
const VIBRATION_MIN := 0.0
const VIBRATION_MAX := 100.0
const VIBRATION_STEP := 5.0
const DEFAULT_VIBRATION := 40.0

signal changed
signal message(text: String)
## Рельсы перестраиваются на лету при смене толщины/вибрации (§6).
signal settings_changed

var character: CharacterState
var inventory: InventoryState
var item_db: ItemDB
var spell_db: SpellDB
## Локальная библиотека своих предметов (v1.9): записи в формате словаря.
## Предмет, удалённый из инвентаря, остаётся здесь, пока его не удалят явно.
var custom_items: Array = []
## Локальная библиотека своих заклинаний (v1.15), формат data/spells.json.
var custom_spells: Array = []
## Куда писать сейв. По умолчанию user://save.json; тестовый каркас
## перенаправляет путь, чтобы не затронуть сейв пользователя.
var save_path: String = SAVE_PATH

## Конфигурации персонажей (v1.11): каждая хранит character, inventory и
## локальную библиотеку. Настройки приложения — общие, вне профилей.
var profiles: Array = []
var active_profile_id := ""
## Персонаж создан (нажата «Создать персонажа» в настройках).
var character_started := true

var rail_thickness: int = DEFAULT_RAIL_THICKNESS
## Отступ между рельсами/колонками, px.
var rail_spacing: int = DEFAULT_RAIL_SPACING
## Сила вибрации 0–100 с шагом 5; 0 — выключено.
var vibration: float = DEFAULT_VIBRATION
## У монет есть масса (50 монет = 1 фнт). Выключено — деньги не весят.
var coins_have_weight := true
## Единая высота строк списков интерфейса, px.
var ui_row_height: int = DEFAULT_UI_ROW_HEIGHT
## Выбранные книги в словаре заклинаний — запоминаются между запусками.
var spell_book_filters: Array = []
## Первый запуск (нет сейва): открыть мастера персонажа (v1.8).
var is_first_launch := false
## Подсказка про улучшения показана (v1.8); хранится в настройках.
var modifier_hint_done := false

var _save_timer: Timer = null


func _ready() -> void:
	character = CharacterState.new()
	inventory = InventoryState.new()
	item_db = ItemDB.new()
	if not item_db.load_file():
		push_error("App: словарь предметов не загружен: " + item_db.load_error)
	spell_db = SpellDB.new()
	if not spell_db.load_file():
		push_error("App: словарь заклинаний не загружен: " + spell_db.load_error)

	_save_timer = Timer.new()
	_save_timer.one_shot = true
	_save_timer.wait_time = SAVE_DELAY
	_save_timer.timeout.connect(_on_save_timeout)
	add_child(_save_timer)

	is_first_launch = not load_game()
	if is_first_launch:
		Rules.sync_character(character)
		ensure_profile()
	changed.emit()


func _on_save_timeout() -> void:
	save_to(save_path)


func _notification(what: int) -> void:
	## §10 (v1.2): немедленный сейв при закрытии и уходе в фон — Android может
	## убить процесс без предупреждения, дебаунс 0.5 с теряется.
	match what:
		NOTIFICATION_WM_CLOSE_REQUEST, NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_FOCUS_OUT:
			save_now()


func _exit_tree() -> void:
	save_now()


func save_now() -> bool:
	if _save_timer != null:
		_save_timer.stop()
	return save_to(save_path)


func notify_changed() -> void:
	changed.emit()
	if _save_timer != null:
		_save_timer.start()


func show_message(text: String) -> void:
	message.emit(text)


# --- Конфигурации персонажей (v1.11) ---------------------------------------

func ensure_profile() -> void:
	if not profiles.is_empty():
		if active_profile_id.is_empty():
			active_profile_id = str(profiles[0].get("id", ""))
		return
	var profile := _make_profile("", false)
	profiles = [profile]
	active_profile_id = str(profile["id"])
	character_started = bool(profile.get("started", false))


func profile_list() -> Array:
	var result: Array = []
	for profile in profiles:
		result.append({
			"id": str(profile.get("id", "")),
			"name": profile_display_name(str(profile.get("id", ""))),
		})
	return result


func profile_display_name(profile_id: String) -> String:
	var profile := _find_profile(profile_id)
	var name := str(profile.get("name", "")).strip_edges()
	if name.is_empty() and profile_id == active_profile_id and character != null:
		name = character.char_name.strip_edges()
	return name if not name.is_empty() else "Новый персонаж"


func active_profile_name() -> String:
	return profile_display_name(active_profile_id)


## Переименовать конфигурацию: имя персонажа и есть имя сохранения.
func rename_active_profile(new_name: String) -> void:
	if character == null:
		return
	character.char_name = new_name
	var profile := _find_profile(active_profile_id)
	if not profile.is_empty():
		profile["name"] = new_name.strip_edges()
	notify_changed()


func add_profile() -> String:
	return add_named_profile("")


## Создать новую конфигурацию с именем (кнопка «+» → имя → создать).
func add_named_profile(profile_name: String) -> String:
	ensure_profile()
	_store_active_profile()
	var clean_name := profile_name.strip_edges()
	var profile := _make_profile(clean_name, true)
	profiles.append(profile)
	active_profile_id = str(profile["id"])
	_load_profile(profile)
	character.char_name = clean_name
	notify_changed()
	return active_profile_id


## Создать персонажа в выбранной конфигурации: показывает редактор.
func start_character() -> void:
	ensure_profile()
	character_started = true
	var profile := _active_profile()
	if not profile.is_empty():
		profile["started"] = true
		## Не подставляем «Персонаж 1»: поле имени должно быть пустым.
		if character.classes.is_empty() and character.char_name.begins_with("Персонаж "):
			character.char_name = ""
	notify_changed()


func switch_profile(profile_id: String) -> bool:
	if profile_id == active_profile_id:
		return false
	var profile := _find_profile(profile_id)
	if profile.is_empty():
		return false
	_store_active_profile()
	active_profile_id = profile_id
	_load_profile(profile)
	notify_changed()
	return true


## Удалить конфигурацию вместе с инвентарём и локальной библиотекой.
## Если это была последняя — остаётся пустой несозданный профиль.
func delete_profile(profile_id: String) -> bool:
	ensure_profile()
	var index := -1
	for i in profiles.size():
		if str(profiles[i].get("id", "")) == profile_id:
			index = i
			break
	if index < 0:
		return false
	var was_active := profile_id == active_profile_id
	profiles.remove_at(index)
	if was_active:
		if profiles.is_empty():
			var fresh := _make_profile("", false)
			profiles = [fresh]
			active_profile_id = str(fresh["id"])
			_load_profile(fresh)
		else:
			var next_index := clampi(index - 1, 0, profiles.size() - 1)
			active_profile_id = str(profiles[next_index].get("id", ""))
			_load_profile(_active_profile())
	notify_changed()
	return true


func _make_profile(name: String, started: bool = true) -> Dictionary:
	var fresh := CharacterState.new()
	var profile := {
		"id": "p%d_%d" % [Time.get_ticks_usec(), profiles.size()],
		"name": name,
		"started": started,
		"character": fresh.to_dict(),
		"inventory": InventoryState.new().to_dict(),
		"custom_items": [],
		"custom_spells": [],
	}
	return profile


func _find_profile(profile_id: String) -> Dictionary:
	for profile in profiles:
		if str(profile.get("id", "")) == profile_id:
			return profile
	return {}


func _active_profile() -> Dictionary:
	return _find_profile(active_profile_id)


## Сохранить текущие объекты в активный профиль (перед сменой/записью).
func _store_active_profile() -> void:
	if character == null or inventory == null or active_profile_id.is_empty():
		return
	var profile := _active_profile()
	if profile.is_empty():
		return
	profile["name"] = character.char_name.strip_edges()
	profile["started"] = character_started
	profile["character"] = character.to_dict()
	profile["inventory"] = inventory.to_dict()
	profile["custom_items"] = custom_items.duplicate(true)
	profile["custom_spells"] = custom_spells.duplicate(true)


func _load_profile(profile: Dictionary) -> void:
	if profile.is_empty():
		return
	character = CharacterState.from_dict(profile.get("character", {}))
	inventory = InventoryState.from_dict(profile.get("inventory", {}))
	custom_items = _sanitize_custom_items(profile.get("custom_items"))
	custom_spells = _sanitize_custom_spells(profile.get("custom_spells"))
	character_started = bool(profile.get("started", true))
	Rules.sync_character(character)
	_migrate_item_types()


## Переименования типов между версиями.
const TYPE_RENAMES := {
	"бросаемое": "метательное",
	"деревянный посох": "посох",
}


## Старые сохранения: тип из словаря и переименования тегов.
func _migrate_item_types() -> void:
	if inventory == null:
		return
	var spilled: Array = []
	for item in inventory.items:
		if item is ItemInstance:
			_migrate_item(item, spilled)
	for child in spilled:
		if child is ItemInstance:
			inventory.items.append(child)
	for entry in custom_items:
		if not (entry is Dictionary):
			continue
		entry["item_type"] = _migrated_type(str(entry.get("item_type", "")))
		var tags: Variant = entry.get("tags")
		if tags is Array:
			_migrate_item_tags(tags)


## Старые сейвы: описанное в словаре содержимое уже учтено в API-весе
## контейнера. Отмечаем ровно столько предметов, сколько описано, чтобы
## добавленные пользователем вещи продолжали увеличивать общий вес.
func _mark_predefined_weight(item: ItemInstance, entry: Dictionary) -> void:
	var refs: Variant = entry.get("contents")
	if not (refs is Array):
		return
	var claimed: Dictionary = {}
	for reference in refs:
		if not (reference is Dictionary):
			continue
		var content_id := str(reference.get("id", ""))
		if content_id.is_empty():
			continue
		var needed := maxi(1, int(reference.get("count", 1)))
		var nested: Variant = reference.get("contents")
		var content_db := item_db.get_by_id(content_id) if item_db != null else {}
		for child in item.contents:
			if needed <= 0:
				break
			if not (child is ItemInstance):
				continue
			var instance := child as ItemInstance
			if instance.db_id != content_id or claimed.has(instance):
				continue
			instance.included_in_weight = true
			claimed[instance] = true
			needed -= 1
			if nested is Array:
				_mark_predefined_weight(instance, {"contents": nested})
			else:
				_mark_predefined_weight(instance, content_db)


func _migrate_item(item: ItemInstance, spilled: Array) -> void:
	item.item_type = _migrated_type(item.item_type)
	_migrate_item_tags(item.tags)
	var entry := {}
	if item_db != null and not item.db_id.is_empty():
		entry = item_db.get_by_id(item.db_id)
	if not entry.is_empty():
		if item.item_type.is_empty():
			item.item_type = _migrated_type(str(entry.get("item_type", "")))
		item.container = bool(entry.get("container", false))
		item.fixed_weight = bool(entry.get("fixed_weight", false))
		item.weight_includes_contents = bool(
				entry.get("weight_includes_contents", false))
		if item.weight_includes_contents:
			_mark_predefined_weight(item, entry)
		var entry_tags: Variant = entry.get("tags")
		if entry_tags is Array:
			item.tags = (entry_tags as Array).duplicate()
		if item.container and item.contents.is_empty():
			_fill_item_contents(item, entry, 0)
	var children: Array = item.contents.duplicate()
	if not item.container:
		## Старый сосуд мог остаться контейнером: вытряхиваем содержимое.
		item.contents.clear()
		for child in children:
			if child is ItemInstance:
				_migrate_item(child, spilled)
				spilled.append(child)
	else:
		for child in children:
			if child is ItemInstance:
				_migrate_item(child, spilled)


func _migrated_type(value: String) -> String:
	return str(TYPE_RENAMES.get(value.to_lower(), value))


func _migrate_item_tags(tags: Array) -> void:
	for index in tags.size():
		if str(tags[index]) == "Бросаемое":
			tags[index] = "Метательное"


func _is_blank_character(profile: Dictionary) -> bool:
	if not character.classes.is_empty() or not inventory.items.is_empty():
		return false
	if inventory.total_coins() > 0:
		return false
	var profile_name := str(profile.get("name", "")).strip_edges()
	var char_name := character.char_name.strip_edges()
	return char_name.is_empty() or char_name == profile_name \
			or char_name.begins_with("Персонаж ")


func _sanitize_profiles(raw: Variant) -> Array:
	var result: Array = []
	if not (raw is Array):
		return result
	for value in raw:
		if not (value is Dictionary):
			continue
		var profile: Dictionary = (value as Dictionary).duplicate(true)
		var profile_id := str(profile.get("id", "")).strip_edges()
		if profile_id.is_empty():
			continue
		profile["id"] = profile_id
		profile["name"] = str(profile.get("name", "")).strip_edges()
		profile["started"] = bool(profile.get("started", true))
		if not (profile.get("character") is Dictionary):
			profile["character"] = CharacterState.new().to_dict()
		if not (profile.get("inventory") is Dictionary):
			profile["inventory"] = InventoryState.new().to_dict()
		profile["custom_items"] = _sanitize_custom_items(profile.get("custom_items"))
		profile["custom_spells"] = _sanitize_custom_spells(profile.get("custom_spells"))
		result.append(profile)
	return result


# --- Сохранение -------------------------------------------------------------

func save_to(path: String) -> bool:
	if character == null or inventory == null:
		return false
	ensure_profile()
	_store_active_profile()
	var payload := {
		"version": SAVE_VERSION,
		"settings": {
			"rail_thickness": rail_thickness,
			"rail_spacing": rail_spacing,
			"ui_row_height": ui_row_height,
			"spell_book_filters": spell_book_filters.duplicate(),
			"vibration": vibration,
			"coins_have_weight": coins_have_weight,
			"modifier_hint_done": modifier_hint_done,
		},
		"active_profile": active_profile_id,
		"profiles": profiles,
	}
	var tmp_path := path + ".tmp"
	var file := FileAccess.open(tmp_path, FileAccess.WRITE)
	if file == null:
		push_error("App: не удалось открыть на запись " + tmp_path)
		return false
	file.store_string(JSON.stringify(payload, "\t"))
	file.close()

	var directory := DirAccess.open(path.get_base_dir())
	if directory == null:
		push_error("App: нет каталога " + path.get_base_dir())
		return false
	var file_name := path.get_file()
	if directory.file_exists(file_name):
		var remove_error := directory.remove(file_name)
		if remove_error != OK:
			push_error("App: не удалось удалить старый сейв")
			return false
	var rename_error := directory.rename(tmp_path.get_file(), file_name)
	if rename_error != OK:
		push_error("App: не удалось заменить сейв (код %d)" % rename_error)
		return false
	return true


func load_game(path: String = SAVE_PATH) -> bool:
	if not FileAccess.file_exists(path):
		return false
	var text := FileAccess.get_file_as_string(path)
	if text.strip_edges().is_empty():
		push_error("App: пустой сейв, взяты значения по умолчанию")
		return false
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary):
		push_error("App: сейв повреждён, взяты значения по умолчанию")
		return false
	var version := int(parsed.get("version", 1))
	if version >= 5 and parsed.get("profiles") is Array:
		profiles = _sanitize_profiles(parsed.get("profiles"))
		if profiles.is_empty():
			push_error("App: в сейве нет профилей, взяты значения по умолчанию")
			return false
		active_profile_id = str(parsed.get("active_profile", ""))
		var active := _active_profile()
		if active.is_empty():
			active = profiles[0]
			active_profile_id = str(active.get("id", ""))
		_load_profile(active)
	else:
		## Миграция v1–v4: один персонаж становится первой конфигурацией.
		var raw_character: Variant = parsed.get("character")
		var raw_inventory: Variant = parsed.get("inventory")
		if not (raw_character is Dictionary) or not (raw_inventory is Dictionary):
			push_error("App: в сейве нет character/inventory, взяты значения по умолчанию")
			return false
		character = CharacterState.from_dict(raw_character)
		inventory = InventoryState.from_dict(raw_inventory)
		custom_items = _sanitize_custom_items(parsed.get("custom_items"))
		_migrate_item_types()
		var migrated_name := character.char_name.strip_edges()
		if migrated_name.is_empty():
			migrated_name = "Новый персонаж"
		active_profile_id = "p_migrated"
		profiles = [{
			"id": active_profile_id,
			"name": migrated_name,
			"started": true,
			"character": character.to_dict(),
			"inventory": inventory.to_dict(),
			"custom_items": custom_items.duplicate(true),
		}]
	_apply_settings(parsed.get("settings"), version)
	## Старые/битые сейвы: профиль помечен созданным, но персонаж пуст.
	var active_saved := _active_profile()
	if character_started and not active_saved.is_empty() and _is_blank_character(active_saved):
		character_started = false
		active_saved["started"] = false
	_migrate_item_weights()
	_migrate_custom_items()
	Rules.sync_character(character)
	return true


## v1.5: старые сейвы не знали масс и тегов магических предметов — берём из словаря.
func _migrate_item_weights() -> void:
	if item_db == null or inventory == null:
		return
	for item in inventory.items:
		if not (item is ItemInstance) or item.db_id.is_empty():
			continue
		var entry := item_db.get_by_id(item.db_id)
		if entry.is_empty():
			continue
		if item.weight_lb == null and entry.get("weight_lb") != null:
			item.weight_lb = entry.get("weight_lb")
		if item.tags.is_empty():
			item.tags = ItemInstance._string_list(entry.get("tags"))


## §7: ключ «settings» опционален; без него — дефолты §6.
## До v1.9 сила вибрации хранилась в диапазоне 0–5: умножаем на 20.
func _apply_settings(raw: Variant, save_version: int = SAVE_VERSION) -> void:
	rail_thickness = DEFAULT_RAIL_THICKNESS
	rail_spacing = DEFAULT_RAIL_SPACING
	ui_row_height = DEFAULT_UI_ROW_HEIGHT
	spell_book_filters = []
	vibration = DEFAULT_VIBRATION
	coins_have_weight = true
	modifier_hint_done = false
	if not (raw is Dictionary):
		return
	rail_thickness = clampi(int(raw.get("rail_thickness", DEFAULT_RAIL_THICKNESS)),
			RAIL_THICKNESS_MIN, RAIL_THICKNESS_MAX)
	rail_spacing = clampi(int(raw.get("rail_spacing", DEFAULT_RAIL_SPACING)),
			RAIL_SPACING_MIN, RAIL_SPACING_MAX)
	ui_row_height = clampi(int(raw.get("ui_row_height", DEFAULT_UI_ROW_HEIGHT)),
			UI_ROW_HEIGHT_MIN, UI_ROW_HEIGHT_MAX)
	var books: Variant = raw.get("spell_book_filters")
	if books is Array:
		for book in books:
			var text := str(book).strip_edges()
			if not text.is_empty() and not spell_book_filters.has(text):
				spell_book_filters.append(text)
	if raw.has("vibration"):
		var stored := float(raw.get("vibration", DEFAULT_VIBRATION))
		if save_version < 4:
			stored *= 20.0
		vibration = _snap_vibration(stored)
	coins_have_weight = bool(raw.get("coins_have_weight", true))
	modifier_hint_done = bool(raw.get("modifier_hint_done", false))


## Шкала вибрации 0–100 с шагом 5: значения всегда кратны пяти.
func _snap_vibration(value: float) -> float:
	return clampf(roundf(value / VIBRATION_STEP) * VIBRATION_STEP,
			VIBRATION_MIN, VIBRATION_MAX)


## Подсказка про улучшения нужна только один раз (v1.8).
func take_modifier_hint() -> bool:
	if modifier_hint_done:
		return false
	modifier_hint_done = true
	notify_changed()
	return true


func set_rail_thickness(value: int) -> void:
	var clamped := clampi(value, RAIL_THICKNESS_MIN, RAIL_THICKNESS_MAX)
	if clamped == rail_thickness:
		return
	rail_thickness = clamped
	settings_changed.emit()
	notify_changed()


func set_rail_spacing(value: int) -> void:
	var clamped := clampi(value, RAIL_SPACING_MIN, RAIL_SPACING_MAX)
	if clamped == rail_spacing:
		return
	rail_spacing = clamped
	settings_changed.emit()
	notify_changed()


## Единая высота строк списков: заклинания, подклассы, предметы.
func set_ui_row_height(value: int) -> void:
	var clamped := clampi(value, UI_ROW_HEIGHT_MIN, UI_ROW_HEIGHT_MAX)
	if clamped == ui_row_height:
		return
	ui_row_height = clamped
	settings_changed.emit()
	notify_changed()


## Память фильтра книг в словаре заклинаний (сохраняется между запусками).
func set_spell_book_filters(filters: Array) -> void:
	var clean: Array = []
	for value in filters:
		var text := str(value).strip_edges()
		if not text.is_empty() and not clean.has(text):
			clean.append(text)
	if clean == spell_book_filters:
		return
	spell_book_filters = clean
	notify_changed()


func set_vibration(value: float) -> void:
	var clamped := _snap_vibration(value)
	if is_equal_approx(clamped, vibration):
		return
	vibration = clamped
	settings_changed.emit()
	notify_changed()


func set_coins_have_weight(value: bool) -> void:
	if coins_have_weight == value:
		return
	coins_have_weight = value
	settings_changed.emit()
	notify_changed()


# --- Действия UI ------------------------------------------------------------

func add_item_from_db(db_item: Dictionary) -> ItemInstance:
	var item := ItemInstance.from_db(db_item)
	_fill_item_contents(item, db_item, 0)
	inventory.add_item(item)
	notify_changed()
	return item


## Наборы и сумки получают описанное содержимое из словаря.
func _fill_item_contents(item: ItemInstance, db_item: Dictionary,
		depth: int = 0) -> void:
	_fill_refs(item, db_item.get("contents"), depth)


## Ссылки могут содержать собственное вложенное содержимое (набор → рюкзак).
func _fill_refs(item: ItemInstance, raw: Variant, depth: int) -> void:
	if depth > 4 or not (raw is Array):
		return
	for reference in raw:
		if not (reference is Dictionary):
			continue
		var content_id := str(reference.get("id", ""))
		if content_id.is_empty():
			continue
		var content_db := item_db.get_by_id(content_id) if item_db != null else {}
		if content_db.is_empty():
			continue
		var child := ItemInstance.from_db(content_db)
		child.count = maxi(1, int(reference.get("count", 1)))
		## Это описанное содержимое: его вес уже включён в вес контейнера.
		child.included_in_weight = true
		var nested: Variant = reference.get("contents")
		if nested is Array:
			_fill_refs(child, nested, depth + 1)
		else:
			_fill_item_contents(child, content_db, depth + 1)
		item.contents.append(child)


func add_item(item: ItemInstance) -> void:
	inventory.add_item(item)
	notify_changed()


func delete_item(item_id: String) -> void:
	if inventory.remove_item(item_id):
		notify_changed()


## Вытряхнуть содержимое контейнера в инвентарь.
func empty_container(item_id: String) -> int:
	var moved := inventory.empty_container_into_items(item_id)
	if moved > 0:
		notify_changed()
	return moved


# --- Локальная библиотека своих предметов (v1.9) ---------------------------

func is_custom_item(item: ItemInstance) -> bool:
	if item == null:
		return false
	return item.db_id.is_empty() or item.db_id.begins_with("custom:")


## Словарь для «Все»: записи словаря плюс свои предметы.
func library_entries() -> Array:
	var result: Array = []
	if item_db != null:
		result.append_array(item_db.items)
	result.append_array(custom_items)
	return result


## Сохранить свой предмет в библиотеку (создание или правка).
func save_custom_item(item: ItemInstance) -> Dictionary:
	var entry := _upsert_custom_entry(item)
	notify_changed()
	return entry


func delete_custom_item(entry_id: String) -> bool:
	for index in range(custom_items.size() - 1, -1, -1):
		if str(custom_items[index].get("id", "")) == entry_id:
			custom_items.remove_at(index)
			notify_changed()
			return true
	return false


func _upsert_custom_entry(item: ItemInstance) -> Dictionary:
	var entry_id := item.db_id
	if not entry_id.begins_with("custom:"):
		var suffix := item.id if not item.id.is_empty() else ItemInstance.new_id()
		entry_id = "custom:" + suffix
	item.db_id = entry_id
	var entry := _custom_entry_of(item, entry_id)
	var replaced := false
	for index in range(custom_items.size()):
		if str(custom_items[index].get("id", "")) == entry_id:
			custom_items[index] = entry
			replaced = true
			break
	if not replaced:
		custom_items.append(entry)
	return entry


func _custom_entry_of(item: ItemInstance, entry_id: String) -> Dictionary:
	var charges_max: Variant = null
	if item.charges is Dictionary:
		charges_max = maxi(0, int(item.charges.get("max", 0)))
	return {
		"id": entry_id,
		"name": item.name,
		"category": item.category,
		"item_type": item.item_type,
		"rarity": item.rarity,
		"weight_lb": item.weight_lb,
		"price_cp": item.price_cp,
		"description": item.description,
		"formula": item.formula,
		"attunement": item.attunement,
		"consumable": item.consumable,
		"charges_max": charges_max,
		"effects": item.effects.duplicate(true),
		"tags": item.tags.duplicate(),
		"focus": item.focus,
		"custom": true,
	}


func _sanitize_custom_items(raw: Variant) -> Array:
	var result: Array = []
	if not (raw is Array):
		return result
	for value in raw:
		if not (value is Dictionary):
			continue
		var entry: Dictionary = (value as Dictionary).duplicate(true)
		var entry_id := str(entry.get("id", "")).strip_edges()
		if entry_id.is_empty():
			continue
		if not entry_id.begins_with("custom:"):
			entry_id = "custom:" + entry_id
		entry["id"] = entry_id
		entry["name"] = str(entry.get("name", "Свой предмет"))
		entry["custom"] = true
		result.append(entry)
	return result


## Старые сейвы: свои предметы лежали только в инвентаре — переносим в библиотеку.
func _migrate_custom_items() -> void:
	if inventory == null:
		return
	for item in inventory.items:
		if item is ItemInstance and is_custom_item(item):
			_upsert_custom_entry(item)


# --- Заклинания (v1.15) -----------------------------------------------------

## Словарь заклинаний плюс свои записи — для полноэкранного списка.
func spell_library_entries() -> Array:
	var result: Array = []
	if spell_db != null:
		result.append_array(spell_db.spells)
	result.append_array(custom_spells)
	return result


func spell_by_id(spell_id: String) -> Dictionary:
	if spell_db != null:
		var entry := spell_db.get_by_id(spell_id)
		if not entry.is_empty():
			return entry
	return custom_spell_by_id(spell_id)


func custom_spell_by_id(spell_id: String) -> Dictionary:
	for entry in custom_spells:
		if entry is Dictionary and str(entry.get("id", "")) == spell_id:
			return entry
	return {}


func is_custom_spell(entry: Dictionary) -> bool:
	return bool(entry.get("custom", false)) \
			or str(entry.get("id", "")).begins_with("custom:")


## Создание или правка своего заклинания в локальной библиотеке.
func save_custom_spell(entry: Dictionary) -> Dictionary:
	var stored: Dictionary = entry.duplicate(true)
	var entry_id := str(stored.get("id", "")).strip_edges()
	if not entry_id.begins_with("custom:spell:"):
		entry_id = "custom:spell:%d" % Time.get_ticks_usec()
		## Не затираем чужую запись при совпадении тиков.
		while not custom_spell_by_id(entry_id).is_empty():
			entry_id += "x"
	stored["id"] = entry_id
	stored["custom"] = true
	for index in custom_spells.size():
		if str(custom_spells[index].get("id", "")) == entry_id:
			custom_spells[index] = stored
			notify_changed()
			return stored
	custom_spells.append(stored)
	notify_changed()
	return stored


func delete_custom_spell(spell_id: String) -> bool:
	for index in range(custom_spells.size() - 1, -1, -1):
		if str(custom_spells[index].get("id", "")) == spell_id:
			custom_spells.remove_at(index)
			_remove_spell_from_character(spell_id)
			notify_changed()
			return true
	return false


func _remove_spell_from_character(spell_id: String) -> void:
	for bucket in ["known", "prepared", "spellbook", "pinned"]:
		for class_id in character.classes.keys():
			character.remove_spell(bucket, str(class_id), spell_id)


func _sanitize_custom_spells(raw: Variant) -> Array:
	var result: Array = []
	if not (raw is Array):
		return result
	for value in raw:
		if not (value is Dictionary):
			continue
		var entry: Dictionary = (value as Dictionary).duplicate(true)
		var entry_id := str(entry.get("id", "")).strip_edges()
		if entry_id.is_empty():
			continue
		if not entry_id.begins_with("custom:spell:"):
			entry_id = "custom:spell:" + entry_id
		entry["id"] = entry_id
		entry["name"] = str(entry.get("name", "Своё заклинание"))
		entry["level"] = clampi(int(entry.get("level", 0)), 0, 9)
		entry["custom"] = true
		if not (entry.get("components") is Dictionary):
			entry["components"] = {"v": false, "s": false, "m": ""}
		if not (entry.get("classes") is Array):
			entry["classes"] = []
		if not (entry.get("subclasses") is Array):
			entry["subclasses"] = []
		result.append(entry)
	return result


## Классы персонажа, у которых уже есть магия (третьи кастеры — с подклассом).
func casting_classes() -> Array:
	var result: Array = []
	for class_id in Rules.classes_order():
		if class_has_spells(class_id):
			result.append(class_id)
	return result


func class_has_spells(class_id: String) -> bool:
	if character.class_level(class_id) <= 0:
		return false
	return spell_max_level(class_id) > 0


func spell_max_level(class_id: String) -> int:
	return Rules.class_spell_max_level(class_id, character.class_level(class_id),
			character.class_subclasses)


func prepared_limit(class_id: String) -> int:
	return Rules.class_prepared_limit(class_id, character.class_level(class_id),
			character.stats)


func uses_preparation(class_id: String) -> bool:
	return prepared_limit(class_id) >= 0


func has_spellbook(class_id: String) -> bool:
	return bool(Rules.class_info(class_id).get("spellbook", false))


## Заклинания подкласса «закреплены» и лимит не занимают.
func always_prepared(class_id: String) -> Array:
	return Rules.subclass_spells(class_id, character.subclass_of(class_id),
			character.class_level(class_id))


## Все закреплённые: ручные плюс always_prepared подкласса.
func pinned_spells(class_id: String) -> Array:
	var result := character.spell_list("pinned", class_id)
	for spell_id in always_prepared(class_id):
		if not result.has(spell_id):
			result.append(spell_id)
	return result


func is_spell_pinned(class_id: String, spell_id: String) -> bool:
	return pinned_spells(class_id).has(spell_id)


func toggle_spell_pinned(class_id: String, spell_id: String) -> bool:
	if always_prepared(class_id).has(spell_id):
		return false
	var entry := spell_by_id(spell_id)
	if entry.is_empty() or not spell_available_for(class_id, entry):
		return false
	if character.has_spell("pinned", class_id, spell_id):
		character.remove_spell("pinned", class_id, spell_id)
	else:
		character.add_spell("pinned", class_id, spell_id)
	notify_changed()
	return true


func spell_available_for(class_id: String, entry: Dictionary) -> bool:
	if entry.is_empty() or class_id.is_empty():
		return false
	if int(entry.get("level", 0)) > spell_max_level(class_id):
		return false
	## Свои заклинания доступны всем классам.
	if is_custom_spell(entry):
		return true
	var classes: Variant = entry.get("classes", [])
	if classes is Array and (classes as Array).has(class_id):
		return true
	var subclass := character.subclass_of(class_id)
	if not subclass.is_empty():
		var subclasses: Variant = entry.get("subclasses", [])
		if subclasses is Array and (subclasses as Array).has(subclass):
			return true
		var list_class := Rules.subclass_spell_list(class_id, subclass)
		if not list_class.is_empty() and classes is Array \
				and (classes as Array).has(list_class):
			return true
	return false


func toggle_spell_known(class_id: String, spell_id: String) -> bool:
	if uses_preparation(class_id) or is_spell_pinned(class_id, spell_id):
		return false
	var entry := spell_by_id(spell_id)
	if entry.is_empty() or not spell_available_for(class_id, entry):
		return false
	if character.has_spell("known", class_id, spell_id):
		character.remove_spell("known", class_id, spell_id)
	else:
		character.add_spell("known", class_id, spell_id)
	notify_changed()
	return true


func toggle_spell_prepared(class_id: String, spell_id: String) -> bool:
	if not uses_preparation(class_id) or is_spell_pinned(class_id, spell_id):
		return false
	var entry := spell_by_id(spell_id)
	if entry.is_empty() or not spell_available_for(class_id, entry):
		return false
	if always_prepared(class_id).has(spell_id):
		return false
	if has_spellbook(class_id) and int(entry.get("level", 0)) > 0 \
			and not character.has_spell("spellbook", class_id, spell_id) \
			and not character.has_spell("prepared", class_id, spell_id):
		show_message("Сначала запишите заклинание в книгу")
		return false
	if character.has_spell("prepared", class_id, spell_id):
		character.remove_spell("prepared", class_id, spell_id)
	else:
		character.add_spell("prepared", class_id, spell_id)
	notify_changed()
	return true


func toggle_spellbook(class_id: String, spell_id: String) -> bool:
	if not has_spellbook(class_id):
		return false
	var entry := spell_by_id(spell_id)
	if entry.is_empty() or not spell_available_for(class_id, entry):
		return false
	if character.has_spell("spellbook", class_id, spell_id):
		character.remove_spell("spellbook", class_id, spell_id)
		character.remove_spell("prepared", class_id, spell_id)
	else:
		character.add_spell("spellbook", class_id, spell_id)
	notify_changed()
	return true


## В счётчик подготовки входят только заклинания 1–9 уровня, не закреплённые.
func prepared_count(class_id: String) -> int:
	var total := 0
	var fixed := pinned_spells(class_id)
	for spell_id in character.spell_list("prepared", class_id):
		if fixed.has(spell_id):
			continue
		var entry := spell_by_id(str(spell_id))
		if int(entry.get("level", 0)) > 0:
			total += 1
	return total


func known_count(class_id: String) -> int:
	return character.spell_list("known", class_id).size()


## Известные заклинания 1–9 уровня: заговоры считаются отдельно.
func known_spell_count(class_id: String) -> int:
	var total := 0
	for spell_id in character.spell_list("known", class_id):
		var entry := spell_by_id(str(spell_id))
		if int(entry.get("level", 0)) > 0:
			total += 1
	return total


func cantrips_limit(class_id: String) -> int:
	return Rules.class_cantrips_limit(class_id, character.class_level(class_id),
			character.subclass_of(class_id))


func known_limit(class_id: String) -> int:
	return Rules.class_known_limit(class_id, character.class_level(class_id),
			character.subclass_of(class_id))


## Заговоры лежат в prepared у подготовляющих и в known у известных.
func cantrips_count(class_id: String) -> int:
	var bucket := "prepared" if uses_preparation(class_id) else "known"
	var total := 0
	for spell_id in character.spell_list(bucket, class_id):
		var entry := spell_by_id(str(spell_id))
		if int(entry.get("level", -1)) == 0:
			total += 1
	return total


## Подпись лимитов для карточки/словаря: подготовка/известные и заговоры.
func spell_limits_text(class_id: String) -> String:
	if class_id.is_empty():
		return ""
	var parts: Array = []
	if uses_preparation(class_id):
		parts.append("Подготовка %d/%d" % [prepared_count(class_id),
				prepared_limit(class_id)])
	else:
		var limit := known_limit(class_id)
		if limit >= 0:
			parts.append("Известно %d/%d" % [known_spell_count(class_id), limit])
		else:
			parts.append("Известно %d" % known_spell_count(class_id))
	var cantrip_limit := cantrips_limit(class_id)
	var cantrip_count := cantrips_count(class_id)
	if cantrip_limit > 0 or cantrip_count > 0:
		parts.append("Заговоры %d/%d" % [cantrip_count, cantrip_limit])
	return " · ".join(parts)


## Классы, где уровень вырос с момента последней подсказки (v1.15).
func pending_spell_levels() -> Dictionary:
	var result: Dictionary = {}
	for class_id in casting_classes():
		var level := character.class_level(class_id)
		if level > character.level_seen_for(class_id):
			result[class_id] = level
	return result


func mark_spell_levels_seen() -> bool:
	var pending := pending_spell_levels()
	if pending.is_empty():
		return false
	for class_id in pending.keys():
		character.mark_level_seen(str(class_id), int(pending[class_id]))
	notify_changed()
	return true


func equip_item(item_id: String) -> Dictionary:
	var result := inventory.equip(item_id)
	if result.get("ok", false):
		notify_changed()
	else:
		show_message(str(result.get("message", "")))
	return result


func attune_item(item_id: String) -> Dictionary:
	var result := inventory.attune(item_id, character.attunement_limit)
	if result.get("ok", false):
		notify_changed()
	else:
		show_message(str(result.get("message", "")))
	return result


func unattune_item(item_id: String) -> void:
	inventory.unattune(item_id)
	notify_changed()


func unequip_item(item_id: String) -> void:
	inventory.unequip(item_id)
	notify_changed()


func set_class_level(class_id: String, level: int) -> void:
	var before := Rules.hit_dice_max(character.classes)
	character.set_class_level(class_id, level)
	var after := Rules.hit_dice_max(character.classes)
	## Новые уровни дают новые кости хитов; старые остатки сохраняются.
	for key in Rules.HIT_DIE_KEYS:
		var gained := int(after[key]) - int(before[key])
		if gained > 0 and character.hit_dice.has(key):
			character.hit_dice[key] = int(character.hit_dice[key]) + gained
	Rules.sync_character(character)
	notify_changed()


func set_class_subclass(class_id: String, subclass_id: String) -> void:
	character.set_class_subclass(class_id, subclass_id)
	Rules.sync_character(character)
	notify_changed()


func set_resource_recharge(resource_id: String, recharge: String) -> void:
	character.set_resource_recharge(resource_id, recharge)
	notify_changed()


func set_hit_die(key: String, value: int) -> void:
	character.set_hit_die(key, value)
	notify_changed()


func short_rest() -> Dictionary:
	var result := Rules.apply_short_rest(character)
	notify_changed()
	return result


func long_rest() -> Dictionary:
	var result := Rules.apply_long_rest(character)
	notify_changed()
	return result


func set_stat(stat_key: String, value: int) -> void:
	character.set_stat(stat_key, value)
	Rules.sync_character(character)
	notify_changed()


func set_size(size_key: String) -> void:
	character.set_size(size_key)
	notify_changed()


func set_hp_max(value: int) -> void:
	character.set_hp_max(value)
	notify_changed()


func adjust_hp(delta: int) -> void:
	character.adjust_hp(delta)
	notify_changed()


func set_hp_cur(value: int) -> void:
	character.set_hp_cur(value)
	notify_changed()


func set_temp_hp(value: int) -> void:
	character.set_temp_hp(value)
	notify_changed()


func set_concentration(value: int) -> void:
	character.set_concentration(value)
	notify_changed()


func set_exhaustion(value: int) -> void:
	character.set_exhaustion(value)
	notify_changed()


func set_death_success(value: int) -> void:
	character.set_death_success(value)
	notify_changed()


func set_death_fail(value: int) -> void:
	character.set_death_fail(value)
	notify_changed()


func set_attunement_limit(value: int) -> void:
	character.attunement_limit = clampi(value, 0, 20)
	notify_changed()


func set_cast_stat(stat_key: String) -> void:
	character.cast_stat = stat_key if stat_key in ["int", "wis", "cha"] else ""
	notify_changed()


func set_carry_override(value: Variant) -> void:
	if value == null:
		character.carry_override = null
	else:
		character.carry_override = maxf(0.0, float(value))
	notify_changed()


func set_slot_remaining(level_index: int, maximum: int, remaining: int) -> void:
	character.set_slot_remaining(level_index, maximum, remaining)
	notify_changed()


func set_pact_remaining(pact_count: int, remaining: int) -> void:
	character.set_pact_remaining(pact_count, remaining)
	notify_changed()


func reset_all() -> void:
	ensure_profile()
	var kept_name := active_profile_name()
	character = CharacterState.new()
	if kept_name != "Без имени":
		character.char_name = kept_name
	inventory = InventoryState.new()
	custom_items.clear()
	custom_spells.clear()
	Rules.sync_character(character)
	_store_active_profile()
	notify_changed()
	save_to(save_path)
