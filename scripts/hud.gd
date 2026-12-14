extends CanvasLayer
## Visar hur långt spelaren har åkt, uppe i vänstra hörnet, och poängen under.

@export var player_path: NodePath

var _player: Node
var _shown := 0.0
var _score := 0
var _score_shown := 0.0
var _score_label: Label
var _time_label: Label
var _time := 0.0
## Samlade lyktor (uppe till höger) och Flow-läget.
var _right: VBoxContainer
var _count_label: Label
var _count_icon: TextureRect
var _flow_pill: PanelContainer
var _flow_label: Label
var _flow_bar: ColorRect
var _count := 0
var _count_shown := 0.0
var _flow_mult := 1
var _flow_frac := 0.0
var _flow_a := 0.0
var _margin: Control
var _cp_pill: PanelContainer
var _cp_label: Label

@onready var _label: Label = %DistanceLabel


func _ready() -> void:
	_player = get_node(player_path)
	# Poäng-pill under sträckan: samma stil, lite mindre.
	var pill: Control = _label.get_parent()
	var margin := pill.get_parent()
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	col.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	col.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	var own := pill.owner
	margin.remove_child(pill)
	col.add_child(pill)
	margin.add_child(col)
	# Behåll ägaren så att %DistanceLabel fortfarande hittas.
	col.owner = own
	pill.owner = own
	_label.owner = own
	var pill2: PanelContainer = pill.duplicate()
	pill2.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	col.add_child(pill2)
	_score_label = pill2.get_child(0)
	_score_label.unique_name_in_owner = false
	_score_label.label_settings = _label.label_settings.duplicate()
	_score_label.label_settings.font_size = 24
	_score_label.text = "0 p"
	# Tid-pill: hur länge åket har pågått (mot banans måltid 2:00).
	var pill3: PanelContainer = pill2.duplicate()
	col.add_child(pill3)
	_time_label = pill3.get_child(0)
	_time_label.label_settings = _score_label.label_settings
	_time_label.text = "0:00.0"
	# Checkpoint-pill: tiden kvar till nästa checkpoint (game.gd), dold när ingen återstår.
	_cp_pill = pill2.duplicate()
	col.add_child(_cp_pill)
	_cp_label = _cp_pill.get_child(0)
	_cp_label.label_settings = _score_label.label_settings.duplicate()
	_cp_label.label_settings.font_size = 20
	_cp_pill.visible = false
	_margin = margin
	_build_right(pill2)


## Lyktor-räknaren och Flow-pillen uppe i högra hörnet, i samma stil som vänstersidan.
func _build_right(template: PanelContainer) -> void:
	var m := MarginContainer.new()
	m.mouse_filter = Control.MOUSE_FILTER_IGNORE
	m.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	m.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	m.add_theme_constant_override("margin_right", 24)
	m.add_theme_constant_override("margin_top", 100)   # under musik- och menyknapparna (game_menu.gd)
	add_child(m)
	_right = VBoxContainer.new()
	_right.add_theme_constant_override("separation", 8)
	_right.alignment = BoxContainer.ALIGNMENT_BEGIN
	m.add_child(_right)
	# Lyktor: en glödande prick + antal.
	var pill: PanelContainer = PanelContainer.new()
	pill.add_theme_stylebox_override("panel", template.get_theme_stylebox("panel"))
	pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pill.size_flags_horizontal = Control.SIZE_SHRINK_END
	_right.add_child(pill)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	pill.add_child(row)
	var g := Gradient.new()
	g.set_color(0, Color(1.0, 0.82, 0.5, 1.0))
	g.add_point(0.45, Color(1.0, 0.58, 0.28, 1.0))
	g.set_color(g.get_point_count() - 1, Color(1.0, 0.5, 0.25, 0.0))
	var tex := GradientTexture2D.new()
	tex.gradient = g
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.0, 0.5)
	tex.width = 30
	tex.height = 30
	_count_icon = TextureRect.new()
	_count_icon.texture = tex
	_count_icon.custom_minimum_size = Vector2(26, 26)
	_count_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_count_icon.pivot_offset = Vector2(13, 13)
	row.add_child(_count_icon)
	_count_label = Label.new()
	_count_label.label_settings = _score_label.label_settings
	_count_label.text = "0"
	_count_label.custom_minimum_size = Vector2(44, 0)
	row.add_child(_count_label)
	# Flow ×2: tonar fram när Flow-läget är igång, med en tunn tidsstapel.
	_flow_pill = PanelContainer.new()
	_flow_pill.add_theme_stylebox_override("panel", template.get_theme_stylebox("panel"))
	_flow_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_flow_pill.size_flags_horizontal = Control.SIZE_SHRINK_END
	_flow_pill.modulate.a = 0.0
	_right.add_child(_flow_pill)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 4)
	_flow_pill.add_child(col)
	_flow_label = Label.new()
	_flow_label.label_settings = _score_label.label_settings.duplicate()
	_flow_label.label_settings.font_size = 20
	_flow_label.label_settings.font_color = Color(1.0, 0.86, 0.62)
	_flow_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_flow_label.text = "Flow ×2"
	col.add_child(_flow_label)
	var track := Control.new()
	track.custom_minimum_size = Vector2(96, 3)
	col.add_child(track)
	_flow_bar = ColorRect.new()
	_flow_bar.color = Color(1.0, 0.72, 0.4, 0.9)
	_flow_bar.size = Vector2(96, 3)
	track.add_child(_flow_bar)


