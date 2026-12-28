extends Node
## WHAT THIS IS: the check of WIDE1's change W3, its first kinds: past the icon line (the whole map in view) a lane tower's
## and a defense post's own picture (UnitVisual, the "Visual" node of each) is asked for only when what it shows has
## changed; on the near side of the line every frame, as before; every other kind of unit every frame, as before.
##
## HOW IT WORKS: setup() builds one unit of each kind UnitVisual draws beside our mothership, lets the match run for half a
## second, then stops the match's ticks, so nothing changes but what a case writes. A probe node runs after every other
## _process() and reports when the picture is drawn; the drawings are counted by each painter's `draw` signal. A case writes
## one change into a unit between two pictures and asks that the very next one draws it. Cases: w1 an idle tower and post;
## w2 what changes in each; w3 a wheel step; w4 over the line and back; w5 back in sight; w6 a pause; w7 the time the
## question takes (printed); w8 every other kind is drawn every frame.
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --all-ai --no-admiral-ai --force-hud --seed=7 --test=wide3_check
##
## HOW TO READ THE OUTPUT: "FAIL wide3 <case>: <what>" for every check that does not hold, "REACHED ..." lines say what the
## cases met, and at the end "wide3_check: N failures (M checks)".
##
## WHO USES IT: main.gd loads it for --test=wide3_check.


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
			print("FAIL wide3 timeout: the check did not end")
			print("wide3_check: 1 failures (timeout)")
			get_tree().quit()
		_report.call_deferred()

	## Deferred from _process(), so it runs after the redraws queued in this frame.
	func _report() -> void:
		done.emit()


## The running match.
var world: World
## The match's camera.
var cam: CameraRig
## The node that says when a picture is done.
var probe: Probe
## How many checks ran.
var checks := 0
## How many of them failed.
var fails := 0
## A spot beside our mothership, where the test units stand.
var home := Vector2.ZERO
## One unit of each kind, by name.
var units := {}
## How many times each painter was drawn (its `draw` signal), by instance id.
var draws := {}
## The seconds since the tower's gun last fired at the tower's last drawing.
var shot_age := 0.0


## main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w
	cam = w.camera
	process_mode = Node.PROCESS_MODE_ALWAYS
	Input.use_accumulated_input = false
	probe = Probe.new()
	add_child(probe)
	_run()


