extends CanvasLayer
## Knapparna uppe i högra hörnet och pausmenyn.
##  - Musik på/av (alltid synlig, även på startskärmen). Valet sparas (audio.gd).
##  - Spöket på/av (ditt bästa åk, ghost.gd). Valet sparas.
##  - Meny (under åket, efter vurpan och i mål): pausar spelet och visar
##    Fortsätt · Börja om · Byt bana (tillbaka till startskärmen med banvalet) och styrguiden.
##  - Esc öppnar/stänger menyn på dator.
## Ligger över allt annat och går även när spelet är pausat (PROCESS_MODE_ALWAYS).

const INK := Color(0.10, 0.20, 0.32)
const CREAM := Color(1.0, 0.97, 0.90)
const WARM := Color(1.0, 0.86, 0.62)
const HAZE := Color(1.0, 0.93, 0.80)
const AUDIO := preload("res://scripts/audio.gd")
const GUIDE := preload("res://scripts/controls_guide.gd")
const GHOST := preload("res://scripts/ghost.gd")
const SIZE := 64.0
const MARGIN := 24.0

## En rund knapp med en ritad symbol (webbens typsnitt saknar not- och menytecken).
class IconButton:
	extends Button
	var kind := "music"
	var on := true

	func _init(k: String) -> void:
		kind = k
		focus_mode = Control.FOCUS_NONE
		custom_minimum_size = Vector2(SIZE, SIZE)
		size = custom_minimum_size
		flat = true
		for st in ["normal", "hover", "pressed", "focus", "disabled", "hover_pressed"]:
			add_theme_stylebox_override(st, StyleBoxEmpty.new())
		mouse_entered.connect(queue_redraw)
		mouse_exited.connect(queue_redraw)
		button_down.connect(queue_redraw)
		button_up.connect(queue_redraw)

	func _draw() -> void:
		var c := size * 0.5
		var r := size.x * 0.5
		var down := is_pressed() or button_pressed
		var bg := Color(WARM, 0.95) if down else (Color(CREAM, 0.92) if is_hovered() else Color(CREAM, 0.78))
		draw_circle(c + Vector2(0, 3), r, Color(0.2, 0.15, 0.3, 0.16))
		draw_circle(c, r, bg)
		var ink := Color(INK, 0.9 if on else 0.45)
		var u := size.x
		if kind == "menu":
			for i in 3:
				var y := c.y + (i - 1) * u * 0.15
				_bar(Vector2(c.x - u * 0.2, y), Vector2(c.x + u * 0.2, y), u * 0.065, ink)
			return
		if kind == "ghost":
			# Ett litet spöke: rundad topp, vågig nederkant och två ögon.
			var hw := u * 0.19
			var top := c.y - u * 0.06
			var pts := PackedVector2Array()
			for k in 13:
				var ang := PI + PI * float(k) / 12.0
				pts.append(Vector2(c.x + cos(ang) * hw, top + sin(ang) * hw))
			var bot := c.y + u * 0.24
			pts.append(Vector2(c.x + hw, bot))
			for k in 6:
				var x := c.x + hw - (2.0 * hw) * float(k + 1) / 6.0
				pts.append(Vector2(x, bot - (u * 0.07 if k % 2 == 0 else 0.0)))
			draw_colored_polygon(pts, ink)
			for ex in [-1.0, 1.0]:
				draw_circle(Vector2(c.x + ex * u * 0.07, top + u * 0.02), u * 0.04, bg)
			if not on:
				_bar(c + Vector2(-u * 0.27, -u * 0.27), c + Vector2(u * 0.27, u * 0.27), u * 0.1, Color(bg, 1.0))
				_bar(c + Vector2(-u * 0.25, -u * 0.25), c + Vector2(u * 0.25, u * 0.25), u * 0.06, Color(0.75, 0.25, 0.2, 0.95))
			return
		# Musiknot: två huvuden, skaft och balk.
		var h1 := c + Vector2(-u * 0.13, u * 0.15)
		var h2 := c + Vector2(u * 0.15, u * 0.10)
		for h in [h1, h2]:
			draw_set_transform(h, -0.35, Vector2(1.25, 0.95))
			draw_circle(Vector2.ZERO, u * 0.085, ink)
			draw_set_transform(Vector2.ZERO)
		var sw := u * 0.05
		var t1 := h1 + Vector2(u * 0.08, -u * 0.36)
		var t2 := h2 + Vector2(u * 0.08, -u * 0.36)
		_bar(h1 + Vector2(u * 0.08, 0), t1, sw, ink)
		_bar(h2 + Vector2(u * 0.08, 0), t2, sw, ink)
		_bar(t1, t2, u * 0.08, ink)
		if not on:
			# Avstängd: ett snett streck över noten.
			_bar(c + Vector2(-u * 0.27, -u * 0.27), c + Vector2(u * 0.27, u * 0.27), u * 0.1, Color(bg, 1.0))
			_bar(c + Vector2(-u * 0.25, -u * 0.25), c + Vector2(u * 0.25, u * 0.25), u * 0.06, Color(0.75, 0.25, 0.2, 0.95))

	func _bar(a: Vector2, b: Vector2, w: float, col: Color) -> void:
		var d := (b - a).normalized()
		var n := Vector2(-d.y, d.x) * w * 0.5
		draw_colored_polygon(PackedVector2Array([a + n, b + n, b - n, a - n]), col)
		draw_circle(a, w * 0.5, col)
		draw_circle(b, w * 0.5, col)


