class_name ItemSlot
extends Control
## A souls-style quick-item slot on the HUD: a framed square with a drawn icon (the flask, or
## the gun's quicksilver bullets) and the count in the corner. The flask's charges also show as
## pips under the frame. It pulses when the count changes, dims when it's empty or put away,
## and flash() turns it red for a press that couldn't happen.

const GOLD := Color(0.72, 0.58, 0.34)
const INK := Color(0.95, 0.91, 0.82)

## &"flask" or &"bullets"
@export var kind := &"flask"
var count := 0
var max_count := 0
## The gun is put away (two-handed and dual-wielded forms): the slot greys out and says so.
var stowed := false
var _glow := 0.0
var _clock := 0.0
var _font: Font


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(64, 64)
	size = Vector2(64, 64)
	pivot_offset = size * 0.5
	_font = ThemeDB.fallback_font


## Show a new count; a change makes the slot pulse (a drink, a shot, a refill).
func set_count(c: int, m: int) -> void:
	if c != count and is_inside_tree():
		_glow = 1.0
		pivot_offset = size * 0.5
		var t := create_tween()
		scale = Vector2.ONE * (1.14 if c > count else 0.9)
		t.tween_property(self, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	count = c
	max_count = m
	queue_redraw()


func set_stowed(on: bool) -> void:
	stowed = on
	queue_redraw()


## A press that couldn't happen: a red flash.
func flash() -> void:
	var t := create_tween()
	modulate = Color(1.0, 0.35, 0.3)
	t.tween_property(self, "modulate", Color.WHITE, 0.35)


func _process(delta: float) -> void:
	_clock += delta
	if _glow > 0.0:
		_glow = maxf(_glow - delta * 2.5, 0.0)
		queue_redraw()
	elif kind == &"flask" and count > 0:
		queue_redraw()  # the liquid's slow shimmer


func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	# the frame: a dark plate, a gold rim, a fainter inner line, corner studs
	draw_rect(r, Color(0.05, 0.04, 0.04, 0.78))
	draw_rect(r, Color(GOLD, 0.85), false, 2.0)
	draw_rect(r.grow(-4.0), Color(GOLD, 0.25), false, 1.0)
	for c in [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]:
		draw_rect(Rect2(c - Vector2(2.5, 2.5), Vector2(5, 5)), GOLD)
	var dim := 0.35 if stowed or count <= 0 else 1.0
	if kind == &"flask":
		_draw_flask(size * 0.5 + Vector2(-2, 2), dim)
	else:
		_draw_bullets(size * 0.5 + Vector2(-4, -1), dim)
	# the count, bottom right, with a shadow
	var text := "—" if stowed else str(count)
	var col := INK if count > 0 and not stowed else Color(0.7, 0.4, 0.35)
	# (right alignment needs a width: the text box runs from the left edge to 6 px inside the right one)
	var at := Vector2(0.0, size.y - 6.0)
	var w := size.x - 6.0
	draw_string(_font, at + Vector2(1, 2), text, HORIZONTAL_ALIGNMENT_RIGHT, w, 18, Color(0, 0, 0, 0.85))
	draw_string(_font, at, text, HORIZONTAL_ALIGNMENT_RIGHT, w, 18, col)
	# the flask's charges as pips under the frame
	if kind == &"flask" and max_count > 0:
		var gap := 10.0
		var x0 := size.x * 0.5 - gap * (max_count - 1) * 0.5
		for i in max_count:
			var p := Vector2(x0 + gap * i, size.y + 8.0)
			var pts := PackedVector2Array([p + Vector2(0, -3.5), p + Vector2(3.5, 0), p + Vector2(0, 3.5), p + Vector2(-3.5, 0)])
			draw_colored_polygon(pts, Color(1.0, 0.62, 0.2) if i < count else Color(0.25, 0.2, 0.18, 0.9))
	if stowed:
		draw_string(_font, Vector2(0, size.y + 14.0), "holstered", HORIZONTAL_ALIGNMENT_CENTER, size.x, 11, Color(0.7, 0.68, 0.64, 0.8))


## A round-bellied glass flask: amber blood glowing inside while charges remain.
func _draw_flask(c: Vector2, dim: float) -> void:
	var glass := Color(0.75, 0.78, 0.82, 0.55 * dim + 0.2)
	if count > 0 and not stowed:
		var pulse := 0.5 + 0.12 * sin(_clock * 2.4) + 0.4 * _glow
		draw_circle(c + Vector2(0, 6), 19.0, Color(1.0, 0.45, 0.1, 0.18 * pulse))  # the glow around it
		draw_circle(c + Vector2(0, 6), 13.0, Color(0.95, 0.45, 0.12, 0.95))         # the blood
		draw_circle(c + Vector2(-4, 3), 4.0, Color(1.0, 0.8, 0.45, 0.9))            # its shine
	else:
		draw_circle(c + Vector2(0, 6), 13.0, Color(0.1, 0.08, 0.08, 0.9))
	draw_arc(c + Vector2(0, 6), 13.5, 0.0, TAU, 28, glass, 2.0)
	draw_rect(Rect2(c + Vector2(-4, -15), Vector2(8, 9)), Color(0.12, 0.1, 0.1, 0.9))  # the neck
	draw_rect(Rect2(c + Vector2(-4, -15), Vector2(8, 9)), glass, false, 1.5)
	draw_rect(Rect2(c + Vector2(-5, -20), Vector2(10, 5)), Color(0.45, 0.3, 0.18, dim))  # the cork


## Three quicksilver bullets standing in a row: silver tips in brass cases.
func _draw_bullets(c: Vector2, dim: float) -> void:
	for i in 3:
		var x := c.x - 11.0 + 11.0 * i
		var base := Vector2(x, c.y + 12.0)
		var brass := Color(0.78, 0.58, 0.28, dim)
		var silver := Color(0.82, 0.86, 0.92, dim)
		draw_rect(Rect2(base + Vector2(-4, -12), Vector2(8, 12)), brass)                    # the case
		draw_rect(Rect2(base + Vector2(-4.5, -1), Vector2(9, 2)), Color(brass, dim).darkened(0.3))  # its rim
		draw_rect(Rect2(base + Vector2(-4, -20), Vector2(8, 8)), silver)                    # the slug
		draw_circle(base + Vector2(0, -20), 4.0, silver)                                    # its round tip
		draw_line(base + Vector2(-2, -21), base + Vector2(-2, -13), Color(1, 1, 1, 0.55 * dim), 1.2)  # a shine
