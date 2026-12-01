class_name StatBar
extends Control
## A Souls-style bar: when it drops, a pale "trail" shows the chunk you just lost,
## then drains away after a beat.

@export var fill := Color(0.62, 0.09, 0.07)
@export var trail_color := Color(0.85, 0.72, 0.4)
@export var back := Color(0.0, 0.0, 0.0, 0.6)
@export var edge := Color(0.8, 0.75, 0.62, 0.55)
## Drawn right after the fill: the health bar uses it for rally (health you can win back).
@export var extra_color := Color(0.95, 0.5, 0.12)

var extra := 0.0
## A tick on the bar at this value (the blood bar marks the current skill's cost); < 0 = none.
var mark := -1.0

var value := 100.0
var max_value := 100.0
var _trail := 100.0
var _trail_wait := 0.0


func set_values(v: float, m: float) -> void:
	if v < value:
		_trail = maxf(_trail, value)
		_trail_wait = 0.6
	value = v
	max_value = m
	if _trail < value:
		_trail = value
	queue_redraw()


func set_extra(v: float) -> void:
	extra = v
	queue_redraw()


func _process(delta: float) -> void:
	if _trail > value:
		if _trail_wait > 0.0:
			_trail_wait -= delta
		else:
			_trail = move_toward(_trail, value, max_value * 0.5 * delta)
		queue_redraw()


func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	draw_rect(r, back)
	var inner := r.grow(-2.0)
	var w := inner.size.x
	if max_value > 0.0:
		draw_rect(Rect2(inner.position, Vector2(w * clampf(_trail / max_value, 0, 1), inner.size.y)), trail_color)
		var fill_w := w * clampf(value / max_value, 0, 1)
		if extra > 0.0:
			var extra_w := w * clampf((value + extra) / max_value, 0, 1) - fill_w
			draw_rect(Rect2(inner.position + Vector2(fill_w, 0), Vector2(extra_w, inner.size.y)), extra_color)
		draw_rect(Rect2(inner.position, Vector2(fill_w, inner.size.y)), fill)
		# a lit top edge and a shaded bottom one, so the fill reads as a rounded bar
		if fill_w > 1.0:
			draw_rect(Rect2(inner.position, Vector2(fill_w, maxf(1.0, inner.size.y * 0.3))), Color(1, 1, 1, 0.16))
			draw_rect(Rect2(inner.position + Vector2(0, inner.size.y * 0.78), Vector2(fill_w, inner.size.y * 0.22)), Color(0, 0, 0, 0.22))
			draw_rect(Rect2(inner.position + Vector2(fill_w - 1.5, 0), Vector2(1.5, inner.size.y)), fill.lightened(0.45))  # its leading edge
	if mark >= 0.0 and max_value > 0.0:
		var x := inner.position.x + w * clampf(mark / max_value, 0, 1)
		draw_line(Vector2(x, r.position.y - 2), Vector2(x, r.end.y + 2), Color(1, 0.9, 0.75, 0.85), 2.0)
	draw_rect(r, edge, false, 1.0)
