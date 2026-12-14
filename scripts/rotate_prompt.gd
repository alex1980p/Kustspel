extends Control
## Mobil: spelet spelas stående. Vänds telefonen på sidan täcks skärmen av en ruta med en
## telefon som vrider sig upp och texten "Vrid telefonen", och spelet pausas tills man vridit den.
## (Webbläsare på iPhone låter inte en sida låsa skärmens riktning, så det här är reserven.)
## Ligger i ett eget CanvasLayer överst och körs även när spelet är pausat.

const INK := Color(0.10, 0.20, 0.32)
const CREAM := Color(1.0, 0.97, 0.90)
const WARM := Color(1.0, 0.86, 0.62)

var font: Font
var blocked := false
var _t := 0.0


func _ready() -> void:
	add_to_group("rotate_prompt")
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP     # inga tryck når spelet bakom rutan
	visible = false
	get_tree().root.size_changed.connect(_check)
	_check.call_deferred()


func _check() -> void:
	if DisplayServer.get_name() == "headless":
		return     # tester utan skärm styr rutan själva
	var sz := get_tree().root.size
	set_blocked(sz.x > sz.y)


## Visa rutan och pausa spelet (true), eller ta bort den och fortsätt (false).
func set_blocked(on: bool) -> void:
	if on == blocked and visible == on:
		return
	blocked = on
	visible = on
	# Pausmenyn (game_menu.gd) kan vara öppen – då ska spelet förbli pausat.
	var menu_open := false
	for m in get_tree().get_nodes_in_group("pause_menu"):
		menu_open = menu_open or bool(m.get("is_open"))
	get_tree().paused = on or menu_open
	if on:
		# Släpp hållna knappar, annars fortsätter man svänga/bromsa när spelet går igen.
		for a in ["steer_left", "steer_right", "brake", "tuck", "push"]:
			if InputMap.has_action(a):
				Input.action_release(a)
	queue_redraw()


func _process(delta: float) -> void:
	if visible:
		_t += delta
		queue_redraw()


func _draw() -> void:
	var vs := get_viewport_rect().size     # hela skärmen, oavsett när layouten hunnit räknas
	var w := vs.x
	var h := vs.y
	var u := minf(w, h)
	if u < 1.0:
		return
	draw_rect(Rect2(Vector2.ZERO, vs), Color(INK, 0.94))
	var c := Vector2(w * 0.5, h * 0.40)

	# Telefonen vrids från liggande till stående, väntar, och börjar om.
	var cycle := fmod(_t, 2.6)
	var k := smoothstep(0.5, 1.4, cycle)
	var ang := -PI * 0.5 * (1.0 - k)
	var pw := u * 0.22
	var ph := u * 0.40
	draw_set_transform(c, ang)
	var phone := StyleBoxFlat.new()
	phone.bg_color = Color(CREAM, 0.08)
	phone.border_color = CREAM
	phone.set_border_width_all(int(maxf(u * 0.012, 3.0)))
	phone.set_corner_radius_all(int(u * 0.035))
	draw_style_box(phone, Rect2(-pw * 0.5, -ph * 0.5, pw, ph))
	draw_rect(Rect2(-pw * 0.18, -ph * 0.5 + u * 0.022, pw * 0.36, u * 0.012), CREAM)   # högtalaren
	draw_set_transform(Vector2.ZERO)

	# Pil i en båge runt telefonen, åt hållet den vrids.
	var r := ph * 0.68
	var a0 := -PI * 0.92
	var a1 := -PI * 0.62
	draw_arc(c, r, a0, a1, 24, Color(WARM, 0.95), maxf(u * 0.012, 3.0), true)
	var tip := c + Vector2(cos(a1), sin(a1)) * r
	var tangent := Vector2(-sin(a1), cos(a1))     # bågens riktning mot pilspetsen
	var normal := Vector2(cos(a1), sin(a1))
	var s := u * 0.035
	draw_colored_polygon(PackedVector2Array([tip + tangent * s * 1.2, tip - normal * s, tip + normal * s]), Color(WARM, 0.95))

	if font:
		_text("Vrid telefonen", h * 0.40 + ph * 0.5 + u * 0.16, int(u * 0.085), CREAM)
		_text("KustSkate spelas stående", h * 0.40 + ph * 0.5 + u * 0.25, int(u * 0.045), Color(CREAM, 0.8))


func _text(t: String, y: float, fs: int, col: Color) -> void:
	var tw := font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	draw_string(font, Vector2((get_viewport_rect().size.x - tw) * 0.5, y), t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)
