extends Node3D
## Spöket: ditt bästa åk på banan, som en halvgenomskinlig åkare att tävla mot.
##
## Inspelning: tio gånger i sekunden (i speltid, game.run_time) sparas var på vägen åkaren är
## och hur kroppen står – allt i vägens koordinater (sträcka + läge i vägens ram), så att
## origin shift inte spelar någon roll – plus vilken rörelse (animation) som syns.
## Bästa åket per bana sparas i user://ghost_<bana>.dat: ett åk i mål slår alltid ett som
## slutade i en vurpa; i mål vinner snabbaste tiden, annars längsta sträckan. Åk som börjar
## vid en checkpoint spelas inte in (de saknar början), men spöket syns ändå: det följer
## åktiden, som fortsätter från checkpointen.
## Uppspelning: en kopia av åkaren (utan skript) i en ljusblå, genomskinlig färg. Den tonar
## bort när den är nära spelaren och efter sitt slut (en vurpa eller målet).
## På/av sparas i user://kustskate.cfg (sektion settings, "ghost"); knappen sitter i hörnet
## (game_menu.gd).

const SAVE_FMT := "user://ghost_%s.dat"
const SETTINGS_PATH := "user://kustskate.cfg"
const ROAD_PATH := preload("res://scripts/road_path.gd")
const SKATES := preload("res://scripts/roller_skates.gd")
const COURSE := preload("res://scripts/course.gd")
const DT := 0.1                ## Sekunder mellan två inspelade lägen.
const STRIDE := 23             ## Tal per läge: s, ram(3+4), bräda(3+4), åkare(3+4), rörelse.
const ALPHA := 0.42            ## Spökets genomskinlighet på avstånd.
const COLOR := Color(0.62, 0.86, 1.0)

var game: Node
var player: Node
var enabled := true

# Inspelningen av det här åket.
var _rec := PackedFloat32Array()
var _rec_names: Array[String] = []
var _rec_ok := false           # börjar från början (inte vid en checkpoint)
var _next_t := 0.0
var _ended := false

# Det sparade bästa åket.
var _data := PackedFloat32Array()
var _names: Array = []
var _n := 0

# Spökets kropp.
var _vis: Node3D
var _board: Node3D
var _rider: Node3D
var _anim: AnimationPlayer
var _cur_anim := -1
var _mat: StandardMaterial3D
var _mat_frames := 0


static func is_on() -> bool:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) != OK:
		return true
	return bool(cfg.get_value("settings", "ghost", true))


static func set_on(on: bool) -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)       # behåll rekorden och musikvalet
	cfg.set_value("settings", "ghost", on)
	cfg.save(SETTINGS_PATH)


static func save_path() -> String:
	return SAVE_FMT % COURSE.LEVEL


## Anropas av game.gd i _ready (innan resume används): spelar vi in det här åket?
func setup(g: Node, p: Node, resumed: bool) -> void:
	game = g
	player = p
	_rec_ok = not resumed
	enabled = is_on()
	add_to_group("ghost")
	_load()


func _ready() -> void:
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	if _n >= 2:
		_build_visual()
	_update_visible()


func set_enabled(on: bool) -> void:
	enabled = on
	_update_visible()


func has_ghost() -> bool:
	return _n >= 2


func _update_visible() -> void:
	if _vis:
		_vis.visible = enabled and _n >= 2


# ---------------------------------------------------------------- vägens ram

func _road() -> Node:
	return player.get("road")


## Vägens ram vid sträckan s: origo på mittlinjen, x = höger, y = upp, -z = framåt.
func _frame(s: float) -> Transform3D:
	var road := _road()
	var p0: Vector3 = road.world_point(s)
	var fwd: Vector3 = (road.world_point(s + 0.5) - road.world_point(s - 0.5)).normalized()
	var r: Vector3 = ROAD_PATH.right(s)
	r = (r - fwd * r.dot(fwd)).normalized()
	return Transform3D(Basis(r, r.cross(fwd), -fwd), p0)


# ---------------------------------------------------------------- inspelning

func _physics_process(_delta: float) -> void:
	if _ended or not _rec_ok or game == null or player == null or _road() == null:
		return
	if int(game.get("state")) != 1 or not bool(player.get("active")) or bool(player.get("is_crashed")) \
			or bool(game.get("finished")):
		return
	var t: float = game.get("run_time")
	while t >= _next_t:
		_record()
		_next_t += DT


func _record() -> void:
	var s: float = player.get("distance")
	var vis: Node3D = player.get_node("Visual")
	var rel := _frame(s).affine_inverse() * vis.global_transform
	_rec.append(s)
	_push_xf(rel)
	_push_xf((player.get_node("Visual/Board") as Node3D).transform)
	_push_xf((player.get_node("Visual/Rider") as Node3D).transform)
	var ch: Node = player.get_node("Visual/Rider/Character")
	var a := String(ch.call("current_animation")) if ch.has_method("current_animation") else ""
	var id := _rec_names.find(a)
	if id < 0:
		id = _rec_names.size()
		_rec_names.append(a)
	_rec.append(float(id))


func _push_xf(xf: Transform3D) -> void:
	var q := xf.basis.orthonormalized().get_rotation_quaternion()
	_rec.append_array([xf.origin.x, xf.origin.y, xf.origin.z, q.x, q.y, q.z, q.w])


