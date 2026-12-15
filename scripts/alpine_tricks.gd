extends Node
## Alpvägens tricks på rullskridskor: Powerslide, 360 Grab och Manual.
##
## Läggs som barn till spelaren (player.gd) på alpvägen. Spelarens vanliga rörelse (fart,
## styrning, backar, hopp över krön och ramper, grind, vurpor) sköts som förut av player.gd;
## den här noden är en liten state machine ovanpå som läser knapparna, ändrar farten och
## styrningen, säger åt animationen vad den ska visa och ger poäng via game.gd:s kombo.
##
## Knappar (input-actions i project.godot, samma knappar på mobilen via touch_buttons.gd):
##   powerslide (Q)       håll: sladda i hög fart. Släpp = fartboost efter mätaren.
##   grab (mellanslag)    tryck på marken: hopp. Håll i luften: 360 grab (snurr + grepp).
##                        Släpp före landningen så att kroppen hinner räta upp sig!
##   manual (E)           håll: balansera på bakhjulen. Parera balansen med ← → (styr emot).
##
## Tillstånd och övergångar:
##
##        ┌──────────── släpp / hopp / för långsamt ─────────────┐
##        ▼                                                       │
##      RIDE ── håll powerslide (fart ≥ slide_min_speed) ──▶ POWERSLIDE ── släpp ──▶ RIDE (+boost)
##        │  ── håll manual (fart ≥ manual_min_speed) ────▶ MANUAL ── släpp ──▶ RIDE (kombon lever)
##        │                                                  └─ balansen ±1 ──▶ RIDE (vingel, kombon bryts)
##        │  ── tryck grab på marken / flyger från krön eller ramp ──▶ AIR
##      AIR ── håll grab (tillräckligt högt) ──▶ GRAB ── släpp ──▶ UNWIND ── uppvriden ──▶ AIR (klart)
##        landning i AIR: klart trick ger poäng · landning i GRAB/UNWIND: vingel, tappar fart
##
## Hinder (hazards.gd och cows.gd frågar den här noden hur åkaren klarar sig – reglerna
## finns samlade här, i on_rough_ground(), on_cow_hit(), on_cow_passed() och on_ramp_launch()):
##   grus / smältvatten   RIDE/POWERSLIDE: tappar fästet, farten sjunker kraftigt, kombon bryts.
##                        MANUAL: glider rakt över på bakhjulen – ingen inbromsning, kombon lever
##                        (+ bonus). I luften: rör inte underlaget alls.
##   träramp              Lyfter åkaren (som kustens ramper) – luft för en 360 grab. Genvägsrampen
##                        står på kurvans insida: i luften svänger vägen bort under en (mer drift),
##                        så man måste styra tillbaka. Ren landning = "Genväg!", nära kanten = vingel.
##   ko                   Krock på marken: åkaren snubblar (ingen vurpa – designregel), tappar det
##                        mesta av farten och kombon bryts. Hopp över kon eller en powerslide tätt
##                        förbi ger poäng. Ett hopp med en ko rakt fram blir extra högt.
##
## Bygga vidare: lägg till ett tillstånd i State, en gren i update() och vad det ger i
## _award(). Allt som spelaren läser (drift_scale, side_scale, edge_safe, visual_basis()) har
## neutrala värden i RIDE, så ett nytt trick behöver bara sätta det som ska ändras.

signal state_changed(from_state: int, to_state: int)

const RC := preload("res://scripts/road_chunk.gd")

enum State { RIDE, POWERSLIDE, AIR, GRAB, UNWIND, MANUAL }

