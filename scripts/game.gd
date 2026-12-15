extends CanvasLayer
## Spelflödet: startskärm -> åk -> mjuk "game over" -> åk igen.
##  - Startskärm: kameran svävar lugnt över kustvägen och havet, titel + "Tryck för att åka".
##  - Start: kameran glider mjukt in bakom åkaren, som sparkar fart.
##  - Krock (muren mot stupet eller trottoarkanten): farten mjuknar, skärmen tonar till
##    ett varmt dis och visar sträckan + "Åk igen".
##  - Åk igen: tonar till helt, laddar om banan och åker direkt (utan startskärm).
## Kombo: tricks och grinds i följd bygger en kombo (poäng × antal moment). Kombon lever så
## länge man grindar eller gör nästa moment inom COMBO_WINDOW sekunder efter landningen.
## Tappar man balansen eller krockar bryts kombon och poängen försvinner.
## Banan är ca 2 minuter: bergsvägen, byn (publik som hejar = Crowd Hype) och bryggan där
## mållinjen stoppar tiden. Rampen kastar ut åkaren över vattnet i slowmotion (FinishLine),
## plasket avslutar åket och resultatmenyn räknar upp trickpoäng, tidsbonus, total och stjärnor.
## Gränssnittet byggs i koden så att allt ligger samlat här.

@export var player_path: NodePath
@export var camera_path: NodePath
@export var hud_path: NodePath
@export var audio_path: NodePath
@export var title := "KustSkate"
@export var intro_glide_time := 2.6       ## Hur länge kameran glider in bakom spelaren.
@export var game_over_delay := 2.0        ## Paus efter fallet (när hon landat) innan "Åk igen" tonar fram.
@export var max_fall_wait := 1.6          ## Längsta väntan på landningen innan pausen börjar.
@export var time_bonus_per_second := 100.0  ## Tidsbonus per sekund under måltiden (2:00).
@export var two_star_score := 6000        ## Totalpoäng för två stjärnor (en får man för att gå i mål).
@export var three_star_score := 14000     ## ...och för tre.

## Hoppa över startskärmen (sätts vid "Åk igen" och i tester).
static var quick_start := false
@export var skip_menu := false

const SAVE_PATH := "user://kustskate.cfg"
const INK := Color(0.10, 0.20, 0.32)          # mörk havsblå text
const CREAM := Color(1.0, 0.97, 0.90)
const WARM_TIP := Color(1.0, 0.86, 0.62)
const HAZE := Color(1.0, 0.93, 0.80)          # varmt gyllene dis för toningarna

const Course := preload("res://scripts/course.gd")
const LEVELS := preload("res://scripts/levels.gd")
const HUD := preload("res://scripts/hud.gd")
const COMBO_WINDOW := 2.4
const TRICK_POINTS := {"Ollie": 100, "Kickflip": 300, "Pop shove-it": 250}
const GRIND_POINTS := {"50-50": 200, "Boardslide": 300, "Feeble": 280}
const GRIND_PER_M := {"50-50": 20.0, "Boardslide": 30.0, "Feeble": 26.0}

enum State { MENU, PLAYING, CRASHED, FINISHED }
const PLATFORM := preload("res://scripts/platform.gd")
const WARMUP := preload("res://scripts/shader_warmup.gd")
var state := State.MENU
var best := 0
var best_total := 0
## Åktid (s), tiden vid mållinjen och publikens bonus.
var run_time := 0.0
var finish_time := 0.0
var finished := false
var hype_points := 0

var _player: Node
var _camera: Node
var _hud: CanvasLayer
var _hud_ui: Control          # HUD:ens innehåll (för toning)
var _touch_buttons: Control   # synliga knappar på mobilen (null på dator)
var _audio: Node
var _fade: ColorRect
var _menu: Control
var _over: Control
var _distance_label: Label
var _best_label: Label
var _start_button: Button
var _warmup: Node              # shader-uppvärmningen (webben) – startknappen väntar in den
## Shaders som väl kompilerats ligger kvar tills appen stängs. Vid omstart laddas scenen om
## men uppvärmningen behövs inte igen (dess rutnät syntes annars mitt i bilden under åket).
static var _warmed_up := {}     # bana -> true (en uppvärmning per bana och sidladdning)
var _again_button: Button
var _level_box: HBoxContainer   # banvalet på startskärmen
var _switching_level := false
var _font: SystemFont
var _t := 0.0
var _trick_label: Label
var _trick_tween: Tween
## Bankade poäng och pågående kombo.
var score := 0
var combo_points := 0.0
var combo_mult := 0
var combo_names: Array[String] = []
var combo_timer := 0.0
var _grind_name := ""
var _grind_last_len := 0.0
var _combo_label: Label
var combo_lights := 0          # samlarobjekt plockade under den pågående kombon
var _combo_sub: Label
var _balance_bar: Control
var _balance_dot: ColorRect
var _meter_bar: Control          # alpvägen: sladdens mätare (fylls medan man sladdar)
var _meter_fill: ColorRect
var _banner: Label
var _hype_label: Label
var _hype_tween: Tween
var _results: Control
var _res_time: Label
var _res_trick: Label
var _res_bonus: Label
var _res_total: Label
var _res_best: Label
var _res_stars: Array[Label] = []
var _res_buttons: HBoxContainer
var _res_soon: Label
var _again2_button: Button
## Checkpoints (COURSE.CHECKPOINTS): poäng om man når dem inom tiden, och efter en vurpa kan man
## fortsätta från den senaste. `resume` överlever omladdningen av banan (static) och håller
## läget när checkpointen nåddes: {idx, s, score, run_time, lanterns}. Tom = börja från början.
static var resume := {}
@export var checkpoint_points := 500          ## Poäng för att nå en checkpoint i tid...
@export var checkpoint_second_points := 50    ## ...plus så här mycket per sekund som blev över.
var cp_next := 0                              ## Nästa checkpoint att nå (index).
var _checkpoints: Node3D                      # portarna (checkpoints.gd)
var _cp_button: Button                        # "Fortsätt från checkpoint" efter en vurpa
var _cp_sub: Label                            # raden under checkpoint-bannern
var _guide: Control             # styrguiden (controls_guide.gd) på startskärmen
var _corner: CanvasLayer        # musik på/av + meny (game_menu.gd)
const GUIDE := preload("res://scripts/controls_guide.gd")
const GHOST := preload("res://scripts/ghost.gd")
var _ghost: Node                # spöket: bästa åket på banan (ghost.gd)


