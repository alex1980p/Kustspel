extends Control
## Synliga touchknappar på mobilen (flera fingrar samtidigt):
##   nere till höger (som piltangenterna):      Sparka
##                                         ◀  Broms  ▶   (håll; tummen glider mellan ◀ och ▶)
##   nere till vänster (som Q/E/Shift/space):  Shove-it | Kickflip
##                                             Huka     | Ollie
## Knapparna trycker spelets vanliga inputs (steer_left, push, ollie...), så de gör exakt
## samma sak som tangenterna. Svep och tryck utanför knapparna fungerar som förut.

const INK := Color(0.10, 0.20, 0.32)
const CREAM := Color(1.0, 0.97, 0.90)
const WARM := Color(1.0, 0.86, 0.62)

## [id, text, action, håll?, form]
const BUTTONS := [
	["left", "◀", "steer_left", true, "pad"],
	["right", "▶", "steer_right", true, "pad"],
	["brake", "Broms", "brake", true, "pad"],
	["tuck", "Huka", "tuck", true, "round"],
	["shoveit", "Shove-it", "shoveit", false, "round"],
	["kickflip", "Kickflip", "kickflip", false, "round"],
	["push", "Sparka", "push", false, "pad"],
	["ollie", "Ollie", "ollie", false, "big"],
]

var font: Font
var _rects := {}            # id -> Rect2
var _fingers := {}          # touch-index -> id
var _held := {}             # id -> antal fingrar
var _flash := {}            # id -> tid kvar av "tryckt"-ljus för tryckknappar


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_to_group("touch_buttons")
	get_viewport().size_changed.connect(_layout)
	visibility_changed.connect(_release_all)
	_layout()


func _layout() -> void:
	var s := get_viewport_rect().size
	var u := minf(s.x, s.y)
	var m := u * 0.035
	var gap := u * 0.018
	var bottom := s.y - u * 0.07           # luft för hemindikatorn
	# Höger, som piltangenterna:   [Sparka]
	#                          [◀] [Broms] [▶]
	var pw := u * 0.155
	var bw := u * 0.135
	var x0 := s.x - m - (pw * 2.0 + bw + gap * 2.0)
	_rects["left"] = Rect2(x0, bottom - pw, pw, pw)
	_rects["brake"] = Rect2(x0 + pw + gap, bottom - pw, bw, pw)
	_rects["right"] = Rect2(x0 + pw + gap + bw + gap, bottom - pw, pw, pw)
	var ph := u * 0.12
	_rects["push"] = Rect2(x0 + pw + gap, bottom - pw - gap - ph, bw, ph)
	# Vänster, som Q/E, Shift och mellanslag:  [Shove-it] [Kickflip]
	#                                          [Huka]     [Ollie]
	var big := u * 0.18
	var small := u * 0.145
	var ollie_c := Vector2(m + small + gap + big * 0.5, bottom - big * 0.5)
	_rects["ollie"] = Rect2(ollie_c - Vector2.ONE * big * 0.5, Vector2.ONE * big)
	var tuck_c := Vector2(m + small * 0.5, ollie_c.y + (big - small) * 0.5)
	_rects["tuck"] = Rect2(tuck_c - Vector2.ONE * small * 0.5, Vector2.ONE * small)
	var kick_c := Vector2(ollie_c.x, ollie_c.y - (big + small) * 0.5 - gap)
	_rects["kickflip"] = Rect2(kick_c - Vector2.ONE * small * 0.5, Vector2.ONE * small)
	var shove_c := Vector2(tuck_c.x, kick_c.y)
	_rects["shoveit"] = Rect2(shove_c - Vector2.ONE * small * 0.5, Vector2.ONE * small)
	queue_redraw()


## Ligger punkten på en knapp? (TouchControls hoppar då över fingret.)
func claims(pos: Vector2) -> bool:
	return is_visible_in_tree() and _hit(pos, 1.12) != ""


