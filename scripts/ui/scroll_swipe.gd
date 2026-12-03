class_name ScrollSwipe
extends VBoxContainer
## Свайп-прокрутка содержимого (v1.5.1). Godot ScrollContainer сам не
## прокручивается пальцем, а панели поглощают touch. Touch-события
## всплывают от панелей к этому VBox; рельсы и кнопки их поглощают
## (accept_event), поэтому драг по ним не листает страницу.
## После отпускания — короткий выбег (v1.8), общая инерция ScrollInertia.

const THRESHOLD := 12.0

## Контейнер, который нужно прокручивать.
var scroll: ScrollContainer = null

var _active := false
var _accum := 0.0
var _scrolling := false
var _last_time := 0
var _inertia := ScrollInertia.new()


## Инерция выбега (v1.8): общая для ScrollSwipe, SwipeListOverlay и FieldShield.
class ScrollInertia:
	extends RefCounted

	const MAX_SPEED := 1500.0
	const START_SPEED := 80.0
	const STOP_SPEED := 24.0
	const DECAY := 7.0

	var _velocity := 0.0
	var _speed := 0.0

	func reset() -> void:
		_velocity = 0.0
		_speed = 0.0

	## Слежение за скоростью пальца: hint — скорость события, иначе путь/время.
	func track(relative_y: float, elapsed_sec: float, hint_velocity: float = 0.0) -> void:
		var instant := float(hint_velocity)
		if is_zero_approx(instant):
			instant = relative_y / maxf(0.001, elapsed_sec)
		_velocity = lerpf(_velocity, instant, 0.35)

	## Палец отпущен: запускает выбег, если скорость достаточна.
	func release() -> bool:
		if absf(_velocity) >= START_SPEED:
			_speed = clampf(-_velocity, -MAX_SPEED, MAX_SPEED)
			return true
		_speed = 0.0
		return false

	func is_running() -> bool:
		return not is_zero_approx(_speed)

	## Смещение за кадр; 0 — выбег закончился.
	func step(delta: float) -> float:
		if is_zero_approx(_speed):
			return 0.0
		var offset := _speed * delta
		_speed *= exp(-DECAY * delta)
		if absf(_speed) < STOP_SPEED:
			_speed = 0.0
		return offset

	func stop() -> void:
		_speed = 0.0


func _ready() -> void:
	set_process(false)
	## Панели по умолчанию поглощают touch (MOUSE_FILTER_STOP). Пропускаем
	## события от них к этому VBox; кнопки, поля и рельсы оставляем как есть.
	child_order_changed.connect(_on_child_order_changed)
	call_deferred("_relax_tree")


func _on_child_order_changed() -> void:
	call_deferred("_relax_tree")


func _relax_tree() -> void:
	_relax_children(self)


func _relax_children(node: Node) -> void:
	for child in node.get_children():
		if child is Control:
			_relax_control(child as Control)
		_relax_children(child)


func _relax_control(control: Control) -> void:
	if control is BaseButton or control is LineEdit or control is TextEdit \
			or control is ItemList or control is ScrollBar or control is Range \
			or control is TrackerRail or control is HorizontalRail:
		return
	if control.has_meta("keep_mouse_filter"):
		return
	if control.mouse_filter == Control.MOUSE_FILTER_STOP:
		control.mouse_filter = Control.MOUSE_FILTER_PASS


func _gui_input(event: InputEvent) -> void:
	if scroll == null or not scroll.is_visible_in_tree():
		return
	if HorizontalRail.is_dragging_active():
		return
	if event is InputEventScreenTouch:
		if event.pressed:
			_stop_inertia()
			_active = true
			_accum = 0.0
			_scrolling = false
			_last_time = Time.get_ticks_usec()
			_inertia.reset()
		elif _active:
			_active = false
			if _scrolling and _inertia.release():
				set_process(true)
			_scrolling = false
	elif event is InputEventScreenDrag and _active:
		var now := Time.get_ticks_usec()
		var elapsed := maxf(0.001, float(now - _last_time) / 1000000.0)
		_last_time = now
		_inertia.track(float(event.relative.y), elapsed, float(event.velocity.y))
		_accum += event.relative.y
		if not _scrolling and absf(_accum) > THRESHOLD:
			_scrolling = true
		if not _scrolling:
			return
		_apply_scroll(-float(event.relative.y))


func _apply_scroll(delta: float) -> void:
	var bar := scroll.get_v_scroll_bar()
	var maximum := maxf(0.0, bar.max_value - bar.page)
	scroll.scroll_vertical = int(round(clampf(float(scroll.scroll_vertical) + delta, 0.0, maximum)))


func _process(delta: float) -> void:
	if scroll == null or not scroll.is_visible_in_tree():
		_stop_inertia()
		return
	var offset := _inertia.step(delta)
	if is_zero_approx(offset):
		_stop_inertia()
		return
	var bar := scroll.get_v_scroll_bar()
	var maximum := maxf(0.0, bar.max_value - bar.page)
	var current := float(scroll.scroll_vertical)
	var next := clampf(current + offset, 0.0, maximum)
	scroll.scroll_vertical = int(round(next))
	if (next <= 0.0 and offset < 0.0) or (next >= maximum and offset > 0.0) \
			or is_equal_approx(next, current):
		_stop_inertia()


func _stop_inertia() -> void:
	_inertia.stop()
	set_process(false)