@export_group("Powerslide")
@export var slide_min_speed := 9.0          ## Lägsta fart för att kunna sladda (m/s).
@export var slide_friction := 2.2           ## Sladden bromsar (m/s²) ...
@export var slide_floor_speed := 6.0        ## ... men aldrig under den här farten.
@export var slide_charge_time := 1.6        ## Så länge sladden ska hållas för full mätare (s).
@export var slide_min_time := 0.35          ## Kortare sladd än så ger varken boost eller poäng.
@export var slide_boost_max := 6.5          ## Fartökning vid full mätare (m/s).
@export var slide_grip := 0.15              ## Andel av kurvornas utåtdrift kvar under sladden.
@export var slide_steer := 1.35             ## Styrningen är skarpare under sladden.
@export var slide_yaw := 1.1                ## Skridskorna vrids så här mycket på tvären (rad).
@export var slide_points := 150.0           ## Poäng för en sladd ...
@export var slide_points_per_s := 120.0     ## ... plus per sekund.
@export_group("Hopp och 360 grab")
@export var jump_height := 0.6              ## Hoppets höjd från plan mark (m).
@export var grab_min_height := 0.25         ## Så högt över marken innan greppet kan tas (m).
@export var spin_speed := TAU / 0.55        ## Snurrfart medan knappen hålls (rad/s).
@export var unwind_speed := TAU / 0.3       ## Hur fort kroppen snurrar klart och rätar upp sig.
@export var grab_points := 300.0            ## Poäng per helt varv ...
@export var grab_points_per_s := 450.0      ## ... plus per sekund greppet hålls.
@export var bail_speed_keep := 0.45         ## Andel av farten kvar efter en misslyckad landning.
@export_group("Hinder")
@export var rough_slowdown := 0.55          ## Andel av farten grus/smältvatten tar (utan manual).
@export var rough_time := 0.7               ## ... under så här lång tid (s).
@export var rough_manual_points := 200.0    ## Bonus för en manual över gruset/vattnet.
@export var cow_speed_keep := 0.3           ## Andel av farten kvar efter en krock med en ko.
@export var cow_jump_height := 1.25         ## Hoppets höjd när en ko står rakt fram (m).
@export var cow_jump_points := 350.0        ## "Kohopp!" – hopp rakt över en ko.
@export var cow_slide_points := 250.0       ## "Sladd runt kon!" – powerslide tätt förbi.
@export var shortcut_air_drift := 1.8       ## Kurvans drift i luften efter en genvägsramp (× vanlig).
@export var shortcut_points := 250.0        ## "Genväg!" – ren landning efter genvägsrampen.
@export var shortcut_edge := 0.7            ## Landning närmare kanten än så (m) = vingel.
@export_group("Manual")
@export var manual_min_speed := 4.0         ## Lägsta fart för en manual (m/s).
@export var manual_instability := 2.4       ## Hur snabbt en lutning växer av sig själv.
@export var manual_noise := 1.4             ## Hur ojämnt underlaget knuffar balansen.
@export var manual_control := 4.0           ## Hur mycket styrningen (← →) rättar balansen.
@export var manual_curve := 45.0            ## Kurvor gör det svårare (× vägens krökning).
@export var manual_steer := 0.35            ## Andel av vanlig styrning i sidled under manualen.
@export var manual_pitch := 0.16            ## Hur mycket framhjulen lyfter (rad).
@export var manual_points := 100.0          ## Poäng när manualen börjar ...
@export var manual_points_per_s := 70.0     ## ... plus per sekund.

## Pågående tillstånd (State).
var state := State.RIDE
## Powerslide: åt vilket håll (+1 höger, -1 vänster), mätaren 0..1 och hur länge.
var slide_dir := 1.0
var slide_meter := 0.0
var slide_time := 0.0
## 360 grab: snurrad vinkel (rad), målet när kroppen rätar upp sig, hur länge greppet hölls.
var spin := 0.0
var spin_target := 0.0
var spin_dir := 1.0
var grab_time := 0.0
## Manual: balansen -1..1 (vid ±1 tippar man), + = tippar åt höger.
var balance := 0.0
var balance_vel := 0.0
var manual_time := 0.0

## Läses av player.gd varje bildruta (neutrala värden = vanlig åkning).
var drift_scale := 1.0      ## Kurvornas utåtdrift.
var side_scale := 1.0       ## Styrningens sidfart.
var edge_safe := false      ## Kanten ger ingen vurpa (bara skrap) – sladden klarar hårnålarna.

var _player      # player.gd (otypad: läser dess variabler direkt)
var _game: Node
var _character: Node
var _pending := {}          # klart lufttrick som räknas vid landningen: {label, points}
var _jump_request := false
var _t := 0.0
var _seed := 0.0
var _vis_yaw := 0.0
var _vis_pitch := 0.0
var _vis_roll := 0.0
var _shortcut := false      # flyger från en genvägsramp
var _hazards: Node          # hazards.gd (frågas om en ko står i vägen vid hopp)


