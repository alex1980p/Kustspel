extends CharacterBody3D
## Skateåkaren följer den kurviga vägen nedför och styrs i sidled (piltangenter/A-D eller touch).
## Farten styr man själv:
##  - Pil upp / W: sparka fart. Varje spark ger mer fart (upp till max_speed).
##  - Pil ner / S: fotbroms tills man står still.
##  - Utan sparkar rullar man vidare nedför i lugn takt (start_speed).
## Tuck (håll Shift / två fingrar): aerodynamisk hukning – mindre luftmotstånd och högre toppfart,
##  men brädan svarar trögt på styrningen. I kurvor drar farten åt ytterkanten, så i tuck
##  i hög fart måste man släppa i tid (risk/belöning på raksträckorna).
## Tricks (mellanslag = ollie, E = kickflip, Q = pop shove-it, eller svep uppåt på touch):
##  åkaren laddar i knäna, poppar, drar upp benen, brädan snurrar under och landar med svikt.
## Grinds: hoppa (ollie) upp på trottoarkanten, murkrönet eller ett räcke när du åker nära
##  kanten i hög fart. Under grinden: Q = boardslide, E = feeble, ↑ = 50-50, mellanslag = hoppa av.
##  Håll balansen med ← → (styr emot åt motsatt håll mot det du tippar åt).
## Positionen räknas fram från vägkurvan, så åkaren följer S-kurvorna och lutningen exakt.
## Alpvägen: rullskridskornas tricks (Powerslide, 360 Grab, Manual) i alpine_tricks.gd, som
##  läggs till som barn och läses här via alpine_tricks (null på kustvägen).

@export var start_speed := 8.0          ## Rullfart nedför utan att sparka (m/s).
@export var max_speed := 20.0           ## Högsta fart man kan sparka upp till.
@export var push_boost := 2.6           ## Fart som en spark ger (m/s), fördelat över sparken.
@export var push_time := 0.45           ## Hur länge en spark trycker på (s).
@export var roll_accel := 1.0           ## Nedförsbacken drar upp farten mot start_speed (m/s²).
@export var roll_drag := 0.10           ## Luftmotstånd ovanför rullfarten (andel per sekund).
@export var brake_decel := 5.5          ## Fotbromsens inbromsning (m/s²).
@export var max_side_speed := 3.6       ## Max sidledsfart vid fullt styrutslag.
@export var steer_response := 5.0       ## Hur snabbt sidfarten följer styrningen.
@export var touch_steer_response := 8.0 ## ...när man styr med fingret (snabbare, utan knappar).
@export var air_control := 0.35         ## Andel styrning i luften.
@export var edge_margin := 0.45         ## Avstånd från muren/trottoaren.
@export var board_lean := 0.16          ## Brädans lutning i svängar (radianer).
@export var rider_lean := 0.12          ## Extra lutning i svängar (radianer) – animationen lutar själv.
@export var lean_smoothing := 6.0
@export var rider_smoothing := 4.0      ## Kroppens krängning följer lite efter brädan (mjukare).
@export var curve_lean := 0.12          ## Hur mycket vägens egna kurvor får åkaren att luta (carving).
@export var crash_side_speed := 1.8     ## Sidfart (m/s) mot muren/trottoarkanten som räknas som krock i toppfart.
@export var safe_edge_speed := 12.0     ## Under den här farten (m/s) skrapar man bara längs kanten, ingen vurpa.
@export var crash_slowdown := 1.3       ## Hur snabbt farten mjuknar av efter en krock.
@export_group("Tuck")
@export var tuck_speed := 23.0          ## Fart som tuck rullar upp mot nedför (m/s).
@export var tuck_max_speed := 26.0      ## Toppfart i tuck.
@export var tuck_accel := 1.8           ## Nedförsacceleration i tuck (m/s²).
@export var tuck_drag := 0.025          ## Luftmotstånd i tuck (andel per sekund över rullfarten).
@export var tuck_steer := 0.4           ## Andel av sidfarten man kan styra med i tuck.
@export var tuck_steer_response := 2.0  ## Trögare styrsvar i tuck.
@export var overspeed_drag := 0.6       ## Bromsar ner mot max_speed när man reser sig ur tuck.
@export var tuck_crash_side_speed := 0.6  ## I hög tuck-fart: så lite sidfart in i kanten räcker för en vurpa.
@export var curve_drift := 0.15         ## Hur mycket farten drar åt ytterkanten i kurvor (v² · krökning).
@export_group("Grind")
@export var grind_min_speed := 10.0     ## Så fort måste man åka för att kunna grinda.
@export var grind_reach := 0.95         ## Hur nära (i sidled) en kant måste vara för att hoppet ska ta dit.
@export var grind_hop := 0.24           ## Hur högt över kanten hoppet når.
@export var grind_balance_gain := 4.2   ## Hur mycket styrningen rättar balansen.
@export_group("")

## Skickas när åkaren kör in i muren mot stupet eller trottoarkanten mot husen.
signal crashed(side: float)
signal impact(position: Vector3, strength: float)   ## Ragdollen slår i marken (kameraskak, damm).
## Skickas när ett trick landar (namn som visas i HUD).
signal trick_landed(trick_name: String)
## Skickas vid upphopp och landning (för ljud).
signal took_off
signal landed(impact: float)
## Ett luft-trick (från en ramp) hann inte bli klart före landningen – man vinglar men står kvar.
signal trick_bailed
## Kroppen (ragdollen) tar i marken – varje gång, även små studsar. Styrka 0..1.
signal body_hit(strength: float)
## Den lösa brädan efter en vurpa slår i marken.
signal board_hit(position: Vector3, strength: float)
## Grind: start (namn som visas + yta: "curb", "ledge", "rail"), byte och slut.
signal grind_started(grind_name: String, surface: String)
signal grind_switched(grind_name: String)
## clean = false om man tappade balansen.
signal grind_ended(clean: bool)
## Rampen längst ut på bryggan kastar ut åkaren över vattnet (målgångens final).
signal launched
## Åkaren landar i vattnet.
signal splashed

## Styrvärde -1..1 från touch. Sätts av TouchControls.
var touch_steer := 0.0
var _touch_steering := false   # styr fingret just nu (snabbare styrsvar)
## Touch: fingret svept nedåt och kvarhållet = broms.
var touch_brake := false
## Touch: två fingrar på skärmen = tuck.
var touch_tuck := false
var tucking := false
## 0..1, mjukt följande tuck (kamera, ljud).
var tuck_amount := 0.0
## Sidodrift utåt i kurvor (m/s), för kamera/test.
var drift := 0.0
## Hur långt spelaren har åkt längs vägen (meter) = sträckan s på vägkurvan.
var distance := COURSE.START_S     # 0 = banans början, annars en checkpoint (game.gd)
## Sidoläge från vägens mitt (m), höger = +.
var lateral := 0.0
## Aktuell fart framåt (m/s).
var forward_speed := 0.0
## -1..1, hur mycket åkaren svänger just nu (används av kameran).
var turn_amount := 0.0
## Sätts av vägen (road_generator.gd).
var road
## Sätts av vägen när världen flyttats mot origo.
var teleported := false
## Står still (startskärmen) tills start() anropas.
var active := false
## Kan stängas av (t.ex. i tester).
var crash_enabled := true
var is_crashed := false
## Hur långt man hann åka när man krockade.
var final_distance := 0.0
var braking := false
## Höjd över vägen under ett trick (m).
var air_height := 0.0
var airborne := false
## Pågående trick ("" om inget).
var trick := ""
## Pågående grind ("" om ingen): "5050", "boardslide" eller "feeble", och kantens yta.
var grind := ""
var grind_surface := ""
## Balansen under grinden, -1..1 (vid ±1 ramlar man av). + = tippar åt höger.
var grind_balance := 0.0
## Meter grindat i den pågående grinden.
var grind_length := 0.0

