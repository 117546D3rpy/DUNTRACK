class_name TrackerRail
extends Control
## Вертикальная рельса физического трекера: прорезь с лунками 0..max,
## мелкие цифры у лунок и стальной шарик на текущем значении.
## Геометрия v1.3 (§4): шаг лунок ЕДИНЫЙ = толщина × 1.4, высота рельсы
## = (max + 1) × шаг — рельса занимает столько места, сколько требует шкала.
## Тап ставит ближайшую лунку; драг — тугой (гистерезис), с вибрацией.

signal value_changed(value: int)

const DEFAULT_THICKNESS := 28
const MIN_THICKNESS := 8.0
const MAX_THICKNESS := 64.0
## Оставлено для чистой snap_value (совместимость с тапами старого вида).
const PAD_VERTICAL := 20.0
const SIDE_PADDING := 4.0

const TRACK_COLOR := Color(0.796, 0.718, 0.549)
const POCKET_COLOR := Color(0.749, 0.663, 0.494)
const POCKET_ACTIVE := Color(0.612, 0.533, 0.376)
const NUMBER_COLOR := Color(0.353, 0.275, 0.196)
const BALL_RIM := Color(0.494, 0.506, 0.514)
const BALL_BODY := Color(0.769, 0.776, 0.780)
const BALL_SHINE := Color(0.973, 0.976, 0.976)
## Шарик из красной меди — для магии договора.
const COPPER_RIM := Color(0.588, 0.271, 0.173)
const COPPER_BODY := Color(0.804, 0.427, 0.290)
const COPPER_SHINE := Color(0.949, 0.706, 0.549)

var max_value: int = 9
var value: int = 0
var show_numbers := true
## Шаг подписи лунки: 1, 10 или 100 (§4). Значение рельсы — индекс лунки.
var step: int = 1
## Толщина канавки/шарика из настроек приложения (§6).
var rail_thickness: int = DEFAULT_THICKNESS
## Сила вибрации 0–100 с шагом 5; 0 — выключено, на десктопе вызов и так no-op.
var vibration_strength: float = 40.0
## Шарик из красной меди (магия договора) вместо стального.
var copper_ball := false

var _dragging := false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_NONE
	resized.connect(queue_redraw)
	_apply_geometry()
	queue_redraw()


func setup(maximum: int, current: int, label_step: int = 1, thickness: int = -1) -> void:
	max_value = maxi(0, maximum)
	step = label_step if label_step in [1, 10, 100] else 1
	if thickness > 0:
		rail_thickness = clampi(thickness, int(MIN_THICKNESS), int(MAX_THICKNESS))
	value = clampi(current, 0, max_value)
	_apply_geometry()
	queue_redraw()


func set_thickness(thickness: int) -> void:
	rail_thickness = clampi(thickness, int(MIN_THICKNESS), int(MAX_THICKNESS))
	_apply_geometry()
	queue_redraw()


func set_vibration_strength(strength: float) -> void:
	vibration_strength = clampf(strength, 0.0, 100.0)


func set_value(new_value: int, notify: bool = false) -> void:
	var clamped := clampi(new_value, 0, max_value)
	if clamped == value:
		return
	value = clamped
	queue_redraw()
	if notify:
		value_changed.emit(value)


# --- Чистая математика рельсы ----------------------------------------------

## Порядковый номер лунки → подпись с шагом (10, 20 … 90 / 100, 200 … 900).
static func pocket_label(index: int, label_step: int) -> String:
	return str(index * label_step)


## Шаг между лунками: ЕДИНЫЙ для всех рельс (§4).
static func pocket_step(thickness: float) -> float:
	return maxf(MIN_THICKNESS, thickness) * 1.4


## Высота рельсы пропорциональна числу лунок: (max + 1) × шаг.
static func rail_height_for(maximum: int, thickness: float) -> float:
	return float(maxi(0, maximum) + 1) * pocket_step(thickness)


static func pocket_radius(thickness: float) -> float:
	return maxf(MIN_THICKNESS, thickness) * 0.5 + 1.5


static func ball_radius(thickness: float) -> float:
	return maxf(MIN_THICKNESS, thickness) * 0.5 + 2.5


static func number_font_size(thickness: float) -> int:
	return clampi(roundi(maxf(MIN_THICKNESS, thickness) * 0.5), 9, 18)


## Цифры лунок рисуются внутри рельсы, отдельной колонки справа нет.
static func rail_width(thickness: float, _with_numbers: bool) -> float:
	var safe := maxf(MIN_THICKNESS, thickness)
	return safe + SIDE_PADDING * 2.0


## Значение, к которому прилипает шарик при координате local_y (тап).
static func snap_value(local_y: float, height: float, maximum: int,
		top_pad: float = PAD_VERTICAL, bottom_pad: float = PAD_VERTICAL) -> int:
	if maximum <= 0:
		return 0
	var usable := height - top_pad - bottom_pad
	if usable <= 0.0:
		return 0
	var ratio := 1.0 - (local_y - top_pad) / usable
	return clampi(roundi(ratio * float(maximum)), 0, maximum)


