extends SkeletonModifier3D
## Hår i vinden, ovanpå animationerna: animationerna (Blender) har redan grundvinden och
## de förskjutna vågorna i hårkedjorna (hair.*.1 → .2 → .3). Den här modifieraren lägger
## till det som bara spelet vet: hur fort huvudet faktiskt rör sig – fart, hopp och fall –
## så att topparna släpar efter med en fjäder (eftersläp) när farten ändras.

@export var full_speed := 22.0      ## Fart (m/s) där vinden böjer håret fullt ut.
@export var bend := 0.4             ## Extra böjning bakåt i full fart (rel. benlängd).
@export var flutter := 0.08         ## Extra fladder i full fart.
@export var stiffness := 38.0       ## Fjäderns styvhet (högre = följer snabbare).
@export var damping := 7.0          ## Dämpning (högre = mindre gungning).

var _chains: Array = []             ## [[idx1, idx2, idx3], ...]
var _state := {}                    ## ben-idx -> [offset: Vector3, vel: Vector3]
var _head := -1
var _last_pos := Vector3.ZERO
var _vel := Vector3.ZERO
var _last_us := 0
var _time := 0.0


func _ready() -> void:
	var skel := get_skeleton()
	if skel == null:
		return
	_head = skel.find_bone("head")
	for i in skel.get_bone_count():
		var n := skel.get_bone_name(i)
		if n.begins_with("hair.") and n.ends_with(".1"):
			var prefix := n.left(n.length() - 1)
			var chain: Array = []
			var k := 1
			while skel.find_bone(prefix + str(k)) >= 0:
				chain.append(skel.find_bone(prefix + str(k)))
				k += 1
			_chains.append(chain)
	for c in _chains:
		for i in c:
			_state[i] = [Vector3.ZERO, Vector3.ZERO]


func _process_modification() -> void:
	var skel := get_skeleton()
	if skel == null or _chains.is_empty():
		return
	var now := Time.get_ticks_usec()
	var dt := clampf((now - _last_us) / 1e6, 0.0, 0.05) if _last_us > 0 else 0.0
	_last_us = now
	if dt <= 0.0:
		return
	_time += dt

	# Huvudets fart i världen → relativ vind i skelettets rum.
	var to_world := skel.global_transform
	var head_pos := to_world * (skel.get_bone_global_pose(_head).origin if _head >= 0 else Vector3.ZERO)
	var v := (head_pos - _last_pos) / dt
	_last_pos = head_pos
	if v.length() > 60.0:            # teleport/omstart: ignorera
		v = _vel
	_vel = _vel.lerp(v, clampf(dt * 10.0, 0.0, 1.0))
	var wind := -(to_world.basis.inverse() * _vel)
	var strength := clampf(wind.length() / full_speed, 0.0, 1.0)
	var wind_dir := wind.normalized() if wind.length() > 0.01 else Vector3.ZERO

	for ci in _chains.size():
		var c: Array = _chains[ci]
		for k in c.size():
			var idx: int = c[k]
			var gp := skel.get_bone_global_pose(idx)
			var dir := gp.basis.y.normalized()
			var share := float(k + 1) / float(c.size())
			var phase := ci * 1.7 + k * 0.9
			var side := dir.cross(wind_dir if wind_dir != Vector3.ZERO else Vector3.UP).normalized()
			var flap := (sin(_time * (11.0 + ci) + phase) + 0.5 * sin(_time * 23.0 + phase * 2.3)) * flutter * strength
			var target := wind_dir * bend * strength * share + (side + Vector3.UP * 0.5) * flap * share
			var st: Array = _state[idx]
			var off: Vector3 = st[0]
			var vel: Vector3 = st[1]
			vel += ((target - off) * stiffness - vel * damping) * dt
			off += vel * dt
			_state[idx] = [off, vel]
			var new_dir := (dir + off).normalized()
			if new_dir.dot(dir) > 0.9999:
				continue
			var rot := Quaternion(dir, new_dir)
			var new_global := Transform3D(Basis(rot) * gp.basis, gp.origin)
			var parent := skel.get_bone_parent(idx)
			var parent_global := skel.get_bone_global_pose(parent) if parent >= 0 else Transform3D()
			var local := parent_global.affine_inverse() * new_global
			skel.set_bone_pose_rotation(idx, local.basis.get_rotation_quaternion())
