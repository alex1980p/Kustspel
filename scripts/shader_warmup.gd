extends Node
## Shader-uppvärmning för webben (Compatibility/WebGL).
##
## WebGL kompilerar en shader först när något med det materialet ritas för första gången,
## och det tar 50–500 ms – ett tydligt hack mitt i åket (första lyktan, gnistorna, byn...).
## Medan startskärmen visas ritar vi därför en liten bit av varje material (vanlig mesh,
## MultiMesh och partiklar, med skuggor) i en pytteliten, osynlig SubViewport som delar
## världen och ljuset med spelet. Då är shadervarianterna redan klara när man åker.
##
## Telefonens grafik förbereds per kombination av material OCH modellens uppbyggnad, så till
## sist byggs även vägbitarna med gränder, byn och bryggan i förväg (utanför världen) och deras
## riktiga modeller ritas i miniformat en gång – annars hackar det första gången man når dit.

const PER_FRAME := 4            # material per bildruta (sprider ut kompileringen)
const ENV := preload("res://scripts/env_library.gd")
const VILLAGE := preload("res://scripts/village_library.gd")
const GRASS := preload("res://scripts/grass_library.gd")
const CHUNK_SCENE := preload("res://scenes/RoadChunk.tscn")
const RC := preload("res://scripts/road_chunk.gd")
const COURSE := preload("res://scripts/course.gd")
const PREVIEW_CHUNKS := [7, 11, 12, 16, 17, 20, 21, 26]   ## gränder, byn, hamnen, bryggan
const BUILD_BUDGET_USEC := 6000                            ## byggtid per bildruta på startskärmen
## Rutnätets skala: så litet att allt hamnar inom en pixel och inte syns på startskärmen
## (shadern kompileras ändå, eftersom modellerna ritas).
const RIG_SCALE := 0.0001
## Billboards utan "keep scale" ritas i full storlek hur små vi än gör dem: de läggs så här långt
## bort (i riggens krympta mått = 400 m framför kameran) så att de bara blir en prick.
const FAR_Z := -400.0 / RIG_SCALE

var _scene: Node
var _vp: SubViewport
var _rig: Node3D
var _queue: Array = []          # [material, mode] där mode = "mesh" | "mm" | "mmcc"
var _particles: Array = []      # partikelnoder att kopiera in och låta spruta en gång
var _samples: Array = []        # riktiga exempelnoder (lykta, stjärna, ramp, pöl...)
var _box: BoxMesh
var _i := 0
var _done_frames := -1
var _preview: Array = []        # vägbitar kvar att bygga i förväg
var _chunk: Node3D              # den som byggs just nu
var _harvested := {}            # redan ritade kombinationer av modell och material
var _n_real := 0
var _late_particles: Array = []   # partiklar från vägbitarna som byggs i förväg


