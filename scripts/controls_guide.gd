extends Control
## Visuell styrguide på startskärmen (och i pausmenyn) i stället för en liten text.
## Mobil: kort med en ritad hand som drar fram och tillbaka längs en grön pil (sväng),
## trycker (sparka) och sveper nedåt (broms), plus en bild av trickknapparna för vänster tumme.
## Dator: tangenter som trycks ner i tur och ordning, med vad de gör under.
## Allt ritas i koden (webbens standardtypsnitt saknar piltecken) och anpassas efter banan:
## Alpvägen visar rullskridskornas tricks (Sladd, Hopp/360 grab, Manual).

const INK := Color(0.10, 0.20, 0.32)
const CREAM := Color(1.0, 0.97, 0.90)
const WARM := Color(1.0, 0.86, 0.62)
const GREEN := Color(0.50, 0.74, 0.24)
const GREEN_DARK := Color(0.28, 0.46, 0.12)
const CARD := Color(0.08, 0.16, 0.28, 0.42)
const COURSE := preload("res://scripts/course.gd")
const PLATFORM := preload("res://scripts/platform.gd")

var font: Font
var mobile := false
var backing := false          ## mörk platta bakom allt (pausmenyn ligger på ett ljust dis)
var _t := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	mobile = PLATFORM.is_mobile()
	if font == null:
		font = get_theme_default_font()
	resized.connect(queue_redraw)


func _process(delta: float) -> void:
	if is_visible_in_tree():
		_t += delta
		queue_redraw()


## Höjden guiden behöver vid en viss bredd (game.gd placerar den nertill på skärmen).
func needed_height(w: float) -> float:
	if mobile:
		var cw := _mobile_card_w(w)
		return cw * 1.05 + 14.0 + cw * 0.78 + 44.0
	return _desk_card_w(w) * 0.95 + 44.0


func _mobile_card_w(w: float) -> float:
	return minf((w - 2.0 * 14.0) / 3.0, 230.0)


func _desk_card_w(w: float) -> float:
	return minf((w - 6.0 * 12.0) / 7.0, 160.0)


func _draw() -> void:
	if backing:
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.08, 0.16, 0.28, 0.72)
		sb.set_corner_radius_all(26)
		draw_style_box(sb, Rect2(Vector2(-14, -14), size + Vector2(28, 24)))
	if mobile:
		_draw_mobile()
	else:
		_draw_desktop()


# ---------------------------------------------------------------- mobil

func _draw_mobile() -> void:
	var w := size.x
	var cw := _mobile_card_w(w)
	var ch := cw * 1.05
	var gap := 14.0
	var x0 := (w - (cw * 3.0 + gap * 2.0)) * 0.5
	var caps := [["DRA", "för att svänga"], ["TRYCK", "för att sparka"], ["SVEP NER", "för att bromsa"]]
	for i in 3:
		var r := Rect2(x0 + i * (cw + gap), 0.0, cw, ch)
		_card(r)
		var art := Rect2(r.position, Vector2(cw, ch * 0.66))
		match i:
			0: _art_drag(art)
			1: _art_tap(art)
			2: _art_swipe(art)
		_caption(r, caps[i][0], caps[i][1])
	# Trickknapparna: samma placering som på skärmen under åket (nere till vänster).
	var tw := cw * 3.0 + gap * 2.0
	var r2 := Rect2(x0, ch + gap, tw, cw * 0.78)
	_card(r2)
	_mini_buttons(Rect2(r2.position + Vector2(18, 10), Vector2(r2.size.y * 1.05, r2.size.y - 20)))
	var tx := r2.position.x + r2.size.y * 1.05 + 40.0
	var alpine := COURSE.LEVEL == "alpine"
	var head := "TRICKS"
	var lines := ["Knapparna nere till vänster", "– tryck med vänster tumme"]
	if alpine:
		lines = ["Sladd och Manual: håll inne", "Hopp: håll i luften = 360 grab"]
	else:
		lines = ["Ollie, Kickflip och Shove-it", "Huka: lägre och snabbare"]
	var fy := r2.position.y + r2.size.y * 0.34
	_text(Vector2(tx, fy), head, 34, CREAM, true)
	_text(Vector2(tx, fy + 36), lines[0], 21, Color(CREAM, 0.92))
	_text(Vector2(tx, fy + 64), lines[1], 21, Color(CREAM, 0.92))
	_tip(r2.end.y + 32.0)