# Trickens tidslinje i sekunder, samma bildrutor som animationerna (blender/scripts/char_tricks.py).
const TRICK_LENGTH := 30.0 / 30.0
const TAKEOFF := 5.0 / 30.0
const LAND := 21.0 / 30.0
const TRICKS := {
	"ollie": {"label": "Ollie", "height": 0.42},
	"kickflip": {"label": "Kickflip", "height": 0.48},
	"shoveit": {"label": "Pop shove-it", "height": 0.45},
}
const GRINDS := {
	# friction: inbromsning (m/s²), wobble: hur ostadig balansen är,
	# yaw/roll/pitch: brädans vinkel mot kanten, drop: hur långt under kantens topp brädan ligger.
	"5050": {"label": "50-50", "friction": 0.8, "wobble": 0.8, "yaw": 0.0, "roll": 0.0, "pitch": 0.0, "drop": 0.06},
	"boardslide": {"label": "Boardslide", "friction": 1.5, "wobble": 1.0, "yaw": PI * 0.5, "roll": 0.0, "pitch": 0.0, "drop": 0.12},
	"feeble": {"label": "Feeble", "friction": 1.1, "wobble": 1.25, "yaw": 0.3, "roll": 0.2, "pitch": -0.1, "drop": 0.07},
}
const BOARD_PIVOT := Vector3(0.0, 0.09, 0.0)   # brädans mitt (däckshöjd) – den snurrar kring den

var _side_speed := 0.0
var _rider_base_y := 0.0
var _crash_side := 0.0
var _crash_t := 0.0
var ragdoll_active := false   # kroppen styrs av fysiken (efter en vurpa)
var has_landed := false       # ragdollen har slagit i marken första gången
var crash_dir := Vector3.FORWARD   # färdriktningen i kraschögonblicket (världen)
var _rag_t := 0.0
var _rag_air := true
## Ljudet: hur fort kroppen glider längs asfalten (m/s, 0 i luften).
var rag_slide := 0.0
## Ljudet: den lösa brädans rullfart på marken (m/s) och läge.
var board_roll := 0.0
var board_position := Vector3.ZERO
var _board_prev_v := Vector3.ZERO
var _board_hit_t := 0.0
var _dust_t := 0.0
var _crash_ground: StaticBody3D
var _loose_board: RigidBody3D
var _board_speed := 0.0     # brädans egen fart efter vurpan (tvärstannar mot kanten)
var _board_slide := 0.0     # hur långt bakom åkaren brädan blivit liggande
var _push_left := 0.0
var _push_queue := 0
var _trick_t := 0.0
var _trick_dir := 1.0
var _lean_z := 0.0
var _land_bob := 0.0
var _land_vel := 0.0
var _yaw := 0.0
var _grind_line := {}
var _grind_t := 0.0
var _balance_vel := 0.0
var _grind_seed := 0.0
var _grind_b := Basis()
var _air_target := {}         # kanten ett hopp siktar mot
var _trick_height := 0.0
var _trick_base := 0.0        # höjden tricket startar från (avhopp från en grind)
var _fall_v := 0.0            # fall efter en grind som tar slut
var _sparks: CPUParticles3D

@onready var _visual: Node3D = $Visual
@onready var _board: Node3D = $Visual/Board
@onready var _rider: Node3D = $Visual/Rider
@onready var _character: Node = $Visual/Rider/Character
## Hjulen i skateboard.glb (WheelFL, WheelFR, WheelBL, WheelBR – inte navkapslarna).
@onready var _wheels: Array[Node] = $Visual/Board.find_children("Wheel??", "Node3D", true, false)

const WHEEL_RADIUS := 0.05
const RC := preload("res://scripts/road_chunk.gd")
const ROAD_PATH := preload("res://scripts/road_path.gd")
const COURSE := preload("res://scripts/course.gd")
const ALLEY := preload("res://scripts/alley.gd")
const GRAVITY := 9.8 * 1.4
const MAX_LAUNCH_V := 7.4     # tak för avstampsfarten uppåt från ramper/backar (~2 m luft)
const MAX_POP_V := 8.2        # tak när man dessutom poppar ett trick på kanten (~2,4 m)
## Gränden spelaren åker i (vägbitens index), eller -1 på kustvägen.
var alley_idx := -1
## Sidled från grändens mittlinje.
var alley_off := 0.0
## Markens höjd under åkaren (över vägytan) – kameran följer den.
var ground_height := 0.0
var _prev_g := 0.0
var _terrain_air := false     # flyger efter ett krön (inte ett trick)
var _terrain_pitch := 0.0     # brädan följer backarna och flygbanan
var _knee := 0.0              # fjädring i knäna efter en landning
var _knee_v := 0.0
var _crouch_s := 1.0
var _alley_glide := false
var _slow_t := 0.0            # mjuk inbromsning kvar (s), t.ex. genom en vattenpöl
var _slow_k := 0.0            # inbromsningstakt (andel per sekund, exponentiellt)
var _wobble := 0.0            # vingel efter en snubbling (0..1, avtar)
var _wobble_t := 0.0
var _obstacles: Node          # hazards.gd: ramper och lådor med höjd (ground_at)
var _grounded := false       # stod på marken förra bildrutan (då blir ett tvärt markfall en flygning)
var _g_slope := 0.0           # markens lutning under brädan (för brädans vinkel)
var _pop_trick := false       # tricket poppades från en backe/ramp (flyger ballistiskt, räknas alltid)
var _air_trick := false       # pågående trick under en flygning från en ramp/krön
var _air_tricks: Array[String] = []   # klara luft-trick som räknas när man landar rent
const WATER_GRAVITY := 9.8 * 1.4

## Alpvägens tricks (alpine_tricks.gd), eller null på kustvägen.
var alpine_tricks: Node = null

## Finalen: utflygningen från rampen (kroppen flyger på riktigt, så att Area3D-zonerna ser den).
var finale := false
var in_water := false
var _water_t := 0.0
var _sink_v := 0.0


func _ready() -> void:
	add_to_group("player")
	forward_speed = 0.0
	_rider_base_y = _rider.position.y
	_sparks = _make_sparks()
	_visual.add_child(_sparks)
	if COURSE.LEVEL == "alpine":
		alpine_tricks = preload("res://scripts/alpine_tricks.gd").new()
		alpine_tricks.name = "AlpineTricks"
		add_child(alpine_tricks)


## Börja åka: första sparken.
func start() -> void:
	active = true
	touch_steer = 0.0
	push()


## En spark. Trycker man igen medan man sparkar köas nästa spark (max två i kö).
func push() -> void:
	if grind != "":
		_switch_grind("5050")
		return
	if not active or is_crashed or trick != "" or tucking:
		return
	if _push_left > push_time * 0.35:
		_push_queue = mini(_push_queue + 1, 2)
		return
	_push_left = push_time
	if braking:
		_set_braking(false)
	if _character.has_method("push"):
		_character.push()


## Starta ett trick: "ollie", "kickflip" eller "shoveit".
func do_trick(trick_name: String) -> void:
	if grind != "":
		# Under grinden: E/Q byter grind, mellanslag hoppar av.
		match trick_name:
			"kickflip": _switch_grind("feeble")
			"shoveit": _switch_grind("boardslide")
			_: _pop_off_grind()
		return
	if finale:
		_finale_trick(trick_name)
		return
	if _terrain_air and airborne and (trick == "" or (_air_trick and _trick_t >= LAND)):
		_start_air_trick(trick_name)
		return
	if not active or is_crashed or trick != "" or not TRICKS.has(trick_name) or air_height > _ground_h() + 0.02:
		return
	_trick_base = air_height     # i gränden står man på en kulle
	_trick_height = TRICKS[trick_name]["height"]
	_air_target = _find_grind_target()
	if not _air_target.is_empty():
		_trick_height = maxf(_trick_height, _air_target["h"] + grind_hop)
	if braking:
		_set_braking(false)
	if tucking:
		_set_tucking(false)
	if _air_target.is_empty() and (ground_height > 0.01 or alley_idx >= 0) and forward_speed > 4.0:
		# Popp från en backe, ramp eller låda: brädan flyger med backens fart + poppet,
		# så ett trick på krönet ger mer luft i stället för att tryckas ner mot vägen.
		# Poppet och backens fart läggs inte rakt ihop (det sköt iväg en flera meter
		# upp vid rampkanten): den största räknas fullt, den andra bara lite.
		var up := maxf(_fall_v, 0.0)
		var pop := sqrt(2.0 * GRAVITY * _trick_height)
		_fall_v = minf(maxf(up, pop) + 0.3 * minf(up, pop), MAX_POP_V)
		air_height += 0.01
		_terrain_air = true
		airborne = true
		took_off.emit()
		trick = trick_name
		_air_trick = true
		_pop_trick = true
		_trick_t = 0.0
		_push_left = 0.0
		_push_queue = 0
		_trick_dir = -1.0 if randf() < 0.5 else 1.0
		if _character.has_method("play_trick"):
			_character.play_trick(trick_name)
		return
	trick = trick_name
	_trick_t = 0.0
	_push_left = 0.0
	_push_queue = 0
	_trick_dir = -1.0 if randf() < 0.5 else 1.0
	if _character.has_method("play_trick"):
		_character.play_trick(trick_name)