func start(scene: Node, game_camera: Camera3D) -> void:
	_scene = scene
	# Ritas i själva spelbilden (samma miljö, ljus och skuggor = exakt samma shadervarianter),
	# som ett pyttelitet rutnät precis framför kameran: mindre än en pixel, så det syns inte.
	_vp = SubViewport.new()      # (bara som "igång"-flagga)
	_rig = Node3D.new()
	_rig.process_mode = Node.PROCESS_MODE_ALWAYS    # partiklarna sprutar även när spelet är pausat
	_rig.position = Vector3(0.0, 0.0, -0.3)
	_rig.scale = Vector3.ONE * RIG_SCALE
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
	if _done_frames == -1:
		# Riktiga modeller: först vägbitarna som redan finns, sedan de som byggs i förväg.
		var road := _scene.get_node_or_null("Road")
		if road:
			for c in road.find_children("Chunk*", "", true, false):
				_harvest(c)
			# Kustvägens specialbitar (gränder, by, brygga); alpvägens bitar ser likadana ut hela vägen.
			_preview = PREVIEW_CHUNKS.duplicate() if COURSE.LEVEL == "coast" else []
		_done_frames = -2
		return
	if _done_frames == -2:
		if _build_preview():
			return
		print("Shader-uppvärmning: %d riktiga modeller" % _n_real)
		_done_frames = -3
		return
	# Exempelnoderna (lykta, stjärna, ramp...) och partiklarna sist: en del av dem lyser
	# starkare ju längre de står, så de får bara vara med de sista bildrutorna.
	if not _samples.is_empty():
		var k := 0
		for n in _samples:
			if is_instance_valid(n):
				n.get_parent().remove_child(n)
				_rig.add_child(n)
				n.transform = Transform3D(Basis().scaled(Vector3.ONE * 0.25), Vector3(float(k) * 0.6 - 2.0, 2.2, 0.0))
				if _ignores_scale(n):
					n.position.z = FAR_Z     # t.ex. lyktans sken: full storlek oavsett skala
				if n is CPUParticles3D:
					_shrink(n as CPUParticles3D)
				k += 1
		_samples.clear()
		return
	if _done_frames == -3:
		for p in _particles + _late_particles:
			if is_instance_valid(p):
				var c := (p as Node).duplicate() as GeometryInstance3D
				c.transform = Transform3D(Basis().scaled(Vector3.ONE * 0.01), Vector3.ZERO)
				_rig.add_child(c)
				if _ignores_scale(c):
					c.position.z = FAR_Z     # t.ex. dimman vid plasket: full storlek oavsett skala
				if c is CPUParticles3D:
					_shrink(c as CPUParticles3D)
				elif c is GPUParticles3D:
					var gp := c as GPUParticles3D
					gp.local_coords = true
					gp.emitting = true
		for p in _late_particles:
			(p as Node).free()
		_particles.clear()
		_late_particles.clear()
		_done_frames = 0
		return
	_done_frames += 1
	if _done_frames > 20:
		print("Shader-uppvärmning klar")
		_rig.queue_free()
		_vp.free()
		queue_free()      # klart: allt är kompilerat


## Bygger nästa vägbit i förväg (några millisekunder per bildruta) och ritar dess modeller.
## Returnerar false när alla är klara.
func _build_preview() -> bool:
	var deadline := Time.get_ticks_usec() + BUILD_BUDGET_USEC
	while Time.get_ticks_usec() < deadline:
		if _chunk == null:
			if _preview.is_empty():
				return false
			var road := _scene.get_node("Road")
			var idx: int = _preview.pop_front()
			if road.get("_chunks").has(idx):
				continue      # finns redan i världen och är redan med
			_chunk = CHUNK_SCENE.instantiate()
			_chunk.call("setup", idx, road.get("path"), idx * RC.CHUNK_LENGTH, true)
		if _chunk.call("build_step", deadline):
			_harvest(_chunk)
			_chunk.free()     # aldrig med i världen: bara modellerna lånas
			_chunk = null
	return true


## Har noden (eller något under den) ett billboard-material som struntar i skalan?
func _ignores_scale(root: Node) -> bool:
	for n in [root] + root.find_children("*", "GeometryInstance3D", true, false):
		var mats := []
		if n is GeometryInstance3D:
			mats.append((n as GeometryInstance3D).material_override)
		var meshes := []
		if n is MeshInstance3D and (n as MeshInstance3D).mesh:
			var mi := n as MeshInstance3D
			for i in mi.mesh.get_surface_count():
				mats.append(mi.get_surface_override_material(i))
		if n is MeshInstance3D:
			meshes.append((n as MeshInstance3D).mesh)
		elif n is GPUParticles3D:
			var gp := n as GPUParticles3D
			for k in gp.draw_passes:
				meshes.append(gp.get_draw_pass_mesh(k))
		elif n is CPUParticles3D:
			meshes.append((n as CPUParticles3D).mesh)
		for me in meshes:
			if me:
				for i in (me as Mesh).get_surface_count():
					mats.append((me as Mesh).surface_get_material(i))
		for m in mats:
			if m is BaseMaterial3D and (m as BaseMaterial3D).billboard_mode != BaseMaterial3D.BILLBOARD_DISABLED \
					and not (m as BaseMaterial3D).billboard_keep_scale:
				return true
	return false