func _caption(r: Rect2, big: String, small: String) -> void:
	var fs := int(clampf(r.size.x * 0.15, 20.0, 32.0))
	if big.length() > 6:
		fs = int(fs * 0.86)
	_text_c(Vector2(r.get_center().x, r.position.y + r.size.y * 0.80), big, fs, CREAM, true)
	_text_c(Vector2(r.get_center().x, r.position.y + r.size.y * 0.80 + fs * 0.95), small, int(fs * 0.62), Color(CREAM, 0.88))


## Dra: handen glider fram och tillbaka längs en grön dubbelpil (som i spelet).
func _art_drag(r: Rect2) -> void:
	var c := r.get_center() + Vector2(0, -r.size.y * 0.06)
	var half := r.size.x * 0.38
	_double_arrow(c - Vector2(half, 0), c + Vector2(half, 0), r.size.x * 0.045)
	var x := sin(_t * 2.0) * half * 0.62
	_hand(c + Vector2(x, -r.size.y * 0.02), r.size.x * 0.27)


## Tryck: handen knackar och en ring sprider sig.
func _art_tap(r: Rect2) -> void:
	var c := r.get_center() + Vector2(0, -r.size.y * 0.12)
	var ph := fmod(_t * 1.1, 1.0)
	var press := smoothstep(0.0, 0.12, ph) * (1.0 - smoothstep(0.2, 0.35, ph))
	if ph > 0.15:
		var k := (ph - 0.15) / 0.85
		var rad := lerpf(r.size.x * 0.06, r.size.x * 0.28, k)
		draw_arc(c, rad, 0.0, TAU, 40, Color(GREEN, 0.9 * (1.0 - k)), maxf(3.0, r.size.x * 0.025) * (1.0 - k * 0.5), true)
	draw_circle(c, r.size.x * 0.05, Color(GREEN, 0.5 + 0.5 * press))
	_hand(c + Vector2(0, -press * 6.0 + 4.0), r.size.x * 0.27)


## Svep ner: handen drar snabbt nedåt längs en pil.
func _art_swipe(r: Rect2) -> void:
	var top := r.position + Vector2(r.size.x * 0.5, r.size.y * 0.12)
	var bot := top + Vector2(0, r.size.y * 0.58)
	_arrow(top, bot, r.size.x * 0.045)
	var ph := fmod(_t * 0.9, 1.0)
	var k := smoothstep(0.1, 0.6, ph)
	var a := 1.0 - smoothstep(0.75, 1.0, ph)
	_hand(top.lerp(bot - Vector2(0, r.size.y * 0.12), k) + Vector2(r.size.x * 0.03, 0), r.size.x * 0.27, a)


## Trickknapparna i miniatyr; den som "trycks" skiftar i tur och ordning.
func _mini_buttons(r: Rect2) -> void:
	var alpine := COURSE.LEVEL == "alpine"
	var names := ["Sladd", "Manual", "Huka", "Hopp"] if alpine else ["Shove-it", "Kickflip", "Huka", "Ollie"]
	var u := r.size.y
	var big := u * 0.52
	var small := u * 0.40
	var g := u * 0.05
	var big_c := Vector2(r.position.x + small + g + big * 0.5, r.end.y - big * 0.5)
	var bl_c := Vector2(r.position.x + small * 0.5, big_c.y + (big - small) * 0.5)
	var tr_c := Vector2(big_c.x, big_c.y - (big + small) * 0.5 - g)
	var tl_c := Vector2(bl_c.x, tr_c.y)
	var spots := [[tl_c, small], [tr_c, small], [bl_c, small], [big_c, big]]
	var lit := int(_t * 1.2) % 4
	for i in 4:
		var c: Vector2 = spots[i][0]
		var d: float = spots[i][1]
		var on := i == lit
		draw_circle(c, d * 0.5 + 2.0, Color(1, 1, 1, 0.7 if on else 0.5))
		draw_circle(c, d * 0.5, Color(WARM, 0.95) if on else Color(CREAM, 0.5))
		var fs := int(d * (0.30 if i == 3 else 0.22))
		if (names[i] as String).length() > 6:
			fs = int(fs * 0.85)
		_text_c(c + Vector2(0, fs * 0.36), names[i], fs, INK, true)


# ---------------------------------------------------------------- dator