## Kompilera alla shaders medan startskärmen visas (webben hackar annars första gången
## något nytt syns). Väntar några bildrutor så att vägen och samlarobjekten hunnit byggas.
func _start_warmup() -> void:
	for i in 3:
		await get_tree().process_frame
	var w: Node = WARMUP.new()
	w.process_mode = Node.PROCESS_MODE_ALWAYS    # fortsätter bakom "Vrid telefonen"-rutan
	add_child(w)
	_warmup = w
	w.start(get_parent(), _camera)


func _ready() -> void:
	PLATFORM.apply(get_parent())
	layer = 10
	add_to_group("game")
	Engine.time_scale = 1.0
	_player = get_node(player_path)
	_camera = get_node(camera_path)
	if PLATFORM.is_compat() and not _warmed_up.has(Course.LEVEL):
		_warmed_up[Course.LEVEL] = true
		_start_warmup.call_deferred()
	_hud = get_node(hud_path)
	_hud_ui = _hud.get_child(0)
	_audio = get_node_or_null(audio_path)
	_player.connect("crashed", _on_crashed)
	_player.connect("trick_landed", _on_trick_landed)
	_player.connect("trick_bailed", func():
		if combo_mult > 0:
			_break_combo("Nästan!")
		else:
			_popup("Nästan!"))
	_player.connect("grind_started", _on_grind_started)
	_player.connect("grind_switched", _on_grind_switched)
	_player.connect("grind_ended", _on_grind_ended)
	_player.connect("splashed", _on_splashed)
	_load_best()
	_build_ui()
	_build_results()
	var resumed := not resume.is_empty()
	_ghost = GHOST.new()
	_ghost.name = "Ghost"
	_ghost.setup(self, _player, resumed)
	get_parent().add_child.call_deferred(_ghost)
	if resumed:
		score = int(resume["score"])
		run_time = float(resume["run_time"])
		cp_next = int(resume["idx"]) + 1
		_hud.call("set_score", score)
		_hud.call("set_time", run_time)
	Course.START_S = 0.0           # spelaren har redan läst den (se course.gd)
	_setup_checkpoints.call_deferred(resumed)

	if skip_menu or quick_start:
		quick_start = false
		if resumed:
			_popup("Checkpoint %d" % cp_next)
		_menu.visible = false
		_fade.color = Color(HAZE, 1.0)
		create_tween().tween_property(_fade, "color:a", 0.0, 0.7).set_trans(Tween.TRANS_SINE)
		_begin(true)
	else:
		state = State.MENU
		_camera.set("intro_weight", 1.0)
		_hud.visible = false
		if _audio:
			_audio.set_menu(true)
		# Toning in från dis när spelet startar.
		_fade.color = Color(HAZE, 1.0)
		var tw := create_tween()
		tw.tween_property(_fade, "color:a", 0.0, 1.6).set_trans(Tween.TRANS_SINE)
		_menu.modulate.a = 0.0
		tw.parallel().tween_property(_menu, "modulate:a", 1.0, 1.4).set_delay(0.6)
		_start_button.grab_focus.call_deferred()


func _process(delta: float) -> void:
	_t += delta
	# Knappen andas lite på startskärmen.
	if _menu.visible:
		_start_button.modulate.a = 0.82 + 0.18 * sin(_t * 2.2)
		var warming := _is_warming()
		_start_button.disabled = warming
		_start_button.text = "Förbereder …" if warming else "Tryck för att åka"
	_update_combo(delta)
	if _touch_buttons:
		_touch_buttons.visible = state == State.PLAYING


func _unhandled_input(event: InputEvent) -> void:
	if state == State.MENU and _menu.visible and _menu.modulate.a > 0.5:
		# Tryck på banvalet startar inte åket (knapparna byter bana).
		if event is InputEventScreenTouch and _level_box and _level_box.get_global_rect().grow(12.0).has_point(event.position):
			return
		if event is InputEventScreenTouch and _corner.claims(event.position):
			return          # musikknappen i hörnet
		if _switching_level:
			return
		# Var som helst på skärmen, mellanslag eller Enter startar.
		if (event is InputEventScreenTouch and not event.pressed) or event.is_action_pressed("ui_accept") \
				or event.is_action_pressed("push"):
			start()
			get_viewport().set_input_as_handled()
	elif state == State.PLAYING:
		if event.is_action_pressed("push"):
			_player.push()
		elif _player.get("alpine_tricks") != null:
			return          # alpvägen: tricksen läses av alpine_tricks.gd (samma tangenter)
		elif event.is_action_pressed("ollie"):
			_player.do_trick("ollie")
		elif event.is_action_pressed("kickflip"):
			_player.do_trick("kickflip")
		elif event.is_action_pressed("shoveit"):
			_player.do_trick("shoveit")
	elif (state == State.CRASHED and _over.visible and _over.modulate.a > 0.6) \
			or (state == State.FINISHED and _results.visible and _res_buttons.modulate.a > 0.6):
		if event.is_action_pressed("ui_accept"):
			if state == State.CRASHED and not resume.is_empty():
				restart_from_checkpoint()
			else:
				restart()
			get_viewport().set_input_as_handled()


## "Tryck för att åka": kameran glider ner bakom åkaren som sparkar iväg.
func start() -> void:
	if state != State.MENU or _is_warming():
		return
	var tw := create_tween()
	tw.tween_property(_menu, "modulate:a", 0.0, 0.5).set_trans(Tween.TRANS_SINE)
	tw.tween_callback(func(): _menu.visible = false)
	_begin(false)


## Shaders kompileras fortfarande (startar man då hackar första åket på mobilen).
func _is_warming() -> bool:
	return _warmup != null and is_instance_valid(_warmup)


func _begin(instant: bool) -> void:
	state = State.PLAYING
	if _audio:
		_audio.set_menu(false)
	if instant:
		_camera.set("intro_weight", 0.0)
		_player.start()
		_hud.visible = true
		return
	var tw := create_tween()
	tw.tween_property(_camera, "intro_weight", 0.0, intro_glide_time).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	# Åkaren sparkar iväg när kameran är på väg ner.
	get_tree().create_timer(intro_glide_time * 0.35).timeout.connect(_player.start)
	_hud_ui.modulate.a = 0.0
	_hud.visible = true
	var hud_tw := create_tween()
	hud_tw.tween_property(_hud_ui, "modulate:a", 1.0, 0.8).set_delay(intro_glide_time * 0.7)


