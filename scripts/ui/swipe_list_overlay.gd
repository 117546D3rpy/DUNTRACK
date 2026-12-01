class_name SwipeListOverlay
extends Control
## Свайп и тап поверх ItemList (v1.5.1): сам ItemList не листается пальцем.
## Оверлей прокручивает его вертикальный скроллбар, выбирает строку по тапу,
## а долгое нажатие открывает описание записи (v1.8).

signal tapped(index: int)
signal activated(index: int)
signal long_pressed(index: int)

const THRESHOLD := 12.0
const MOVE_LIMIT := 16.0
const DOUBLE_TAP_MS := 400
const LONG_PRESS_MS := 500

var list: ItemList = null

var _active := false
var _accum := 0.0
var _scrolling := false
var _last_tap_index := -1
var _last_tap_time := 0
var _last_time := 0
var _inertia := ScrollSwipe.ScrollInertia.new()
var _long_timer: Timer = null
var _press_position := Vector2.ZERO
var _long_fired := false


func _ready() -> void:
	set_process(false)
	_long_timer = Timer.new()
	_long_timer.one_shot = true
	_long_timer.wait_time = LONG_PRESS_MS / 1000.0
	_long_timer.timeout.connect(_on_long_timeout)
	add_child(_long_timer)


func _gui_input(event: InputEvent) -> void:
	if list == null:
		return
	if event is InputEventScreenTouch:
		if event.pressed:
			_stop_inertia()
			_active = true
			_accum = 0.0
			_scrolling = false
			_long_fired = false
			_press_position = event.position
			_last_time = Time.get_ticks_usec()
			_inertia.reset()
			if _long_timer != null:
				_long_timer.start()
		elif _active:
			_active = false
			if _long_timer != null:
				_long_timer.stop()
			if _long_fired:
				pass
			elif not _scrolling:
				_tap(event.position)
			elif _inertia.release():
				set_process(true)
			_scrolling = false
	elif event is InputEventScreenDrag and _active:
		if (event.position - _press_position).length() > MOVE_LIMIT and _long_timer != null:
			_long_timer.stop()
		var now := Time.get_ticks_usec()
		var elapsed := maxf(0.001, float(now - _last_time) / 1000000.0)
		_last_time = now
		_inertia.track(float(event.relative.y), elapsed, float(event.velocity.y))
		_accum += event.relative.y
		if not _scrolling and absf(_accum) > THRESHOLD:
			_scrolling = true
		if _scrolling:
			_scroll_by(-float(event.relative.y))


func _on_long_timeout() -> void:
	if _active and not _scrolling:
		_long_fired = true
		var index := _index_at(_press_position)
		if index >= 0:
			long_pressed.emit(index)


## Позиция → строка; переопределяется в тестах (headless без layout ItemList).
func _index_at(position: Vector2) -> int:
	if list == null:
		return -1
	return list.get_item_at_position(position)


func _scroll_by(delta: float) -> void:
	var bar := list.get_v_scroll_bar()
	var maximum := maxf(0.0, bar.max_value - bar.page)
	bar.value = clampf(bar.value + delta, 0.0, maximum)


func _process(delta: float) -> void:
	if list == null:
		_stop_inertia()
		return
	var offset := _inertia.step(delta)
	if is_zero_approx(offset):
		_stop_inertia()
		return
	var bar := list.get_v_scroll_bar()
	var maximum := maxf(0.0, bar.max_value - bar.page)
	var current := float(bar.value)
	var next := clampf(current + offset, 0.0, maximum)
	bar.value = next
	if (next <= 0.0 and offset < 0.0) or (next >= maximum and offset > 0.0) \
			or is_equal_approx(next, current):
		_stop_inertia()


func _stop_inertia() -> void:
	_inertia.stop()
	set_process(false)


func _tap(position: Vector2) -> void:
	var index := _index_at(position)
	if index < 0:
		return
	list.select(index)
	tapped.emit(index)
	var now := Time.get_ticks_msec()
	if index == _last_tap_index and now - _last_tap_time <= DOUBLE_TAP_MS:
		activated.emit(index)
		_last_tap_index = -1
	else:
		_last_tap_index = index
		_last_tap_time = now