func _crash(side: float) -> void:
	if grind != "":
		_end_grind(false)
	is_crashed = true
	_crash_side = side
	# Brädan tar i kanten och tvärstannar – åkaren fortsätter framåt av farten.
	_board_speed = forward_speed * 0.3
	_board_slide = 0.0
	if not _start_ragdoll(side) and _character.has_method("fall"):
		_character.fall(side)
	final_distance = distance
	if braking:
		_set_braking(false)
	crashed.emit(side)


# ---------------------------------------------------------------- ragdoll-vurpa

const GROUND_LAYER := 1 << 5
const BOARD_LAYER := 1 << 6


## Kroppen kastas framåt och lite uppåt med exakt den fart och riktning hon hade, brädan
## lossnar och studsar iväg åt ett annat håll. Falskt om karaktären saknar ragdoll.
func _start_ragdoll(side: float) -> bool:
	if not _character.has_method("start_ragdoll") or road == null:
		return false
	var s := distance
	var fwd: Vector3 = (road.world_point(s + 0.5, lateral) - road.world_point(s, lateral)).normalized()
	var right: Vector3 = ROAD_PATH.right(s)
	crash_dir = fwd
	var speed := forward_speed
	var vel: Vector3 = fwd * speed + right * _side_speed
	_build_crash_ground(s)
	var up := Vector3.UP * (1.7 + speed * 0.07)
	var bounce := -right * side * 0.5             # studsar lite ut från kanten
	# Fötterna fastnar med brädan, överkroppen fortsätter: hon tippar framåt över brädan.
	var share := {"foot.L": 0.4, "foot.R": 0.4, "shin.L": 0.55, "shin.R": 0.55,
			"thigh.L": 0.8, "thigh.R": 0.8, "hips": 0.9}
	var v_of := func(bone_name: String, _pos: Vector3) -> Vector3:
		var k: float = share.get(bone_name, 1.05)
		return vel * k + up * (0.6 + 0.4 * k) + bounce
	if not _character.start_ragdoll(v_of):
		_free_crash_ground()
		return false
	ragdoll_active = true
	has_landed = false
	_rag_t = 0.0
	_rag_air = true
	_detach_board(vel, right, side)
	return true


## Tillfällig kollisionsmark längs vägen framför kraschen: vägbana, trottoar och osynliga
## kanter vid muren och slänten (så att hon stannar på vägen).
func _build_crash_ground(s0: float) -> void:
	_free_crash_ground()
	var body := StaticBody3D.new()
	body.name = "CrashGround"
	body.collision_layer = GROUND_LAYER
	body.collision_mask = 0
	var mat := PhysicsMaterial.new()
	mat.friction = 0.9
	mat.bounce = 0.05
	body.physics_material_override = mat
	get_parent().add_child(body)
	var seg := 2.0
	var half: float = RC.ROAD_HALF
	var boxes := [   # [lateral mitt, bredd, överkant, tjocklek]
		[0.0, half * 2.0 + 0.02, 0.0, 1.0],
		[half + RC.SIDEWALK_W * 0.5, RC.SIDEWALK_W, RC.SIDEWALK_H, 1.0 + RC.SIDEWALK_H],
		[-half - 0.25, 0.5, 1.3, 2.3],
		[half + RC.SIDEWALK_W + 0.4, 0.8, 1.4, 2.4],
	]
	var i := -4
	while i * seg < 100.0:
		var a := s0 + i * seg
		var p0: Vector3 = road.world_point(a)
		var p1: Vector3 = road.world_point(a + seg)
		var f := (p1 - p0).normalized()
		var r: Vector3 = ROAD_PATH.right(a + seg * 0.5)
		r = (r - f * r.dot(f)).normalized()
		var z := -f
		var seg_basis := Basis(r, z.cross(r), z)
		var seg_boxes := boxes
		var mid_s := a + seg * 0.5
		var in_alley := alley_idx >= 0 and mid_s > alley_idx * ALLEY.CHUNK + ALLEY.FORK \
				and mid_s < alley_idx * ALLEY.CHUNK + ALLEY.MERGE
		if in_alley and alpine_tricks != null:
			# Betesvägen: ängens egen krockyta (alpine_chunk.gd) tar emot; ingen osynlig kant.
			seg_boxes = [boxes[0], boxes[1], boxes[2]]
		elif in_alley:
			# Gränden: kullerstenarna (på sin höjd) i stället för den osynliga kanten mot slänten.
			var gh: float = ALLEY.ground(alley_idx, mid_s)
			seg_boxes = [boxes[0], boxes[1], boxes[2],
					[ALLEY.center(alley_idx, mid_s), ALLEY.half(alley_idx, mid_s) * 2.0 + 0.3, gh, gh + 1.0]]
		for b in seg_boxes:
			var cs := CollisionShape3D.new()
			var bs := BoxShape3D.new()
			bs.size = Vector3(b[1], b[3], seg + 0.15)
			cs.shape = bs
			var mid: Vector3 = road.world_point(a + seg * 0.5, b[0])
			cs.transform = Transform3D(seg_basis, mid + seg_basis.y * (b[2] - b[3] * 0.5))
			body.add_child(cs)
		i += 1
	_crash_ground = body


func _free_crash_ground() -> void:
	if is_instance_valid(_crash_ground):
		_crash_ground.queue_free()
	_crash_ground = null


## Brädan blir ett eget fysikobjekt med låg friktion som studsar och snurrar iväg.
func _detach_board(vel: Vector3, right: Vector3, side: float) -> void:
	# Själva brädan (alpvägen har ingen: där åker man rullskridskor, och Flow-ljuset som
	# också sitter på Board får inte flyga iväg som en lös bräda).
	var skate := _board.get_node_or_null("Skateboard") as Node3D
	if skate == null:
		return
	var rb := RigidBody3D.new()
	rb.name = "LooseBoard"
	rb.mass = 2.4
	rb.collision_layer = BOARD_LAYER
	rb.collision_mask = GROUND_LAYER
	rb.continuous_cd = true
	rb.linear_damp = 0.45         # rullar ut och stannar en bit ner i backen
	rb.angular_damp = 0.6
	var mat := PhysicsMaterial.new()
	mat.friction = 0.15
	mat.bounce = 0.4
	rb.physics_material_override = mat
	get_parent().add_child(rb)
	rb.global_transform = _board.global_transform
	# Kollisionslåda efter brädans mesher (däck + hjul).
	var inv := _board.global_transform.affine_inverse()
	var box := AABB()
	var first := true
	for mi in skate.find_children("*", "MeshInstance3D", true, false):
		var bb: AABB = (inv * (mi as MeshInstance3D).global_transform) * (mi as MeshInstance3D).get_aabb()
		box = bb if first else box.merge(bb)
		first = false
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = box.size if not first else Vector3(0.22, 0.12, 0.8)
	cs.shape = bs
	cs.position = box.get_center() if not first else Vector3(0, 0.06, 0)
	rb.add_child(cs)
	skate.reparent(rb, true)
	# Tar i kanten: fortsätter framåt med halva farten, studsar ut åt andra hållet och snurrar.
	rb.linear_velocity = vel * 0.5 - right * side * 3.2 + Vector3.UP * 2.6
	var b := rb.global_transform.basis
	rb.angular_velocity = b * Vector3(randf_range(-5.0, 5.0), randf_range(-9.0, 9.0), -side * randf_range(11.0, 16.0))
	rb.reset_physics_interpolation()
	_loose_board = rb
	_board_prev_v = rb.linear_velocity
	_board_hit_t = 0.15        # första smällen mot kanten har redan ett eget ljud