## Координата центра лунки для значения (0 — внизу, максимум — вверху).
static func value_position(target: int, maximum: int, height: float,
		top_pad: float = PAD_VERTICAL, bottom_pad: float = PAD_VERTICAL) -> float:
	var usable := height - top_pad - bottom_pad
	if maximum <= 0 or usable <= 0.0:
		return top_pad
	var clamped := clampi(target, 0, maximum)
	return (height - bottom_pad) - usable * float(clamped) / float(maximum)


## Центр лунки по геометрии v1.3 (полшага от края).
static func pocket_y(target: int, maximum: int, height: float, thickness: float) -> float:
	var spacing := pocket_step(thickness)
	var bottom_center := height - spacing * 0.5
	return bottom_center - float(clampi(target, 0, maximum)) * spacing


## Непрерывная координата пальца в индексах лунок (0 — нижняя лунка).
static func pointer_index(local_y: float, height: float, thickness: float) -> float:
	var spacing := pocket_step(thickness)
	if spacing <= 0.0:
		return 0.0
	var bottom_center := height - spacing * 0.5
	return (bottom_center - local_y) / spacing


## Тугой ход (§4): лунка принимается только когда палец пересёк центр
## СОСЕДНЕЙ лунки. Внутри текущей — значение не меняется (гистерезис).
static func drag_value(current: int, pointer_value: float) -> int:
	var index := float(current)
	if pointer_value >= index + 1.0:
		return floori(pointer_value)
	if pointer_value <= index - 1.0:
		return ceili(pointer_value)
	return current


# --- Ввод -------------------------------------------------------------------

func _gui_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		_dragging = event.pressed
		if event.pressed:
			_set_from_y(event.position.y, false)
		accept_event()
	elif event is InputEventScreenDrag:
		if _dragging:
			_set_from_y(event.position.y, true)
		accept_event()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_dragging = event.pressed
		if event.pressed:
			_set_from_y(event.position.y, false)
		accept_event()
	elif event is InputEventMouseMotion and _dragging:
		_set_from_y(event.position.y, true)
		accept_event()


func _set_from_y(local_y: float, tight: bool) -> void:
	var previous := value
	var next: int
	if tight:
		var pointer := pointer_index(local_y, size.y, rail_thickness)
		next = clampi(drag_value(value, pointer), 0, max_value)
	else:
		var half_step := pocket_step(rail_thickness) * 0.5
		next = snap_value(local_y, size.y, max_value, half_step, half_step)
	if next == previous:
		return
	set_value(next, true)
	_vibrate()


func _vibrate() -> void:
	var milliseconds := Rules.vibration_ms(vibration_strength)
	if milliseconds > 0:
		Input.vibrate_handheld(milliseconds)


# --- Рисование --------------------------------------------------------------

func _draw() -> void:
	var height := size.y
	var thickness := float(rail_thickness)
	var spacing := pocket_step(thickness)
	var track_x := _track_center_x()
	var pocket_radius := pocket_radius(thickness)
	var ball_radius := ball_radius(thickness)
	var top_center := spacing * 0.5
	var bottom_center := height - spacing * 0.5

	var track_style := StyleBoxFlat.new()
	track_style.bg_color = TRACK_COLOR
	track_style.set_corner_radius_all(int(thickness * 0.5))
	draw_style_box(track_style, Rect2(track_x - thickness * 0.5, top_center,
			thickness, maxf(thickness, bottom_center - top_center)))

	var font := get_theme_default_font()
	if font == null:
		font = ThemeDB.fallback_font
	var number_size := number_font_size(thickness)

	for pocket in max_value + 1:
		var center := Vector2(track_x, pocket_y(pocket, max_value, height, thickness))
		if pocket == value:
			draw_circle(center, pocket_radius + 1.0, POCKET_ACTIVE, true, -1.0, true)
		draw_circle(center, pocket_radius, POCKET_COLOR, true, -1.0, true)

	## Значения — внутри лунок и ПОД шариком (рисуются раньше него).
	## Нулевую лунку не подписываем.
	if show_numbers:
		for pocket in range(1, max_value + 1):
			var center := Vector2(track_x, pocket_y(pocket, max_value, height, thickness))
			var text := pocket_label(pocket, step)
			var text_width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT,
					-1.0, number_size).x
			draw_string(font,
					Vector2(center.x - text_width * 0.5, center.y + number_size * 0.36),
					text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, number_size, NUMBER_COLOR)

	var ball_center := Vector2(track_x, pocket_y(value, max_value, height, thickness))
	var rim_color := COPPER_RIM if copper_ball else BALL_RIM
	var body_color := COPPER_BODY if copper_ball else BALL_BODY
	var shine_color := COPPER_SHINE if copper_ball else BALL_SHINE
	draw_circle(ball_center, ball_radius, rim_color, true, -1.0, true)
	draw_circle(ball_center, ball_radius - maxf(1.0, thickness * 0.06), body_color, true, -1.0, true)
	draw_circle(ball_center + Vector2(-ball_radius * 0.3, -ball_radius * 0.3),
			ball_radius * 0.34, shine_color, true, -1.0, true)


func _track_center_x() -> float:
	return SIDE_PADDING + float(rail_thickness) * 0.5


func _apply_geometry() -> void:
	var width := rail_width(float(rail_thickness), show_numbers)
	var height := rail_height_for(max_value, float(rail_thickness))
	custom_minimum_size = Vector2(width, height)
	update_minimum_size()
