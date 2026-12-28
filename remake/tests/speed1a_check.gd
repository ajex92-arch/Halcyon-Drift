extends Node
## WHAT THIS IS: the check of the cheaper world pictures (a unit nobody sees is neither placed nor drawn, and what a player
## sees is as before): the painters of units (UnitVisual, the "Visual" node of each) and the asteroid patches.
##
## HOW IT WORKS: setup() builds one unit of each kind UnitVisual draws beside our mothership, lets the match run for half a
## second (so the fog has looked), then stops the match's ticks (World's physics), so nothing moves while the camera is put
## where each case wants it. A probe node runs after every other _process() and reports when the picture is laid out and
## drawn; every place is read then, in the SAME picture as the camera move. Cases: a1 a patch's rocks as one triangle list
## (drawing()); a2 a far unit and a fogged one rest; a3 the
## camera jumps onto resting units at four zooms; a4 a unit comes out of the fog; a5 the same in a pause; a6 a far
## mothership gets a move order and it ends; a7 over the icon line and back, never both pictures, never none; a8 the class
## marks' records; a9 the rounds as one list in draw order.
## A spectator (--all-ai) has no fog, so a2's fogged unit and a4 are left out there.
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --role=pilot --bot=input --no-admiral-ai --force-hud --seed=7 --test=speed1a_check
##   godot --headless --path remake --fixed-fps 60 -- --auto --all-ai --no-admiral-ai --force-hud --seed=7 --test=speed1a_check
##
## HOW TO READ THE OUTPUT: "FAIL speed1a <case>: <what>" for every check that does not hold, "REACHED ..." lines say what the
## cases met, and at the end "speed1a_check: N failures (M checks)".
##
## WHO USES IT: main.gd loads it for --test=speed1a_check.


## Runs after every other _process() of a frame and says when that picture is done (its drawings too).
class Probe extends Node:
	## The picture of this frame is done.
	signal done
	## Frames seen so far.
	var frames := 0

	## Run last in every frame, in a pause too.
	func _init() -> void:
		process_priority = 1000
		process_mode = Node.PROCESS_MODE_ALWAYS

	## Report after the drawings asked for so far; give up on a check that never ends.
	func _process(_dt: float) -> void:
		frames += 1
		if frames > 20000:
			print("FAIL speed1a timeout: the check did not end")
			print("speed1a_check: 1 failures (timeout)")
			get_tree().quit()
		_report.call_deferred()

	## Deferred from _process(), so it runs after the redraws queued in this frame.
	func _report() -> void:
		done.emit()


## Runs after the camera's own work and before the painters: when a jump is waiting, it asks ViewCull once (so the frame's
## first question is behind us) and then makes the jump, in the same picture.
class Jumper extends Node:
	## The waiting jump (none when not valid).
	var jump := Callable()

	## Between CameraRig (-100) and the painters (0).
	func _init() -> void:
		process_priority = -50
		process_mode = Node.PROCESS_MODE_ALWAYS

	## Ask, then jump.
	func _process(_dt: float) -> void:
		if jump.is_valid():
			ViewCull.near(get_viewport(), Vector2.ZERO, 0.0)
			jump.call()
			jump = Callable()


## The running match.
var world: World
## Makes a3's camera jumps after the picture's first ViewCull question.
var jumper: Jumper
## The match's camera.
var cam: CameraRig
## The node that says when a picture is done.
var probe: Probe
## How many checks ran.
var checks := 0
## How many of them failed.
var fails := 0
## The viewer's team (0 for a spectator) and whether the fog applies.
var team := 0
var fogged_view := false
## A spot beside our mothership, where the test units stand, and a far corner with none of them.
var home := Vector2.ZERO
var away := Vector2.ZERO
## One unit of each kind, by name.
var units := {}
## How many times each painter was drawn (its `draw` signal), by instance id.
var draws := {}


## main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w
	cam = w.camera
	process_mode = Node.PROCESS_MODE_ALWAYS
	Input.use_accumulated_input = false
	probe = Probe.new()
	add_child(probe)
	jumper = Jumper.new()
	add_child(jumper)
	_run()