## Landning (kameraskak + dammpuff) och damm när hon glider längs asfalten.
func _update_ragdoll(delta: float) -> void:
	_rag_t += delta
	var space := get_world_3d().direct_space_state
	# Närmast marken av kroppsdelarna (vilken del som helst kan slå i först).
	var h := INF
	var hit := {}
	var rag: Node = _character.ragdoll()
	var parts: Dictionary = rag.get("bones")
	for bone_name in parts:
		if (bone_name as String).begins_with("foot"):
			continue        # fötterna står redan nära marken på brädan
		var bp: Vector3 = (parts[bone_name] as Node3D).global_position
		var q := PhysicsRayQueryParameters3D.create(bp + Vector3.UP * 0.4, bp - Vector3.UP * 3.0, GROUND_LAYER)
		var r := space.intersect_ray(q)
		if r.is_empty():
			continue
		var d: float = bp.y - (r["position"] as Vector3).y
		if d < h:
			h = d
			hit = r
	if hit.is_empty():
		return
	h -= 0.08          # kroppsdelarnas ungefärliga tjocklek
	var v: Vector3 = _character.ragdoll_velocity()
	if h < 0.06 and _rag_t > 0.1:
		if _rag_air:
			var strength := clampf(0.35 + absf(v.y) * 0.12 + v.length() * 0.02, 0.3, 1.0)
			body_hit.emit(maxf(strength, 0.8) if not has_landed else strength)
			if not has_landed:
				has_landed = true
				strength = maxf(strength, 0.7)
			if has_landed and (strength > 0.45 or _rag_t < 0.2):
				impact.emit(hit["position"], strength)
				_dust(hit["position"], strength)
			_rag_air = false
		# Glider längs asfalten: små puffar.
		_dust_t -= delta
		var flat := Vector3(v.x, 0.0, v.z).length()
		rag_slide = flat
		if flat > 3.0 and _dust_t <= 0.0:
			_dust_t = 0.16
			_dust(hit["position"], clampf(flat / 16.0, 0.12, 0.3))
	elif h > 0.3:
		_rag_air = true
		rag_slide = 0.0
	else:
		rag_slide = lerpf(rag_slide, 0.0, 1.0 - exp(-8.0 * delta))


## Den lösa brädan: hittar studsarna (plötslig fartändring utöver tyngdkraften) och rullfarten.
func _update_loose_board(delta: float) -> void:
	if _loose_board == null or not is_instance_valid(_loose_board):
		board_roll = 0.0
		return
	var v := _loose_board.linear_velocity
	board_position = _loose_board.global_position
	var dv := (v - _board_prev_v - Vector3.DOWN * 9.8 * delta).length()
	_board_prev_v = v
	_board_hit_t -= delta
	if dv > 1.2 and _board_hit_t <= 0.0:
		_board_hit_t = 0.07
		board_hit.emit(board_position, clampf(dv / 4.0, 0.15, 1.0))
	var q := PhysicsRayQueryParameters3D.create(board_position + Vector3.UP * 0.2, board_position - Vector3.UP * 0.4, GROUND_LAYER)
	var r := get_world_3d().direct_space_state.intersect_ray(q)
	var on_ground := not r.is_empty() and board_position.y - (r["position"] as Vector3).y < 0.16
	board_roll = Vector3(v.x, 0.0, v.z).length() if on_ground else 0.0


## Liten dammpuff av sand/asfaltsdamm.
func _dust(at: Vector3, strength: float) -> CPUParticles3D:
	var ps := CPUParticles3D.new()
	ps.one_shot = true
	ps.explosiveness = 0.92
	ps.amount = int(lerpf(5.0, 18.0, strength))
	ps.lifetime = lerpf(0.6, 1.1, strength)
	ps.direction = Vector3.UP
	ps.spread = 75.0
	ps.initial_velocity_min = 0.2 * strength + 0.1
	ps.initial_velocity_max = 1.1 * strength + 0.3
	ps.gravity = Vector3(0, 0.15, 0)
	ps.damping_min = 2.0
	ps.damping_max = 3.5
	ps.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	ps.emission_sphere_radius = 0.08 + 0.12 * strength
	ps.scale_amount_min = 0.6
	ps.scale_amount_max = 1.2
	var sc := Curve.new()
	sc.add_point(Vector2(0.0, 0.35))
	sc.add_point(Vector2(1.0, 1.0))
	ps.scale_amount_curve = sc
	var g := Gradient.new()
	g.set_color(0, Color(0.82, 0.71, 0.55, 0.32))
	g.set_color(1, Color(0.82, 0.71, 0.55, 0.0))
	ps.color_ramp = g
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * (0.2 + 0.25 * strength)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.vertex_color_use_as_albedo = true
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	var tex := GradientTexture2D.new()
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.0, 0.5)
	var tg := Gradient.new()
	tg.set_color(0, Color(1, 1, 1, 1))
	tg.set_color(1, Color(1, 1, 1, 0))
	tex.gradient = tg
	mat.albedo_texture = tex
	quad.material = mat
	ps.mesh = quad
	get_parent().add_child(ps)
	ps.global_position = at + Vector3.UP * 0.05
	ps.emitting = true
	get_tree().create_timer(ps.lifetime + 0.3).timeout.connect(ps.queue_free)
	return ps


## En dammpuff för shader-uppvärmningen på webben.
func warmup_nodes() -> Array:
	return [_dust(global_position, 0.5)]


## Ny runda: ragdollen nollställs, lös bräda och kraschmark tas bort.
func reset_ragdoll() -> void:
	if _character.has_method("stop_ragdoll"):
		_character.stop_ragdoll()
	ragdoll_active = false
	has_landed = false
	_free_crash_ground()
	if is_instance_valid(_loose_board):
		_loose_board.queue_free()
	_loose_board = null


func _set_tucking(on: bool) -> void:
	tucking = on
	if _character.has_method("set_tuck"):
		_character.set_tuck(on)


func _set_braking(on: bool) -> void:
	braking = on
	if _character.has_method("set_braking"):
		_character.set_braking(on)