## Count one check of case `case`; print `what` when it does not hold.
func _check(case: String, ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		fails += 1
		print("FAIL wide3 %s: %s" % [case, what])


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


## The whole map in view.
func _whole() -> void:
	_look(Vector2(MapLayout.W * 0.5, MapLayout.CY), MapLayout.W * 1.1)


## The near side of the icon line, over the unit named `name` (one far from the view rests and is not drawn at all).
func _near(name: String = "turret") -> void:
	_look((units[name] as Unit).global_position, 6000.0)


## The painter of the unit named `name`.
func _painter(name: String) -> UnitVisual:
	return (units[name] as Unit).get_node("Visual") as UnitVisual


## Count one drawing of the painter with instance id `id`; for the tower's also note how old its gun's shot is.
func _count(id: int) -> void:
	draws[id] = int(draws.get(id, 0)) + 1
	if id == _painter("turret").get_instance_id():
		var ages: PackedFloat64Array = (_painter("turret").get("_kicks") as GunKick).ages
		shot_age = ages[0] if ages.size() > 0 else GunKick.NEVER


## The number of drawings of `name`'s painter since the last call.
func _drawn_since(name: String) -> int:
	var id := _painter(name).get_instance_id()
	var n := int(draws.get(id, 0))
	draws[id] = 0
	return n


## The drawings of `name`'s painter over `n` pictures, `each` (when given) called before every one of them.
func _over(name: String, n: int, each: Callable = Callable()) -> int:
	_drawn_since(name)
	for i in n:
		if each.is_valid():
			each.call()
		await _pictures(1)
	return _drawn_since(name)


## A quiet unit is left alone; `change` is written into it; the very next picture draws it.
func _next(name: String, what: String, change: Callable) -> void:
	await _pictures(3)
	var before: int = await _over(name, 3)
	var after: int = await _over(name, 1, change)
	_check("w2", before == 0 and after == 1, "%s %s: quiet before (%d drawings in 3), drawn in the next picture (%d)" % [name, what, before, after])


## Make one unit of each kind near home, sturdy enough not to die.
func _build() -> void:
	var team := 0
	var ms := world.mothership(team)
	var inward := (Vector2(MapLayout.W * 0.5, MapLayout.CY) - ms.global_position).normalized()
	home = ms.global_position + inward * 1100.0
	var sp: WorldSpawner = world.spawner
	units["mothership"] = ms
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
	var carrier := sp.spawn_derelict("wide3", "carrier", home + Vector2(-300.0, -300.0))
	units["carrier"] = carrier
	units["raider"] = sp.spawn_derelict("wide3b", "gunship", home + Vector2(300.0, -300.0))
	units["snub"] = sp.spawn_snub(carrier)
	for name: String in units:
		var u: Unit = units[name]
		u.hull_max = 1.0e6
		u.hull = 1.0e6
		var p := _painter(name)
		p.draw.connect(_count.bind(p.get_instance_id()))


## Set the scene, run the cases, print the summary and quit.
func _run() -> void:
	world.minion_director.next_wave = INF
	for i in 30:
		await get_tree().physics_frame
	_build()
	_look(home, 6000.0)
	for i in 40:
		await get_tree().physics_frame
	world.set_physics_process(false)
	for u: Unit in units.values():
		u.flash = 0.0
		u.prev_pos = u.global_position
		u.prev_rot = u.rotation
	var t := units["turret"] as Turret
	t.target = null
	t.build_left = 0.0
	(units["post"] as DefensePost).build_left = 0.0
	await _rest_guns()
	_check("setup", units.size() == 11, "one unit of each kind (%d of 11)" % units.size())
	_whole()
	await _pictures(6)
	print("REACHED view: icon layer past its line=%s, units=%d, tower guns=%d, tower shields=%s" % [IconLayer.active, units.size(), t.mounts.size(), t.shields != null])
	_check("setup", IconLayer.active, "the whole map is past the icon line (use --force-hud)")
	await _w1()
	await _w2_tower()
	await _w2_post()
	await _w3()
	await _w4()
	await _w5()
	await _w6()
	await _w7()
	await _w8()
	print("wide3_check: %d failures (%d checks)" % [fails, checks])
	get_tree().quit()


## Let every gun come home: the painters start over after a long gap (GunKick).
func _rest_guns() -> void:
	world.time += 1.0
	await _pictures(3)


## An idle tower and post: at most 3 drawings in 120 pictures with the whole map in view, one a picture on the near side.
func _w1() -> void:
	for name: String in ["turret", "post"]:
		var far: int = await _over(name, 120)
		print("REACHED w1: idle %s drawn %d times in 120 pictures, whole map" % [name, far])
		_check("w1", far <= 3, "an idle %s, whole map: %d drawings in 120 pictures" % [name, far])
		_near(name)
		await _pictures(2)
		var close: int = await _over(name, 120)
		_check("w1", close == 120, "an idle %s, 6,000 across: %d drawings in 120 pictures" % [name, close])
		_whole()
		await _pictures(3)


## What changes in a tower's picture.
func _w2_tower() -> void:
	var t := units["turret"] as Turret
	var gun: WeaponMount = t.mounts[0]
	await _next("turret", "gun turned", func() -> void: gun.angle += 0.06)
	await _next("turret", "gun turned a little", func() -> void: gun.angle += 0.01)
	# A shot: every picture while the head is back, then one of the resting gun, then none.
	await _next("turret", "fires", func() -> void: gun.cd += 1.0)
	await _rest_guns()
	var slide: float = GunKick.TURRET.get(TurretPaint.class_of(gun), {}).get("time", 0.0)
	gun.cd += 1.0
	var tick := func() -> void: world.time += 1.0 / 60.0
	var all: int = await _over("turret", 40, tick)
	var at_end := shot_age
	var after: int = await _over("turret", 20, tick)
	var want := int(ceil(slide * 60.0)) + 1
	print("REACHED w2 kick: a slide of %.2f s drew %d pictures (about %d), the last at age %.3f, then %d in 20" % [slide, all, want, at_end, after])
	_check("w2", slide > 0.0 and absi(all - want) <= 1 and after == 0, "a kicking gun is drawn until it is home, then not (%d drawings, about %d, then %d)" % [all, want, after])
	_check("w2", at_end >= slide, "the last drawing is of the gun at rest (age %.3f of %.2f)" % [at_end, slide])
	await _rest_guns()
	await _next("turret", "has a target", func() -> void: t.target = units["ward"])
	var live: int = await _over("turret", 12)
	_check("w2", live == 12, "a tower with a living target is drawn every picture (%d of 12)" % live)
	var lost: int = await _over("turret", 1, func() -> void: t.target = null)
	var quiet: int = await _over("turret", 6)
	_check("w2", lost == 1 and quiet == 0, "the target gone: drawn once more (%d), then left alone (%d in 6)" % [lost, quiet])
	await _next("turret", "is hit", func() -> void: t.flash = 0.2)
	await _next("turret", "stops flashing", func() -> void: t.flash = 0.0)
	await _next("turret", "has lost hull", func() -> void: t.hull = t.hull_max * 0.5)
	await _next("turret", "has lost a little more", func() -> void: t.hull -= t.hull_max * 0.001)
	if t.shields != null:
		await _next("turret", "has lost shield", func() -> void: t.shields.values[0] *= 0.5)
	await _next("turret", "is being built", func() -> void: t.build_left = 5.0)
	var same: int = await _over("turret", 1, func() -> void: t.build_left = 4.5)
	_check("w2", same == 0, "the same whole second of building is not drawn again (%d)" % same)
	await _next("turret", "counts a second down", func() -> void: t.build_left = 3.5)
	await _next("turret", "is finished", func() -> void: t.build_left = 0.0)


## What changes in a post's picture.
func _w2_post() -> void:
	var post := units["post"] as DefensePost
	await _next("post", "is being rebuilt", func() -> void: post.build_left = 5.0)
	var same: int = await _over("post", 1, func() -> void: post.build_left = 4.5)
	_check("w2", same == 0, "the same whole second of rebuilding is not drawn again (%d)" % same)
	await _next("post", "counts a second down", func() -> void: post.build_left = 3.5)
	await _next("post", "is finished", func() -> void: post.build_left = 0.0)
	await _next("post", "has lost hull", func() -> void: post.hull = post.hull_max * 0.5)
	await _next("post", "is hit", func() -> void: post.flash = 0.2)
	await _next("post", "stops flashing", func() -> void: post.flash = 0.0)


## One wheel step of 3 percent (the zoom set directly: the camera's own easing makes under 2 percent in its first frame).
func _w3() -> void:
	await _pictures(4)
	for name: String in ["turret", "post"]:
		_drawn_since(name)
	var z := cam.zoom.x * 1.03
	cam.target_zoom = z
	cam.zoom = Vector2(z, z)
	await _pictures(1)
	for name: String in ["turret", "post"]:
		var n := _drawn_since(name)
		_check("w3", n == 1 and IconLayer.active, "a wheel step of 3 percent: the %s drawn in the next picture (%d)" % [name, n])
		var still: int = await _over(name, 10)
		_check("w3", still == 0, "and then the %s is left alone (%d drawings in 10)" % [name, still])
	# A step under DrawCache.ZOOM_TOL (2 percent): the widths of the picture still change, so it is drawn anew.
	for name: String in ["turret", "post"]:
		_drawn_since(name)
	z = cam.zoom.x * 1.01
	cam.target_zoom = z
	cam.zoom = Vector2(z, z)
	await _pictures(1)
	for name: String in ["turret", "post"]:
		var n := _drawn_since(name)
		_check("w3", n == 1 and IconLayer.active, "a zoom step of 1 percent: the %s drawn in the next picture (%d)" % [name, n])
	_whole()
	await _pictures(4)


## Over the line and back within 5 frames: the near picture again, and the far one is asked for anew.
func _w4() -> void:
	_near()
	await _pictures(3)
	_whole()
	await _pictures(2)
	_near()
	await _pictures(1)
	var close: int = await _over("turret", 10)
	_check("w4", not IconLayer.active and close == 10, "back under the line: drawn every picture (%d of 10)" % close)
	_whole()
	var first: int = await _over("turret", 3)
	_check("w4", IconLayer.active and first >= 1 and first <= 2, "past the line again: drawn anew (%d drawings in 3)" % first)


## A unit just back in sight is drawn in that picture.
func _w5() -> void:
	for name: String in ["turret", "post"]:
		var u: Unit = units[name]
		await _pictures(4)
		u.visible = false
		await _pictures(3)
		var back: int = await _over(name, 1, func() -> void: u.visible = true)
		# (Godot asks for a drawing itself when a node is shown, so there can be two.)
		_check("w5", back >= 1 and back <= 2, "%s back in sight: drawn in that picture (%d)" % [name, back])
		var after: int = await _over(name, 8)
		_check("w5", after == 0, "%s then left alone (%d drawings in 8)" % [name, after])


## A pause: one drawing, of the pause's moment; a pause's drawing is not kept as the running match's.
func _w6() -> void:
	var t := units["turret"] as Turret
	var gun: WeaponMount = t.mounts[0]
	await _pictures(6)
	_drawn_since("turret")
	_drawn_since("post")
	get_tree().paused = true
	await _pictures(4)
	var at_pause := _drawn_since("turret")
	var post_pause := _drawn_since("post")
	_check("w6", at_pause == 1 and post_pause == 1, "a pause draws the tower and the post once, at its moment (%d and %d in 4 pictures)" % [at_pause, post_pause])
	get_tree().paused = false
	var after: int = await _over("turret", 1)
	_check("w6", after == 1, "and once more when the match goes on (%d)" % after)
	var quiet: int = await _over("turret", 10)
	_check("w6", quiet == 0, "then not (%d drawings in 10)" % quiet)
	# Beside a firing tower.
	gun.cd += 1.0
	await _pictures(1)
	world.time += 0.02
	_drawn_since("turret")
	get_tree().paused = true
	await _pictures(3)
	var firing := _drawn_since("turret")
	# (The `draw` signal comes before _draw(): the drawing's own look at the gun is read after it.)
	var age: float = (_painter("turret").get("_kicks") as GunKick).ages[0]
	_check("w6", firing == 1 and age > 0.01 and age < 0.1, "a pause beside a firing tower: one picture, of that moment (%d drawings, shot %.3f s old)" % [firing, age])
	get_tree().paused = false
	await _rest_guns()


## The time of the question itself, per unit: under 10 microseconds.
func _w7() -> void:
	await _pictures(6)
	var there := _painter("turret").has_method("_changed")
	_check("w7", there, "the painter has its question")
	if not there:
		return
	var line: Array = []
	var worst := 0.0
	for name: String in ["turret", "post"]:
		var ask := Callable(_painter(name), "_changed")
		ask.call()
		var best := INF
		for round_no in 5:
			var t0 := Time.get_ticks_usec()
			for i in 400:
				ask.call()
			best = minf(best, float(Time.get_ticks_usec() - t0) / 400.0)
		line.append("%s %.1f" % [name, best])
		worst = maxf(worst, best)
	print("REACHED w7 microseconds a question (best of 5 rounds of 400): %s" % ", ".join(line))
	_check("w7", worst < 10.0, "the question takes under 10 microseconds a unit (worst %.1f)" % worst)


## Every other kind is drawn every picture, as before.
func _w8() -> void:
	await _pictures(3)
	var others: Array = []
	for name: String in units:
		if name != "turret" and name != "post":
			others.append(name)
			_drawn_since(name)
	await _pictures(20)
	var short: Array = []
	for name: String in others:
		var n := _drawn_since(name)
		if n != 20:
			short.append("%s %d" % [name, n])
	_check("w8", IconLayer.active and others.size() == 9 and short.is_empty(), "the other %d kinds are drawn in every one of 20 pictures (not: %s)" % [others.size(), short])