func _on_crashed(_side: float) -> void:
	_break_combo("")
	state = State.CRASHED
	if _audio:
		_audio.set_crashed(true)
	var dist := int(round(_player.get("final_distance")))
	_ghost.end_run(false, run_time, float(_player.get("final_distance")))
	var new_best := dist > best
	if new_best:
		best = dist
		_save_best()
	_distance_label.text = "%s m" % _thousands(dist)
	_best_label.text = "Nytt rekord!" if new_best and dist > 0 else "Bästa: %s m" % _thousands(best)
	_best_label.text += "   ·   %s poäng" % _thousands(score)
	_cp_button.visible = not resume.is_empty()
	if _cp_button.visible:
		_cp_button.text = "Fortsätt från checkpoint %d" % (int(resume["idx"]) + 1)
	_again_button.text = "Börja om" if _cp_button.visible else "Åk igen"

	# Vänta tills hon landat (ragdollen), sedan ca 2 s innan "Åk igen" tonar fram.
	var waited := 0.0
	while waited < max_fall_wait and not bool(_player.get("has_landed")) and bool(_player.get("ragdoll_active")):
		await get_tree().physics_frame
		waited += get_physics_process_delta_time()
	if state != State.CRASHED:
		return
	var tw := create_tween()
	tw.tween_interval(game_over_delay)
	tw.tween_property(_fade, "color:a", 0.55, 1.2).set_trans(Tween.TRANS_SINE)
	tw.parallel().tween_property(_hud_ui, "modulate:a", 0.0, 0.8)
	tw.tween_callback(func():
		_over.visible = true
		(_cp_button if _cp_button.visible else _again_button).grab_focus())
	tw.tween_property(_over, "modulate:a", 1.0, 0.7).set_trans(Tween.TRANS_SINE)


func _on_trick_landed(trick_name: String) -> void:
	_combo_add(trick_name, TRICK_POINTS.get(trick_name, 100))
	_popup(trick_name + "!")


