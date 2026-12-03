class_name RailToggle
extends Control
## Тумблер в стиле рельсы: короткая горизонтальная канавка с шариком.
## Длина канавки — два деления рельсы, высота согласована с толщиной рельс.

signal toggled(value: bool)

var text := ""
var button_pressed := false
var thickness := TrackerRail.DEFAULT_THICKNESS

var _label: Label


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_NONE
	_label = Label.new()
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label.add_theme_font_size_override("font_size", 18)
	_label.add_theme_color_override("font_color", AppTheme.INK)
	add_child(_label)
	resized.connect(_layout)
	_update_minimum()
	_layout()


func setup(value_text: String, pressed: bool, rail_thickness: int = -1) -> void:
	text = value_text
	button_pressed = pressed
	if rail_thickness > 0:
		thickness = rail_thickness
	_update_minimum()
	_layout()
	queue_redraw()


func set_pressed_no_signal(value: bool) -> void:
	if button_pressed == value:
		return
	button_pressed = value
	queue_redraw()


func set_thickness(value: int) -> void:
	if thickness == value:
		return
	thickness = clampi(value, 12, 48)
	_update_minimum()
	_layout()
	queue_redraw()


func _track_width() -> float:
	return TrackerRail.pocket_step(float(thickness)) * 2.0


func _update_minimum() -> void:
	var font := get_theme_default_font()
	if font == null:
		font = ThemeDB.fallback_font
	var text_width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT,
			-1.0, 18).x
	custom_minimum_size = Vector2(_track_width() + 12.0 + text_width + 4.0,
			float(thickness) + 12.0)
	update_minimum_size()


func _layout() -> void:
	if _label == null:
		return
	var track_width := _track_width()
	_label.text = text
	_label.position = Vector2(track_width + 12.0, 0)
	_label.size = Vector2(maxf(0.0, size.x - track_width - 12.0), size.y)


func _gui_input(event: InputEvent) -> void:
	var pressed := false
	if event is InputEventScreenTouch:
		pressed = (event as InputEventScreenTouch).pressed
	elif event is InputEventMouseButton:
		var mouse := event as InputEventMouseButton
		if mouse.button_index == MOUSE_BUTTON_LEFT:
			pressed = mouse.pressed
	if pressed:
		button_pressed = not button_pressed
		queue_redraw()
		toggled.emit(button_pressed)
		accept_event()


func _draw() -> void:
	var thickness_f := float(thickness)
	var spacing := TrackerRail.pocket_step(thickness_f)
	var track_width := spacing * 2.0
	var center_y := size.y * 0.5
	var style := StyleBoxFlat.new()
	style.bg_color = TrackerRail.TRACK_COLOR
	style.set_corner_radius_all(int(thickness_f * 0.5))
	draw_style_box(style, Rect2(0.0, center_y - thickness_f * 0.5,
			track_width, thickness_f))

	var left := Vector2(spacing * 0.5, center_y)
	var right := Vector2(spacing * 1.5, center_y)
	var pocket_r := TrackerRail.pocket_radius(thickness_f)
	draw_circle(left, pocket_r, TrackerRail.POCKET_COLOR, true, -1.0, true)
	draw_circle(right, pocket_r, TrackerRail.POCKET_COLOR, true, -1.0, true)
	var active := right if button_pressed else left
	draw_circle(active, pocket_r + 1.0, TrackerRail.POCKET_ACTIVE, true, -1.0, true)

	var ball_r := TrackerRail.ball_radius(thickness_f)
	draw_circle(active, ball_r, TrackerRail.BALL_RIM, true, -1.0, true)
	draw_circle(active, ball_r - maxf(1.0, thickness_f * 0.06),
			TrackerRail.BALL_BODY, true, -1.0, true)
	draw_circle(active + Vector2(-ball_r * 0.3, -ball_r * 0.3),
			ball_r * 0.34, TrackerRail.BALL_SHINE, true, -1.0, true)