func _draw_desktop() -> void:
	var w := size.x
	var cw := _desk_card_w(w)
	var ch := cw * 0.95
	var gap := 12.0
	var alpine := COURSE.LEVEL == "alpine"
	# [tangenter, stor text, liten text]  tangent: "<" ">" "^" "v" = ritade pilar
	var cards := [
		[["<", ">"], "SVÄNG", ""],
		[["^"], "SPARKA", ""],
		[["v"], "BROMSA", ""],
		[["Shift"], "HUKA", "mer fart"],
	]
	if alpine:
		cards += [[["Q"], "SLADD", "håll inne"], [["Mellanslag"], "HOPP", "håll: 360 grab"], [["E"], "MANUAL", "håll inne"]]
	else:
		cards += [[["Mellanslag"], "OLLIE", ""], [["E"], "KICKFLIP", ""], [["Q"], "SHOVE-IT", ""]]
	var x0 := (w - (cw * cards.size() + gap * (cards.size() - 1))) * 0.5
	var lit := int(_t * 1.1) % cards.size()
	for i in cards.size():
		var r := Rect2(x0 + i * (cw + gap), 0.0, cw, ch)
		_card(r)
		var keys: Array = cards[i][0]
		var kh := ch * 0.40
		var widths: Array[float] = []
		var total := 0.0
		for k: String in keys:
			var kw := kh if k.length() <= 1 else minf(cw - 20.0, kh * (0.5 + 0.32 * k.length()))
			widths.append(kw)
			total += kw
		total += 8.0 * (keys.size() - 1)
		var kx := r.get_center().x - total * 0.5
		for j in keys.size():
			_key(Rect2(kx, r.position.y + ch * 0.12, widths[j], kh), keys[j], i == lit)
			kx += widths[j] + 8.0
		var fs := int(clampf(cw * 0.15, 16.0, 24.0))
		_text_c(Vector2(r.get_center().x, r.position.y + ch * 0.76), cards[i][1], fs, CREAM, true)
		if cards[i][2] != "":
			_text_c(Vector2(r.get_center().x, r.position.y + ch * 0.76 + fs * 0.95), cards[i][2], int(fs * 0.68), Color(CREAM, 0.85))
	_tip(ch + 30.0)


## En tangent; den "tryckta" sjunker ner lite.
func _key(r: Rect2, label: String, pressed: bool) -> void:
	var press := 0.0
	if pressed:
		var ph := fmod(_t * 1.1, 1.0)
		press = smoothstep(0.05, 0.15, ph) * (1.0 - smoothstep(0.55, 0.7, ph))
	var depth := 6.0
	var base := StyleBoxFlat.new()
	base.bg_color = Color(0.70, 0.66, 0.60)
	base.set_corner_radius_all(10)
	draw_style_box(base, Rect2(r.position + Vector2(0, depth), r.size))
	var top := StyleBoxFlat.new()
	top.bg_color = CREAM.lerp(WARM, press)
	top.set_corner_radius_all(10)
	var tr := Rect2(r.position + Vector2(0, depth * press), r.size)
	draw_style_box(top, tr)
	var c := tr.get_center()
	var a := r.size.y * 0.22
	match label:
		"<", ">", "^", "v":
			var dir: Vector2 = {"<": Vector2.LEFT, ">": Vector2.RIGHT, "^": Vector2.UP, "v": Vector2.DOWN}[label]
			var side := Vector2(-dir.y, dir.x)
			draw_colored_polygon(PackedVector2Array([c + dir * a, c - dir * a * 0.75 + side * a,
					c - dir * a * 0.75 - side * a]), INK)
		_:
			var fs := int(r.size.y * (0.42 if label.length() <= 1 else 0.28))
			_text_c(c + Vector2(0, fs * 0.36), label, fs, INK, true)


# ---------------------------------------------------------------- gemensamt

func _tip(y: float) -> void:
	var tip := "Grind: hoppa upp på en kant i hög fart"
	if COURSE.LEVEL == "alpine":
		tip = "Manual över grus och vatten  ·  hoppa eller sladda förbi korna"
	elif not mobile:
		tip = "Grind: hoppa upp på en kant i hög fart – Q boardslide, E feeble, pilarna balans"
	_text_c(Vector2(size.x * 0.5, y), tip, 18, Color(CREAM, 0.9))