func _popup(text: String) -> void:
	_trick_label.text = text
	_trick_label.pivot_offset = Vector2(get_viewport().get_visible_rect().size.x * 0.5, 30)
	if _trick_tween:
		_trick_tween.kill()
	_trick_label.modulate.a = 0.0
	_trick_label.scale = Vector2.ONE * 0.8
	_trick_tween = create_tween()
	_trick_tween.tween_property(_trick_label, "modulate:a", 1.0, 0.15)
	_trick_tween.parallel().tween_property(_trick_label, "scale", Vector2.ONE, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_trick_tween.tween_interval(0.7)
	_trick_tween.tween_property(_trick_label, "modulate:a", 0.0, 0.5)


## Samlarobjekt (collectibles.gd): poängen går in i en pågående kombo (trick + lyktor),
## annars direkt till poängen. En stjärna under ett trick i luften = Stylish Air!
func collect(points: int, _kind: String, stylish: bool) -> void:
	if state != State.PLAYING:
		return
	if stylish:
		_combo_add("Stylish Air!", points)
		_popup("Stylish Air!")
		return
	if combo_mult > 0:
		combo_points += points
		combo_lights += 1
		combo_timer = maxf(combo_timer, 0.9)   # lyktorna håller kombon vid liv
	else:
		score += points
		_hud.call("set_score", score)


## Flow-läget börjar/slutar (fem samlarobjekt i rad).
func flow_changed(on: bool) -> void:
	if on and state == State.PLAYING:
		_popup("Flow!")


## Snälla hinder (hazards.gd): en popup, ev. kombopoäng, och ev. bruten kombo (snubbel).
func hazard_event(text: String, points := 0, breaks_combo := false) -> void:
	if state != State.PLAYING:
		return
	if breaks_combo and combo_mult > 0:
		_break_combo(text)
	elif text != "":
		_popup(text)
	if points > 0:
		_combo_add(text if text != "" else "Luft", points)


# ---------------------------------------------------------------- kombo

func _combo_add(move: String, points: float) -> void:
	combo_points += points
	combo_mult += 1
	combo_names.append(move)
	combo_timer = COMBO_WINDOW


## Alpvägens tricks (alpine_tricks.gd): move != "" och new_move = en ny rörelse i kombon
## (multiplikatorn ökar, namnet visas); annars läggs poängen till pågående rörelse.
func trick_points(move: String, points: float, new_move: bool) -> void:
	if state != State.PLAYING:
		return
	if new_move or combo_mult == 0:
		_combo_add(move if move != "" else "Manual", points)
		if move != "":
			_popup(move + "!")
	else:
		combo_points += points


## Tricket misslyckades (t.ex. tippade ur en manual): kombon bryts.
func trick_failed(message: String) -> void:
	if combo_mult > 0:
		_break_combo(message)
	else:
		_popup(message)


## Tricket avslutades rent: kombon får ett nytt tidsfönster att länka nästa rörelse i.
func trick_keep_combo() -> void:
	if combo_mult > 0:
		combo_timer = COMBO_WINDOW


func _on_grind_started(grind_name: String, _surface: String) -> void:
	_grind_name = grind_name
	_grind_last_len = 0.0
	_combo_add(grind_name, GRIND_POINTS.get(grind_name, 200))
	_popup(grind_name + "!")


func _on_grind_switched(grind_name: String) -> void:
	_grind_name = grind_name
	_combo_add(grind_name, GRIND_POINTS.get(grind_name, 200) * 0.5)
	_popup(grind_name + "!")


func _on_grind_ended(clean: bool) -> void:
	_grind_name = ""
	if clean:
		combo_timer = COMBO_WINDOW
	else:
		_break_combo("Tappade balansen")


func _break_combo(message: String) -> void:
	if combo_mult == 0:
		return
	combo_points = 0.0
	combo_mult = 0
	combo_names.clear()
	combo_lights = 0
	_grind_name = ""
	if message != "":
		_popup(message)
	_combo_label.modulate = Color(1.0, 0.55, 0.45, _combo_label.modulate.a)
	var tw := create_tween()
	tw.tween_property(_combo_label, "modulate:a", 0.0, 0.5)
	tw.parallel().tween_property(_combo_sub, "modulate:a", 0.0, 0.5)


func _bank_combo() -> void:
	var gained := int(round(combo_points)) * combo_mult
	score += gained
	_hud.call("set_score", score)
	_combo_sub.text = "+%s" % _thousands(gained)
	combo_points = 0.0
	combo_mult = 0
	combo_names.clear()
	combo_lights = 0
	var tw := create_tween()
	tw.tween_interval(0.6)
	tw.tween_property(_combo_label, "modulate:a", 0.0, 0.5)
	tw.parallel().tween_property(_combo_sub, "modulate:a", 0.0, 0.5)


func _update_combo(delta: float) -> void:
	var grinding: bool = _player.get("grind") != ""
	var tricks: Node = _player.get("alpine_tricks")
	var manual: bool = tricks != null and tricks.is_manual()
	# Poäng per grindad meter.
	if grinding and _grind_name != "":
		var length: float = _player.get("grind_length")
		combo_points += maxf(length - _grind_last_len, 0.0) * GRIND_PER_M.get(_grind_name, 20.0)
		_grind_last_len = length
	if combo_mult > 0 and state == State.PLAYING:
		# Timern står still i luften och på kanten.
		# Manualen är bryggan mellan tricks: kombon lever så länge den hålls.
		if not grinding and not manual and _player.get("air_height") <= 0.0:
			combo_timer -= delta
		var names := " + ".join(combo_names.slice(maxi(combo_names.size() - 4, 0)))
		if combo_names.size() > 4:
			names = "… + " + names
		if combo_lights > 0:
			names += ("  +  " if names != "" else "") + "%d lyktor" % combo_lights
		_combo_label.text = names
		_combo_sub.text = "%s × %d" % [_thousands(int(round(combo_points))), combo_mult]
		var a := clampf(combo_timer / 0.6, 0.35, 1.0) if not (grinding or manual) else 1.0
		_combo_label.modulate = Color(1, 1, 1, a)
		_combo_sub.modulate = Color(1, 1, 1, a)
		if combo_timer <= 0.0:
			_bank_combo()
	# Balansmätaren under grinden.
	_balance_bar.visible = (grinding or manual) and state == State.PLAYING
	if _balance_bar.visible:
		var b: float = clampf(tricks.balance if manual else _player.get("grind_balance"), -1.0, 1.0)
		var w := _balance_bar.size.x
		_balance_dot.position.x = (b * 0.5 + 0.5) * (w - _balance_dot.size.x)
		_balance_dot.color = Color(1.0, 0.97, 0.9).lerp(Color(1.0, 0.45, 0.35), smoothstep(0.45, 0.95, absf(b)))
	# Sladdens mätare (alpvägen): fylls medan man håller sladden, ger boost när man släpper.
	var sliding: bool = tricks != null and tricks.state == tricks.State.POWERSLIDE
	_meter_bar.visible = sliding and state == State.PLAYING
	if _meter_bar.visible:
		var m: float = tricks.slide_meter
		_meter_fill.size.x = (_meter_bar.size.x - 4.0) * m
		_meter_fill.color = Color(1.0, 0.86, 0.62).lerp(Color(1.0, 0.62, 0.3), smoothstep(0.7, 1.0, m))


## "Åk igen": tona till helt och ladda om banan, sedan åker man direkt.
func restart() -> void:
	if state != State.CRASHED and state != State.FINISHED:
		return
	resume = {}            # från början
	_reload()


## Efter en vurpa: ladda om banan och börja vid den senaste checkpointen, med poängen,
## tiden och lyktorna som de var där.
func restart_from_checkpoint() -> void:
	if state != State.CRASHED or resume.is_empty():
		return
	Course.START_S = float(resume["s"])
	_reload()


func _reload() -> void:
	state = State.MENU     # förhindra dubbeltryck
	Engine.time_scale = 1.0
	var tw := create_tween().set_ignore_time_scale(true)
	tw.tween_property(_over, "modulate:a", 0.0, 0.3)
	tw.parallel().tween_property(_results, "modulate:a", 0.0, 0.3)
	tw.parallel().tween_property(_fade, "color:a", 1.0, 0.45).set_trans(Tween.TRANS_SINE)
	tw.tween_callback(func():
		quick_start = true
		if _player.has_method("reset_ragdoll"):
			_player.reset_ragdoll()      # physical_bones_stop_simulation() + lös bräda bort
		get_tree().reload_current_scene())


# ---------------------------------------------------------------- gränssnitt

func _build_ui() -> void:
	_font = SystemFont.new()
	_font.font_names = PackedStringArray(["Avenir Next", "SF Pro Rounded", "Nunito", "Roboto", "Helvetica Neue", "sans-serif"])
	_font.font_weight = 600

	_fade = ColorRect.new()
	_fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fade.color = Color(HAZE, 0.0)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_fade)

	# --- Startskärm
	_menu = _full_rect()
	var menu_box := _column(_menu, 0.40)
	var t := _label(title, 112, CREAM)
	var bold := _font.duplicate() as SystemFont
	bold.font_weight = 800
	t.label_settings.font = bold
	t.label_settings.shadow_size = 10
	t.label_settings.shadow_color = Color(0.25, 0.20, 0.35, 0.28)
	t.label_settings.shadow_offset = Vector2(0, 4)
	menu_box.add_child(t)
	var sub := _label(LEVELS.info(Course.LEVEL)["sub"], 24, Color(CREAM, 0.92))
	sub.label_settings.shadow_size = 6
	sub.label_settings.shadow_color = Color(0.25, 0.20, 0.35, 0.25)
	menu_box.add_child(sub)
	menu_box.add_child(_spacer(26))
	_level_box = _build_level_picker()
	menu_box.add_child(_level_box)
	menu_box.add_child(_spacer(26))
	_start_button = _pill_button("Tryck för att åka")
	_start_button.pressed.connect(start)
	menu_box.add_child(_start_button)
	# Styrningen visas som bilder (kort med hand/tangenter) nertill på skärmen.
	_guide = GUIDE.new()
	var guide_font := _font.duplicate() as SystemFont
	guide_font.font_weight = 800
	_guide.font = guide_font
	_guide.anchor_left = 0.0
	_guide.anchor_right = 1.0
	_guide.anchor_top = 1.0
	_guide.anchor_bottom = 1.0
	_menu.add_child(_guide)
	_menu.resized.connect(_place_guide)
	_place_guide.call_deferred()
	# iPhone/iPad: Safari ger inte webbsidor helskärm – men från hemskärmen får spelet hela skärmen.
	if OS.has_feature("web_ios") and not _ios_standalone():
		var tip := _label("Tips: Dela → Lägg till på hemskärmen ger spelet hela skärmen", 16, Color(WARM_TIP, 0.95))
		tip.label_settings.shadow_size = 5
		tip.label_settings.shadow_color = Color(0.15, 0.12, 0.25, 0.45)
		menu_box.add_child(_spacer(10))
		menu_box.add_child(tip)
	add_child(_menu)
	# Musik på/av och menyn (paus, börja om, byt bana) uppe i högra hörnet.
	_corner = preload("res://scripts/game_menu.gd").new()
	_corner.game = self
	_corner.font = _guide.font
	add_child(_corner)
	if PLATFORM.is_mobile():
		var tb_layer := CanvasLayer.new()
		tb_layer.layer = 5
		_touch_buttons = preload("res://scripts/touch_buttons.gd").new()
		_touch_buttons.font = _font
		_touch_buttons.visible = false
		tb_layer.add_child(_touch_buttons)
		add_child(tb_layer)
		# Sänker grafiken stegvis om telefonen inte hinner med (sparas till nästa gång).
		add_child(preload("res://scripts/perf_governor.gd").new())
		# Telefonen på sidan: be om stående läge och pausa tills dess.
		var rot_layer := CanvasLayer.new()
		rot_layer.layer = 100
		rot_layer.process_mode = Node.PROCESS_MODE_ALWAYS
		var rot := preload("res://scripts/rotate_prompt.gd").new()
		rot.font = _font
		rot_layer.add_child(rot)
		add_child(rot_layer)

	# --- Trick-namn som poppar upp en kort stund
	_trick_label = _label("", 44, CREAM)
	_trick_label.label_settings.shadow_size = 8
	_trick_label.label_settings.shadow_color = Color(0.15, 0.12, 0.25, 0.4)
	_trick_label.anchor_left = 0.0
	_trick_label.anchor_right = 1.0
	_trick_label.anchor_top = 0.2
	_trick_label.anchor_bottom = 0.2
	_trick_label.modulate.a = 0.0
	add_child(_trick_label)

	# --- Kombo: momenten i följd och poäng × antal
	_combo_label = _label("", 24, Color(CREAM, 0.95))
	_combo_sub = _label("", 34, CREAM)
	for l: Label in [_combo_label, _combo_sub]:
		l.label_settings.shadow_size = 6
		l.label_settings.shadow_color = Color(0.15, 0.12, 0.25, 0.4)
		l.anchor_left = 0.0
		l.anchor_right = 1.0
		l.modulate.a = 0.0
		add_child(l)
	_combo_label.anchor_top = 0.29
	_combo_label.anchor_bottom = 0.29
	_combo_sub.anchor_top = 0.33
	_combo_sub.anchor_bottom = 0.33

	# --- Balansmätare (syns bara under grinden)
	_balance_bar = Control.new()
	_balance_bar.anchor_left = 0.5
	_balance_bar.anchor_right = 0.5
	_balance_bar.anchor_top = 0.84
	_balance_bar.anchor_bottom = 0.84
	_balance_bar.offset_left = -130
	_balance_bar.offset_right = 130
	_balance_bar.offset_bottom = 14
	_balance_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_balance_bar.visible = false
	var track := Panel.new()
	track.set_anchors_preset(Control.PRESET_FULL_RECT)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.08, 0.16, 0.28, 0.4)
	sb.set_corner_radius_all(7)
	track.add_theme_stylebox_override("panel", sb)
	track.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_balance_bar.add_child(track)
	var mid := ColorRect.new()
	mid.color = Color(CREAM, 0.5)
	mid.position = Vector2(129, 2)
	mid.size = Vector2(2, 10)
	_balance_bar.add_child(mid)
	_balance_dot = ColorRect.new()
	_balance_dot.size = Vector2(14, 14)
	_balance_bar.add_child(_balance_dot)
	add_child(_balance_bar)

	# --- Sladdmätare (alpvägen, syns bara under en powerslide)
	_meter_bar = Control.new()
	_meter_bar.anchor_left = 0.5
	_meter_bar.anchor_right = 0.5
	_meter_bar.anchor_top = 0.84
	_meter_bar.anchor_bottom = 0.84
	_meter_bar.offset_left = -130
	_meter_bar.offset_right = 130
	_meter_bar.offset_bottom = 14
	_meter_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_meter_bar.visible = false
	var mtrack := Panel.new()
	mtrack.set_anchors_preset(Control.PRESET_FULL_RECT)
	mtrack.add_theme_stylebox_override("panel", sb)
	mtrack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_meter_bar.add_child(mtrack)
	_meter_fill = ColorRect.new()
	_meter_fill.position = Vector2(2, 2)
	_meter_fill.size = Vector2(0, 10)
	_meter_bar.add_child(_meter_fill)
	add_child(_meter_bar)

	# --- Game over
	_over = _full_rect()
	_over.visible = false
	_over.modulate.a = 0.0
	var box := _column(_over, 0.5)
	box.add_child(_label("Skönt åkt!", 40, INK))
	box.add_child(_spacer(4))
	_distance_label = _label("0 m", 96, INK)
	box.add_child(_distance_label)
	_best_label = _label("", 22, Color(INK, 0.7))
	box.add_child(_best_label)
	box.add_child(_spacer(40))
	_again_button = _pill_button("Åk igen")
	_again_button.pressed.connect(restart)
	_cp_button = _pill_button("Fortsätt från checkpoint")
	_cp_button.custom_minimum_size.x = 420
	_cp_button.pivot_offset = _cp_button.custom_minimum_size * 0.5
	_cp_button.pressed.connect(restart_from_checkpoint)
	_cp_button.visible = false
	box.add_child(_cp_button)
	box.add_child(_spacer(14))
	box.add_child(_again_button)
	add_child(_over)


