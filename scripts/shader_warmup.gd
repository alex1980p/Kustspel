extends Node
## Shader-uppvärmning för webben (Compatibility/WebGL).
##
## WebGL kompilerar en shader först när något med det materialet ritas för första gången,
## och det tar 50–500 ms – ett tydligt hack mitt i åket (första lyktan, gnistorna, byn...).
## Medan startskärmen visas ritar vi därför en liten bit av varje material (vanlig mesh,
## MultiMesh och partiklar, med skuggor) i en pytteliten, osynlig SubViewport som delar
## världen och ljuset med spelet. Då är shadervarianterna redan klara när man åker.

const PER_FRAME := 4            # material per bildruta (sprider ut kompileringen)
const ENV := preload("res://scripts/env_library.gd")
const VILLAGE := preload("res://scripts/village_library.gd")
const GRASS := preload("res://scripts/grass_library.gd")

var _scene: Node
var _vp: SubViewport
var _rig: Node3D
var _queue: Array = []          # [material, mode] där mode = "mesh" | "mm" | "mmcc"
var _particles: Array = []      # partikelnoder att kopiera in och låta spruta en gång
var _samples: Array = []        # riktiga exempelnoder (lykta, stjärna, ramp, pöl...)
var _box: BoxMesh
var _i := 0
var _done_frames := -1


func start(scene: Node, game_camera: Camera3D) -> void:
	_scene = scene
	# Ritas i själva spelbilden (samma miljö, ljus och skuggor = exakt samma shadervarianter),
	# som ett pyttelitet rutnät precis framför kameran: några pixlar stort under startskärmen.
	_vp = SubViewport.new()      # (bara som "igång"-flagga)
	_rig = Node3D.new()
	_rig.process_mode = Node.PROCESS_MODE_ALWAYS    # partiklarna sprutar även när spelet är pausat
	_rig.position = Vector3(0.0, 0.0, -0.3)
	_rig.scale = Vector3.ONE * 0.004
	game_camera.add_child(_rig)
	var omni := OmniLight3D.new()            # ger även varianterna för Flow-ljuset runt brädan
	omni.omni_range = 0.05
	omni.light_energy = 0.01
	omni.position = Vector3(0.0, 0.0, 0.02)
	_rig.add_child(omni)
	_box = BoxMesh.new()
	_box.size = Vector3.ONE * 0.4
	_gather()
	print("Shader-uppvärmning: %d material/lägen, %d partikelnoder" % [_queue.size(), _particles.size()])


func _gather() -> void:
	var seen := {}
	var add := func(m: Material, mode: String) -> void:
		if m == null:
			return
		# Samma shader = samma kompilering, oavsett materialets parametrar.
		var id := m.get_instance_id()
		if m is ShaderMaterial and (m as ShaderMaterial).shader:
			id = (m as ShaderMaterial).shader.get_instance_id()
		var key := "%d:%s" % [id, mode]
		if seen.has(key):
			return
		seen[key] = true
		_queue.append([m, mode])
	var from_node := func(n: Node, mode: String) -> void:
		if n is GeometryInstance3D:
			add.call((n as GeometryInstance3D).material_override, mode)
		if n is MeshInstance3D:
			var mi := n as MeshInstance3D
			if mi.mesh:
				for s in mi.mesh.get_surface_count():
					add.call(mi.get_surface_override_material(s), mode)
					add.call(mi.mesh.surface_get_material(s), mode)
	# Allt som redan finns i spelet (vägbitar, samlarobjekt, hinder, åkaren, djur...).
	for n in _scene.find_children("*", "GeometryInstance3D", true, false):
		if n is CPUParticles3D or n is GPUParticles3D:
			_particles.append(n)
		elif n is MultiMeshInstance3D:
			var mm := (n as MultiMeshInstance3D).multimesh
			if mm and mm.mesh:
				var mode := "mmcc" if mm.use_colors or mm.use_custom_data else "mm"
				add.call((n as GeometryInstance3D).material_override, mode)
				for s in mm.mesh.get_surface_count():
					add.call(mm.mesh.surface_get_material(s), mode)
		else:
			from_node.call(n, "mesh")
	# Hinder och samlarobjekt som placeras först en bit fram: bygg ett av varje och släng dem.
	# Skylttext (Label3D): rak, vänd och med kontur, som i byn och vid gränderna.
	for v in [[false, 0], [true, 8]]:
		var l := Label3D.new()
		l.text = "Åå"
		l.font_size = 64
		l.pixel_size = 0.004
		l.outline_size = v[1]
		l.double_sided = false
		if v[0]:
			l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_scene.add_child(l)
		_samples.append(l)
	for src_name in ["Hazards", "Collectibles", "Player"]:
		var src := _scene.get_node_or_null(src_name)
		if src and src.has_method("warmup_nodes"):
			for n: Node in src.warmup_nodes():
				# De riktiga noderna (samma mesh, material och billboard) flyttas in i rutnätet.
				_samples.append(n)
	# Sådant som byggs först längre ner i backen: hus, buskar, krukor, byn, båtar, publik.
	ENV.ensure()
	for e in ENV.houses + ENV.bushes + ENV.pots + [ENV.pole]:
		for m in e["mats"]:
			add.call(m, "mesh")
			add.call(m, "mm")
		for ex in e.get("extras", []):
			for m in ex["mats"]:
				add.call(m, "mesh")
	# Vanliga StandardMaterial3D-kombinationer (fåglar, fjärilar, lösa småsaker...):
	# samma funktioner = samma shader, oavsett färg.
	for combo in [[false, false, false], [false, true, false], [true, false, false],
			[true, true, false], [true, false, true], [false, false, true]]:
		var sm := StandardMaterial3D.new()
		if combo[0]:
			sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		sm.vertex_color_use_as_albedo = combo[1]
		if combo[2]:
			sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		add.call(sm, "mesh")
		add.call(sm, "mm")
	GRASS.ensure()
	for m in GRASS.materials.values():
		add.call(m, "mm")
	VILLAGE.ensure()
	for kind in VILLAGE.NAMES:
		var node := VILLAGE.make(kind)
		for n in node.find_children("*", "MeshInstance3D", true, false):
			from_node.call(n, "mesh")
		node.free()


