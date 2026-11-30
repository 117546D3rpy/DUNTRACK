class_name HoldRepeat
extends RefCounted
## Касание даёт один шаг, удержание — повтор с ускорением.
## Нужен для HP, денег, ресурсов и степперов.

static func attach(button: BaseButton, tap_action: Callable, hold_action: Callable = Callable(),
		hold_delay: float = 0.5, repeat_delay: float = 0.15, min_delay: float = 0.03) -> void:
	var timer := Timer.new()
	timer.one_shot = true
	button.add_child(timer)
	var state := {"held": false, "repeating": false}

	timer.timeout.connect(func() -> void:
		state["held"] = true
		if hold_action.is_valid():
			hold_action.call()
		if not bool(state["repeating"]):
			state["repeating"] = true
			timer.wait_time = repeat_delay
		else:
			timer.wait_time = maxf(min_delay, timer.wait_time * 0.85)
		timer.start()
	)

	button.button_down.connect(func() -> void:
		state["held"] = false
		state["repeating"] = false
		timer.wait_time = hold_delay
		timer.start()
	)

	button.button_up.connect(func() -> void:
		timer.stop()
		state["repeating"] = false
	)

	button.pressed.connect(func() -> void:
		if not bool(state["held"]) and tap_action.is_valid():
			tap_action.call()
	)
