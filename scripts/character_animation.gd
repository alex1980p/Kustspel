extends "res://scripts/toon_model.gd"
## Skateåkaren (character.glb): toon-material + animationer via ett AnimationTree.
##
##   output ← shot (OneShot: push / ollie / kickflip / shoveit, med TimeSeek)
##              └ in: state (Transition: ride / brake / tuck / grind_*)
##                       └ ride ← ride_speed (TimeScale) ← steer (BlendSpace1D)
##                                   lean_left (-1) · cruise (0) · lean_right (+1)
##
## Spelaren styr blandningen med set_steer(): -1 = full vänstersväng, +1 = full högersväng.
## cruise/lean_* har samma längd och fas (Blender: char_anim.py), så blandningen är sömlös.
##
## Rullskridskor (outfit "alpine", Blender: char_skate.py) har ett eget åkträd i "ride":
##   ride ← ride_speed ← effort (Blend2, sync): glid/sväng ↔ skär
##            in 0: steer (BlendSpace1D) skate_carve_left · skate_glide · skate_carve_right
##            in 1: skate_stride (benen skjuter växelvis ifrån)
## push() ger ett par skär i stället för skateboardsparken; vid låg fart skär åkaren av sig själv.
## Broms och tuck använder skate_brake / skate_tuck. Tricks, grinds och vurpor är gemensamma.
## Alpvägens tricks (alpine_tricks.gd) byter läge med set_skate_move(): slide_left/right
## (powerslide), grab (360 grab) och manual; "" = tillbaka till åkningen.

@export var cruise_animation := "cruise"
@export var push_animation := "push"
@export var start_with_push := false   ## Spelaren anropar push() när åket startar.
@export var blend_time := 0.35         ## Mjuk övergång mellan lägena (sekunder).
@export var cruise_speed := 1.0        ## Uppspelningshastighet för åkloopen.
@export var steer_smoothing := 6.0     ## Hur snabbt kroppen följer styrningen in i svängen.
@export_group("Rullskridskor")
@export var stride_hold := 0.75        ## Så länge en spark ger skär (s); köade sparkar förlänger.
@export var stride_below := 5.5        ## Under den här farten (m/s) skär åkaren av sig själv.
@export var stride_rate := 1.2         ## Skärens takt (uppspelningshastighet) …
@export var stride_rate_fast := 0.5    ## … plus så här mycket vid toppfart.
@export var effort_smoothing := 5.0    ## Hur mjukt åkaren går mellan glid och skär.

const LOOP_STATES := ["ride", "brake", "tuck", "grind_5050", "grind_boardslide", "grind_feeble",
		"fall_left", "fall_right"]
const FALLS := ["fall_left", "fall_right"]
const SHOTS := ["push", "ollie", "kickflip", "shoveit"]
## Rullskridskorna: animationer som ersätter skateboardens (läge -> animation).
const SKATE_ANIMS := {"cruise": "skate_glide", "lean_left": "skate_carve_left",
		"lean_right": "skate_carve_right", "brake": "skate_brake", "tuck": "skate_tuck"}
const SKATE_LOOPS := ["skate_glide", "skate_carve_left", "skate_carve_right", "skate_stride",
		"skate_brake", "skate_tuck", "skate_slide_left", "skate_slide_right", "skate_grab", "skate_manual"]
## Alpvägens trick-lägen (läge -> animation), bara med rullskridskor.
const SKATE_MOVES := {"slide_left": "skate_slide_left", "slide_right": "skate_slide_right",
		"grab": "skate_grab", "manual": "skate_manual"}

var _anim: AnimationPlayer
var _tree: AnimationTree
var _balance: SkeletonModifier3D
var _state := "ride"
var _shot := ""
var _shot_age := 0.0
var _shot_node: AnimationNodeAnimation
var _state_node: AnimationNodeTransition
var _oneshot: AnimationNodeOneShot
var _steer_target := 0.0
var _steer := 0.0
var _fallen := false
var _ragdoll: PhysicalBoneSimulator3D
var _skates := false
var _stride_left := 0.0
var _effort := 0.0
var _speed := 0.0