## Från collectibles.gd: antal lyktor, Flow-multiplikatorn (1 = av) och kvarvarande flow-tid 0..1.
func set_collect(count: int, flow_mult: int, flow_frac: float) -> void:
	if count > _count and _count_icon:
		# Prickens lilla puls vid varje upplockning.
		_count_icon.scale = Vector2.ONE * 1.35
	_count = count
	_flow_mult = flow_mult
	_flow_frac = flow_frac


## Åktid i sekunder (fryses av Game vid mållinjen).
func set_time(t: float) -> void:
	_time = t


static func format_time(t: float) -> String:
	var tenths := int(floor(t * 10.0))
	@warning_ignore("integer_division")
	return "%d:%02d.%d" % [tenths / 600, (tenths / 10) % 60, tenths % 10]


## Nästa checkpoint: text ("" = dölj) och hur bråttom det är (0..1, färgen går mot rött).
func set_checkpoint(text: String, urgency := 0.0) -> void:
	if _cp_pill == null:
		return
	_cp_pill.visible = text != ""
	_cp_label.text = text
	_cp_label.label_settings.font_color = Color(1.0, 0.97, 0.90).lerp(Color(1.0, 0.55, 0.42), urgency)


func set_score(n: int) -> void:
	_score = n


func _process(delta: float) -> void:
	var target: float = _player.get("distance")
	# Mjuk uppräkning så siffrorna inte hackar.
	_shown = lerpf(_shown, target, 1.0 - exp(-12.0 * delta))
	_label.text = "%s m" % _format_thousands(int(round(_shown)))
	_score_shown = lerpf(_score_shown, _score, 1.0 - exp(-8.0 * delta))
	if absf(_score_shown - _score) < 0.5:
		_score_shown = _score
	_score_label.text = "%s p" % _format_thousands(int(round(_score_shown)))
	_time_label.text = format_time(_time)
	if _right:
		_right.modulate.a = _margin.modulate.a       # tonas tillsammans med resten av HUD:en
		_count_shown = lerpf(_count_shown, _count, 1.0 - exp(-14.0 * delta))
		if absf(_count_shown - _count) < 0.3:
			_count_shown = _count
		_count_label.text = str(int(round(_count_shown)))
		_count_icon.scale = _count_icon.scale.lerp(Vector2.ONE, 1.0 - exp(-10.0 * delta))
		var on := _flow_mult > 1
		_flow_a = lerpf(_flow_a, 1.0 if on else 0.0, 1.0 - exp(-(6.0 if on else 3.0) * delta))
		_flow_pill.modulate.a = _flow_a
		if on:
			_flow_label.text = "Flow ×%d" % _flow_mult
		_flow_bar.size.x = 96.0 * _flow_frac


## 12345 -> "12 345" (svensk tusentalsavgränsning med hårt mellanslag).
static func _format_thousands(n: int) -> String:
	var s := str(n)
	var out := ""
	var count := 0
	for i in range(s.length() - 1, -1, -1):
		out = s[i] + out
		count += 1
		if count % 3 == 0 and i > 0:
			out = "\u00A0" + out
	return out