func _ready() -> void:
	_player = get_parent()
	_character = _player.get_node_or_null("Visual/Rider/Character")


## Hopp från touch-svep (tangenten/knappen läses direkt i update()).
func request_jump() -> void:
	_jump_request = true


func is_manual() -> bool:
	return state == State.MANUAL


## Ett steg: anropas av player.gd i _physics_process (på marken eller i luften, inte under
## grind eller vurpa). Returnerar styrvärdet spelaren ska använda i sidled.
func update(delta: float, steer: float) -> float:
	_t += delta
	var p = _player
	if _game == null:
		_game = get_tree().get_first_node_in_group("game")
	var blocked: bool = p.is_crashed or p.grind != "" or p.trick != "" or p.finale or not p.active
	var on_ground: bool = not p.airborne and p.air_height <= float(p.ground_height) + 0.02
	var grab_held := Input.is_action_pressed("grab")
	var jump := Input.is_action_just_pressed("grab") or _jump_request
	_jump_request = false
	var slide_held := Input.is_action_pressed("powerslide")
	var manual_held := Input.is_action_pressed("manual")
	var speed: float = p.forward_speed
	var out := steer

	if blocked:
		if state != State.RIDE and state != State.AIR:
			_enter(State.RIDE)
		return out

	match state:
		State.RIDE:
			if p.airborne:
				_enter(State.AIR)
			elif jump and on_ground:
				_jump()
			elif slide_held and on_ground and speed >= slide_min_speed and not p.braking:
				slide_dir = signf(steer) if absf(steer) > 0.2 else (signf(p.road.path.curvature(p.distance)) if p.road else 1.0)
				if slide_dir == 0.0:
					slide_dir = 1.0
				_enter(State.POWERSLIDE)
			elif manual_held and on_ground and speed >= manual_min_speed and not p.braking:
				_enter(State.MANUAL)

		State.POWERSLIDE:
			slide_time += delta
			slide_meter = clampf(slide_time / slide_charge_time, 0.0, 1.0)
			p.forward_speed = maxf(speed - slide_friction * delta, minf(speed, slide_floor_speed))
			if p.airborne:
				_end_slide(false)
				_enter(State.AIR)
			elif jump:
				_end_slide(true)
				_jump()
			elif not slide_held or p.braking or p.tucking:
				_end_slide(true)

		State.AIR:
			if not p.airborne:
				_enter(State.RIDE)          # landade utan trick (on_landed har redan räknat)
			elif grab_held and _pending.is_empty() and p.air_height - float(p.ground_height) > grab_min_height:
				spin = 0.0
				grab_time = 0.0
				spin_dir = signf(steer) if absf(steer) > 0.2 else 1.0
				_enter(State.GRAB)

		State.GRAB:
			grab_time += delta
			spin += spin_speed * delta
			if not grab_held:
				# Släppt: snurra klart till närmaste hela varv (minst ett) och räta upp.
				var turns := maxf(1.0, ceilf(spin / TAU - 0.15))
				spin_target = turns * TAU
				_enter(State.UNWIND)

		State.UNWIND:
			spin = move_toward(spin, spin_target, unwind_speed * delta)
			if is_equal_approx(spin, spin_target):
				var turns := int(round(spin_target / TAU))
				_pending = {"label": "%d Grab" % (turns * 360),
						"points": grab_points * turns + grab_points_per_s * grab_time}
				spin = 0.0
				_enter(State.AIR)

		State.MANUAL:
			manual_time += delta
			out = steer * manual_steer
			if p.airborne:
				_end_manual(true)
				_enter(State.AIR)
			elif jump:
				_end_manual(true)
				_jump()
			elif not manual_held or p.braking or speed < manual_min_speed * 0.7:
				_end_manual(true)
			else:
				_update_balance(delta, steer)
				if absf(balance) >= 1.0:
					_end_manual(false)

	_update_modifiers(delta)
	return out