## Guiden nertill på startskärmen; på breda skärmar under knappen, på höga lite högre upp.
func _place_guide() -> void:
	var w := _menu.size.x
	var h: float = _guide.needed_height(w - 48.0)
	var bottom := 28.0 if w > _menu.size.y else _menu.size.y * 0.06
	_guide.offset_left = 24.0
	_guide.offset_right = -24.0
	_guide.offset_top = -h - bottom
	_guide.offset_bottom = -bottom


## Från pausmenyn: tona bort och ladda om banan – direkt på (Börja om) eller till startskärmen
## med banvalet (Byt bana).
func leave(to_start_screen: bool) -> void:
	resume = {}
	state = State.MENU
	_switching_level = true
	Engine.time_scale = 1.0
	var tw := create_tween().set_ignore_time_scale(true)
	tw.tween_property(_over, "modulate:a", 0.0, 0.3)
	tw.parallel().tween_property(_results, "modulate:a", 0.0, 0.3)
	tw.parallel().tween_property(_fade, "color:a", 1.0, 0.45).set_trans(Tween.TRANS_SINE)
	tw.tween_callback(func():
		quick_start = not to_start_screen
		if _player.has_method("reset_ragdoll"):
			_player.reset_ragdoll()
		get_tree().reload_current_scene())