func _physics_process(delta: float) -> void:
	if road == null:
		return
	var steer := 0.0
	if is_crashed:
		# Mjuk inbromsning – ingen tvärstopp.
		_crash_t += delta
		if ragdoll_active:
			forward_speed = 0.0          # kroppen och brädan sköts av fysiken
			_update_ragdoll(delta)
		_update_loose_board(delta)
		forward_speed *= exp(-crash_slowdown * delta)
		_board_speed *= exp(-6.0 * delta)
		_board_slide += (forward_speed - _board_speed) * delta
		_update_trick(delta)
	elif active:
		steer = Input.get_axis("steer_left", "steer_right")
		_touch_steering = absf(touch_steer) > absf(steer)
		if _touch_steering:
			steer = touch_steer
		if finale:
			steer *= 0.0 if in_water else air_control
			_update_finale(delta)
		elif grind != "":
			_update_grind(delta, steer)
			steer = 0.0
		else:
			if alpine_tricks:
				steer = alpine_tricks.update(delta, steer)
			if airborne:
				steer *= air_control
			_update_speed(delta)
			_update_trick(delta)
			# Marken (rampen på bryggan, kullarna i gränderna): följ den, eller flyg över krönet.
			_update_terrain(delta)
			if _slow_t > 0.0:
				forward_speed *= exp(-_slow_k * delta)
				_slow_t -= delta
			if distance >= COURSE.END_S:
				_launch()
	else:
		forward_speed = 0.0
	var trick_side: float = alpine_tricks.side_scale if alpine_tricks else 1.0
	var side_max := max_side_speed * (tuck_steer if tucking else 1.0) * trick_side
	var response := tuck_steer_response if tucking else (touch_steer_response if _touch_steering else steer_response)
	_side_speed = lerpf(_side_speed, steer * side_max, 1.0 - exp(-response * delta))
	tuck_amount = lerpf(tuck_amount, 1.0 if tucking else 0.0, 1.0 - exp(-4.0 * delta))

	# Farten drar åt ytterkanten i kurvorna (växer med farten i kvadrat).
	var curv: float = road.path.curvature(distance)
	drift = -curv * forward_speed * forward_speed * curve_drift if active else 0.0
	if alpine_tricks:
		drift *= alpine_tricks.drift_scale        # sladden greppar i kurvorna
	var side_vel := _side_speed + drift

	var prev_d := distance
	distance += forward_speed * delta
	_update_alley_state(prev_d)
	var limit: float = RC.ROAD_HALF - edge_margin
	var returning := false
	if alley_idx >= 0:
		# I gränden: styr inom grändens bredd, gränden själv leder in mellan husen och ut igen.
		alley_off += side_vel * delta
		var lim: float = ALLEY.half(alley_idx, distance) - edge_margin
		if _alley_glide:
			# Kom in i gränden utanför dess kant (t.ex. ner från ett räcke): glid mjukt in, ingen krock.
			alley_off = lerpf(alley_off, clampf(alley_off, -lim, lim), 1.0 - exp(-7.0 * delta))
			_side_speed = 0.0
			_alley_glide = absf(alley_off) > lim + 0.01
		elif absf(alley_off) > lim:
			# Kanterna styr bara emot – i genvägen kan man hålla full fart utan att ramla.
			alley_off = clampf(alley_off, -lim, lim)
			_side_speed = 0.0
		lateral = ALLEY.center(alley_idx, distance) + alley_off
	elif grind != "":
		# Låst på kanten.
		lateral = lerpf(lateral, _grind_line["lat"], 1.0 - exp(-20.0 * delta))
		_side_speed = 0.0
		side_vel = 0.0
	elif not _air_target.is_empty() and airborne:
		# Hoppet tar sig mjukt upp mot kanten.
		lateral = lerpf(lateral + side_vel * delta, _air_target["lat"], 1.0 - exp(-9.0 * delta))
	elif absf(lateral) > limit + 0.01:
		# Efter en grind (ute över kanten): glid mjukt tillbaka in på vägen, ingen krock.
		returning = true
		lateral = lerpf(lateral, clampf(lateral, -limit, limit), 1.0 - exp(-7.0 * delta))
		_side_speed = minf(_side_speed * signf(lateral), 0.0) * signf(lateral)
	else:
		lateral += side_vel * delta
	if alley_idx < 0 and absf(lateral) > limit and grind == "" and air_height <= 0.0 and not returning \
			and distance < COURSE.PIER_S - 2.0:
		var into_edge := side_vel * signf(lateral)        # >0 = på väg in i kanten
		# Långsamt: kanten tar bara emot. Snabbare: allt mindre sidfart in i kanten räcker för en vurpa
		# (fullt styrutslag ger en vurpa först en bit över safe_edge_speed).
		var fast := inverse_lerp(safe_edge_speed, max_speed, forward_speed)
		var threshold := INF if fast <= 0.0 else lerpf(max_side_speed * 1.05, crash_side_speed, clampf(fast, 0.0, 1.0))
		if tucking and forward_speed > max_speed * 0.9:
			threshold = tuck_crash_side_speed            # i full tuck räcker en lätt glidning in i kanten
		var slide_safe: bool = alpine_tricks != null and alpine_tricks.edge_safe
		if crash_enabled and active and not is_crashed and trick == "" and into_edge > threshold and not slide_safe:
			_crash(signf(lateral))
		lateral = clampf(lateral, -limit, limit)
		_side_speed = 0.0
	elif alley_idx < 0 and distance >= COURSE.PIER_S - 2.0:
		lateral = clampf(lateral, -limit, limit)     # bryggan: inga vurpor mot kanten

	var pos: Vector3 = road.world_point(distance, lateral)
	if finale:
		pos += Vector3.UP * air_height          # kroppen själv flyger (vattenzonen känner av den)
	var fwd: Vector3 = road.path.tangent(distance)
	if alley_idx >= 0:
		fwd = (fwd + ROAD_PATH.right(distance) * ALLEY.center_slope(alley_idx, distance)).normalized()
	global_transform = Transform3D(Basis.looking_at(fwd, Vector3.UP), pos)
	if teleported:
		reset_physics_interpolation()
		teleported = false

	# Svängkänsla = egen styrning + vägens kurva (carving).
	var curve_turn: float = road.path.curvature(distance) * forward_speed * forward_speed * curve_lean
	turn_amount = clampf(_side_speed / max_side_speed + (0.0 if airborne else curve_turn), -1.0, 1.0)
	_update_visual(delta)


func _update_speed(delta: float) -> void:
	var want_brake := (Input.is_action_pressed("brake") or touch_brake) and trick == "" and forward_speed > 0.0
	if want_brake != braking:
		_set_braking(want_brake)
	var want_tuck := (Input.is_action_pressed("tuck") or touch_tuck) and not braking and trick == "" \
			and forward_speed > 1.0
	if want_tuck != tucking:
		_set_tucking(want_tuck)
	if braking:
		forward_speed = maxf(forward_speed - brake_decel * delta, 0.0)
		_push_left = 0.0
		_push_queue = 0
		if forward_speed <= 0.0:
			_set_braking(false)
		return
	if forward_speed < 0.05 and _push_left <= 0.0:
		forward_speed = 0.0          # står still tills man sparkar
		return
	# Sparken: farten läggs på mjukt under sparkens gång (mest mitt i fotens drag),
	# och sparkar biter sämre ju närmare toppfarten man är.
	if _push_left > 0.0:
		var u := 1.0 - _push_left / push_time
		var shape := sin(u * PI) * PI * 0.5             # medelvärde 1 över sparken
		var bite := 1.0 - smoothstep(max_speed * 0.75, max_speed, forward_speed)
		forward_speed += push_boost / push_time * shape * bite * delta
		_push_left -= delta
		if _push_left <= 0.0 and _push_queue > 0:
			_push_queue -= 1
			_push_left = push_time
			if _character.has_method("push"):
				_character.push()
	# Backen drar mot rullfarten, luftmotståndet bromsar över den. I tuck är rullfarten
	# och toppfarten högre och luftmotståndet mindre.
	var coast := tuck_speed if tucking else start_speed
	var accel := tuck_accel if tucking else roll_accel
	var drag := tuck_drag if tucking else roll_drag
	if forward_speed < coast:
		forward_speed = minf(forward_speed + accel * delta, coast)
	else:
		forward_speed -= (forward_speed - coast) * drag * delta
	var cap := tuck_max_speed if tucking else max_speed
	if forward_speed > cap:
		# Reser man sig ur tuck i hög fart bromsar vinden mjukt ner farten.
		forward_speed -= (forward_speed - cap) * overspeed_drag * delta


func _update_trick(delta: float) -> void:
	if trick == "":
		return
	_trick_t += delta
	if _air_trick:
		# Flygningen (_update_terrain) sköter höjden; tricket räknas klart när brädan är i nivå igen.
		if _trick_t >= LAND and (_air_tricks.is_empty() or _air_tricks[-1] != "#" + trick):
			_air_tricks.append("#" + trick)
		return
	var h: float = _trick_height
	var was_air := airborne
	airborne = _trick_t >= TAKEOFF and _trick_t < LAND
	if airborne:
		var u := (_trick_t - TAKEOFF) / (LAND - TAKEOFF)
		air_height = lerpf(_trick_base, 0.0, smoothstep(0.0, 1.0, u)) + 4.0 * h * u * (1.0 - u)
		air_height = maxf(air_height, _ground_h())
		if not was_air:
			took_off.emit()
		# Landar på en kant -> grind.
		if not _air_target.is_empty() and u > 0.5 and not is_crashed:
			var line: Dictionary = _air_target
			if air_height <= line["h"] + 0.04 and absf(lateral - line["lat"]) < 0.3 \
					and distance < line["s1"] - 1.0 and forward_speed >= grind_min_speed * 0.8:
				var label: String = TRICKS[trick]["label"]
				var landed_trick := trick != "ollie"
				trick = ""
				airborne = false
				_air_target = {}
				if landed_trick:
					trick_landed.emit(label)
				_start_grind(line)
				return
	else:
		air_height = 0.0
		if was_air:
			# Landning: brädan trycks ner och fjädrar tillbaka.
			_land_vel = -1.6
			landed.emit(1.0)
			if not is_crashed:
				trick_landed.emit(TRICKS[trick]["label"])
	if _trick_t >= TRICK_LENGTH:
		trick = ""
		airborne = false
		_air_target = {}