func _hit(pos: Vector2, grow := 1.0) -> String:
	for b in BUTTONS:
		var r: Rect2 = _rects[b[0]]
		if r.grow(r.size.x * (grow - 1.0) * 0.5).has_point(pos):
			return b[0]
	return ""


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event is InputEventScreenTouch:
		var t := event as InputEventScreenTouch
		if t.pressed:
			var id := _hit(t.position, 1.12)
			if id != "":
				_fingers[t.index] = id
				_press(id)
				get_viewport().set_input_as_handled()
		elif _fingers.has(t.index):
			_release(_fingers[t.index])
			_fingers.erase(t.index)
			get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag:
		var d := event as InputEventScreenDrag
		if not _fingers.has(d.index):
			return
		get_viewport().set_input_as_handled()
		# Tummen kan glida mellan ◀ och ▶ utan att lyftas.
		var cur: String = _fingers[d.index]
		if cur == "left" or cur == "right":
			var other := "right" if cur == "left" else "left"
			var r: Rect2 = _rects[other]
			if r.grow(r.size.x * 0.06).has_point(d.position):
				_release(cur)
				_fingers[d.index] = other
				_press(other)


func _spec(id: String) -> Array:
	for b in BUTTONS:
		if b[0] == id:
			return b
	return []


func _press(id: String) -> void:
	var b := _spec(id)
	if b[3]:
		_held[id] = int(_held.get(id, 0)) + 1
		Input.action_press(b[2])
	else:
		_flash[id] = 0.18
		for down in [true, false]:
			var ev := InputEventAction.new()
			ev.action = b[2]
			ev.pressed = down
			Input.parse_input_event(ev)
	queue_redraw()


func _release(id: String) -> void:
	var b := _spec(id)
	if b[3] and _held.has(id):
		_held[id] -= 1
		if _held[id] <= 0:
			_held.erase(id)
			Input.action_release(b[2])
	queue_redraw()


func _release_all() -> void:
	for id in _held:
		Input.action_release(_spec(id)[2])
	_held.clear()
	_fingers.clear()
	queue_redraw()


func _process(delta: float) -> void:
	if _flash.is_empty():
		return
	for id in _flash.keys():
		_flash[id] -= delta
		if _flash[id] <= 0.0:
			_flash.erase(id)
	queue_redraw()


func _draw() -> void:
	if font == null:
		font = get_theme_default_font()
	var u := minf(get_viewport_rect().size.x, get_viewport_rect().size.y)
	for b in BUTTONS:
		var id: String = b[0]
		var r: Rect2 = _rects[id]
		var on := _held.has(id) or _flash.has(id)
		var bg := Color(WARM, 0.92) if on else Color(CREAM, 0.42)
		var fg := Color(INK, 1.0 if on else 0.85)
		var sb := StyleBoxFlat.new()
		sb.bg_color = bg
		sb.border_color = Color(1, 1, 1, 0.75 if on else 0.55)
		sb.set_border_width_all(int(maxf(2.0, u * 0.004)))
		sb.shadow_color = Color(0.15, 0.12, 0.25, 0.18)
		sb.shadow_size = int(u * 0.01)
		match b[4]:
			"pad":
				sb.set_corner_radius_all(int(r.size.y * 0.28))
			_:
				sb.set_corner_radius_all(int(r.size.y * 0.5))
		var draw_r := r
		if on:
			draw_r = r.grow(-r.size.x * 0.03)
		draw_style_box(sb, draw_r)
		if id == "left" or id == "right":
			# Ritad pil (webbens standardtypsnitt saknar pil-tecknen).
			var c := r.get_center()
			var a := r.size.x * 0.2
			var dir := -1.0 if id == "left" else 1.0
			draw_colored_polygon(PackedVector2Array([c + Vector2(dir * a, 0.0),
					c + Vector2(-dir * a * 0.75, -a), c + Vector2(-dir * a * 0.75, a)]), fg)
			continue
		var text: String = b[1]
		var fs := int(u * 0.036)
		if b[4] == "big":
			fs = int(u * 0.048)
		elif text.length() > 5:
			fs = int(u * 0.03)
		var ts := font.get_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, -1, fs)
		var pos := Vector2(r.get_center().x - ts.x * 0.5, r.get_center().y + font.get_ascent(fs) * 0.5 - font.get_descent(fs) * 0.35)
		draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, fg)
