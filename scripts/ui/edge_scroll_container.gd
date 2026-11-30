class_name EdgeScrollContainer
extends ScrollContainer
## Прокрутка только за правой кромкой экрана (§4, v1.3).
## Обычный свайп по контенту не листает: нативный драг отключён большим
## deadzone, а события в центре поглощаются. Правая зона ~64 px — Control
## поверх страницы (латунная полоса с индикатором позиции) — прокручивает
## контейнер программно. Применяется ко всем трём вкладкам.

const EDGE_WIDTH := 64.0
const EDGE_COLOR := Color(0.541, 0.427, 0.231, 0.14)
const EDGE_LINE := Color(0.541, 0.427, 0.231, 0.55)
const KNOB_COLOR := Color(0.541, 0.427, 0.231, 0.85)

var _edge_dragging := false
var _touch_seen := false
var _edge_overlay: Control = null


class EdgeZone extends Control:
	const ZONE_COLOR := Color(0.541, 0.427, 0.231, 0.14)
	const ZONE_LINE := Color(0.541, 0.427, 0.231, 0.55)
	const KNOB := Color(0.541, 0.427, 0.231, 0.85)

	var host: EdgeScrollContainer = null

	func _draw() -> void:
		if host == null:
			return
		draw_rect(Rect2(0.0, 0.0, size.x, size.y), ZONE_COLOR, true)
		draw_line(Vector2(1.0, 0.0), Vector2(1.0, size.y), ZONE_LINE, 2.0)
		if not host.has_scroll_range():
			return
		var knob_height := clampf(size.y * 0.22, 56.0, 160.0)
		var travel := maxf(0.0, size.y - knob_height)
		var top := travel * host.scroll_ratio()
		var style := StyleBoxFlat.new()
		style.bg_color = KNOB
		style.set_corner_radius_all(int(size.x * 0.3))
		draw_style_box(style, Rect2(6.0, top, size.x - 12.0, knob_height))

	func _gui_input(event: InputEvent) -> void:
		if host != null:
			host.handle_edge_input(event)


func _ready() -> void:
	horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	## Большой deadzone полностью отключает нативный драг пальцем.
	scroll_deadzone = 1000000
	mouse_filter = Control.MOUSE_FILTER_STOP
	resized.connect(_update_overlay)
	item_rect_changed.connect(_update_overlay)
	get_v_scroll_bar().value_changed.connect(_on_scroll_changed)
	call_deferred("_ensure_overlay")


func _exit_tree() -> void:
	if _edge_overlay != null and is_instance_valid(_edge_overlay):
		_edge_overlay.queue_free()
	_edge_overlay = null


## Обычный драг по контенту поглощается и НЕ прокручивает; прокрутка —
## только от события в правой кромке или программным edge_scroll_by().
func _gui_input(event: InputEvent) -> void:
	if event is InputEventScreenDrag:
		_touch_seen = true
		if is_edge_position(event.position.x):
			edge_scroll_by(-event.relative.y)
		accept_event()
	elif event is InputEventScreenTouch:
		_touch_seen = true
		_edge_dragging = event.pressed
		accept_event()
	elif event is InputEventMouseMotion:
		if is_edge_position(event.position.x):
			handle_edge_input(event)
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_edge_dragging = event.pressed
		if is_edge_position(event.position.x):
			handle_edge_input(event)
		accept_event()


func is_edge_position(local_x: float) -> bool:
	return local_x >= size.x - EDGE_WIDTH


func handle_edge_input(event: InputEvent) -> void:
	if event is InputEventScreenDrag:
		_touch_seen = true
		edge_scroll_by(-event.relative.y)
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_edge_dragging = event.pressed
	elif event is InputEventMouseMotion and _edge_dragging:
		## При emulate_touch_from_mouse мышь дублирует touch — не скроллим дважды.
		if not _touch_seen:
			edge_scroll_by(-event.relative.y)


## Программная прокрутка на delta пикселей (клампится диапазоном).
func edge_scroll_by(delta: float) -> void:
	var maximum := KeyboardRiser.scroll_range(self)
	var next := clampf(float(scroll_vertical) + delta, 0.0, maximum)
	scroll_vertical = int(round(next))
	_queue_overlay_redraw()


func scroll_ratio() -> float:
	var maximum := KeyboardRiser.scroll_range(self)
	if maximum <= 0.0:
		return 0.0
	return clampf(float(scroll_vertical) / maximum, 0.0, 1.0)


func has_scroll_range() -> bool:
	return KeyboardRiser.scroll_range(self) > 0.0


func _on_scroll_changed(_value: float) -> void:
	_queue_overlay_redraw()


# --- Краевая зона -----------------------------------------------------------

func _ensure_overlay() -> void:
	if not is_inside_tree():
		return
	if _edge_overlay != null and is_instance_valid(_edge_overlay):
		return
	var host := _overlay_host()
	if host == null:
		return
	var zone := EdgeZone.new()
	zone.name = "EdgeScrollZone"
	zone.host = self
	zone.mouse_filter = Control.MOUSE_FILTER_STOP
	zone.focus_mode = Control.FOCUS_NONE
	host.add_child(zone)
	_edge_overlay = zone
	_update_overlay()


func _overlay_host() -> Control:
	var node := get_parent()
	var fallback: Control = null
	while node != null:
		if node is Control:
			fallback = node as Control
			if not (node is Container):
				return fallback
		node = node.get_parent()
	return fallback


func _update_overlay() -> void:
	if _edge_overlay == null or not is_instance_valid(_edge_overlay):
		return
	if not is_inside_tree() or not _edge_overlay.is_inside_tree():
		return
	var rect := get_global_rect()
	_edge_overlay.global_position = Vector2(
			rect.position.x + rect.size.x - EDGE_WIDTH, rect.position.y)
	_edge_overlay.size = Vector2(EDGE_WIDTH, rect.size.y)
	_edge_overlay.queue_redraw()


func _queue_overlay_redraw() -> void:
	if _edge_overlay != null and is_instance_valid(_edge_overlay):
		_edge_overlay.queue_redraw()