## Lägger in en miniatyr av varje ny kombination av modell och material i rutnätet.
func _harvest(root: Node) -> void:
	for n in root.find_children("*", "GeometryInstance3D", true, false):
		var gi := n as GeometryInstance3D
		if n is GPUParticles3D or n is CPUParticles3D:
			# Konfetti och plask vid målet: sprutar en gång i slutet av uppvärmningen.
			var psig := "P%s" % n.name
			if not _harvested.has(psig):
				_harvested[psig] = true
				_late_particles.append(n.duplicate())
			continue
		if n is Label3D:
			# Skylttext: bokstäverna ritas fram (i sin storlek) första gången de syns.
			var l := n as Label3D
			var lsig := "L%s|%d|%d|%s" % [l.text, l.font_size, l.outline_size, l.font]
			if not _harvested.has(lsig):
				_harvested[lsig] = true
				var lc := l.duplicate() as Label3D
				lc.transform = Transform3D(Basis().scaled(Vector3.ONE * 0.05), Vector3(float(_n_real % 8) * 0.5 - 1.75, -2.4, 0.0))
				_rig.add_child(lc)
				_n_real += 1
			continue
		var mesh: Mesh
		var mm: MultiMesh
		if n is MultiMeshInstance3D:
			mm = (n as MultiMeshInstance3D).multimesh
			if mm == null or mm.mesh == null:
				continue
			mesh = mm.mesh
		elif n is MeshInstance3D:
			mesh = (n as MeshInstance3D).mesh
			if mesh == null:
				continue
		else:
			continue
		var sig := _signature(gi, mesh, mm)
		if _harvested.has(sig):
			continue
		_harvested[sig] = true
		var clone: GeometryInstance3D
		if mm:
			var m2 := MultiMesh.new()
			m2.transform_format = MultiMesh.TRANSFORM_3D
			m2.use_colors = mm.use_colors
			m2.use_custom_data = mm.use_custom_data
			m2.mesh = mesh
			m2.instance_count = 1
			m2.set_instance_transform(0, Transform3D())
			if m2.use_colors:
				m2.set_instance_color(0, Color.WHITE)
			var mmi := MultiMeshInstance3D.new()
			mmi.multimesh = m2
			clone = mmi
		else:
			var mi := MeshInstance3D.new()
			mi.mesh = mesh
			var src := n as MeshInstance3D
			for i in mesh.get_surface_count():
				mi.set_surface_override_material(i, src.get_surface_override_material(i))
			clone = mi
		clone.material_override = gi.material_override
		clone.cast_shadow = gi.cast_shadow
		clone.transparency = gi.transparency
		# Krymp modellen till rutnätets rutstorlek, oavsett hur stor den är på riktigt.
		var aabb := mesh.get_aabb()
		var k := minf(0.4 / maxf(aabb.get_longest_axis_size(), 0.001), 1.0)
		var cell := _queue.size() + _n_real
		clone.scale = Vector3.ONE * k
		clone.position = Vector3(float(cell % 8) * 0.5 - 1.75, float((cell >> 3) % 8) * 0.5 - 1.75, 0.0) - aabb.get_center() * k
		if _ignores_scale(clone):
			clone.position.z = FAR_Z
		_rig.add_child(clone)
		_n_real += 1


func _signature(gi: GeometryInstance3D, mesh: Mesh, mm: MultiMesh) -> String:
	var parts := PackedStringArray()
	if mm:
		parts.append("mm%d%d" % [int(mm.use_colors), int(mm.use_custom_data)])
	if gi.material_override:
		parts.append(_mat_key(gi.material_override))
	for i in mesh.get_surface_count():
		var fmt := 0
		if mesh is ArrayMesh:
			fmt = (mesh as ArrayMesh).surface_get_format(i)
		else:
			parts.append(mesh.get_class())
		var m: Material = null
		if gi is MeshInstance3D:
			m = (gi as MeshInstance3D).get_surface_override_material(i)
		if m == null:
			m = mesh.surface_get_material(i)
		parts.append("%d/%s" % [fmt, _mat_key(m) if m else "-"])
	return "|".join(parts)


## Varje material för sig: förutom shadern laddas även dess texturer upp först när de ritas.
func _mat_key(m: Material) -> String:
	return "m%d" % m.get_instance_id()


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
	if _ignores_scale(gi):
		gi.position.z = FAR_Z
	_rig.add_child(gi)