## Åket är slut (game.gd): spara det om det är det bästa hittills på banan.
func end_run(finished: bool, time: float, dist: float) -> void:
	if _ended:
		return
	_ended = true
	if not _rec_ok or _rec.size() < STRIDE * 2:
		return
	var old := _read()
	if not old.is_empty():
		var old_fin := bool(old.get("finished", false))
		var better := false
		if finished:
			better = not old_fin or time < float(old.get("time", INF))
		else:
			better = not old_fin and dist > float(old.get("dist", 0.0))
		if not better:
			return
	var f := FileAccess.open(save_path(), FileAccess.WRITE)
	if f == null:
		return
	f.store_var({"v": 1, "finished": finished, "time": time, "dist": dist,
			"names": _rec_names, "data": _rec})
	f.close()


func _read() -> Dictionary:
	if not FileAccess.file_exists(save_path()):
		return {}
	var f := FileAccess.open(save_path(), FileAccess.READ)
	if f == null:
		return {}
	var d = f.get_var()
	f.close()
	return d if d is Dictionary else {}


func _load() -> void:
	var d := _read()
	if d.is_empty() or int(d.get("v", 0)) != 1:
		return
	_data = d.get("data", PackedFloat32Array())
	_names = d.get("names", [])
	_n = _data.size() / STRIDE


## Det sparade bästa åket (för tester och resultat): {finished, time, dist} eller tomt.
func best_meta() -> Dictionary:
	var d := _read()
	if d.is_empty():
		return {}
	return {"finished": d.get("finished", false), "time": d.get("time", 0.0), "dist": d.get("dist", 0.0)}


# ---------------------------------------------------------------- spökets kropp

func _build_visual() -> void:
	_mat = StandardMaterial3D.new()
	_mat.albedo_color = Color(COLOR, 0.0)
	_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS
	_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat.rim_enabled = false
	_vis = Node3D.new()
	_vis.name = "GhostRider"
	add_child(_vis)
	_board = Node3D.new()
	_vis.add_child(_board)
	for c in player.get_node("Visual/Board").get_children():
		if c is Node3D and (c as Node).scene_file_path != "":
			var b: Node3D = load((c as Node).scene_file_path).instantiate()
			b.set_script(null)
			b.transform = (c as Node3D).transform
			_board.add_child(b)
	_rider = Node3D.new()
	_vis.add_child(_rider)
	var ch: Node3D = player.get_node("Visual/Rider/Character")
	var body: Node3D = load(ch.scene_file_path).instantiate()
	body.set_script(null)
	body.transform = ch.transform
	_rider.add_child(body)
	var players := body.find_children("*", "AnimationPlayer", true, false)
	if not players.is_empty():
		_anim = players[0]
	# Alpvägen: rullskridskorna (byggs i _ready på skelettet, som hos åkaren).
	if not ch.find_children("RollerSkates", "", true, false).is_empty():
		var skels := body.find_children("*", "Skeleton3D", true, false)
		if not skels.is_empty():
			skels[0].add_child(SKATES.new())
	_apply_material()


## Allt i spöket ritas med samma genomskinliga material, utan skuggor.
func _apply_material() -> void:
	for n in _vis.find_children("*", "GeometryInstance3D", true, false):
		var gi := n as GeometryInstance3D
		gi.material_override = _mat
		gi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


# ---------------------------------------------------------------- uppspelning

func _process(_delta: float) -> void:
	if _vis == null or not _vis.visible or _road() == null:
		return
	if _mat_frames < 10:              # skridskorna byggs först när de kommit in i trädet
		_mat_frames += 1
		_apply_material()
	var st := int(game.get("state"))
	var t: float = game.get("run_time")
	if st == 1 and bool(player.get("active")) and not bool(game.get("finished")):
		t += Engine.get_physics_interpolation_fraction() * get_physics_process_delta_time()
	var u := t / DT
	var i := int(floor(u))
	var fade := 1.0
	if i >= _n - 1:
		# Efter slutet (vurpan eller målet): står kvar och tonar bort.
		fade = clampf(1.0 - (u - float(_n - 1)) * DT / 0.6, 0.0, 1.0)
		i = _n - 2
		u = float(_n - 1)
	var w := u - float(i)
	var a := i * STRIDE
	var b := a + STRIDE
	var s := lerpf(_data[a], _data[b], w)
	_vis.global_transform = _frame(s) * _lerp_xf(a + 1, b + 1, w)
	_board.transform = _lerp_xf(a + 8, b + 8, w)
	_rider.transform = _lerp_xf(a + 15, b + 15, w)
	var id := int(_data[(a if w < 0.5 else b) + 22])
	if _anim and id != _cur_anim and id < _names.size():
		_cur_anim = id
		var anim_name: String = _names[id]
		if _anim.has_animation(anim_name):
			_anim.play(anim_name, 0.15)
	# Nära spelaren (starten, sida vid sida): tona bort så att de inte går i varandra.
	var me: Vector3 = (player.get_node("Visual") as Node3D).get_global_transform_interpolated().origin
	var d := _vis.global_position.distance_to(me)
	var alpha := ALPHA * clampf((d - 0.8) / 2.2, 0.0, 1.0) * fade
	_mat.albedo_color = Color(COLOR, alpha)


func _lerp_xf(a: int, b: int, w: float) -> Transform3D:
	var pa := Vector3(_data[a], _data[a + 1], _data[a + 2])
	var pb := Vector3(_data[b], _data[b + 1], _data[b + 2])
	var qa := Quaternion(_data[a + 3], _data[a + 4], _data[a + 5], _data[a + 6])
	var qb := Quaternion(_data[b + 3], _data[b + 4], _data[b + 5], _data[b + 6])
	return Transform3D(Basis(qa.slerp(qb, w)), pa.lerp(pb, w))