func _full_rect() -> Control:
	var c := Control.new()
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


## Centrerad kolumn med mitten på höjden `center_y` (andel av skärmen).
func _column(parent: Control, center_y: float) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.anchor_left = 0.0
	v.anchor_right = 1.0
	v.anchor_top = center_y
	v.anchor_bottom = center_y
	v.grow_vertical = Control.GROW_DIRECTION_BOTH
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_theme_constant_override("separation", 0)
	parent.add_child(v)
	return v


## Startat från iPhonens hemskärm (då finns ingen adressrad att bli av med)?
static func _ios_standalone() -> bool:
	return bool(JavaScriptBridge.eval("window.navigator.standalone === true || window.matchMedia('(display-mode: standalone)').matches", true))


func _label(text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ls := LabelSettings.new()
	ls.font = _font
	ls.font_size = size
	ls.font_color = color
	l.label_settings = ls
	return l


func _spacer(h: float) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, h)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


func _pill_button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	b.custom_minimum_size = Vector2(300, 72)
	b.add_theme_font_override("font", _font)
	b.add_theme_font_size_override("font_size", 28)
	for st in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(st, INK)
	b.add_theme_color_override("font_disabled_color", Color(INK, 0.55))
	var normal := _pill(Color(CREAM, 0.88))
	var hover := _pill(Color(1.0, 1.0, 1.0, 0.97))
	var pressed := _pill(Color(1.0, 0.90, 0.72, 0.97))
	b.add_theme_stylebox_override("normal", normal)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", pressed)
	b.add_theme_stylebox_override("disabled", _pill(Color(CREAM, 0.6)))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.pivot_offset = b.custom_minimum_size * 0.5
	b.mouse_entered.connect(func(): create_tween().tween_property(b, "scale", Vector2.ONE * 1.04, 0.15))
	b.mouse_exited.connect(func(): create_tween().tween_property(b, "scale", Vector2.ONE, 0.15))
	return b


## Banvalet: en knapp per bana, den som visas nu är markerad. Byter man bana laddas dess
## scen (med startskärmen kvar), så att man ser den nya banan bakom menyn.
func _build_level_picker() -> HBoxContainer:
	var box := HBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 14)
	box.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	for l: Dictionary in LEVELS.LIST:
		var b := Button.new()
		b.text = l["name"]
		b.custom_minimum_size = Vector2(190, 52)
		b.add_theme_font_override("font", _font)
		b.add_theme_font_size_override("font_size", 22)
		var current: bool = l["id"] == Course.LEVEL
		var fg := INK if current else CREAM
		for st in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
			b.add_theme_color_override(st, fg)
		var bg := _pill(Color(CREAM, 0.9) if current else Color(0.08, 0.16, 0.28, 0.38))
		bg.set_corner_radius_all(26)
		bg.content_margin_left = 22
		bg.content_margin_right = 22
		bg.content_margin_top = 6
		bg.content_margin_bottom = 8
		if not current:
			bg.border_color = Color(CREAM, 0.7)
			bg.set_border_width_all(2)
		var hover := bg.duplicate() as StyleBoxFlat
		hover.bg_color = Color(CREAM, 0.95) if current else Color(0.08, 0.16, 0.28, 0.55)
		b.add_theme_stylebox_override("normal", bg)
		b.add_theme_stylebox_override("hover", hover)
		b.add_theme_stylebox_override("pressed", hover)
		b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
		b.focus_mode = Control.FOCUS_NONE
		if not current:
			b.pressed.connect(_switch_level.bind(l["scene"]))
		box.add_child(b)
	return box


func _switch_level(scene_path: String) -> void:
	if _switching_level or state != State.MENU:
		return
	_switching_level = true
	var tw := create_tween()
	tw.tween_property(_menu, "modulate:a", 0.0, 0.3)
	tw.parallel().tween_property(_fade, "color:a", 1.0, 0.45).set_trans(Tween.TRANS_SINE)
	tw.tween_callback(func(): get_tree().change_scene_to_file(scene_path))


func _pill(bg: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(36)
	sb.content_margin_left = 40
	sb.content_margin_right = 40
	sb.content_margin_top = 12
	sb.content_margin_bottom = 14
	sb.shadow_color = Color(0.2, 0.15, 0.3, 0.18)
	sb.shadow_size = 14
	sb.shadow_offset = Vector2(0, 5)
	return sb


func _load_best() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) == OK:
		best = int(cfg.get_value(_save_section(), "best", 0))
		best_total = int(cfg.get_value(_save_section(), "best_total", 0))


func _save_best() -> void:
	var cfg := ConfigFile.new()
	cfg.load(SAVE_PATH)       # behåll de andra banornas rekord
	cfg.set_value(_save_section(), "best", best)
	cfg.set_value(_save_section(), "best_total", best_total)
	cfg.save(SAVE_PATH)


## Kustvägens rekord ligger kvar under "score" (som förut); övriga banor får en egen sektion.
func _save_section() -> String:
	return "score" if Course.LEVEL == "coast" else "score_" + Course.LEVEL


static func _thousands(n: int) -> String:
	var s := str(n)
	var out := ""
	var count := 0
	for i in range(s.length() - 1, -1, -1):
		out = s[i] + out
		count += 1
		if count % 3 == 0 and i > 0:
			out = " " + out
	return out


# ---------------------------------------------------------------- checkpoints

## Portarna på vägen; vid start från en checkpoint visas de passerade som klarade och
## lyktorna återställs.
func _setup_checkpoints(resumed: bool) -> void:
	_checkpoints = preload("res://scripts/checkpoints.gd").new()
	_checkpoints.setup(_player.get("road"), _player)
	get_parent().add_child(_checkpoints)
	if resumed:
		_checkpoints.mark_done(int(resume["idx"]))
		var col := get_parent().get_node_or_null("Collectibles")
		if col:
			col.set("collected", int(resume.get("lanterns", 0)))
			if col.has_method("_update_hud"):
				col.call("_update_hud")