## Landning efter en flygning (anropas av player.gd när hjulen tar i marken).
func on_landed() -> void:
	var shortcut := _shortcut
	_shortcut = false
	if shortcut and _player.active and not _player.is_crashed:
		var room: float = RC.ROAD_HALF - absf(float(_player.lateral))
		if room < shortcut_edge and state != State.GRAB and state != State.UNWIND:
			_player.wobble(1.0)
			_player.soft_slowdown(0.3, 0.5)
			if _game and _game.has_method("trick_failed"):
				_game.trick_failed("Nära kanten!")
		elif state != State.GRAB and state != State.UNWIND:
			_award("Genväg", shortcut_points, true)
	if state == State.GRAB or state == State.UNWIND:
		# Höll fortfarande greppet (eller hann inte räta upp sig): vingel och tappad fart.
		spin = 0.0
		_pending = {}
		_player.stumble()
		_player.forward_speed *= bail_speed_keep / 0.5     # stumble() halverar redan farten
		_player.trick_bailed.emit()
		_enter(State.RIDE)
		return
	if not _pending.is_empty():
		_award(_pending["label"], _pending["points"], true)
		_pending = {}
	if state == State.AIR:
		_enter(State.RIDE)


# ---------------------------------------------------------------- hinder

## Åkaren rullar in på grus eller smältvatten (kind = "grus"/"smältvatten"). Returnerar true om
## underlaget inte gjorde något (manual eller i luften), annars bromsar det och kombon bryts.
func on_rough_ground(kind: String) -> bool:
	var p = _player
	if not p.active or p.is_crashed:
		return true
	if p.airborne or state == State.AIR or state == State.GRAB or state == State.UNWIND:
		return true
	if state == State.MANUAL:
		_award("Manual över " + kind, rough_manual_points, true)
		return true
	if state == State.POWERSLIDE:
		_end_slide(false)                 # sladden tappar greppet: ingen boost
	p.soft_slowdown(rough_slowdown, rough_time)
	p.wobble(0.7)
	if _game and _game.has_method("trick_failed"):
		var where: String = {"grus": "i gruset", "smältvatten": "i vattnet"}.get(kind, "på " + kind)
		_game.trick_failed("Tappade fästet " + where)
	return false


## Krock med en ko: snubbla (ingen vurpa), tappa farten, kombon bryts.
func on_cow_hit() -> void:
	on_obstacle_hit("Krock med en ko!")


## Ett hinder klarat (Betesvägen: Höbalshopp, Under/Över bommen).
func on_obstacle_passed(move: String, points: float) -> void:
	_award(move, points, true)


## Rakt in i en ko: snubbla (ingen vurpa), tappa farten, kombon bryts.
func on_obstacle_hit(message: String) -> void:
	var p = _player
	if not p.active or p.is_crashed:
		return
	spin = 0.0
	_pending = {}
	_shortcut = false
	if state == State.MANUAL or state == State.POWERSLIDE:
		balance = 0.0
		slide_meter = 0.0
	p.stumble()                               # halverar farten och vinglar till
	p.forward_speed *= cow_speed_keep / 0.5
	p.trick_bailed.emit()
	if _game and _game.has_method("trick_failed"):
		_game.trick_failed(message)
	_enter(State.RIDE)


## Rakt in i höbalen eller bommen: en riktig vurpa (ragdoll). side = åt vilket håll man faller.
func on_obstacle_crash(side: float) -> void:
	var p = _player
	if not p.active or p.is_crashed or not p.crash_enabled:
		return
	spin = 0.0
	_pending = {}
	_shortcut = false
	balance = 0.0
	slide_meter = 0.0
	_enter(State.RIDE)
	p._crash(side)


## En ko passerades tätt (inom ett par meter): över den i luften eller runt den i en sladd.
func on_cow_passed(over: bool) -> void:
	if over:
		_award("Kohopp", cow_jump_points, true)
	elif state == State.POWERSLIDE:
		_award("Sladd runt kon", cow_slide_points, true)


## Åkaren lämnar en ramp (anropas av hazards.gd när den flyger). shortcut = genvägsrampen.
func on_ramp_launch(shortcut: bool) -> void:
	_shortcut = shortcut


## Extra vridning av åkarens visuella del (läggs på i player._update_visual): skridskorna på
## tvären i sladden, snurren i greppet, framhjulen upp och sidobalansen i manualen.
func visual_basis() -> Basis:
	return Basis(Vector3.UP, _vis_yaw) * Basis(Vector3.RIGHT, _vis_pitch) * Basis(Vector3.FORWARD, _vis_roll)


# ---------------------------------------------------------------- tillstånd