func _card(r: Rect2) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = CARD
	sb.set_corner_radius_all(int(minf(r.size.x, r.size.y) * 0.14))
	sb.border_color = Color(CREAM, 0.35)
	sb.set_border_width_all(2)
	draw_style_box(sb, r)


func _text(pos: Vector2, s: String, fs: int, col: Color, shadow := false) -> void:
	if shadow:
		draw_string(font, pos + Vector2(0, 3), s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0.15, 0.12, 0.25, 0.45))
	draw_string(font, pos, s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)


func _text_c(pos: Vector2, s: String, fs: int, col: Color, shadow := false) -> void:
	var w := font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	_text(pos - Vector2(w * 0.5, 0), s, fs, col, shadow)


func _double_arrow(a: Vector2, b: Vector2, t: float) -> void:
	for pass_i in 2:
		var grow := t * 0.35 if pass_i == 0 else 0.0
		var col := GREEN_DARK if pass_i == 0 else GREEN
		var d := (b - a).normalized()
		var n := Vector2(-d.y, d.x)
		var head := t * 3.0
		var shaft_a := a + d * head
		var shaft_b := b - d * head
		var tt := t * 0.5 + grow
		draw_colored_polygon(PackedVector2Array([shaft_a + n * tt, shaft_b + n * tt, shaft_b - n * tt, shaft_a - n * tt]), col)
		var hw := t * 1.9 + grow * 1.6
		draw_colored_polygon(PackedVector2Array([a - d * grow * 1.6, shaft_a + n * hw, shaft_a - n * hw]), col)
		draw_colored_polygon(PackedVector2Array([b + d * grow * 1.6, shaft_b + n * hw, shaft_b - n * hw]), col)


func _arrow(a: Vector2, b: Vector2, t: float) -> void:
	for pass_i in 2:
		var grow := t * 0.35 if pass_i == 0 else 0.0
		var col := GREEN_DARK if pass_i == 0 else GREEN
		var d := (b - a).normalized()
		var n := Vector2(-d.y, d.x)
		var head := t * 3.0
		var shaft_b := b - d * head
		var tt := t * 0.5 + grow
		draw_colored_polygon(PackedVector2Array([a + n * tt - d * grow, shaft_b + n * tt, shaft_b - n * tt, a - n * tt - d * grow]), col)
		var hw := t * 1.9 + grow * 1.6
		draw_colored_polygon(PackedVector2Array([b + d * grow * 1.6, shaft_b + n * hw, shaft_b - n * hw]), col)


## En vit tecknad hand som pekar med pekfingret; `tip` = fingertoppen, `s` = storlek.
func _hand(tip: Vector2, s: float, alpha := 1.0) -> void:
	var outline := maxf(2.5, s * 0.035)
	# [från, till, radie] – kapslar (från == till blir en cirkel)
	var parts := [
		[Vector2(0.0, 0.14), Vector2(0.0, 0.70), 0.13],      # pekfinger
		[Vector2(0.22, 0.70), Vector2(0.22, 0.80), 0.12],     # böjda fingrar
		[Vector2(0.40, 0.78), Vector2(0.40, 0.86), 0.11],
		[Vector2(0.54, 0.88), Vector2(0.54, 0.94), 0.10],
		[Vector2(-0.10, 1.02), Vector2(-0.30, 0.82), 0.10],   # tumme
		[Vector2(0.10, 1.00), Vector2(0.38, 1.00), 0.30],     # handflata
		[Vector2(0.24, 1.16), Vector2(0.24, 1.16), 0.26],     # handens nederdel
	]
	var ink := Color(INK, 0.9 * alpha)
	var fill := Color(1, 1, 1, alpha)
	for pass_i in 2:
		for p in parts:
			var r: float = p[2] * s + (outline if pass_i == 0 else 0.0)
			_capsule(tip + (p[0] as Vector2) * s, tip + (p[1] as Vector2) * s, r, ink if pass_i == 0 else fill)
	# En nagel på pekfingret.
	draw_circle(tip + Vector2(0, 0.12) * s, s * 0.06, Color(0.92, 0.90, 0.88, alpha))


func _capsule(a: Vector2, b: Vector2, r: float, col: Color) -> void:
	draw_circle(a, r, col)
	if a.distance_to(b) < 0.5:
		return
	draw_circle(b, r, col)
	var d := (b - a).normalized()
	var n := Vector2(-d.y, d.x) * r
	draw_colored_polygon(PackedVector2Array([a + n, b + n, b - n, a - n]), col)
