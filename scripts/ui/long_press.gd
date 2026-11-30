class_name LongPress
extends RefCounted
## Долгое нажатие без автоповтора (v1.3): тап и удержание — разные действия.
## Для кнопок используется pressed/button_down, для меток — событие гуи.

const DEFAULT_DELAY := 0.5
const MOVE_LIMIT := 16.0

## Кнопка: тап вызывает on_tap, удержание дольше delay — on_long (тап не срабатывает).
static func attach(button: BaseButton, on_tap: Callable, on_long: Callable,
		delay: float = DEFAULT_DELAY) -> void:
	var timer := Timer.new()
	timer.one_shot = true
	timer.wait_time = delay
	button.add_child(timer)
	var state := {"fired": false}

	timer.timeout.connect(func() -> void:
		state["fired"] = true
		if on_long.is_valid():
			on_long.call()
	)
	button.button_down.connect(func() -> void:
		state["fired"] = false
		timer.start()
	)
	button.button_up.connect(func() -> void:
		timer.stop()
	)
	button.pressed.connect(func() -> void:
		if not bool(state["fired"]) and on_tap.is_valid():
			on_tap.call()
	)


## Произвольный Control (метка значения): удержание запускает on_long.
## Короткий тап ничего не делает; сдвиг пальца удержание отменяет.
static func attach_control(control: Control, on_long: Callable,
		delay: float = DEFAULT_DELAY) -> void:
	control.mouse_filter = Control.MOUSE_FILTER_STOP
	var timer := Timer.new()
	timer.one_shot = true
	timer.wait_time = delay
	control.add_child(timer)
	var state := {"pressed": false, "start": Vector2.ZERO}

	timer.timeout.connect(func() -> void:
		if not bool(state["pressed"]):
			return
		if on_long.is_valid():
			on_long.call()
	)
	control.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventScreenTouch:
			if event.pressed:
				state["pressed"] = true
				state["start"] = event.position
				timer.start()
			else:
				state["pressed"] = false
				timer.stop()
			control.accept_event()
		elif event is InputEventScreenDrag:
			if bool(state["pressed"]) \
					and (event.position - Vector2(state["start"])).length() > MOVE_LIMIT:
				timer.stop()
			control.accept_event()
		elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				state["pressed"] = true
				state["start"] = event.position
				timer.start()
			else:
				state["pressed"] = false
				timer.stop()
			control.accept_event()
		elif event is InputEventMouseMotion and bool(state["pressed"]):
			if (event.position - Vector2(state["start"])).length() > MOVE_LIMIT:
				timer.stop()
	)