func _ready() -> void:
	super._ready()
	var players := find_children("*", "AnimationPlayer", true, false)
	if players.is_empty():
		push_warning("character.glb saknar AnimationPlayer")
		return
	_anim = players[0]
	_skates = outfit == "alpine" and _anim.has_animation("skate_stride")
	var skels := find_children("*", "Skeleton3D", true, false)
	if not skels.is_empty():
		_balance = preload("res://scripts/rider_balance.gd").new()
		skels[0].add_child(_balance)
		skels[0].add_child(preload("res://scripts/hair_wind.gd").new())
		# Ragdoll: avstängd medan man åker, tar över skelettet vid en vurpa.
		_ragdoll = preload("res://scripts/ragdoll.gd").new()
		_ragdoll.name = "Ragdoll"
		skels[0].add_child(_ragdoll)
		# Alpvägen: rullskridskor på fötterna i stället för skateboarden (som scenen inte har).
		if _skates:
			var skates := preload("res://scripts/roller_skates.gd").new()
			skates.name = "RollerSkates"
			skels[0].add_child(skates)
	for n in [cruise_animation, "lean_left", "lean_right"]:
		if _anim.has_animation(n):
			_anim.get_animation(n).loop_mode = Animation.LOOP_LINEAR
	for n in SHOTS:
		if _anim.has_animation(n):
			_anim.get_animation(n).loop_mode = Animation.LOOP_NONE
	for n in ["brake", "tuck", "grind_5050", "grind_boardslide", "grind_feeble"]:
		if _anim.has_animation(n):
			_anim.get_animation(n).loop_mode = Animation.LOOP_PINGPONG
	for n in FALLS:
		if _anim.has_animation(n):
			_anim.get_animation(n).loop_mode = Animation.LOOP_NONE   # blir sittande på slutet
	if _skates:
		for n in SKATE_LOOPS:
			if _anim.has_animation(n):
				_anim.get_animation(n).loop_mode = Animation.LOOP_LINEAR
	_anim.stop()
	_build_tree()
	if start_with_push and _anim.has_animation(push_animation):
		push()
	else:
		cruise()


func _anim_node(anim_name: String) -> AnimationNodeAnimation:
	var a := AnimationNodeAnimation.new()
	if _skates:
		anim_name = SKATE_ANIMS.get(anim_name, SKATE_MOVES.get(anim_name, anim_name))
	a.animation = anim_name
	return a


func _build_tree() -> void:
	var bt := AnimationNodeBlendTree.new()
	# Styrning: vänster ← cruise → höger.
	var steer := AnimationNodeBlendSpace1D.new()
	steer.min_space = -1.0
	steer.max_space = 1.0
	steer.sync = true
	steer.add_blend_point(_anim_node("lean_left"), -1.0, -1, &"lean_left")
	steer.add_blend_point(_anim_node(cruise_animation), 0.0, -1, &"cruise")
	steer.add_blend_point(_anim_node("lean_right"), 1.0, -1, &"lean_right")
	bt.add_node("steer", steer, Vector2(0, 0))
	var speed := AnimationNodeTimeScale.new()
	bt.add_node("ride_speed", speed, Vector2(200, 0))
	if _skates:
		# Rullskridskor: glid/sväng ↔ skär, i takt med varandra.
		var effort := AnimationNodeBlend2.new()
		effort.sync = true
		bt.add_node("effort", effort, Vector2(100, 0))
		bt.add_node("stride", _anim_node("skate_stride"), Vector2(0, 120))
		bt.connect_node("effort", 0, "steer")
		bt.connect_node("effort", 1, "stride")
		bt.connect_node("ride_speed", 0, "effort")
	else:
		bt.connect_node("ride_speed", 0, "steer")
	# Lägen som loopar.
	_state_node = AnimationNodeTransition.new()
	_state_node.xfade_time = blend_time
	var states: Array = LOOP_STATES.duplicate()
	if _skates:
		for m in SKATE_MOVES:
			if _anim.has_animation(SKATE_MOVES[m]):
				states.append(m)
	for n in states:
		_state_node.add_input(n)
	bt.add_node("state", _state_node, Vector2(400, 0))
	bt.connect_node("state", 0, "ride_speed")
	for i in range(1, states.size()):
		var nm: String = states[i]
		bt.add_node(nm, _anim_node(nm), Vector2(200, 120 * i))
		bt.connect_node("state", i, nm)
	# Engångsrörelser ovanpå (spark, tricks).
	_oneshot = AnimationNodeOneShot.new()
	_oneshot.mix_mode = AnimationNodeOneShot.MIX_MODE_BLEND
	bt.add_node("shot", _oneshot, Vector2(600, 0))
	_shot_node = _anim_node(push_animation)
	bt.add_node("shot_anim", _shot_node, Vector2(200, 900))
	bt.add_node("seek", AnimationNodeTimeSeek.new(), Vector2(400, 900))
	bt.connect_node("seek", 0, "shot_anim")
	bt.connect_node("shot", 0, "state")
	bt.connect_node("shot", 1, "seek")
	bt.connect_node("output", 0, "shot")

	_tree = AnimationTree.new()
	_tree.name = "AnimationTree"
	_tree.tree_root = bt
	_anim.get_parent().add_child(_tree)
	_tree.anim_player = _tree.get_path_to(_anim)
	_tree.set("parameters/ride_speed/scale", cruise_speed)
	_tree.active = true