## Count one check of case `case`; print `what` when it does not hold.
func _check(case: String, ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		fails += 1
		print("FAIL speed1a %s: %s" % [case, what])


## Wait until `n` pictures are done.
func _pictures(n: int = 1) -> void:
	for i in n:
		await probe.done


## Put the camera on `at`, showing `width` world units across, without its own easing.
func _look(at: Vector2, width: float) -> void:
	var z := get_viewport().get_visible_rect().size.x / width
	cam.set_process(false)
	cam.global_position = at
	cam.target_zoom = z
	cam.zoom = Vector2(z, z)


## The painter of unit `u`.
func _painter(u: Unit) -> UnitVisual:
	return u.get_node("Visual") as UnitVisual


## Count one drawing of the painter with instance id `id` (its `draw` signal).
func _count(id: int) -> void:
	draws[id] = int(draws.get(id, 0)) + 1


## The number of drawings of `p` since the last call.
func _drawn_since(p: UnitVisual) -> int:
	var n := int(draws.get(p.get_instance_id(), 0))
	draws[p.get_instance_id()] = 0
	return n


## What is wrong with the painter of `u` in this picture ("" when it is placed, upright and its body turned as the unit).
func _wrong(u: Unit) -> String:
	var p := _painter(u)
	var off := p.global_position.distance_to(CameraRig.pos(u))
	if off > 0.01:
		return "%.2f from the unit" % off
	if absf(wrapf(p.global_rotation, -PI, PI)) > 0.001:
		return "its picture is turned %.3f" % p.global_rotation
	var spin: Node2D = p.get("_spin")
	if spin != null and p.visible and absf(angle_difference(spin.rotation, CameraRig.rot(u))) > 0.001:
		return "its body is turned %.3f off" % angle_difference(spin.rotation, CameraRig.rot(u))
	return ""


## Make one unit of each kind near home (and pick the far corner), sturdy enough not to die.
func _build() -> void:
	var ms := world.mothership(team)
	var inward := (Vector2(MapLayout.W * 0.5, MapLayout.CY) - ms.global_position).normalized()
	home = ms.global_position + inward * 1100.0
	away = Vector2(MapLayout.W, MapLayout.H) if ms.global_position.x < MapLayout.W * 0.5 else Vector2(0.0, 0.0)
	var sp: WorldSpawner = world.spawner
	units["mothership"] = ms
	units["minion"] = sp.spawn_minion(team, "fighter", "top", home)
	var miner := sp.spawn_mining_drone(team, "")
	miner.global_position = home + Vector2(120.0, 0.0)
	units["mining drone"] = miner
	units["repair drone"] = sp.spawn_repair_drone(ms, team, home + Vector2(-120.0, 0.0), RepairDrone.MODE_LOGISTICS)
	units["ward"] = sp.spawn_ward(team, home + Vector2(0.0, 200.0))
	units["practice drone"] = sp.spawn_practice_drone("capital", home + Vector2(0.0, -500.0))
	units["bay"] = sp.spawn_bay(team, home + Vector2(300.0, 300.0))
	var near_node: ResourceNode = null
	for n: ResourceNode in world.nodes:
		if near_node == null or n.global_position.distance_to(ms.global_position) < near_node.global_position.distance_to(ms.global_position):
			near_node = n
	units["turret"] = sp.spawn_turret(team, near_node, 0, "pd", true)
	for ps: PostSite in world.defense_posts.sites:
		if ps.team == team:
			units["post"] = sp.spawn_post(ps, true)
			break
	var den := sp.spawn_derelict("speed1a", "carrier", home + Vector2(-300.0, -300.0))
	units["derelict"] = den
	units["snub"] = sp.spawn_snub(den)
	for u: Unit in units.values():
		u.hull_max = 1.0e9
		u.hull = 1.0e9
		var p := _painter(u)
		p.draw.connect(_count.bind(p.get_instance_id()))


## Set the scene, run the cases, print the summary and quit.
func _run() -> void:
	world.minion_director.next_wave = INF
	for i in 30:
		await get_tree().physics_frame
	team = maxi(world.viewer_team, 0)
	fogged_view = world.viewer_team >= 0 and not FogOff.is_on()
	_build()
	# The mouse in the middle, so the edge pan and the edge peek do nothing.
	var ev := InputEventMouseMotion.new()
	ev.position = get_viewport().get_final_transform() * (get_viewport().get_visible_rect().size * 0.5)
	ev.global_position = ev.position
	Input.parse_input_event(ev)
	_look(home, 2400.0)
	for i in 40:
		await get_tree().physics_frame
	world.set_physics_process(false)
	await _pictures(3)
	print("REACHED view: viewer_team=%d fog=%s units=%d" % [world.viewer_team, fogged_view, units.size()])
	_check("setup", units.size() == 11, "one unit of each kind (%d of 11)" % units.size())
	await _a1()
	await _a2()
	# A headless run draws on the simulation's own places: a3 to a5 use a test clock half way between two ticks.
	CameraRig.set_test_clock(1000000)
	CameraRig.mark_tick(20000.0)
	CameraRig.set_test_clock(1010000)
	CameraRig.advance()
	print("REACHED test clock: alpha=%.2f" % CameraRig.alpha())
	_check("setup", CameraRig.alpha() > 0.0 and CameraRig.alpha() < 1.0, "the pose is between two ticks")
	await _a3()
	if fogged_view:
		await _a4()
	await _a5()
	CameraRig.set_test_clock(-1)
	await _a6()
	await _a7()
	await _a8()
	await _a9()
	print("speed1a_check: %d failures (%d checks)" % [fails, checks])
	get_tree().quit()


## What is wrong with the rock lists `steps` of patch `members` ("" when they hold every live rock in order, each as its
## corners in its fill colour and then its soft edge, its triangles inside its own points and covering its outline, and
## nothing else). The destroyed rocks of `emptied` are still in the list: their triangles must be empty.
func _rocks_wrong(members: PackedInt32Array, steps: Array, emptied: Array = []) -> String:
	var field := world.asteroids
	var s := 0
	var v := 0
	var t := 0
	for i in members:
		if field.alive[i] == 0 and not emptied.has(i):
			continue
		if s >= steps.size():
			return "rock %d is missing" % i
		var step: Dictionary = steps[s]
		if step.has("rock"):
			if v != 0 or int(step["rock"]) != i:
				return "rock %d: the old way is out of order" % i
			s += 1
			continue
		var at: PackedVector2Array = step["at"]
		var cols: PackedColorArray = step["cols"]
		var poly: PackedVector2Array = field.outline[i]
		var n := poly.size()
		if v + n * 5 > at.size():
			return "rock %d: the list is short" % i
		var idx: PackedInt32Array = step["idx"]
		var inner := 3 * (n - 2)
		if t + inner + 18 * n > idx.size():
			return "rock %d: the index list is short" % i
		if emptied.has(i):
			for k in range(t, t + inner + 18 * n, 3):
				if idx[k] != idx[k + 1] or idx[k] != idx[k + 2] or idx[k] >= at.size():
					return "rock %d: a triangle of the destroyed rock is left" % i
		else:
			var area := 0.0
			for k in range(t, t + inner, 3):
				for j in 3:
					if idx[k + j] < v or idx[k + j] >= v + n:
						return "rock %d: a fill triangle leaves its corners" % i
				area += absf((at[idx[k + 1]] - at[idx[k]]).cross(at[idx[k + 2]] - at[idx[k]])) * 0.5
			var whole := 0.0
			for k in n:
				whole += poly[k].cross(poly[(k + 1) % n])
			whole = absf(whole) * 0.5
			if absf(area - whole) > maxf(1.0, whole * 0.002):
				return "rock %d: the fill covers %.0f of %.0f" % [i, area, whole]
			for k in range(t + inner, t + inner + 18 * n):
				if idx[k] < v + n or idx[k] >= v + n * 5:
					return "rock %d: an edge triangle leaves its edge points" % i
		var fill := Palette.ROCK_A.lerp(Palette.ROCK_B, field.shade[i])
		if field.node_rock[i] == 1:
			fill = fill.lerp(Palette.ORE_ROCK, 0.25)
		for k in n:
			var corner := field.pos[i] + poly[k]
			if at[v + k] != corner or not cols[v + k].is_equal_approx(fill):
				return "rock %d: fill corner %d" % [i, k]
			var q := v + n + k * 4
			if ((at[q + 1] + at[q + 2]) * 0.5).distance_to(corner) > 0.01 or at[q + 1].distance_to(at[q + 2]) < 3.9:
				return "rock %d: edge corner %d" % [i, k]
			if cols[q].a != 0.0 or cols[q + 3].a != 0.0 or not cols[q + 1].is_equal_approx(Palette.ROCK_EDGE):
				return "rock %d: edge colours at corner %d" % [i, k]
			# The clear border lies 3.25 to either side of the outline.
			var normal := (poly[(k + 1) % n] - poly[k]).normalized().orthogonal()
			var one := (at[q] - corner).dot(normal)
			var other := (at[q + 3] - corner).dot(normal)
			if absf(absf(one) - 3.25) > 0.02 or absf(one + other) > 0.02:
				return "rock %d: the border at corner %d is %.2f and %.2f off" % [i, k, one, other]
		v += n * 5
		t += inner + 18 * n
		if v == at.size():
			if t != (step["idx"] as PackedInt32Array).size():
				return "rock %d: index numbers left over" % i
			s += 1
			v = 0
			t = 0
	if s != steps.size():
		return "the lists hold more than the live rocks"
	return ""


## The number of points in the triangle lists of `steps`.
func _points(steps: Array) -> int:
	var n := 0
	for step: Dictionary in steps:
		if step.has("at"):
			n += (step["at"] as PackedVector2Array).size()
	return n


## A patch of rocks goes out as one list: every live rock, none that was destroyed, a grown one with its new corners, a
## shape that crosses itself the old way. It also times 20 patches' drawing.
func _a1() -> void:
	var field := world.asteroids
	var all: Array = field.chunks.values()
	all.sort_custom(func(a: AsteroidFieldChunk, b: AsteroidFieldChunk) -> bool: return a.members.size() > b.members.size())
	var twenty := all.slice(0, 20)
	var chunk: Node2D = all[0]
	var members: PackedInt32Array = all[0].members
	var spent: Array = []
	for rep in 9:
		var t := [0, 0]
		(func() -> void: t[0] = Time.get_ticks_usec()).call_deferred()
		for c: Node2D in twenty:
			# Built anew where the patch keeps its list.
			if c.has_method("remake"):
				c.call("remake")
			else:
				c.queue_redraw()
		(func() -> void: t[1] = Time.get_ticks_usec()).call_deferred()
		await _pictures(2)
		spent.append(float(t[1] - t[0]) / 1000.0)
	spent.sort()
	print("REACHED a1 timing: %d patches drawn in %.2f ms (median of 9)" % [twenty.size(), spent[4]])
	_check("a1", chunk.has_method("drawing"), "the patch gives its rocks as a list")
	if not chunk.has_method("drawing"):
		return
	var wrong := ""
	var old := 0
	for c: Node2D in all:
		var steps: Array = c.call("drawing")
		var bad := _rocks_wrong((c as AsteroidFieldChunk).members, steps)
		if bad != "" and wrong == "":
			wrong = bad
		for step: Dictionary in steps:
			if step.has("rock"):
				old += 1
	print("REACHED a1: %d patches, %d rocks, %d drawn the old way" % [all.size(), field.pos.size(), old])
	_check("a1", wrong == "", "all live rocks of every patch: %s" % wrong)
	var picked: Array = []
	for i in members:
		if field.alive[i] == 1 and field.node_rock[i] == 0:
			picked.append(i)
	_check("a1", picked.size() >= 3, "three rocks of a patch to work on (%d)" % picked.size())
	if picked.size() < 3:
		return
	var gone: int = picked[0]
	# Destroying a rock empties its triangles in the kept list; the picture after it sends the same list.
	var before := _points(chunk.get("_kept"))
	field.destroy(gone)
	var bad_now := _rocks_wrong(members, chunk.get("_kept"), [gone])
	await _pictures(2)
	var after := _points(chunk.get("_kept"))
	var bad_after := _rocks_wrong(members, chunk.get("_kept"), [gone])
	_check("a1", before > 0 and after == before and bad_now == "" and bad_after == "", "a destroyed rock's triangles are empty, the list not built anew (%d and %d points) %s %s" % [before, after, bad_now, bad_after])
	var fresh := _rocks_wrong(members, chunk.call("drawing"))
	_check("a1", fresh == "", "none of a destroyed rock in a list built anew %s" % fresh)
	var grown: int = picked[1]
	var corner_before: Vector2 = field.outline[grown][0]
	field._resize(grown, field.rad[grown] * 1.25)
	chunk.call("remake")
	await _pictures(2)
	var steps: Array = chunk.get("_kept")
	_check("a1", field.outline[grown][0] != corner_before and _rocks_wrong(members, steps) == "", "a grown rock has its new corners in the kept list %s" % _rocks_wrong(members, steps))
	var crossed: int = picked[2]
	var shape: PackedVector2Array = field.outline[crossed]
	field.outline[crossed] = PackedVector2Array([Vector2(-60, -40), Vector2(60, 40), Vector2(60, -40), Vector2(-20, 50)])
	steps = chunk.call("drawing")
	var found := false
	for step: Dictionary in steps:
		if step.has("rock") and int(step["rock"]) == crossed:
			found = true
	_check("a1", found and _rocks_wrong(members, steps) == "", "a shape that crosses itself takes the old way (found=%s) %s" % [found, _rocks_wrong(members, steps)])
	field.outline[crossed] = shape


## A far unit of ours and a fogged enemy one are left alone: what is written into their painters stays.
func _a2() -> void:
	var enemy := Rules.enemy_of(team)
	var at := world.mothership(enemy).global_position
	var hidden := world.spawner.spawn_minion(enemy, "fighter", "top", at + Vector2(0.0, 500.0))
	hidden.hull_max = 1.0e9
	hidden.hull = 1.0e9
	units["enemy minion"] = hidden
	world.set_physics_process(true)
	for i in 24:
		await get_tree().physics_frame
	world.set_physics_process(false)
	var far: Unit = units["mining drone"]
	_look(hidden.global_position, 2400.0)
	await _pictures(3)
	var list: Array = [["far", far]]
	if fogged_view:
		print("REACHED a2 fogged: unit.visible=%s" % hidden.visible)
		_check("a2", not hidden.visible, "the enemy minion is hidden by the fog")
		list.append(["fogged", hidden])
	for e: Array in list:
		_painter(e[1]).position = Vector2(7.0, 7.0)
	await _pictures(2)
	for e: Array in list:
		var p := _painter(e[1])
		_check("a2", p.position == Vector2(7.0, 7.0), "the %s unit's painter is left alone (it is at %s)" % [e[0], p.position])


## Give `u` a last-tick pose a little behind, so a picture placed from the simulation's own numbers would be wrong.
func _between(u: Unit) -> void:
	u.prev_pos = u.global_position - Vector2(8.0, 0.0)
	u.prev_rot = u.rotation - 0.2


## The camera jumps onto units that rested, after the picture's first ViewCull question: right place, upright, the body
## turned as the unit, in that same picture.
func _a3() -> void:
	var rested := 0
	var by_kind := {}
	var jumps := 0
	for width: float in [1100.0, 5200.0, 15900.0, MapLayout.W * 1.1]:
		for name: String in units:
			if name == "enemy minion":
				continue
			var u: Unit = units[name]
			_look(away, 1100.0)
			await _pictures(2)
			u.rotation = wrapf(u.rotation + 1.0, -PI, PI)
			_between(u)
			await _pictures(1)
			if absf(wrapf(_painter(u).global_rotation, -PI, PI)) > 0.5:
				rested += 1
				by_kind[name] = int(by_kind.get(name, 0)) + 1
			jumps += 1
			jumper.jump = _look.bind(u.global_position, width)
			await _pictures(1)
			var bad := _wrong(u)
			_check("a3", bad == "", "%s at %.0f across: %s" % [name, width, bad])
	print("REACHED a3: %d of %d jumps met a resting picture" % [rested, jumps])
	for name: String in units:
		if name != "enemy minion":
			_check("a3", int(by_kind.get(name, 0)) == 4, "the %s rested before each of the 4 jumps (%d)" % [name, int(by_kind.get(name, 0))])


## A unit that comes out of the fog is right in the picture it shows in.
func _a4() -> void:
	var hidden: Unit = units["enemy minion"]
	_look(hidden.global_position, 2400.0)
	await _pictures(2)
	hidden.rotation = wrapf(hidden.rotation + 1.0, -PI, PI)
	var eye: Unit = units["mining drone"]
	eye.global_position = hidden.global_position + Vector2(200.0, 0.0)
	world.set_physics_process(true)
	var shown := false
	for i in 90:
		await _pictures(1)
		if hidden.visible:
			shown = true
			var bad := _wrong(hidden)
			_check("a4", bad == "", "the unit out of the fog: %s" % bad)
			break
	world.set_physics_process(false)
	print("REACHED a4: came out of the fog=%s" % shown)
	_check("a4", shown, "the enemy minion came out of the fog")
	eye.global_position = home + Vector2(120.0, 0.0)


## In a pause: turn a resting unit, pause, pan to it and zoom with the camera's own work: right all the same.
func _a5() -> void:
	for name: String in ["minion", "mining drone", "ward", "turret", "derelict", "mothership"]:
		var u: Unit = units[name]
		_look(away, 1100.0)
		await _pictures(2)
		u.rotation = wrapf(u.rotation + 1.0, -PI, PI)
		_between(u)
		await _pictures(1)
		get_tree().paused = true
		cam.free = true
		cam.set_process(true)
		cam._free_pos = u.global_position
		cam.global_position = u.global_position
		await _pictures(3)
		var bad := _wrong(u)
		_check("a5", bad == "", "%s, paused, panned to: %s" % [name, bad])
		var z := cam.zoom_limits()
		cam.target_zoom = lerpf(z.x, z.y, 0.5)
		cam.zoom = Vector2(cam.target_zoom, cam.target_zoom)
		await _pictures(3)
		bad = _wrong(u)
		_check("a5", bad == "", "%s, paused, zoomed: %s" % [name, bad])
		get_tree().paused = false
	# A window of another size in a pause (its signal; the camera does not move).
	var m: Unit = units["minion"]
	_look(away, 1100.0)
	await _pictures(2)
	m.rotation = wrapf(m.rotation + 1.0, -PI, PI)
	await _pictures(1)
	get_tree().paused = true
	get_viewport().size_changed.emit()
	await _pictures(2)
	var wrong := _wrong(m)
	_check("a5", wrong == "", "a resized window in a pause: %s" % wrong)
	get_tree().paused = false


## A far mothership with no order rests; an order draws it in the next picture; its end draws it once more, without the line.
func _a6() -> void:
	var ms := units["mothership"] as Mothership
	var p := _painter(ms)
	ms.move_target = Vector2.INF
	_look(away, 1100.0)
	await _pictures(3)
	_drawn_since(p)
	await _pictures(10)
	var n := _drawn_since(p)
	_check("a6", n == 0, "a far mothership with no order rests (%d drawings in 10 pictures)" % n)
	# A shot fired while it rests is seen then, not when it comes into view (GunKick).
	var guns: GunKick = p.get("_kicks")
	if not CinderPaint.alien(ms.team):
		ms.mounts[0].cd += 1.0
		await _pictures(1)
		var age: float = guns.ages[0] if guns.ages.size() > 0 else -1.0
		print("REACHED a6 guns: %d mounts, age of the shot %.2f" % [ms.mounts.size(), age])
		_check("a6", age == 0.0, "a resting mothership still watches its guns (age %.2f)" % age)
	ms.move_target = ms.global_position + Vector2(3000.0, 0.0)
	await _pictures(1)
	n = _drawn_since(p)
	_check("a6", n == 1 and p.get("_line_drawn") == true, "a new order draws it in the next picture, with its line (%d drawings)" % n)
	await _pictures(3)
	_drawn_since(p)
	ms.move_target = Vector2.INF
	await _pictures(10)
	n = _drawn_since(p)
	_check("a6", n == 1 and p.get("_line_drawn") == false, "the order's end draws it exactly once more, without the line (%d drawings)" % n)


## The class marks' records are those the walk over every unit gave: our ships in view, in World's order, each with its
## class's levels; with no level anywhere there are none.
func _a8() -> void:
	var hud := get_tree().root.find_child("Hud", true, false) as Hud
	if hud == null or hud.overlay == null or hud.overlay.marks == null:
		_check("a8", false, "the marks layer exists (use --force-hud)")
		return
	var marks: MarksLayer = hud.overlay.marks
	var ts: TeamState = world.teams[world.human_team]
	ts.production.spawn_now("scout", 2)
	world.set_physics_process(true)
	for i in 6:
		await get_tree().physics_frame
	world.set_physics_process(false)
	await _pictures(1)
	var armor := ts.armor.duplicate()
	var drive := ts.drive.duplicate()
	for tier: String in Tech.TIERS:
		ts.armor[tier] = 1
		ts.drive[tier] = 2
	marks._zoom = 1.0
	marks._snapshot()
	var want: Array = []
	for u: Unit in world.units:
		if u == null or not is_instance_valid(u) or u.kind != Unit.K_SHIP or u.team != world.human_team or not u.alive or not u.visible:
			continue
		var ship := u as Ship
		if u.radius * marks._zoom < MarksLayer.MARK_MIN_RADIUS_PX:
			continue
		var c := MarksLayer.counts(ts, Tech.TIERS[u.size_class])
		var length := float(ship.def["length"]) if ship.def.has("length") else u.radius * 2.0
		want.append([CameraRig.pos(u).x, CameraRig.pos(u).y, CameraRig.rot(ship), maxf(length * marks._zoom, ShipVisual.MIN_PX) * 0.5 + MarksLayer.PAD_PX, c.x, c.y, u.uid])
	print("REACHED a8: %d ships in the world, %d records" % [world.ships.size(), want.size()])
	_check("a8", not want.is_empty() and marks.records() == want, "the records are those of the old walk (%d against %d)" % [marks.records().size(), want.size()])
	ts.armor.clear()
	ts.drive.clear()
	marks._snapshot()
	_check("a8", marks.records().is_empty(), "no level anywhere, no records")
	ts.armor.merge(armor)
	ts.drive.merge(drive)


## The shapes round `i` of `proj` puts into the list at `px` 1, in order, each [points, colour]: a line is 6 points, a disc
## 192, a dart 9, a barbed head 15 and its hollow 3 (three points a triangle).
func _round_shapes(proj: Projectiles, i: int) -> Array:
	var t := proj.team[i]
	var k := proj.kind[i]
	var dim := ProjectilesDraw.round_alpha(proj.src_minion[i])
	var col := Palette.bolt(t)
	if dim < 1.0:
		col = Palette.with_alpha(col, dim)
	if k == Rules.W_TORP:
		var armed := proj.armed(i)
		var hull := col if armed else Palette.with_alpha(col, ProjectilesDraw.COLD_ALPHA)
		var torp: Array = [[6, Palette.with_alpha(col, 0.3)], [9, hull]] if armed else [[9, hull]]
		if t == Rules.CINDER:
			torp.append([9, Palette.VOID])
		elif t == Rules.HALCYON:
			torp.append([192, hull])
		torp.append([6, Palette.with_alpha(col, 0.85 if armed else ProjectilesDraw.COLD_ALPHA)])
		if armed:
			torp.append([192, col.lerp(Color.WHITE, 0.6)])
		return torp
	var line := Palette.with_alpha(col, 0.9 * dim) if k == Rules.W_FLAK else col
	if t == Rules.HALCYON:
		return [[6, line], [192, col]]
	if t != Rules.CINDER:
		return [[6, line]]
	var size := ProjectilesDraw.minion_size(proj.src_minion[i])
	var big_r := ProjectilesDraw.head_radius(k, proj.radius[i], 1.0, size)
	var h := ProjectilesDraw.barb_half(big_r, ProjectilesDraw.tail(k, big_r, size).y)
	return [[15, col], [3, Palette.VOID]] if 2.0 * h >= 5.0 else [[15, col]]


## The rounds of a picture go into one list, in draw order: 60 rounds of all kinds and teams (and whatever else flies).
func _a9() -> void:
	var script: GDScript = load("res://scripts/world/projectiles_draw.gd")
	var there := false
	for m: Dictionary in script.get_script_method_list():
		there = there or m["name"] == "gather_rounds"
	_check("a9", there, "the rounds are gathered into one list")
	if not there:
		return
	var proj := world.projectiles
	var at := world.mothership(team).global_position
	var kinds: Array = [Rules.W_BOLT, Rules.W_PD, Rules.W_FLAK, Rules.W_SHELL, Rules.W_TORP]
	var teams: Array = [Rules.HALCYON, Rules.CINDER, Rules.NEUTRAL]
	for n in 60:
		var slot := proj.spawn(at + Vector2(500.0 * (n % 10), 500.0 * (n / 10)), Vector2.from_angle(float(n)) * 400.0, 5.0, 1.0, kinds[n % 5], {}, null, null)
		proj.team[slot] = teams[n % 3]
		proj.src_minion[slot] = 1 if n % 7 == 0 else 0
		proj.arm_left[slot] = 1.0 if n % 4 == 0 else 0.0
	var viewer := proj.viewer_team
	proj.viewer_team = -1
	script.set("_at", PackedVector2Array())
	script.set("_cols", PackedColorArray())
	script.call("gather_rounds", proj, Rect2(-1.0e7, -1.0e7, 2.0e7, 2.0e7), 1.0)
	var pts: PackedVector2Array = script.get("_at")
	var cols: PackedColorArray = script.get("_cols")
	var v := 0
	var wrong := ""
	var seen := {}
	var order := ProjectilesDraw.draw_order(proj)
	for i in order:
		seen[[proj.kind[i], proj.team[i]]] = true
		var shapes := _round_shapes(proj, i)
		for s in shapes.size():
			var n: int = shapes[s][0]
			var want: Color = shapes[s][1]
			if wrong != "" or v + n > pts.size():
				wrong = wrong if wrong != "" else "the list ends early at round %d" % i
				break
			if not cols[v].is_equal_approx(want) or not cols[v + n - 1].is_equal_approx(want):
				wrong = "shape %d of round %d (kind %d, team %d) is %s, not %s" % [s, i, proj.kind[i], proj.team[i], cols[v], want]
			for k in n:
				if pts[v + k].distance_to(proj.pos[i]) > 100.0:
					wrong = "point %d of round %d is elsewhere (out of draw order)" % [k, i]
			v += n
	print("REACHED a9: %d rounds, %d points, %d kind-and-team pairs" % [order.size(), pts.size(), seen.size()])
	_check("a9", wrong == "" and v == pts.size() and cols.size() == pts.size() and order.size() >= 60 and seen.size() >= 15, "each shape in draw order, in its colour: %s (%d points, %d expected)" % [wrong, pts.size(), v])
	proj.viewer_team = viewer
	script.set("_at", PackedVector2Array())
	script.set("_cols", PackedColorArray())
	proj.queue_redraw()
	await _pictures(2)
	_check("a9", (script.get("_at") as PackedVector2Array).is_empty(), "a drawing sends the whole list")


## Never both pictures (the painter's and the icon layer's), never none: running and paused, also a minion born meanwhile.
func _a7() -> void:
	var hud := get_tree().root.find_child("Hud", true, false) as Hud
	var there := hud != null and hud.overlay != null and hud.overlay.icons != null
	print("REACHED a7: icon layer there=%s" % there)
	_check("a7", there, "the icon layer exists (use --force-hud)")
	if not there:
		return
	IconLayer.set_line(RtsUiCalls.ICON_VIEW_W, false)
	var m: Unit = units["minion"]
	_look(m.global_position, 5200.0)
	await _pictures(3)
	_check("a7", not IconLayer.active and _painter(m).visible and _wrong(m) == "", "under the line: the minion's own picture")
	# Icons on, over the left end of the map; a minion born far to the right is out of sight.
	var left := Vector2(2000.0, MapLayout.CY)
	var born_at := Vector2(minf(MapLayout.W - 500.0, left.x + 17000.0 * 0.5 + 4000.0), MapLayout.CY)
	_look(left, 17000.0)
	await _pictures(3)
	_check("a7", IconLayer.active and not _painter(m).visible, "past the line: the icon layer has the minion")
	for paused: bool in [false, true]:
		var how := "paused" if paused else "running"
		_look(left, 17000.0)
		await _pictures(3)
		var born := world.spawner.spawn_minion(team, "fighter", "top", born_at)
		born.rotation = 1.0
		await _pictures(3)
		var p := _painter(born)
		print("REACHED a7 %s: born out of sight, resting=%s" % [how, absf(p.rotation) < 0.001])
		get_tree().paused = paused
		# The camera's own call for a paused view that moved.
		_look(born_at, 17000.0)
		cam._redraw_if_paused()
		await _pictures(3)
		_check("a7", IconLayer.active and not p.visible, "%s, past the line, a minion born meanwhile: not both pictures" % how)
		_look(born_at, 5200.0)
		cam._redraw_if_paused()
		await _pictures(3)
		var bad := _wrong(born)
		_check("a7", not IconLayer.active and p.visible and bad == "", "%s, back under the line: its own picture (visible=%s %s)" % [how, p.visible, bad])
		_look(born_at, 17000.0)
		cam._redraw_if_paused()
		await _pictures(3)
		_check("a7", IconLayer.active and not p.visible, "%s, over the line again: not both pictures" % how)
		get_tree().paused = false
		_look(born_at, 5200.0)
		await _pictures(3)
