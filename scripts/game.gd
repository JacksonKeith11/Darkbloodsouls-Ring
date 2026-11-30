extends Node
## Game-wide helpers: hit-stop, camera shake requests, debug-box visibility.

signal shake_requested(strength: float)
signal debug_boxes_changed(visible: bool)

var debug_boxes := false
## The weapon picked on the loadout screen (index into WeaponData.ORDER); survives retries.
var weapon_index := 0
var _hitstop_token := 0


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("debug_boxes"):
		debug_boxes = not debug_boxes
		debug_boxes_changed.emit(debug_boxes)


## Freeze the game for a moment so hits land with weight.
func hit_stop(duration: float, scale := 0.05) -> void:
	_hitstop_token += 1
	var token := _hitstop_token
	Engine.time_scale = scale
	await get_tree().create_timer(duration, true, false, true).timeout
	if token == _hitstop_token:
		Engine.time_scale = 1.0


func shake(strength: float) -> void:
	shake_requested.emit(strength)


func _exit_tree() -> void:
	Engine.time_scale = 1.0