## Brädans rörelse under tricket: popp (noset upp), flip/shove-it, nivå inför landningen.
func _trick_board_basis() -> Basis:
	if trick == "":
		return Basis()
	var t := _trick_t
	# Popp: tailen slår i asfalten -> noset pekar upp, främre foten drar ner den i nivå.
	var pitch := 0.0
	if t < TAKEOFF:
		pitch = smoothstep(TAKEOFF - 0.06, TAKEOFF, t) * 0.5
	elif t < LAND:
		var u := (t - TAKEOFF) / (LAND - TAKEOFF)
		pitch = 0.5 * (1.0 - smoothstep(0.0, 0.35, u)) - 0.08 * sin(u * PI) * smoothstep(0.3, 0.6, u)
	var spin := 0.0
	if t >= TAKEOFF:
		spin = _ease_flip(clampf((t - TAKEOFF) / ((LAND - TAKEOFF) * 0.72), 0.0, 1.0))
	var b := Basis(Vector3.RIGHT, pitch)
	if trick == "kickflip":
		b = b * Basis(Vector3.FORWARD, spin * TAU * _trick_dir)    # ett varv kring längdaxeln
	elif trick == "shoveit":
		b = b * Basis(Vector3.UP, spin * PI * _trick_dir)          # ett halvt varv runt
	return b


static func _ease_flip(u: float) -> float:
	# Snabb i början (flicken), mjuk inbromsning när fötterna fångar.
	return 1.0 - pow(1.0 - u, 2.2)


func _update_visual(delta: float) -> void:
	var t := 1.0 - exp(-lean_smoothing * delta)
	# Peka brädan lite åt det håll den glider.
	var yaw := -atan2(_side_speed, maxf(forward_speed, 1.0)) * 0.6
	if is_crashed:
		yaw = 0.0                    # åkaren kastas rakt fram längs vägen
	_yaw = lerp_angle(_yaw, yaw, t)
	# Grindens brädvinkel (boardslide tvärs över, feeble snett med noset över kanten).
	var gb := Basis()
	if grind != "":
		var g: Dictionary = GRINDS[grind]
		var side := signf(_grind_line["lat"])
		gb = Basis(Vector3.UP, g["yaw"] * side) * Basis(Vector3.FORWARD, g["roll"] * side) \
				* Basis(Vector3.RIGHT, g["pitch"])
	_grind_b = _grind_b.slerp(gb, 1.0 - exp(-14.0 * delta)).orthonormalized()

	# Hopp + landningssvikt (fjäder).
	_land_vel += (-_land_bob * 160.0 - _land_vel * 14.0) * delta
	_land_bob += _land_vel * delta
	_visual.position.y = (0.0 if finale else air_height) + minf(_land_bob, 0.0) * 0.05

	# Brädan lutar lite in i svängen och gör trickets rörelse kring sin mitt.
	_lean_z = lerpf(_lean_z, -turn_amount * board_lean if grind == "" else 0.0, t)
	if is_crashed:
		_lean_z = 0.0
	var board_basis := Basis.from_euler(Vector3(0.0, 0.0, _lean_z)) * _trick_board_basis()
	var board_off := Vector3.ZERO
	if is_crashed:
		# Brädan smäller i kanten: nosen studsar upp, den voltar och blir liggande upp och ner
		# en bit bakom åkaren.
		var u := _crash_t
		var flip := smoothstep(0.06, 0.7, u)
		var hop := sin(PI * clampf((u - 0.03) / 0.55, 0.0, 1.0)) * 0.3
		var nose := sin(PI * clampf(u / 0.45, 0.0, 1.0)) * 0.55
		board_basis = Basis(Vector3.UP, _crash_side * 0.8 * smoothstep(0.0, 1.0, u)) \
				* Basis(Vector3.FORWARD, -_crash_side * PI * flip) * Basis(Vector3.RIGHT, nose)
		board_off = Vector3(-_crash_side * 0.3 * smoothstep(0.0, 0.8, u), hop - 0.085 * flip, _board_slide)
	_board.transform = Transform3D(board_basis, BOARD_PIVOT - board_basis * BOARD_PIVOT + board_off)

	# Åkaren står kvar med fötterna på däcket (följer brädans lutning), krängar mjukt lite
	# mer än brädan och står mer upprätt än den branta vägen.
	_rider.position = Vector3(-sin(_lean_z), cos(_lean_z), 0.0) * _rider_base_y
	var rider_t := 1.0 - exp(-rider_smoothing * delta)   # lite långsammare = mjukare kroppsrörelse
	var balance := sin(distance * 0.21) * 0.025 * clampf(forward_speed / start_speed, 0.0, 1.0)
	var body_tilt := -turn_amount * rider_lean + balance
	if _wobble > 0.001:
		# Snubbling: kroppen vinglar till och hittar balansen igen.
		_wobble_t += delta
		_wobble = maxf(_wobble - delta * 1.4, 0.0)
		body_tilt += sin(_wobble_t * 17.0) * 0.32 * _wobble
	if grind != "":
		body_tilt = -grind_balance * 0.38       # åkaren tippar med balansen
		rider_t = 1.0 - exp(-12.0 * delta)
	_rider.rotation.z = lerpf(_rider.rotation.z, body_tilt, rider_t)
	_rider.rotation.x = 0.0
	# Upprätt i backen: överkroppen vinklas från höften, fötterna står kvar på däcket.
	if _character.has_method("set_lean"):
		_character.set_lean(ROAD_PATH.slope_at(distance) * 0.65 if not is_crashed else 0.0)
	# Svängen i kroppen: AnimationTree blandar cruise ↔ lean_left/lean_right efter styrningen.
	if _character.has_method("set_steer"):
		_character.set_steer(turn_amount if grind == "" and not is_crashed else 0.0)
	# Rullskridskorna (alpvägen) skär av sig själva i låg fart och glider i hög.
	if _character.has_method("set_speed"):
		_character.set_speed(forward_speed if active and not airborne and not is_crashed else 0.0)
	# Sjunk ihop i knäna i svängar – skalas kring fötterna så de står kvar på brädan.
	var crouch := absf(turn_amount) * 0.07 + (1.0 + sin(distance * 0.5)) * 0.006
	if trick != "" or braking or tucking or grind != "":
		crouch = 0.0                 # animationen sköter knäna
	if is_crashed:
		# Fallanimationen (fall_left/fall_right) sköter hela kroppen – från brädan ner i asfalten.
		_rider.position = Vector3(0.0, _rider_base_y, 0.0)
		_rider.rotation = Vector3.ZERO
		crouch = 0.0
		rider_t = 1.0
	_crouch_s = lerpf(_crouch_s, 1.0 - crouch, rider_t)
	# Landningen: knäna fjädrar (dämpad fjäder) – mer ju hårdare nedslaget var.
	_knee_v += (-_knee * 95.0 - _knee_v * 11.0) * delta
	_knee += _knee_v * delta
	_rider.scale.y = _crouch_s - clampf(_knee, 0.0, 0.2) * (0.0 if is_crashed else 1.0)
	# Brädan följer backarna i gränden och flygbanan över krönen.
	var pitch_target := 0.0
	if not is_crashed and grind == "" and not finale:
		if _terrain_air:
			pitch_target = clampf(atan2(_fall_v, maxf(forward_speed, 1.0)) * 0.7, -0.45, 0.35)
		elif trick == "" and (alley_idx >= 0 or ground_height > 0.0):
			pitch_target = atan(_g_slope)   # gränden, ramper och lådor
	_terrain_pitch = lerpf(_terrain_pitch, pitch_target, 1.0 - exp(-(5.0 if _terrain_air else 14.0) * delta))
	_visual.basis = Basis(Vector3.RIGHT, _terrain_pitch) * Basis(Vector3.UP, _yaw) * _grind_b
	if alpine_tricks and not is_crashed:
		_visual.basis = _visual.basis * alpine_tricks.visual_basis()
	_sparks.emitting = grind != ""

	# Snurra hjulen kring axeln (lokal X); ovansidan rör sig framåt (-Z).
	var spin := forward_speed / WHEEL_RADIUS * delta * (0.5 if airborne or air_height > 0.0 else 1.0)
	if grind != "":
		spin *= 0.05
	for w in _wheels:
		(w as Node3D).rotate_object_local(Vector3.RIGHT, -spin)