func _process(delta: float) -> void:
	if not _tree:
		return
	_steer = lerpf(_steer, _steer_target, 1.0 - exp(-steer_smoothing * delta))
	_tree.set("parameters/steer/blend_position", _steer)
	if _skates:
		_update_effort(delta)
	# Begäran tas emot vid trädets nästa uppdatering: ge den en stund innan vi läser "active".
	if _shot != "":
		_shot_age += delta
		if _shot_age > 0.15 and not bool(_tree.get("parameters/shot/active")):
			_shot = ""


func _set_state(state_name: String, fade: float) -> void:
	if not _tree:
		return
	_state_node.xfade_time = fade
	_tree.set("parameters/state/transition_request", state_name)
	_state = state_name


func _fire(anim_name: String, fade_in: float, fade_out: float) -> void:
	if not _tree or not _anim.has_animation(anim_name):
		return
	_shot_node.animation = anim_name
	_oneshot.fadein_time = fade_in
	_oneshot.fadeout_time = fade_out
	_tree.set("parameters/shot/request", AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE)
	_shot = anim_name
	_shot_age = 0.0


## Rullskridskor: skär efter en spark och när det går långsamt, annars glid. Skären vägs
## ner i svängar (där carvingen tar över) och i högsta takt vid hög fart.
func _update_effort(delta: float) -> void:
	_stride_left = maxf(_stride_left - delta, 0.0)
	var want := 0.0
	if _state == "ride" and not _fallen:
		if _stride_left > 0.0:
			want = 1.0
		elif _speed > 0.3 and _speed < stride_below:
			want = 1.0 - smoothstep(stride_below * 0.7, stride_below, _speed)
		want *= 1.0 - 0.5 * absf(_steer)
	_effort = lerpf(_effort, want, 1.0 - exp(-effort_smoothing * delta))
	_tree.set("parameters/effort/blend_amount", _effort)
	var fast := clampf(_speed / 20.0, 0.0, 1.0)
	_tree.set("parameters/ride_speed/scale", lerpf(cruise_speed, stride_rate + stride_rate_fast * fast, _effort))


## Farten (m/s), för rullskridskornas skär. Anropas av spelaren varje bildruta.
func set_speed(speed: float) -> void:
	_speed = speed


## Loopande åkning: knäna fjädrar, armarna balanserar, hår och remmar i vinden.
func cruise() -> void:
	_set_state("ride", blend_time)


## Bakre foten sparkar fart i backen; tonar sedan tillbaka till åkningen av sig själv.
func push() -> void:
	if _skates:
		_stride_left = maxf(_stride_left, 0.0) + stride_hold
		_stride_left = minf(_stride_left, stride_hold * 2.0)
		return
	_fire(push_animation, 0.2, 0.3)


## Trick: laddar, poppar, drar upp benen / flickar, fångar och landar med svikt.
## Bildrutorna matchar player.gd (TAKEOFF/LAND), så den spelas i normal hastighet.
func play_trick(trick_name: String) -> void:
	_fire(trick_name, 0.08, 0.15)


## Styrningen (-1 vänster … +1 höger): kroppen lutar in i svängen, armarna motbalanserar.
func set_steer(amount: float) -> void:
	if _fallen:
		return
	_steer_target = clampf(amount, -1.0, 1.0)


