extends Control
## Оболочка приложения: три страницы и нижняя панель вкладок.

const PAGE_PATHS := [
	"res://scenes/tracker_page.tscn",
	"res://scenes/inventory_page.tscn",
	"res://scenes/settings_page.tscn",
]
const TAB_TITLES := ["Трекер", "Инвентарь", "Настройки"]

var _pages: Array[Control] = []
var _tab_buttons: Array[Button] = []
var _toast: Label
var _toast_timer: Timer
var _current := -1


func _ready() -> void:
	theme = AppTheme.build()
	_build_background()
	get_tree().node_added.connect(_on_node_added)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "top", "right", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 8)
	add_child(margin)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	margin.add_child(column)

	var host := Control.new()
	host.size_flags_vertical = Control.SIZE_EXPAND_FILL
	host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_child(host)

	_toast = Label.new()
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_toast.add_theme_color_override("font_color", AppTheme.PARCHMENT_TEXT)
	_toast.visible = false
	column.add_child(_toast)

	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 6)
	column.add_child(tabs)

	for index in PAGE_PATHS.size():
		var scene: PackedScene = load(PAGE_PATHS[index])
		var page: Control = scene.instantiate()
		page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		page.visible = false
		host.add_child(page)
		_pages.append(page)

		var tab := Button.new()
		tab.text = TAB_TITLES[index]
		tab.toggle_mode = true
		tab.custom_minimum_size = Vector2(0, 88)
		tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tab.add_theme_font_size_override("font_size", 20)
		tab.pressed.connect(_select_tab.bind(index))
		tabs.add_child(tab)
		_tab_buttons.append(tab)

	_toast_timer = Timer.new()
	_toast_timer.one_shot = true
	_toast_timer.wait_time = 3.5
	_toast_timer.timeout.connect(func() -> void: _toast.visible = false)
	add_child(_toast_timer)

	App.message.connect(_show_toast)
	_select_tab(0)


## Фон окна — тёмное дерево из процедурного вытянутого шума (§14).
## Если текстура недоступна, остаётся сплошной цвет-подложка.
func _build_background() -> void:
	var solid := ColorRect.new()
	solid.color = AppTheme.WOOD_DARK
	solid.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	solid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(solid)

	var texture := AppTheme.wood_texture()
	if texture == null:
		return
	var background := TextureRect.new()
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	background.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	background.stretch_mode = TextureRect.STRETCH_SCALE
	background.texture = texture
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(background)


func _select_tab(index: int) -> void:
	if index < 0 or index >= _pages.size():
		return
	_current = index
	for page_index in _pages.size():
		_pages[page_index].visible = page_index == index
		_tab_buttons[page_index].button_pressed = page_index == index
	## §4: пока открыт трекер, экран не гаснет (Android FLAG_KEEP_SCREEN_ON).
	if DisplayServer.has_method("screen_set_keep_on"):
		DisplayServer.screen_set_keep_on(index == 0)


func _show_toast(text: String) -> void:
	if text.strip_edges().is_empty():
		return
	_toast.text = text
	_toast.visible = true
	_toast_timer.start()


# --- Подъём поля над клавиатурой (§5, v1.3) ---------------------------------

func _on_node_added(node: Node) -> void:
	if not (node is LineEdit or node is TextEdit):
		return
	if not is_ancestor_of(node):
		return
	var field := node as Control
	TouchFocus.attach(field)
	field.focus_entered.connect(_on_field_focused.bind(field))


func _on_field_focused(field: Control) -> void:
	if not is_instance_valid(field) or not field.is_inside_tree():
		return
	## Поля с TouchFocus поднимают страницу только после тапа, не при свайпе.
	if field.has_meta("touch_focus"):
		if bool(field.get_meta("touch_tapped", false)):
			field.set_meta("touch_tapped", false)
		else:
			return
	_reveal_field(field)


func _reveal_field(field: Control) -> void:
	var keyboard := _keyboard_canvas_height()
	var scroll := _find_scroll_ancestor(field)
	if scroll != null:
		KeyboardRiser.reveal(scroll, field, keyboard)
	var popup := _find_popup_ancestor(field)
	if popup != null:
		popup.call("lift_for_keyboard", keyboard)


func _find_scroll_ancestor(node: Node) -> ScrollContainer:
	var current := node.get_parent()
	while current != null:
		if current is ScrollContainer:
			return current as ScrollContainer
		current = current.get_parent()
	return null


func _find_popup_ancestor(node: Node) -> Control:
	var current := node.get_parent()
	while current != null:
		## Любой попап с lift_for_keyboard (NumberEntryPopup, ItemBrowserPopup).
		if current is Control and current.has_method("lift_for_keyboard"):
			return current as Control
		current = current.get_parent()
	return null


## Высота клавиатуры в координатах интерфейса (на десктопе 0).
func _keyboard_canvas_height() -> float:
	var physical := float(DisplayServer.virtual_keyboard_get_height())
	if physical <= 0.0:
		return 0.0
	var window := get_window()
	if window == null or window.size.y <= 0:
		return physical
	return physical * get_viewport_rect().size.y / float(window.size.y)