var game: Node                 ## game.gd (sätts innan add_child)
var font: Font
var is_open := false
var _music: IconButton
var _ghost_btn: IconButton
var _menu: IconButton
var _bar: HBoxContainer
var _overlay: Control
var _shade: ColorRect
var _resume: Button
var _guide: Control
var _busy := false


func _ready() -> void:
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("touch_buttons")       # touch_controls.gd hoppar över fingrar på knapparna
	add_to_group("pause_menu")

	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	_build_overlay(root)

	_bar = HBoxContainer.new()
	_bar.add_theme_constant_override("separation", 14)
	_bar.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_bar.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_bar.offset_right = -MARGIN
	_bar.offset_top = MARGIN
	_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_bar)
	_music = IconButton.new("music")
	_music.on = AUDIO.music_on()
	_music.tooltip_text = "Musik på/av"
	_music.pressed.connect(_toggle_music)
	_bar.add_child(_music)
	_ghost_btn = IconButton.new("ghost")
	_ghost_btn.on = GHOST.is_on()
	_ghost_btn.tooltip_text = "Spöket (ditt bästa åk) på/av"
	_ghost_btn.pressed.connect(_toggle_ghost)
	_bar.add_child(_ghost_btn)
	_menu = IconButton.new("menu")
	_menu.tooltip_text = "Meny"
	_menu.pressed.connect(toggle)
	_bar.add_child(_menu)


func _build_overlay(root: Control) -> void:
	_overlay = Control.new()
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.visible = false
	_overlay.modulate.a = 0.0
	root.add_child(_overlay)
	_shade = ColorRect.new()
	_shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_shade.color = Color(HAZE, 0.62)
	_overlay.add_child(_shade)
	var box: VBoxContainer = game._column(_overlay, 0.34)
	var title: Label = game._label("Paus", 64, INK)
	box.add_child(title)
	box.add_child(game._spacer(24))
	_resume = game._pill_button("Fortsätt")
	_resume.pressed.connect(close)
	box.add_child(_resume)
	box.add_child(game._spacer(14))
	var again: Button = game._pill_button("Börja om")
	again.pressed.connect(_leave.bind(false))
	box.add_child(again)
	box.add_child(game._spacer(14))
	var change: Button = game._pill_button("Byt bana")
	change.pressed.connect(_leave.bind(true))
	box.add_child(change)
	for b: Button in [_resume, again, change]:
		b.process_mode = Node.PROCESS_MODE_ALWAYS
	# Styrguiden nertill, på en mörk platta så att den syns mot det ljusa diset.
	_guide = GUIDE.new()
	_guide.font = font
	_guide.backing = true
	_guide.anchor_left = 0.0
	_guide.anchor_right = 1.0
	_guide.anchor_top = 1.0
	_guide.anchor_bottom = 1.0
	_overlay.add_child(_guide)
	_overlay.resized.connect(_place_guide)
	_place_guide.call_deferred()