func _enter(new_state: State) -> void:
	if new_state == state:
		return
	var old := state
	state = new_state
	match new_state:
		State.POWERSLIDE:
			slide_time = 0.0
			slide_meter = 0.0
			if _player.tucking:
				_player.call("_set_tucking", false)
		State.MANUAL:
			manual_time = 0.0
			balance = 0.0
			balance_vel = 0.0
			_seed = randf() * 100.0
			_award("Manual", manual_points, true)
	if _character and _character.has_method("set_skate_move"):
		var move := ""
		match new_state:
			State.POWERSLIDE: move = "slide_right" if slide_dir > 0.0 else "slide_left"
			State.GRAB: move = "grab"
			State.MANUAL: move = "manual"
		_character.set_skate_move(move)
	state_changed.emit(old, new_state)


func _jump() -> void:
	# Nära ett räcke: hoppet blir en grind (player.gd sköter den som förut).
	if _player.call("_find_grind_target").size() > 0:
		_player.do_trick("ollie")
		_enter(State.RIDE)
		return
	_pending = {}
	var h := jump_height
	if _hazards == null:
		_hazards = get_tree().get_first_node_in_group("ground_obstacles")
	if _hazards and _hazards.has_method("cow_ahead") and _hazards.cow_ahead(_player.distance, _player.lateral, 9.0):
		h = cow_jump_height
	_player.pop_jump(h)
	_enter(State.AIR)


func _end_slide(clean: bool) -> void:
	if clean and slide_time >= slide_min_time:
		_player.forward_speed = minf(_player.forward_speed + slide_boost_max * slide_meter,
				float(_player.tuck_max_speed) + 1.5)
		_award("Powerslide", slide_points + slide_points_per_s * slide_time, true)
	slide_meter = 0.0
	_enter(State.RIDE)


func _end_manual(clean: bool) -> void:
	if not clean:
		_player.wobble(1.0)
		_player.forward_speed *= 0.8
		if _game and _game.has_method("trick_failed"):
			_game.trick_failed("Tippade över")
	elif _game and _game.has_method("trick_keep_combo"):
		_game.trick_keep_combo()
	balance = 0.0
	_enter(State.RIDE)


## Manualens balans: en instabil pendel. Lutningen växer av sig själv, underlaget och kurvorna
## knuffar, och spelaren styr emot (styr vänster när man tippar åt höger).
func _update_balance(delta: float, steer: float) -> void:
	var p = _player
	var bump := sin(_t * 1.7 + _seed) * 0.6 + sin(_t * 3.3 + _seed * 2.0) * 0.4
	var curv: float = p.road.path.curvature(p.distance) if p.road else 0.0
	var acc := balance * manual_instability + bump * manual_noise * (1.0 + manual_time * 0.06) \
			+ curv * manual_curve + steer * manual_control
	balance_vel += acc * delta
	balance_vel *= exp(-1.2 * delta)
	balance = clampf(balance + balance_vel * delta, -1.0, 1.0)
	_award("", manual_points_per_s * delta, false)


func _update_modifiers(delta: float) -> void:
	var sliding := state == State.POWERSLIDE
	drift_scale = slide_grip if sliding else (shortcut_air_drift if _shortcut and _player.airborne else 1.0)
	side_scale = slide_steer if sliding else 1.0
	edge_safe = sliding or (_shortcut and _player.airborne)
	var yaw := 0.0
	var pitch := 0.0
	var roll := 0.0
	match state:
		State.POWERSLIDE:
			yaw = -slide_dir * slide_yaw
		State.GRAB, State.UNWIND:
			yaw = -spin_dir * spin
		State.MANUAL:
			pitch = manual_pitch
			roll = -balance * 0.35
	var k := 1.0 - exp(-12.0 * delta)
	if state == State.GRAB or state == State.UNWIND:
		_vis_yaw = yaw                    # snurren följs exakt
	else:
		_vis_yaw = lerp_angle(_vis_yaw, yaw, k)
	_vis_pitch = lerpf(_vis_pitch, pitch, k)
	_vis_roll = lerpf(_vis_roll, roll, k)


## Poäng till game.gd:s kombo. move = "" lägger bara till poäng på pågående rörelse.
func _award(move: String, points: float, new_move: bool) -> void:
	if _game and _game.has_method("trick_points"):
		_game.trick_points(move, points, new_move)