## Alpvägens tricks: "slide_left"/"slide_right", "grab", "manual" eller "" (vanlig åkning).
func set_skate_move(move: String) -> void:
	if not _skates or _fallen or not _tree:
		return
	if move == "":
		if SKATE_MOVES.has(_state):
			_set_state("ride", 0.25)
	elif SKATE_MOVES.has(move) and _anim.has_animation(SKATE_MOVES[move]):
		_set_state(move, 0.12 if move == "grab" else 0.2)


## Fotbroms: bakre foten släpar i asfalten. Släpps -> tillbaka till åkningen.
func set_braking(on: bool) -> void:
	if on:
		_set_state("brake", 0.25)
	elif _state == "brake":
		_set_state("ride", blend_time)


## Tuck: djup aerodynamisk hukning. Släpps -> reser sig mjukt.
func set_tuck(on: bool) -> void:
	if on:
		_set_state("tuck", 0.35)
	elif _state == "tuck":
		_set_state("ride", 0.45)


## Grind ("5050", "boardslide", "feeble") eller "" för att gå tillbaka till åkningen.
func set_grind(grind_name: String) -> void:
	if grind_name != "":
		if _tree and _shot != "":
			_tree.set("parameters/shot/request", AnimationNodeOneShot.ONE_SHOT_REQUEST_FADE_OUT)
			_shot = ""
		_set_state("grind_" + grind_name, 0.15)
	elif _state.begins_with("grind_"):
		_set_state("ride", 0.3)


## Vurpa: brädan tvärstannar, hon kastas framåt, tar emot sig, rullar över och blir sittande.
## side > 0 = krock mot högra kanten, < 0 = vänstra.
func fall(side: float) -> void:
	if not _tree or _fallen:
		return
	_fallen = true
	if _shot != "":
		_tree.set("parameters/shot/request", AnimationNodeOneShot.ONE_SHOT_REQUEST_ABORT)
		_shot = ""
	if _balance:
		_balance.set("lean", 0.0)
	_steer_target = 0.0
	# Hon studsar ut från kanten och rullar in mot vägen (bort från trottoarkanten/muren).
	_set_state("fall_left" if side > 0.0 else "fall_right", 0.08)


## Vurpa med fysik: animationen stängs av och ragdollen tar över. v_of(ben, position) ger
## varje kroppsdels startfart i världen. Falskt om ragdollen saknas (då används fall()).
func start_ragdoll(v_of: Callable) -> bool:
	if _ragdoll == null or (_ragdoll.get("bones") as Dictionary).is_empty():
		return false
	_fallen = true
	_steer_target = 0.0
	if _balance:
		_balance.set("lean", 0.0)
	if _tree:
		_tree.active = false
	_ragdoll.call("start", v_of)
	return true


## Nollställ ragdollen (ny runda): fysiken släpps och animationen tar tillbaka skelettet.
func stop_ragdoll() -> void:
	if _ragdoll:
		_ragdoll.call("stop")
	_fallen = false
	if _tree:
		_tree.active = true
		_set_state("ride", 0.0)


func ragdoll_active() -> bool:
	return _ragdoll != null and bool(_ragdoll.get("simulating"))


func ragdoll_focus() -> Vector3:
	return _ragdoll.call("focus_position") if _ragdoll else global_position


func ragdoll_velocity() -> Vector3:
	return _ragdoll.call("body_velocity") if _ragdoll else Vector3.ZERO


func ragdoll() -> Node:
	return _ragdoll


## Hoppa in mitt i ett trick (avhopp från en grind börjar vid upphoppet).
func seek_trick(t: float) -> void:
	if _tree:
		_tree.set("parameters/seek/seek_request", t)


## Överkroppens lutning mot lodlinjen (fötterna står kvar på däcket).
func set_lean(angle: float) -> void:
	if _balance and not _fallen:
		_balance.set("lean", angle)


## Vad som syns just nu: engångsrörelsen om en spelas, annars läget ("cruise" vid åkning).
func current_animation() -> String:
	if _shot != "":
		return _shot
	if _skates and _state in ["ride", "brake", "tuck"]:
		if _state == "ride":
			return "skate_stride" if _effort > 0.5 else "skate_glide"
		return SKATE_ANIMS[_state]
	if _skates and SKATE_MOVES.has(_state):
		return SKATE_MOVES[_state]
	return cruise_animation if _state == "ride" else _state
