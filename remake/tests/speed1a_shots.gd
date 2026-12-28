extends Node
## WHAT THIS IS: the pictures of the cheaper world drawing: the same spots of the same match, taken on two builds and compared
## pixel by pixel, to show that a player sees no difference.
##
## HOW IT WORKS: setup() lets the seed's match run to a fixed tick, stops the match's ticks (World's physics), pins the
## picture's pose to the simulation (a test clock) and hides the particle flames (they are random from run to run). Then it
## sets the camera on each spot, waits some frames and saves the screen: the rocks, a lane fight, each mothership, a tower,
## the whole map, a paused match panned to another spot, and last a set of rounds of every kind put at one clear spot (so
## rounds are seen for certain; FAIL when none shows). With --against=<folder> each picture is compared with the one of
## the same name there: the share of pixels with a channel more than 8 of 255 off, and the worst difference. A picture passes
## with less than 0.1 percent of the pixels over 8 and none over 64.
##
## HOW TO RUN IT (a window is needed; "godot" is the Godot console program, started from the folder that holds remake/):
##   godot --path remake --resolution 1920x1080 --fixed-fps 60 -- --auto --all-ai --seed=7 --test=speed1a_shots --shots=<folder>
## then on the other build the same with --against=<the first folder>. --ticks=<n> moves the stop (default 5400).
##
## HOW TO READ THE OUTPUT: "PICTURE <name>: <what it shows>", "DIFF <name>: ..." with --against, and at the end
## "speed1a_shots: N pictures, F differ".
##
## WHO USES IT: main.gd loads it for --test=speed1a_shots.

## The running match.
var world: World
## The match's camera.
var cam: CameraRig
## Where the pictures go, and the folder to compare with ("" for none).
var dir := ""
var against := ""
## Pictures taken, and how many differ more than allowed.
var taken := 0
var differ := 0


## main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w
	cam = w.camera
	process_mode = Node.PROCESS_MODE_ALWAYS
	dir = str(Game.opt("shots", ""))
	against = str(Game.opt("against", ""))
	if dir == "" or DisplayServer.get_name() == "headless":
		print("speed1a_shots: NOT RUN (it needs a window and --shots=<folder>)")
		get_tree().quit()
		return
	_run()


## Put the camera on `at`, showing `width` world units across.
func _look(at: Vector2, width: float) -> void:
	var z := get_viewport().get_visible_rect().size.x / width
	cam.set_process(false)
	cam.global_position = at
	cam.target_zoom = z
	cam.zoom = Vector2(z, z)


## Wait `n` frames.
func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