func _place_guide() -> void:
	var w := _overlay.size.x
	var h: float = _guide.needed_height(w - 48.0)
	_guide.offset_left = 24.0
	_guide.offset_right = -24.0
	_guide.offset_top = -h - 40.0
	_guide.offset_bottom = -40.0


func _process(_delta: float) -> void:
	var st: int = game.get("state")
	_menu.visible = st != 0 or is_open          # 0 = State.MENU (startskärmen har egen meny)
	_resume.visible = st == 1                    # 1 = State.PLAYING
	_bar.modulate.a = 1.0 if is_open else (0.9 if st != 0 else game.get("_menu").modulate.a)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		toggle()
		get_viewport().set_input_as_handled()
	elif is_open and event.is_action_pressed("ui_accept") and _resume.visible:
		close()
		get_viewport().set_input_as_handled()


## Ligger punkten på en av hörnknapparna (eller är menyn öppen)?
func claims(pos: Vector2) -> bool:
	if is_open:
		return true
	for b: Control in [_music, _ghost_btn, _menu]:
		if b.is_visible_in_tree() and b.get_global_rect().grow(10.0).has_point(pos):
			return true
	return false


func _toggle_ghost() -> void:
	_ghost_btn.on = not _ghost_btn.on
	GHOST.set_on(_ghost_btn.on)
	get_tree().call_group("ghost", "set_enabled", _ghost_btn.on)
	_ghost_btn.queue_redraw()


func _toggle_music() -> void:
	_music.on = not _music.on
	AUDIO.set_music_on(_music.on)
	_music.queue_redraw()


func toggle() -> void:
	if is_open:
		close()
	else:
		open()


func open() -> void:
	if is_open or _busy or int(game.get("state")) == 0:
		return
	is_open = true
	get_tree().paused = true
	# Släpp hållna knappar, annars fortsätter man svänga/bromsa när spelet går igen.
	for a in ["steer_left", "steer_right", "brake", "tuck", "push", "powerslide", "grab", "manual"]:
		if InputMap.has_action(a):
			Input.action_release(a)
	_overlay.visible = true
	var tb: Control = game.get("_touch_buttons")
	if tb:
		tb.visible = false          # game.gd visar dem igen när spelet går
	var tw := create_tween()
	tw.tween_property(_overlay, "modulate:a", 1.0, 0.2)
	if _resume.visible:
		_resume.grab_focus.call_deferred()


func close() -> void:
	if not is_open or _busy:
		return
	is_open = false
	var blocked := false
	for n in get_tree().get_nodes_in_group("rotate_prompt"):
		blocked = blocked or bool(n.get("blocked"))
	get_tree().paused = blocked
	var tw := create_tween()
	tw.tween_property(_overlay, "modulate:a", 0.0, 0.18)
	tw.tween_callback(func(): _overlay.visible = is_open)


## Börja om (direkt på banan) eller Byt bana (startskärmen med banvalet).
func _leave(to_start_screen: bool) -> void:
	if _busy:
		return
	_busy = true
	get_tree().paused = false
	game.leave(to_start_screen)
	var tw := create_tween()
	tw.tween_property(_overlay, "modulate:a", 0.0, 0.3)