## Tidsgränsen för checkpoint i (s från start): banans måltid i proportion till sträckan,
## lite marginal, avrundat uppåt till hela 5 sekunder.
func checkpoint_limit(i: int) -> float:
	var frac: float = Course.CHECKPOINTS[i] / Course.FINISH_S
	return ceilf(Course.TARGET_TIME * frac * 1.05 / 5.0) * 5.0


func _update_checkpoints() -> void:
	var list: Array[float] = Course.CHECKPOINTS
	var d: float = _player.get("distance")
	while cp_next < list.size() and d >= list[cp_next]:
		_reach_checkpoint(cp_next)
		cp_next += 1
	if cp_next >= list.size():
		_hud.call("set_checkpoint", "")
		return
	var left := checkpoint_limit(cp_next) - run_time
	if left > 0.0:
		_hud.call("set_checkpoint", "Checkpoint %d  ·  %d s" % [cp_next + 1, int(ceilf(left))],
				1.0 - smoothstep(3.0, 10.0, left))
	else:
		_hud.call("set_checkpoint", "Checkpoint %d  ·  för sent" % (cp_next + 1), 0.0)


func _reach_checkpoint(i: int) -> void:
	var left := checkpoint_limit(i) - run_time
	var in_time := left >= 0.0
	var pts := 0
	if in_time:
		pts = checkpoint_points + checkpoint_second_points * int(floorf(left))
		score += pts
		_hud.call("set_score", score)
	var col := get_parent().get_node_or_null("Collectibles")
	resume = {"idx": i, "s": Course.CHECKPOINTS[i], "score": score, "run_time": run_time,
		"lanterns": int(col.get("collected")) if col else 0}
	if _checkpoints:
		_checkpoints.mark(i, in_time)
	_banner.text = "Checkpoint %d!" % (i + 1)
	_cp_sub.text = ("+%s poäng" % _thousands(pts)) if in_time else "För sent – men du kan fortsätta härifrån"
	_cp_sub.label_settings.font_color = Color(1.0, 0.9, 0.55) if in_time else Color(CREAM, 0.92)
	_banner.modulate.a = 0.0
	_banner.scale = Vector2.ONE * 0.85
	_banner.pivot_offset = Vector2(get_viewport().get_visible_rect().size.x * 0.5, 40)
	_cp_sub.modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(_banner, "modulate:a", 1.0, 0.3)
	tw.parallel().tween_property(_cp_sub, "modulate:a", 1.0, 0.3)
	tw.parallel().tween_property(_banner, "scale", Vector2.ONE, 0.45).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_interval(1.4)
	tw.tween_property(_banner, "modulate:a", 0.0, 0.5)
	tw.parallel().tween_property(_cp_sub, "modulate:a", 0.0, 0.5)


# ---------------------------------------------------------------- byn och målgången

## Tidtagningen: tiden räknas i speltid (slowmotion påverkar inte – den börjar först efter mål).
func _physics_process(delta: float) -> void:
	if state == State.PLAYING and _player.get("active") and not finished:
		run_time += delta
		_hud.call("set_time", run_time)
		_update_checkpoints()


## Publiken (CrowdGroup) jublar: Crowd Hype-bonus direkt in i poängen.
func add_hype(points: int, _at: Vector3) -> void:
	if state != State.PLAYING:
		return
	hype_points += points
	score += points
	_hud.call("set_score", score)
	_hype_label.text = "Publiken jublar!  +%d" % points
	if _hype_tween:
		_hype_tween.kill()
	_hype_label.modulate.a = 0.0
	_hype_tween = create_tween()
	_hype_tween.tween_property(_hype_label, "modulate:a", 1.0, 0.15)
	_hype_tween.tween_interval(1.0)
	_hype_tween.tween_property(_hype_label, "modulate:a", 0.0, 0.5)


## VillageZone: sorlet tonar in och "Byn – Sista spurten!" visas en kort stund.
func enter_village() -> void:
	if _audio and _audio.has_method("set_village"):
		_audio.set_village(true)
	_banner.modulate.a = 0.0
	_banner.scale = Vector2.ONE * 0.85
	_banner.pivot_offset = Vector2(get_viewport().get_visible_rect().size.x * 0.5, 40)
	var tw := create_tween()
	tw.tween_property(_banner, "modulate:a", 1.0, 0.35)
	tw.parallel().tween_property(_banner, "scale", Vector2.ONE, 0.5).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_interval(1.6)
	tw.tween_property(_banner, "modulate:a", 0.0, 0.6)


## FinishLine/LineZone: tiden stannar exakt på linjen. `over` = hur många sekunder spelaren
## hann åka förbi linjen innan zonen märkte det (dras av).
func finish_line_crossed(over: float) -> void:
	if finished:
		return
	finished = true
	finish_time = maxf(run_time - over, 0.0)
	_ghost.end_run(true, finish_time, Course.FINISH_S)
	_hud.call("set_time", finish_time)
	_popup("MÅL!  " + HUD.format_time(finish_time))


## Spelaren plaskar i vattnet: kombon (med sista tricket) bankas, sedan resultatmenyn.
func _on_splashed() -> void:
	finish_run()


## Åket är slut efter målet (kusten: plasket i havet, alperna: utrullningen efter målet).
func finish_run() -> void:
	if state != State.PLAYING:
		return
	resume = {}
	_hud.call("set_checkpoint", "")
	if not finished:                  # (kan inte hända på banan, men ändå)
		finish_line_crossed(0.0)
	state = State.FINISHED
	if combo_mult > 0:
		_bank_combo()
	if _audio and _audio.has_method("set_village"):
		_audio.set_village(false)
	# Låt plasket och jublet höras klart (verklig tid, oberoende av time_scale).
	await get_tree().create_timer(1.6, true, false, true).timeout
	_show_results()


