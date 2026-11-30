class_name AutoScrollContainer
extends ScrollContainer
## Обычная прокрутка свайпом (v1.5). Справа нет постоянной полосы:
## тонкий индикатор прогресса появляется только во время прокрутки
## и исчезает через HIDE_DELAY. Он нарисован поверх страницы и не
## занимает места в вёрстке.

const HINT_WIDTH := 5.0
const HINT_MARGIN := 8.0
const HINT_MIN_HEIGHT := 32.0
const HIDE_DELAY := 0.8

var _hint: Control = null
var _hide_timer: Timer = null


class ScrollHint extends Control:
	const COLOR := Color(0.541, 0.427, 0.231, 0.55)

	var host: AutoScrollContainer = null

	func _draw() -> void:
		if host == null or not host.has_scroll_range():
			return
		var total := host.scroll_maximum()
		if total <= 0.0:
			return
		var page_ratio := clampf(host.scroll_page() / total, 0.06, 1.0)
		var knob := maxf(AutoScrollContainer.HINT_MIN_HEIGHT, size.y * page_ratio)
		var travel := maxf(0.0, size.y - knob)
		var top := travel * host.scroll_ratio()
		var style := StyleBoxFlat.new()
		style.bg_color = COLOR
		style.set_corner_radius_all(int(size.x * 0.5))
		draw_style_box(style, Rect2(0.0, top, size.x, knob))


func _ready() -> void:
	horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	get_v_scroll_bar().value_changed.connect(_on_scrolled)
	resized.connect(_update_hint_rect)
	item_rect_changed.connect(_update_hint_rect)
	_hide_timer = Timer.new()
	_hide_timer.one_shot = true
	_hide_timer.wait_time = HIDE_DELAY
	_hide_timer.timeout.connect(_hide_hint)
	add_child(_hide_timer)
	call_deferred("_ensure_hint")


func _exit_tree() -> void:
	if _hint != null and is_instance_valid(_hint):
		_hint.queue_free()
	_hint = null


func _on_scrolled(_value: float) -> void:
	_ensure_hint()
	if _hint == null:
		return
	_hint.visible = true
	_update_hint_rect()
	_hint.queue_redraw()
	if _hide_timer != null:
		_hide_timer.start()


func _hide_hint() -> void:
	if _hint != null and is_instance_valid(_hint):
		_hint.visible = false


func _ensure_hint() -> void:
	if not is_inside_tree():
		return
	if _hint != null and is_instance_valid(_hint):
		return
	var host := _overlay_host()
	if host == null:
		return
	var hint := ScrollHint.new()
	hint.name = "ScrollHint"
	hint.host = self
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hint.focus_mode = Control.FOCUS_NONE
	hint.visible = false
	host.add_child(hint)
	_hint = hint
	_update_hint_rect()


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


func _update_hint_rect() -> void:
	if _hint == null or not is_instance_valid(_hint):
		return
	if not is_inside_tree() or not _hint.is_inside_tree():
		return
	var rect := get_global_rect()
	_hint.global_position = Vector2(
			rect.position.x + rect.size.x - HINT_MARGIN - HINT_WIDTH,
			rect.position.y + HINT_MARGIN)
	_hint.size = Vector2(HINT_WIDTH, maxf(0.0, rect.size.y - HINT_MARGIN * 2.0))
	_hint.queue_redraw()


## Полная высота содержимого и видимая высота — для индикатора.
func scroll_maximum() -> float:
	return maxf(0.0, get_v_scroll_bar().max_value)


func scroll_page() -> float:
	return get_v_scroll_bar().page


func scroll_ratio() -> float:
	var maximum := scroll_maximum() - scroll_page()
	if maximum <= 0.0:
		return 0.0
	return clampf(float(scroll_vertical) / maximum, 0.0, 1.0)


func has_scroll_range() -> bool:
	return scroll_maximum() - scroll_page() > 0.0
