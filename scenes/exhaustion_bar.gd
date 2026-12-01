class_name ExhaustionBar
extends Control
## Горизонтальная шкала истощения (v1.9): уровни 0–5, пять делений.
## Стоит справа от кнопок отдыха; тап и драг ставят ближайший уровень.

signal value_changed(value: int)

const MAX_VALUE := 5
const TRACK_COLOR := Color(0.796, 0.718, 0.549)
const POCKET_COLOR := Color(0.749, 0.663, 0.494)
const POCKET_ACTIVE := Color(0.612, 0.533, 0.376)
const NUMBER_COLOR := Color(0.353, 0.275, 0.196)
const BALL_RIM := Color(0.494, 0.506, 0.514)
const BALL_BODY := Color(0.769, 0.776, 0.780)
const BALL_SHINE := Color(0.973, 0.976, 0.976)

var value: int = 0
var vibration_strength: float = 40.0

var _dragging := false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_NONE
	custom_minimum_size = Vector2(0, 64)
	resized.connect(queue_redraw)
	queue_redraw()


func set_value(new_value: int, notify: bool = false) -> void:
	var clamped := clampi(new_value, 0, MAX_VALUE)
	if clamped == value:
		return
	value = clamped
	queue_redraw()
	if notify:
		value_changed.emit(value)


func set_vibration_strength(strength: float) -> void:
	vibration_strength = clampf(strength, 0.0, 100.0)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		_dragging = event.pressed
		if event.pressed:
			_set_from_x(event.position.x)
		accept_event()
	elif event is InputEventScreenDrag:
		if _dragging:
			_set_from_x(event.position.x)
		accept_event()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_dragging = event.pressed
		if event.pressed:
			_set_from_x(event.position.x)
		accept_event()
	elif event is InputEventMouseMotion and _dragging:
		_set_from_x(event.position.x)
		accept_event()


func _set_from_x(local_x: float) -> void:
	var next := _value_at(local_x)
	if next == value:
		return
	set_value(next, true)
	var milliseconds := Rules.vibration_ms(vibration_strength)
	if milliseconds > 0:
		Input.vibrate_handheld(milliseconds)


func _value_at(local_x: float) -> int:
	var thickness := _thickness()
	var left := thickness * 0.5 + 8.0
	var right := maxf(left, size.x - thickness * 0.5 - 8.0)
	if right <= left:
		return 0
	var spacing := (right - left) / float(MAX_VALUE)
	if spacing <= 0.0:
		return 0
	return clampi(roundi((local_x - left) / spacing), 0, MAX_VALUE)


func _thickness() -> float:
	return clampf(size.y * 0.36, 14.0, 24.0)


func _pocket_x(index: int, thickness: float) -> float:
	var left := thickness * 0.5 + 8.0
	var right := maxf(left, size.x - thickness * 0.5 - 8.0)
	return left + (right - left) * float(index) / float(MAX_VALUE)


func _draw() -> void:
	var thickness := _thickness()
	var track_y := size.y * 0.42
	var left := _pocket_x(0, thickness)
	var right := _pocket_x(MAX_VALUE, thickness)
	var pocket_radius := thickness * 0.5 + 1.5
	var ball_radius := thickness * 0.5 + 2.5

	var track_style := StyleBoxFlat.new()
	track_style.bg_color = TRACK_COLOR
	track_style.set_corner_radius_all(int(thickness * 0.5))
	draw_style_box(track_style, Rect2(left, track_y - thickness * 0.5,
			maxf(thickness, right - left), thickness))

	var font := get_theme_default_font()
	if font == null:
		font = ThemeDB.fallback_font
	var font_size := clampi(roundi(thickness * 0.55), 10, 14)

	for index in MAX_VALUE + 1:
		var center := Vector2(_pocket_x(index, thickness), track_y)
		if index == value:
			draw_circle(center, pocket_radius + 1.0, POCKET_ACTIVE, true, -1.0, true)
		draw_circle(center, pocket_radius, POCKET_COLOR, true, -1.0, true)
		## Подписи 1–5; нулевой уровень — пустая левая лунка.
		if index > 0:
			draw_string(font, Vector2(center.x - font_size * 0.35,
					track_y + thickness * 0.5 + font_size + 2.0), str(index),
					HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size, NUMBER_COLOR)

	var ball_center := Vector2(_pocket_x(value, thickness), track_y)
	draw_circle(ball_center, ball_radius, BALL_RIM, true, -1.0, true)
	draw_circle(ball_center, ball_radius - maxf(1.0, thickness * 0.06), BALL_BODY,
			true, -1.0, true)
	draw_circle(ball_center + Vector2(-ball_radius * 0.3, -ball_radius * 0.3),
			ball_radius * 0.34, BALL_SHINE, true, -1.0, true)