# ---------------------------------------------------------------- grind

## Närmaste grindbara kant inom räckhåll i sidled (högre kanter föredras: räcket före trottoarkanten).
func _find_grind_target() -> Dictionary:
	if alley_idx >= 0:
		return {}
	if forward_speed < grind_min_speed or road == null or not road.has_method("grind_lines"):
		return {}
	var best := {}
	var best_score := INF
	for line: Dictionary in road.grind_lines(distance + forward_speed * 0.35):
		var d := absf(line["lat"] - lateral)
		if d > grind_reach or line["s1"] - distance < 4.0:
			continue
		var score: float = d - line["h"] * 1.5
		if score < best_score:
			best_score = score
			best = line
	return best


func _start_grind(line: Dictionary) -> void:
	_grind_line = line
	grind = "5050"
	grind_surface = line["kind"]
	grind_balance = randf_range(-0.12, 0.12)
	_balance_vel = 0.0
	grind_length = 0.0
	_grind_t = 0.0
	_grind_seed = randf() * 100.0
	_fall_v = 0.0
	air_height = line["h"] - GRINDS[grind]["drop"]
	_land_vel = -1.0
	if tucking:
		_set_tucking(false)
	if _character.has_method("set_grind"):
		_character.set_grind(grind)
	grind_started.emit(GRINDS[grind]["label"], grind_surface)


func _switch_grind(grind_name: String) -> void:
	if grind == "" or grind == grind_name:
		return
	grind = grind_name
	_balance_vel += randf_range(-0.25, 0.25)       # bytet rubbar balansen lite
	if _character.has_method("set_grind"):
		_character.set_grind(grind)
	grind_switched.emit(GRINDS[grind]["label"])


func _update_grind(delta: float, steer: float) -> void:
	var g: Dictionary = GRINDS[grind]
	_grind_t += delta
	forward_speed = maxf(forward_speed - g["friction"] * delta, 0.0)
	grind_length += forward_speed * delta
	air_height = lerpf(air_height, _grind_line["h"] - g["drop"], 1.0 - exp(-16.0 * delta))
	# Balans: vägens kurvor och små ryck vill tippa åkaren, och ju mer man lutar desto
	# snabbare tippar man (instabilt). Styr emot för att hålla sig kvar.
	var curv: float = road.path.curvature(distance)
	var w: float = g["wobble"] * (1.0 + _grind_t * 0.08)   # svårare ju längre man håller ut
	var t := _grind_t + _grind_seed
	var disturb := (sin(t * 2.3) * 0.6 + sin(t * 5.1 + 1.7) * 0.35 + sin(t * 0.9) * 0.4) * w
	disturb += -curv * forward_speed * forward_speed * 0.12
	_balance_vel += (disturb + grind_balance * 4.0 * w + steer * grind_balance_gain) * delta
	_balance_vel *= exp(-1.2 * delta)
	grind_balance += _balance_vel * delta
	if absf(grind_balance) >= 1.0:
		_end_grind(false)
	elif distance >= _grind_line["s1"] or forward_speed < grind_min_speed * 0.45:
		_end_grind(true)


## Grinden tar slut (clean) eller man tappar balansen: brädan faller ner på vägen.
func _end_grind(clean: bool) -> void:
	if grind == "":
		return
	grind = ""
	_grind_line = {}
	_fall_v = 1.2 if clean else 0.3
	if not clean:
		forward_speed *= 0.7
		_side_speed = -signf(lateral) * 1.5         # ramlar av inåt mot vägen
	if _character.has_method("set_grind"):
		_character.set_grind("")
	grind_ended.emit(clean)


## Mellanslag under grinden: ollie av kanten, ner på vägen.
func _pop_off_grind() -> void:
	var h := air_height
	_end_grind(true)
	_fall_v = 0.0
	trick = "ollie"
	_trick_t = TAKEOFF
	_trick_base = h
	_trick_height = 0.3
	_air_target = {}
	airborne = true
	took_off.emit()
	_side_speed = -signf(lateral) * 1.2
	if _character.has_method("play_trick"):
		_character.play_trick("ollie")
		_character.seek_trick(TAKEOFF)


func _make_sparks() -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.emitting = false
	p.amount = 48
	p.lifetime = 0.35
	p.position = Vector3(0.0, 0.03, 0.2)
	p.direction = Vector3(0.0, 0.6, 1.0)
	p.spread = 35.0
	p.initial_velocity_min = 2.0
	p.initial_velocity_max = 4.5
	p.gravity = Vector3(0.0, -9.0, 0.0)
	p.scale_amount_min = 0.5
	p.scale_amount_max = 1.0
	p.local_coords = false
	var m := SphereMesh.new()
	m.radius = 0.012
	m.height = 0.024
	m.radial_segments = 4
	m.rings = 2
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1.0, 0.78, 0.35)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.6, 0.2)
	mat.emission_energy_multiplier = 3.0
	m.material = mat
	p.mesh = m
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return p


# ---------------------------------------------------------------- målgångens final

## Markens höjd över vägytan där åkaren är: rampen längst ut på bryggan, annars 0.
func _ground_h() -> float:
	if _obstacles == null:
		_obstacles = get_tree().get_first_node_in_group("ground_obstacles")
	if alley_idx >= 0:
		var ga := ALLEY.ground(alley_idx, distance)
		if _obstacles:
			ga += _obstacles.ground_at(distance, lateral, alley_idx)
		return ga
	var g := 0.0
	if distance >= COURSE.RAMP_S and distance < COURSE.END_S:
		g = COURSE.RAMP_H * (distance - COURSE.RAMP_S) / COURSE.RAMP_LEN
	if _obstacles:
		g = maxf(g, _obstacles.ground_at(distance, lateral))
	return g


## Rampens slut: åkaren kastas upp och ut över vattnet. Ett pågående trick fortsätter.
func _launch() -> void:
	finale = true
	airborne = true
	_air_target = {}
	_fall_v = maxf(6.5, forward_speed * 0.42)
	air_height = maxf(air_height, COURSE.RAMP_H)
	if braking:
		_set_braking(false)
	if tucking:
		_set_tucking(false)
	if trick == "":
		took_off.emit()
	launched.emit()


## Ett sista trick i luften (i slowmotion): hoppar direkt till trickets luftfas.
func _finale_trick(trick_name: String) -> void:
	if in_water or trick != "" or not TRICKS.has(trick_name) or air_height < -COURSE.PIER_H + 1.0:
		return
	trick = trick_name
	_trick_t = TAKEOFF
	_trick_dir = -1.0 if randf() < 0.5 else 1.0
	if _character.has_method("play_trick"):
		_character.play_trick(trick_name)
	if _character.has_method("seek_trick"):
		_character.seek_trick(TAKEOFF)


func _update_finale(delta: float) -> void:
	if in_water:
		_update_water(delta)
		return
	_fall_v -= WATER_GRAVITY * delta
	air_height += _fall_v * delta
	forward_speed *= exp(-0.05 * delta)
	if trick != "":
		_trick_t += delta
		if _trick_t >= LAND:
			# Tricket hann bli klart före vattnet – det räknas.
			trick_landed.emit(TRICKS[trick]["label"])
			trick = ""
	# Reserv om vattenzonen (FinishLine/WaterZone) inte skulle märka kroppen.
	if air_height <= -COURSE.PIER_H - 0.3:
		splash_down()


## Plask: farten bromsas tvärt, åkaren sjunker ner till bröstet och guppar sedan i vattnet.
func splash_down() -> void:
	if in_water:
		return
	in_water = true
	airborne = false
	trick = ""
	_sink_v = minf(_fall_v, 0.0) * 0.35
	_water_t = 0.0
	forward_speed *= 0.35
	splashed.emit()


