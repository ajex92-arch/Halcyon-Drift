extends Node
## WHAT THIS IS: the general net for WIDE1's change W3: in a running match with fights and the whole map in view, is the
## picture a tower or a post has kept (drawn only when its question said so) the picture it would draw now?
##
## HOW IT WORKS: setup() stages fights (towers of both teams on six ore nodes, lane minions of the other team beside each
## tower and post every few seconds, two towers put back under construction) and lets the match run with the whole map in
## view. Ten times in about twenty seconds it holds the match still, saves the screen (the kept pictures), asks every tower
## and post to draw again, saves the screen again, and compares the two round every tower and post: they must be equal to
## the pixel. A window is needed (a headless run draws no pixels).
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --path remake --fixed-fps 60 -- --auto --all-ai --no-admiral-ai --force-hud --seed=7 --test=wide3_net
## With --shots=<folder> the pictures of a moment that differs are saved there.
##
## HOW TO READ THE OUTPUT: a "REACHED moment" line for each of the ten, "FAIL wide3_net: ..." for a moment whose pictures
## differ, and at the end "wide3_net: N failures (M checks)".
##
## WHO USES IT: main.gd loads it for --test=wide3_net.


## How far round a tower or a post (screen pixels) the two pictures are compared.
const REACH := 40
## Pictures between two moments (not a whole number of seconds, so that the moments fall anywhere in the beats).
const APART := 113

## The running match.
var world: World
## How many checks ran.
var checks := 0
## How many of them failed.
var fails := 0
## The towers this test built.
var towers: Array = []
## What the fights came to, counted at the moments.
var seen := {"target": 0, "kicking": 0, "hit": 0, "building": 0, "hurt": 0}


## main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w
	process_mode = Node.PROCESS_MODE_ALWAYS
	_run()


## Wait `n` frames.
func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


## The whole map in view, set directly.
func _whole() -> void:
	var cam := world.camera
	cam.set_process(false)
	var z := get_viewport().get_visible_rect().size.x / (MapLayout.W * 1.1)
	cam.global_position = Vector2(MapLayout.W * 0.5, MapLayout.CY)
	cam.target_zoom = z
	cam.zoom = Vector2(z, z)


## The towers and posts that are there now.
func _watched() -> Array:
	var out: Array = []
	for u: Unit in world.units:
		if u != null and u.alive and (u is Turret or u is DefensePost):
			out.append(u)
	return out


## Lane minions of the other team beside every tower and post.
func _attack() -> void:
	for u: Unit in _watched():
		var lane := "top" if u.global_position.y < MapLayout.CY else "bot"
		for k in 2:
			world.spawner.spawn_minion(Rules.enemy_of(u.team), "fighter", lane, u.global_position + Vector2(220.0 * (k * 2 - 1), 160.0))


## Six ore nodes spread over the map, a tower of one team or the other on each.
func _build() -> void:
	var nodes: Array = world.nodes.duplicate()
	nodes.sort_custom(func(a: ResourceNode, b: ResourceNode) -> bool: return a.global_position.x < b.global_position.x)
	for i in 6:
		var n: ResourceNode = nodes[i * (nodes.size() - 1) / 5]
		towers.append(world.spawner.spawn_turret(i % 2, n, 0, "torp" if i == 2 or i == 3 else "pd", true))


## The screen's pixels once this frame is drawn.
func _screen() -> Image:
	await RenderingServer.frame_post_draw
	return get_viewport().get_texture().get_image()


## How many pixels round unit `u` differ between `a` and `b`.
func _differ(a: Image, b: Image, u: Unit) -> int:
	var at := get_viewport().get_final_transform() * (get_viewport().get_canvas_transform() * u.global_position)
	var n := 0
	for y in range(maxi(0, int(at.y) - REACH), mini(a.get_height(), int(at.y) + REACH)):
		for x in range(maxi(0, int(at.x) - REACH), mini(a.get_width(), int(at.x) + REACH)):
			if a.get_pixel(x, y) != b.get_pixel(x, y):
				n += 1
	return n


## Count what the moment holds.
func _note(u: Unit) -> void:
	if u.flash > 0.0:
		seen["hit"] += 1
	if u.hull < u.hull_max:
		seen["hurt"] += 1
	if u is Turret:
		var t := u as Turret
		if not t.is_built():
			seen["building"] += 1
		elif t.target != null and is_instance_valid(t.target) and t.target.alive:
			seen["target"] += 1
		var kicks: GunKick = u.get_node("Visual").get("_kicks")
		for age: float in kicks.ages:
			if age < 0.1:
				seen["kicking"] += 1
				break


## One moment: the kept pictures against fresh ones.
func _moment(number: int) -> void:
	world.set_physics_process(false)
	Engine.time_scale = 0.0
	for u: Unit in world.units:
		if u != null and u.alive:
			u.prev_pos = u.global_position
			u.prev_rot = u.rotation
	await _frames(2)
	var kept := await _screen()
	var list := _watched()
	for u: Unit in list:
		(u.get_node("Visual") as CanvasItem).queue_redraw()
		_note(u)
	await _frames(1)
	var fresh := await _screen()
	var worst := 0
	var bad: Array = []
	for u: Unit in list:
		var n := _differ(kept, fresh, u)
		worst = maxi(worst, n)
		if n > 0:
			bad.append("%s %d at %s: %d pixels" % ["tower" if u is Turret else "post", u.uid, Vector2i(u.global_position), n])
	checks += 1
	print("REACHED moment %d: t=%.1f, %d towers and posts, icon layer past its line=%s, worst %d pixels differ" % [number, world.time, list.size(), IconLayer.active, worst])
	if not bad.is_empty() or not IconLayer.active:
		fails += 1
		print("FAIL wide3_net moment %d: %s" % [number, ", ".join(bad)])
		var dir := str(Game.opt("shots", ""))
		if dir != "":
			DirAccess.make_dir_recursive_absolute(dir)
			kept.save_png(dir.path_join("moment%d_kept.png" % number))
			fresh.save_png(dir.path_join("moment%d_fresh.png" % number))
	Engine.time_scale = 1.0
	world.set_physics_process(true)


## Stage the fights, run the ten moments, print the summary and quit.
func _run() -> void:
	await _frames(30)
	_whole()
	_build()
	_attack()
	await _frames(300)
	# Two towers go back under construction, so that their countdowns run through the moments.
	(towers[0] as Turret).build_left = 9.0
	(towers[5] as Turret).build_left = 14.0
	for number in 10:
		if number % 3 == 0:
			_attack()
		await _frames(APART)
		await _moment(number + 1)
	print("REACHED fights, over the ten moments: %s" % seen)
	checks += 1
	if seen["target"] == 0 or seen["kicking"] == 0 or seen["hit"] == 0 or seen["building"] == 0 or seen["hurt"] == 0:
		fails += 1
		print("FAIL wide3_net: the moments met no fight of some kind (%s)" % seen)
	print("wide3_net: %d failures (%d checks)" % [fails, checks])
	get_tree().quit()