## Save the screen as `name` and compare it with the other build's, if asked.
func _shot(name: String, what: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(dir.path_join(name + ".png"))
	taken += 1
	print("PICTURE %s (%dx%d): %s" % [name, img.get_width(), img.get_height(), what])
	if against == "":
		return
	var other := Image.load_from_file(against.path_join(name + ".png"))
	if other == null or other.get_size() != img.get_size():
		differ += 1
		print("DIFF %s: no picture of the same size to compare with" % name)
		return
	img.convert(Image.FORMAT_RGB8)
	other.convert(Image.FORMAT_RGB8)
	var a := img.get_data()
	var b := other.get_data()
	var over8 := 0
	var over64 := 0
	var worst := 0
	for p in a.size() / 3:
		var j := p * 3
		var d := maxi(absi(a[j] - b[j]), maxi(absi(a[j + 1] - b[j + 1]), absi(a[j + 2] - b[j + 2])))
		worst = maxi(worst, d)
		if d > 8:
			over8 += 1
			if d > 64:
				over64 += 1
	var share := 100.0 * float(over8) / float(a.size() / 3)
	var ok := share < 0.1 and over64 == 0
	if not ok:
		differ += 1
	print("DIFF %s: %.4f percent over 8, %d pixels over 64, worst %d: %s" % [name, share, over64, worst, "PASS" if ok else "FAIL"])


## How many live units stand within `r` of `at`.
func _units_near(at: Vector2, r: float) -> int:
	var n := 0
	for u: Unit in world.units:
		if u.alive and u.global_position.distance_to(at) < r:
			n += 1
	return n


## Hide every particle flame (random from run to run).
func _still(node: Node) -> void:
	if node is CPUParticles2D or node is GPUParticles2D:
		(node as Node2D).visible = false
		(node as Node2D).modulate.a = 0.0
	for c in node.get_children():
		_still(c)


## The place of the busiest lane fight: the minion with the most units around it.
func _fight() -> Vector2:
	var best := Vector2(MapLayout.W * 0.5, MapLayout.CY)
	var most := 0
	for m: Minion in world.minions:
		var n := _units_near(m.global_position, 1200.0)
		if n > most:
			most = n
			best = m.global_position
	return best


## Run to the stop, then take the pictures.
func _run() -> void:
	var stop := int(Game.opt("ticks", 5400))
	while world.tick_count < stop and world.phase == "play":
		await get_tree().physics_frame
	world.set_physics_process(false)
	CameraRig.set_test_clock(1000000)
	DirAccess.make_dir_recursive_absolute(dir)
	_still(get_tree().root)
	await _frames(30)
	print("PICTURE stopped at tick %d" % world.tick_count)
	var chunk: AsteroidFieldChunk = null
	for c: AsteroidFieldChunk in world.asteroids.chunks.values():
		if chunk == null or c.members.size() > chunk.members.size():
			chunk = c
	var rocks := world.asteroids.pos[chunk.members[0]]
	var fight := _fight()
	var spots: Array = [["1_rocks", rocks, 5200.0, "the fullest rock patch (%d rocks)" % chunk.members.size()],
		["2_lane_fight", fight, 4000.0, "the busiest lane fight (%d units within 1200)" % _units_near(fight, 1200.0)],
		["3a_mothership", world.mothership(0).global_position, 3000.0, "mothership of team 0, guns and bars"],
		["3b_mothership", world.mothership(1).global_position, 3000.0, "mothership of team 1"]]
	if not world.turrets.is_empty():
		spots.append(["4_tower", world.turrets[0].global_position, 2400.0, "a lane tower"])
	elif not world.posts.is_empty():
		spots.append(["4_tower", world.posts[0].global_position, 2400.0, "a defense post (no tower stands)"])
	spots.append(["5_whole_map", Vector2(MapLayout.W * 0.5, MapLayout.CY), MapLayout.W * 1.1, "the whole map, icons on"])
	for s: Array in spots:
		_look(s[1], s[2])
		await _frames(12)
		_still(get_tree().root)
		await _shot(s[0], s[3])
	# A paused match, panned from the last spot to resting units with the camera's own work.
	var far := world.mothership(1).global_position
	_look(world.mothership(0).global_position, 3000.0)
	await _frames(12)
	get_tree().paused = true
	cam.free = true
	cam._free_pos = far
	cam.global_position = far
	cam.target_zoom = get_viewport().get_visible_rect().size.x / 3000.0
	cam.zoom = Vector2(cam.target_zoom, cam.target_zoom)
	cam.set_process(true)
	await _frames(12)
	cam.set_process(false)
	await _shot("6_paused_pan", "paused, panned from one mothership to the other (%d units within 2000)" % _units_near(far, 2000.0))
	get_tree().paused = false
	await _rounds()
	print("speed1a_shots: %d pictures, %d differ" % [taken, differ])
	get_tree().quit()


## The picture that shows rounds for certain: the set of case a9 (60 rounds of every kind, three teams, armed and cold),
## standing still at one clear spot. FAIL when none is in view, or when they change hardly any pixel of the spot.
func _rounds() -> void:
	var proj := world.projectiles
	var ms := world.mothership(0).global_position
	var corner := ms + (Vector2(MapLayout.W * 0.5, MapLayout.CY) - ms).normalized() * 2000.0
	var middle := corner + Vector2(450.0, 250.0)
	_look(middle, 1400.0)
	await _frames(12)
	_still(get_tree().root)
	await RenderingServer.frame_post_draw
	var bare := get_viewport().get_texture().get_image()
	var kinds: Array = [Rules.W_BOLT, Rules.W_PD, Rules.W_FLAK, Rules.W_SHELL, Rules.W_TORP]
	var teams: Array = [Rules.HALCYON, Rules.CINDER, Rules.NEUTRAL]
	var mine: Array = []
	for n in 60:
		var slot := proj.spawn(corner + Vector2(100.0 * (n % 10), 100.0 * (n / 10)), Vector2.from_angle(float(n)) * 400.0, 5.0, 1.0, kinds[n % 5], {}, null, null)
		proj.team[slot] = teams[n % 3]
		proj.src_minion[slot] = 1 if n % 7 == 0 else 0
		proj.arm_left[slot] = 1.0 if n % 4 == 0 else 0.0
		mine.append(slot)
	await _frames(12)
	var view := get_viewport().get_visible_rect().size / cam.zoom.x
	var rect := Rect2(middle - view * 0.5, view)
	var order := ProjectilesDraw.draw_order(proj)
	var shown := 0
	for slot: int in mine:
		if order.has(slot) and rect.has_point(proj.pos[slot]):
			shown += 1
	await _shot("7_rounds", "%d rounds of every kind and team, armed and cold" % shown)
	await RenderingServer.frame_post_draw
	var full := get_viewport().get_texture().get_image()
	var changed := 0
	bare.convert(Image.FORMAT_RGB8)
	full.convert(Image.FORMAT_RGB8)
	var a := bare.get_data()
	var b := full.get_data()
	for p in mini(a.size(), b.size()) / 3:
		var j := p * 3
		if absi(a[j] - b[j]) > 8 or absi(a[j + 1] - b[j + 1]) > 8 or absi(a[j + 2] - b[j + 2]) > 8:
			changed += 1
	var ok := shown > 0 and changed > 500
	if not ok:
		differ += 1
	print("ROUNDS 7_rounds: %d rounds in view, %d pixels changed by them: %s" % [shown, changed, "PASS" if ok else "FAIL"])