func _update_water(delta: float) -> void:
	_water_t += delta
	var target := -COURSE.PIER_H - 0.95 + 0.07 * sin(_water_t * 2.2)
	_sink_v += ((target - air_height) * 9.0 - _sink_v * 3.0) * delta
	air_height += _sink_v * delta
	forward_speed *= exp(-2.5 * delta)



# ---------------------------------------------------------------- gränder och kullar

## Svänger in i gränden om man ligger till höger när man passerar öppningen; ut igen där den
## ansluter till kustvägen.
func _update_alley_state(prev_d: float) -> void:
	if alley_idx >= 0:
		if distance >= ALLEY.end_s(alley_idx):
			lateral = ALLEY.center(alley_idx, distance) + alley_off
			alley_idx = -1
			alley_off = 0.0
		return
	if is_crashed or grind != "" or finale:
		return
	var idx := ALLEY.at(distance)
	if idx < 0:
		return
	var fork := ALLEY.start_s(idx)
	if prev_d < fork and distance >= fork and lateral > ALLEY.ENTER_LAT:
		alley_idx = idx
		alley_off = lateral - ALLEY.center(idx, distance)
		_alley_glide = absf(alley_off) > ALLEY.half(idx, distance) - edge_margin


## Marken under brädan: följ den, men om den faller bort snabbare än tyngdkraften hinner dra
## ner brädan (ett krön i hög fart) lättar hjulen och åkaren flyger en kastbana tills den landar.
func _update_terrain(delta: float) -> void:
	var g := _ground_h()
	var gv := (g - _prev_g) / maxf(delta, 0.001)
	if teleported or absf(gv) > 30.0:
		gv = 0.0
	_prev_g = g
	ground_height = g
	_g_slope = clampf(gv / maxf(forward_speed, 1.0), -0.8, 0.8)
	if (trick != "" and not _air_trick) or grind != "":
		# Tricket sköter höjden i luften; före avstampet och efter landningen står man på marken.
		_grounded = false
		_terrain_air = false
		_fall_v = _launch_v(gv)
		if trick != "" and not airborne:
			air_height = g
		return
	if _grounded and not _terrain_air and air_height > g + 0.001 and forward_speed > 4.0:
		_terrain_air = true      # marken tog slut under brädan (hoppkanten): det är ett hopp
	if _terrain_air or air_height > g + 0.001:
		_grounded = false
		# I luften (efter ett krön, eller ett fall från en grind).
		_fall_v -= GRAVITY * delta
		air_height += _fall_v * delta
		if _terrain_air and not airborne and air_height - g > 0.04:
			airborne = true          # ett riktigt hopp (inte bara ett litet skutt över en ojämnhet)
			took_off.emit()
		if air_height <= g:
			var hit := clampf((gv - _fall_v) / 5.5, 0.25, 1.6)
			var real := airborne or not _terrain_air   # fall från en grind räknas alltid
			air_height = g
			_fall_v = _launch_v(gv)
			_terrain_air = false
			airborne = false
			if real:
				_land_vel = -0.9 - hit * 0.9
				_knee_v += 0.7 + hit * 1.5
				landed.emit(hit)
			_land_air_tricks()
			if alpine_tricks:
				alpine_tricks.on_landed()
		return
	# På marken: skulle brädan ha hamnat ovanför marken om den fick flyga fritt?
	var ballistic := air_height + _fall_v * delta - 0.5 * GRAVITY * delta * delta
	if (alley_idx >= 0 or air_height > 0.01) and forward_speed > 4.0 and g < ballistic - 0.003:
		air_height = ballistic
		_fall_v -= GRAVITY * delta
		_terrain_air = true
		return
	air_height = g
	_fall_v = _launch_v(gv)
	_grounded = true


## Hopp från marken (alpvägens hoppknapp): en riktig kastbana, som över ett krön, så att
## man kan göra luft-trick (360 grab) och landar när marken tar emot.
func pop_jump(height: float) -> void:
	if not active or is_crashed or airborne or grind != "" or trick != "":
		return
	if braking:
		_set_braking(false)
	if tucking:
		_set_tucking(false)
	_fall_v = minf(sqrt(2.0 * GRAVITY * height) + maxf(_fall_v, 0.0) * 0.3, MAX_POP_V)
	air_height += 0.01
	_terrain_air = true
	_grounded = false
	airborne = true
	_push_left = 0.0
	_push_queue = 0
	took_off.emit()


## Markens fart uppåt, begränsad: en brant sida (t.ex. när man kör upp på en ramp
## från sidan) får inte bli en katapult. Bara backens lutning framåt ger avstamp.
func _launch_v(gv: float) -> float:
	return minf(gv, minf(MAX_LAUNCH_V, forward_speed * 0.62))



# ---------------------------------------------------------------- snälla hinder

## Mjuk inbromsning: farten sjunker med andelen fraction under duration sekunder (vattenpölar).
func soft_slowdown(fraction := 0.25, duration := 1.0) -> void:
	if not active or is_crashed:
		return
	_slow_k = -log(1.0 - clampf(fraction, 0.0, 0.9)) / maxf(duration, 0.05)
	_slow_t = duration


## Liten fartökning (t.ex. när man swishar förbi en katt på nära håll).
func speed_boost(amount: float) -> void:
	if not active or is_crashed:
		return
	forward_speed = minf(forward_speed + amount, tuck_max_speed + 1.5)


## Vingla till (ett lätt stöt), utan att tappa farten.
func wobble(strength := 0.5) -> void:
	if is_crashed:
		return
	_wobble = maxf(_wobble, strength)
	_wobble_t = 0.0
	_knee_v += 0.8 * strength


## Snubbla: man tappar mycket fart och vinglar till, men ramlar inte.
func stumble() -> void:
	if not active or is_crashed:
		return
	forward_speed *= 0.5
	_slow_t = 0.0
	if tucking:
		_set_tucking(false)
	wobble(1.0)
	_knee_v += 1.5
	_land_vel = -1.6
	landed.emit(0.7)



# ---------------------------------------------------------------- luft-trick (ramper)

## Trick mitt i en flygning från en ramp eller ett krön. Flera i rad går bra om man hinner.
func _start_air_trick(trick_name: String) -> void:
	if not active or is_crashed or not TRICKS.has(trick_name) or air_height - ground_height < 0.25:
		return
	if _pop_trick and (_air_tricks.is_empty() or _air_tricks[-1] != "#" + trick):
		_air_tricks.append("#" + trick)              # poppet räknas
	_pop_trick = false
	if _air_trick and _trick_t >= LAND and not _air_tricks.is_empty():
		_air_tricks[-1] = TRICKS[trick]["label"]   # förra tricket blev klart
	trick = trick_name
	_air_trick = true
	_trick_t = TAKEOFF
	_trick_dir = -1.0 if randf() < 0.5 else 1.0
	if tucking:
		_set_tucking(false)
	if _character.has_method("play_trick"):
		_character.play_trick(trick_name)
	if _character.has_method("seek_trick"):
		_character.seek_trick(TAKEOFF)


## Landning efter en flygning: klara trick räknas, ett halvfärdigt trick blir en vingel.
func _land_air_tricks() -> void:
	if not _air_trick and _air_tricks.is_empty():
		return
	# Ett trick som poppades från marken räknas alltid (som på vägen); ett sent luft-trick kan bli "Nästan!".
	if _pop_trick and _air_trick and (_air_tricks.is_empty() or _air_tricks[-1] != "#" + trick):
		_air_tricks.append("#" + trick)
	var bailed := _air_trick and _trick_t < LAND - 0.05 and not _pop_trick
	_pop_trick = false
	var labels: Array[String] = []
	for l in _air_tricks:
		labels.append(TRICKS[l.substr(1)]["label"] if l.begins_with("#") else l)
	_air_tricks.clear()
	if _air_trick:
		trick = ""
		_air_trick = false
		airborne = false
	if bailed:
		forward_speed *= 0.65
		wobble(1.0)
		_knee_v += 1.2
		trick_bailed.emit()
		return
	for l in labels:
		trick_landed.emit(l)