func _show_results() -> void:
	var trick_points := score                          # tricks, grinds, kombos, Crowd Hype, sista hoppet
	var time_bonus := int(round(maxf(0.0, Course.TARGET_TIME - finish_time) * time_bonus_per_second))
	var total := trick_points + time_bonus
	var stars := 1 + int(total >= two_star_score) + int(total >= three_star_score)
	var new_best := total > best_total
	if new_best:
		best_total = total
		_save_best()
	_res_time.text = "Tid  " + HUD.format_time(finish_time) + ("   (mål " + HUD.format_time(Course.TARGET_TIME) + ")")
	_res_best.text = "Nytt rekord!" if new_best else "Bästa: %s p" % _thousands(best_total)
	_res_best.modulate.a = 0.0
	for l in [_res_trick, _res_bonus, _res_total]:
		l.text = "0"
	for st in _res_stars:
		st.modulate = Color(1, 1, 1, 0.25)
		st.scale = Vector2.ONE
	_res_buttons.modulate.a = 0.0
	_res_soon.modulate.a = 0.0
	_results.visible = true
	_results.modulate.a = 0.0
	# Alla tweens här ignorerar Engine.time_scale: uppräkningen går i verklig tid även om
	# spelet skulle ligga kvar i slowmotion.
	var tw := create_tween().set_ignore_time_scale(true)
	tw.tween_property(_fade, "color:a", 0.62, 0.8).set_trans(Tween.TRANS_SINE)
	tw.parallel().tween_property(_hud_ui, "modulate:a", 0.0, 0.6)
	tw.parallel().tween_property(_results, "modulate:a", 1.0, 0.6).set_delay(0.3)
	_count_up(tw, _res_trick, trick_points, 1.1)
	_count_up(tw, _res_bonus, time_bonus, 0.8)
	_count_up(tw, _res_total, total, 1.0)
	for i in 3:
		if i < stars:
			tw.tween_callback(_pop_star.bind(i))
			tw.tween_interval(0.32)
	tw.tween_property(_res_best, "modulate:a", 1.0, 0.4)
	tw.tween_property(_res_buttons, "modulate:a", 1.0, 0.4)
	tw.tween_callback(func(): _again2_button.grab_focus())


## Räknar upp en siffra 0 -> value med tween_method (tweenen är redan satt att ignorera time_scale).
func _count_up(tw: Tween, label: Label, value: int, duration: float) -> void:
	tw.tween_method(func(v: float): label.text = _thousands(int(v)), 0.0, float(value), duration) \
			.set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	tw.tween_callback(func():
		label.pivot_offset = label.size * 0.5
		var pop := create_tween().set_ignore_time_scale(true)
		pop.tween_property(label, "scale", Vector2.ONE * 1.12, 0.08)
		pop.tween_property(label, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_BACK))
	tw.tween_interval(0.15)


func _pop_star(i: int) -> void:
	var st: Label = _res_stars[i]
	st.pivot_offset = st.size * 0.5
	st.scale = Vector2.ONE * 1.6
	var tw := create_tween().set_ignore_time_scale(true)
	tw.tween_property(st, "modulate", Color(1, 1, 1, 1), 0.12)
	tw.parallel().tween_property(st, "scale", Vector2.ONE, 0.4).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## "Nästa bana": det finns bara en bana än så länge.
func _next_course() -> void:
	var tw := create_tween().set_ignore_time_scale(true)
	tw.tween_property(_res_soon, "modulate:a", 1.0, 0.25)
	tw.tween_interval(1.8)
	tw.tween_property(_res_soon, "modulate:a", 0.0, 0.5)


func _build_results() -> void:
	# Bybannern och Crowd Hype-texten.
	_banner = _label("Byn – Sista spurten!", 58, CREAM)
	_banner.label_settings.shadow_size = 10
	_banner.label_settings.shadow_color = Color(0.15, 0.12, 0.25, 0.45)
	_banner.anchor_left = 0.0
	_banner.anchor_right = 1.0
	_banner.anchor_top = 0.36
	_banner.anchor_bottom = 0.36
	_banner.modulate.a = 0.0
	add_child(_banner)
	_hype_label = _label("", 26, Color(1.0, 0.9, 0.55))
	_hype_label.label_settings.shadow_size = 6
	_hype_label.label_settings.shadow_color = Color(0.15, 0.12, 0.25, 0.45)
	_hype_label.anchor_left = 0.0
	_hype_label.anchor_right = 1.0
	_hype_label.anchor_top = 0.13
	_hype_label.anchor_bottom = 0.13
	_hype_label.modulate.a = 0.0
	add_child(_hype_label)
	_cp_sub = _label("", 30, CREAM)
	_cp_sub.label_settings.shadow_size = 7
	_cp_sub.label_settings.shadow_color = Color(0.15, 0.12, 0.25, 0.45)
	_cp_sub.anchor_left = 0.0
	_cp_sub.anchor_right = 1.0
	_cp_sub.anchor_top = 0.44
	_cp_sub.anchor_bottom = 0.44
	_cp_sub.modulate.a = 0.0
	add_child(_cp_sub)

	# Resultatmenyn.
	_results = _full_rect()
	_results.visible = false
	var box := _column(_results, 0.5)
	box.add_child(_label("I mål!", 54, INK))
	_res_time = _label("", 22, Color(INK, 0.75))
	box.add_child(_res_time)
	box.add_child(_spacer(22))
	var grid := GridContainer.new()
	grid.columns = 2
	grid.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	grid.add_theme_constant_override("h_separation", 48)
	grid.add_theme_constant_override("v_separation", 6)
	grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(grid)
	for row in [["Trickpoäng", 30], ["Tidsbonus", 30], ["Totalpoäng", 40]]:
		var name_l := _label(row[0], row[1], Color(INK, 0.85))
		name_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		var val := _label("0", row[1], INK)
		val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		val.custom_minimum_size = Vector2(180, 0)
		grid.add_child(name_l)
		grid.add_child(val)
		match row[0]:
			"Trickpoäng": _res_trick = val
			"Tidsbonus": _res_bonus = val
			_: _res_total = val
	box.add_child(_spacer(14))
	var stars := HBoxContainer.new()
	stars.alignment = BoxContainer.ALIGNMENT_CENTER
	stars.add_theme_constant_override("separation", 18)
	stars.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(stars)
	for i in 3:
		var st := _label("★", 76, Color(1.0, 0.78, 0.25))
		st.label_settings.outline_size = 6
		st.label_settings.outline_color = Color(0.55, 0.35, 0.1, 0.6)
		_res_stars.append(st)
		stars.add_child(st)
	_res_best = _label("", 22, Color(INK, 0.7))
	box.add_child(_res_best)
	box.add_child(_spacer(26))
	_res_buttons = HBoxContainer.new()
	_res_buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	_res_buttons.add_theme_constant_override("separation", 24)
	box.add_child(_res_buttons)
	_again2_button = _pill_button("Spela igen")
	_again2_button.pressed.connect(restart)
	_res_buttons.add_child(_again2_button)
	var next := _pill_button("Nästa bana")
	next.pressed.connect(_next_course)
	_res_buttons.add_child(next)
	_res_soon = _label("Fler banor kommer snart!", 22, Color(INK, 0.8))
	box.add_child(_spacer(10))
	box.add_child(_res_soon)
	add_child(_results)