func _process(_delta: float) -> void:
	if _vp == null:
		return
	if _i < _queue.size():
		for k in PER_FRAME:
			if _i >= _queue.size():
				break
			_spawn(_queue[_i][0], _queue[_i][1], _i)
			_i += 1
		return
	if not _samples.is_empty():
		var k := 0
		for n in _samples:
			if is_instance_valid(n):
				n.get_parent().remove_child(n)
				_rig.add_child(n)
				n.transform = Transform3D(Basis().scaled(Vector3.ONE * 0.25), Vector3(float(k) * 0.6 - 2.0, 2.2, 0.0))
				if n is CPUParticles3D:
					_shrink(n as CPUParticles3D)
				k += 1
		_samples.clear()
		return
	if not _particles.is_empty():
		for p in _particles:
			if is_instance_valid(p):
				var c := (p as Node).duplicate() as GeometryInstance3D
				c.scale = Vector3.ONE * 0.01
				c.position = Vector3(0.0, 0.0, 0.0)
				_rig.add_child(c)
				if c is CPUParticles3D:
					_shrink(c as CPUParticles3D)
				elif c is GPUParticles3D:
					var gp := c as GPUParticles3D
					gp.local_coords = true
					gp.emitting = true
		_particles.clear()
		_done_frames = 0
		return
	_done_frames += 1
	if _done_frames > 20:
		print("Shader-uppvärmning klar")
		_rig.queue_free()
		_vp.free()
		queue_free()      # klart: allt är kompilerat


## Partiklar i världsrymd skalas inte med noden: gör dem osynligt små och låt dem spruta här.
func _shrink(cp: CPUParticles3D) -> void:
	cp.scale_amount_min = 0.002
	cp.scale_amount_max = 0.002
	cp.scale_amount_curve = null
	cp.local_coords = true
	cp.restart()
	cp.emitting = true


func _spawn(m: Material, mode: String, idx: int) -> void:
	var pos := Vector3(float(idx % 8) * 0.5 - 1.75, float((idx >> 3) % 8) * 0.5 - 1.75, 0.0)
	var gi: GeometryInstance3D
	if mode == "mesh":
		var mi := MeshInstance3D.new()
		mi.mesh = _box
		gi = mi
	else:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = mode == "mmcc"
		mm.use_custom_data = mode == "mmcc"
		mm.mesh = _box
		mm.instance_count = 1
		mm.set_instance_transform(0, Transform3D())
		if mm.use_colors:
			mm.set_instance_color(0, Color.WHITE)
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		gi = mmi
	gi.material_override = m
	gi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	gi.position = pos
	_rig.add_child(gi)
