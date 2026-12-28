extends Node
## WHAT THIS IS: the check of BAYSEE1: while a repair bay's drone mends a ship, a small green plus stands above that
## ship's bar and pulses (the node "MendMark" under the ship's painter). It names nothing of the new code where Godot
## reads the file, so it runs on the base too, where every case fails on its own line. It finds the mark by its node name;
## the paused zoom cases also read its `_zoom` (the zoom it was drawn for), and _count_asks() gives the mark's script a
## counter of the calls of mending(), in this run only.
##
## HOW TO RUN IT: --auto --all-ai --no-pilots --no-jungle --no-admiral-ai --test=baysee1_check (main.gd loads it). Headless
## is enough: the ships' painters run there; --sim-only must not be on, it switches them off.
##
## HOW TO READ IT: PASS or FAIL for each case, and a REACHED line with the number of ticks in which a repair drone truly
## mended the case's ship, so that a PASS for "no mark" cannot come from a drone that never worked.

var world: World # the match the cases run in
var checks := 0 # cases run
var failures := 0 # cases failed
## Everything a case made; _clear() puts it away.
var _made: Array = []
## The ship whose mended ticks are counted.
var _watched: Ship = null
## Ticks in which a drone mended it, since _watch().
var _mended := 0
## The mark's script with its counter of the calls of mending(), or null when there is none.
var _mark_script: GDScript = null


## main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w
	_run.call_deferred()


## Count a case and print it: PASS when `what` is empty, else FAIL with `what`.
func _case(case_name: String, what: String) -> void:
	checks += 1
	print("baysee1_check: REACHED %s: a drone mended the watched ship in %d ticks" % [case_name, _mended])
	if what == "":
		print("baysee1_check: PASS %s" % case_name)
	else:
		failures += 1
		print("baysee1_check: FAIL %s: %s" % [case_name, what])


## The cases.
func _run() -> void:
	await _ticks(5)
	# The camera stays where the cases put it: its own frame work would ease it back to its start place and zoom, and
	# the painters skip a ship far from the view.
	world.camera.free = true
	world.camera.set_process(false)
	# Before the first ship is made, so that every mark runs the counted script.
	_count_asks()
	await _worn()
	await _whole_ends_it()
	await _drone_gone()
	await _ship_leaves()
	await _bay_locked()
	await _still_flying()
	await _hit_ship()
	await _two_drones()
	await _one_drone_two_ships()
	await _only_bays()
	await _model_off()
	await _unseen_enemy()
	await _far_camera()
	await _place()
	await _pulse()
	await _paused_zoom()
	await _paused_zoom_own()
	await _half_speed()
	await _no_bar_no_search()
	await _ends_with_bar()
	await _own_name()
	await _two_on_one_ship()
	print("baysee1_check: %d checks, %d failures" % [checks, failures])
	get_tree().quit()


# --- helpers ------------------------------------------------------------------------

## Count the calls of mending(): the mark's script gets a counter in its source and is compiled again, in this run only
## (no file is written). Nothing happens on the base, which has no such script.
func _count_asks() -> void:
	var path := "res://scripts/entities/mend_mark.gd"
	if not ResourceLoader.exists(path):
		return
	var script: GDScript = load(path)
	var head := "static func mending(ship: Ship) -> bool:"
	script.source_code = script.source_code.replace(head, "static var asked := 0\n\n\n%s\n\tasked += 1" % head)
	if script.reload(true) == OK:
		_mark_script = script


## How often mending() was asked so far, or -1 when it cannot be counted.
func _asked() -> int:
	var n: Variant = _mark_script.get("asked") if _mark_script != null else null
	return int(n) if n != null else -1


## Wait `n` ticks (no minion lives), count the ticks in which a drone mended the watched ship, then let two frames be
## drawn so that the painters have seen the last tick.
func _ticks(n: int) -> void:
	for i in n:
		await get_tree().physics_frame
		for m: Minion in world.minions.duplicate():
			if m.alive:
				world.combat.kill_silently(m)
		if _watched != null and is_instance_valid(_watched):
			for d: RepairDrone in world.repair_drones:
				if d.alive and d.healing and d.target == _watched:
					_mended += 1
					break
	await get_tree().process_frame
	await get_tree().process_frame


## Put the camera on `at` at zoom `z`, and count the mended ticks of `s` from now.
func _watch(s: Ship, at: Vector2, z: float = 1.0) -> void:
	world.camera.global_position = at
	world.camera.zoom = Vector2(z, z)
	_watched = s
	_mended = 0


## A new ship of hull `hid` at `at`, flown by nothing.
func _ship(hid: String, at: Vector2, team: int = 0, mode: String = "on") -> Ship:
	Game.variants["damage_model"] = mode
	var p := PilotProfile.new(str(Ships.HULLS[hid]["label"]), team, 20 + world.profiles.size(), false)
	p.hull_id = hid
	world.profiles.append(p)
	var s := world.launch(p)
	Game.variants["damage_model"] = "on"
	s.controller = null
	s.global_position = at
	s.velocity = Vector2.ZERO
	world.registry.rebuild_hashes()
	_made.append(s)
	return s


## An anchored repair bay of team `team` at `at` with `n` drones out.
func _bay(at: Vector2, n: int = 1, team: int = 0) -> RepairBay:
	var bay := world.spawn_bay(team, at)
	bay.state = "anchored"
	bay.global_position = at
	for i in n:
		bay.drones.append(world.spawn_repair_drone(bay, team, at, RepairDrone.MODE_BAY))
	world.registry.rebuild_hashes()
	_made.append(bay)
	return bay


## Long work for a Fighter: every armour section gone, every part at `pct` percent.
func _long_work(s: Ship, pct: int = 5) -> void:
	for j in s.parts.rows.size():
		s.parts.hp[j] = int((s.parts.rows[j] as Dictionary)["hp_max"]) * pct / 100
	for j in s.armour.count:
		s.armour.a_hp[j] = 0
	s.parts.dirty = true
	s.follow_meter()


## A hurt Fighter at a new bay, watched, after one second of mending.
func _mending_fighter(at: Vector2, z: float = 1.0, pct: int = 5) -> Array:
	var bay := _bay(at)
	var s := _ship("fighter", at + Vector2(300.0, 0.0))
	_long_work(s, pct)
	_watch(s, at + Vector2(300.0, 0.0), z)
	await _ticks(60)
	return [bay, s]


## The painter of `s`.
func _visual(s: Ship) -> ShipVisual:
	for c in s.get_children():
		if c is ShipVisual:
			return c
	return null


## The mark of `s`, or null.
func _mark(s: Ship) -> Node2D:
	var v := _visual(s)
	return v.get_node_or_null("MendMark") as Node2D if v != null else null


## Is the mark of `s` on the screen's tree and shown?
func _on(s: Ship) -> bool:
	var m := _mark(s)
	return m != null and m.is_visible_in_tree()


## Put everything of a case away.
func _clear() -> void:
	_watched = null
	for u: Variant in _made:
		if u != null and is_instance_valid(u) and (u as Unit).alive:
			if u is RepairBay:
				for d: Variant in (u as RepairBay).drones:
					if is_instance_valid(d) and d.alive:
						world.combat.kill_silently(d)
			(u as Unit).global_position = Vector2(-5000.0, -5000.0)
			world.combat.kill_silently(u)
		elif u != null and is_instance_valid(u) and u is RepairDrone and u.alive:
			world.combat.kill_silently(u)
	_made.clear()
	world.registry.rebuild_hashes()
	await _ticks(30)


# --- cases ----------------------------------------------------------------------------

## The mark is on while the drone mends, tick after tick.
func _worn() -> void:
	var made: Array = await _mending_fighter(Vector2(9000.0, 9000.0))
	var s: Ship = made[1]
	var off := 0
	for i in 90:
		await _ticks(1)
		if not _on(s):
			off += 1
	_case("a Fighter the bay mends wears the mark all the while", "" if off == 0 and _mended > 60 else "off in %d of 90 looks" % off)
	await _clear()


## Whole: off within half a second.
func _whole_ends_it() -> void:
	var made: Array = await _mending_fighter(Vector2(9000.0, 9000.0))
	var s: Ship = made[1]
	var was := _on(s)
	var whole := false
	for i in 90 * 60:
		await get_tree().physics_frame
		if not s.repair.needs(s) and s.hull >= s.hull_max - 0.01:
			whole = true
			break
	await _ticks(30)
	_case("whole: the mark goes within half a second", "" if was and whole and not _on(s) else "on before %s, whole %s, on after %s" % [was, whole, _on(s)])
	await _clear()


## The drone is shot down: off within half a second.
func _drone_gone() -> void:
	var made: Array = await _mending_fighter(Vector2(9000.0, 9000.0))
	var bay: RepairBay = made[0]
	var s: Ship = made[1]
	var was := _on(s)
	for d: Variant in bay.drones:
		if is_instance_valid(d) and d.alive:
			world.combat.kill_silently(d)
	await _ticks(30)
	_case("no drone: the mark goes within half a second", "" if was and not _on(s) else "on before %s, on after %s" % [was, _on(s)])
	await _clear()


## The ship flies away from the bay: off within half a second.
func _ship_leaves() -> void:
	var made: Array = await _mending_fighter(Vector2(9000.0, 9000.0))
	var s: Ship = made[1]
	var was := _on(s)
	s.global_position += Vector2(4000.0, 0.0)
	world.registry.rebuild_hashes()
	world.camera.global_position = s.global_position
	await _ticks(30)
	_case("the ship leaves: the mark goes within half a second", "" if was and not _on(s) else "on before %s, on after %s" % [was, _on(s)])
	await _clear()


## The bay is hit in its hull and stands still for 5 seconds: off, then on again.
func _bay_locked() -> void:
	var made: Array = await _mending_fighter(Vector2(9000.0, 9000.0))
	var bay: RepairBay = made[0]
	var s: Ship = made[1]
	var was := _on(s)
	var foe := _ship("fighter", Vector2(36000.0, 6000.0), 1)
	var info := DamageInfo.from_unit(foe, 5.0, Rules.W_BOLT, bay.global_position + Vector2(-100.0, 0.0))
	world.combat.apply_damage(bay, info)
	await _ticks(30)
	var locked := _on(s)
	await _ticks(330)
	var again := _on(s)
	_case("the bay locked: the mark goes, and comes back with the drone", "" if was and not locked and again else "on before %s, while locked %s, after %s" % [was, locked, again])
	await _clear()


## The drone has the ship as its target and is still on the way: no mark until it mends.
func _still_flying() -> void:
	var at := Vector2(9000.0, 9000.0)
	var bay := _bay(at)
	var s := _ship("fighter", at + Vector2(1200.0, 0.0))
	_long_work(s)
	_watch(s, s.global_position)
	await _ticks(40)
	var d: RepairDrone = bay.drones[0]
	var aimed := d.target == s
	var early := _on(s)
	var worked := _mended
	await _ticks(240)
	var later := _on(s)
	_case("the drone only flies to the ship: no mark yet", "" if aimed and worked == 0 and not early and later else "target %s, mended %d, mark then %s, later %s" % [aimed, worked, early, later])
	await _clear()


## An enemy hit slows the mending and does not stop it: the mark stays.
func _hit_ship() -> void:
	var made: Array = await _mending_fighter(Vector2(9000.0, 9000.0))
	var s: Ship = made[1]
	var foe := _ship("fighter", Vector2(36000.0, 6000.0), 1)
	var info := DamageInfo.from_unit(foe, 1.0, Rules.W_BOLT, s.global_position + Vector2(-100.0, 0.0))
	world.combat.apply_damage(s, info)
	var off := 0
	for i in 90:
		await _ticks(1)
		if not _on(s):
			off += 1
	var hit := world.time - s.last_enemy_hit_time < 3.0
	_case("a hit ship, mended slowly: the mark stays", "" if hit and off == 0 else "hit counted %s, off in %d of 90 looks" % [hit, off])
	await _clear()


## A bay with two drones and three hurt Fighters: two marks at once, none on the one that waits.
func _two_drones() -> void:
	var at := Vector2(9000.0, 9000.0)
	_bay(at, 2)
	var a := _ship("fighter", at + Vector2(300.0, -120.0))
	var b := _ship("fighter", at + Vector2(300.0, 0.0))
	var c := _ship("fighter", at + Vector2(300.0, 120.0))
	_long_work(a)
	_long_work(b)
	_long_work(c, 60)
	_watch(a, b.global_position)
	await _ticks(120)
	_case("two drones, three ships: two marks, none on the waiting one", "" if _on(a) and _on(b) and not _on(c) else "%s, %s, waiting %s" % [_on(a), _on(b), _on(c)])
	await _clear()


## One drone, two hurt ships: the one it mends wears it, the waiting one does not.
func _one_drone_two_ships() -> void:
	var at := Vector2(9000.0, 9000.0)
	_bay(at)
	var a := _ship("fighter", at + Vector2(300.0, -90.0))
	var b := _ship("fighter", at + Vector2(300.0, 90.0))
	_long_work(a, 5)
	_long_work(b, 60)
	_watch(a, at + Vector2(300.0, 0.0))
	await _ticks(120)
	_case("one drone, two ships: only the mended one wears it", "" if _on(a) and not _on(b) else "mended %s, waiting %s" % [_on(a), _on(b)])
	await _clear()


## A Logistics drone, a kit drone and the supply drone give no mark; a bay drone on the same ground does.
func _only_bays() -> void:
	var at := Vector2(9000.0, 9000.0)
	var bad := ""
	var carrier := _ship("support", at + Vector2(0.0, 500.0))
	var s := _ship("fighter", at + Vector2(300.0, 500.0))
	_long_work(s, 60)
	_made.append(world.spawn_repair_drone(carrier, 0, carrier.global_position, RepairDrone.MODE_LOGISTICS))
	_watch(s, s.global_position)
	await _ticks(180)
	if _on(s) or _mended < 30:
		bad += "Logistics: mark %s, mended %d; " % [_on(s), _mended]
	await _clear()
	var k := _ship("fighter", at + Vector2(300.0, 500.0))
	_long_work(k, 60)
	var kit := world.spawn_repair_drone(k, 0, k.global_position, RepairDrone.MODE_KIT)
	kit.lock_target(k)
	k.kit_drones.append(kit)
	_made.append(kit)
	_watch(k, k.global_position)
	await _ticks(180)
	if _on(k) or _mended < 30:
		bad += "kit: mark %s, mended %d; " % [_on(k), _mended]
	await _clear()
	var m := _ship("fighter", at + Vector2(300.0, 0.0))
	_long_work(m)
	var d: SupplyDrone = AdmiralAssetsFeature.SUPPLY_SCENE.instantiate()
	world.registry.attach(d)
	d.setup_supply(world, world.mothership(0), 0, at, at + Vector2(300.0, 0.0))
	world.registry.index(d)
	_made.append(d)
	_watch(m, m.global_position)
	await _ticks(300)
	if _on(m) or _mended < 30:
		bad += "supply drone: mark %s, mended %d; " % [_on(m), _mended]
	await _clear()
	var made: Array = await _mending_fighter(at)
	if not _on(made[1] as Ship):
		bad += "a bay's drone: no mark"
	_case("only a bay's drone gives the mark", bad)
	await _clear()


## Damage model off: a bay mends the hull too, and the mark shows.
func _model_off() -> void:
	var at := Vector2(9000.0, 9000.0)
	Game.variants["damage_model"] = "off"
	_bay(at)
	var s := _ship("fighter", at + Vector2(300.0, 0.0), 0, "off")
	Game.variants["damage_model"] = "off"
	s.hull = 20.0
	_watch(s, s.global_position)
	await _ticks(120)
	var shown := _on(s)
	var no_repair := s.repair == null
	Game.variants["damage_model"] = "on"
	_case("damage model off: the mark shows too", "" if no_repair and shown and _mended > 30 else "model off %s, mark %s, mended %d" % [no_repair, shown, _mended])
	await _clear()


## From a person's seat (team 0, not a spectator who sees all): an enemy that is being mended is unseen, seen, hidden
## and seen again, and the mark goes and comes with its bar.
func _unseen_enemy() -> void:
	var before := world.viewer_team
	world.viewer_team = 0
	var ms := world.mothership(1).global_position
	var at := ms + (Vector2(20000.0, 20000.0) - ms).normalized() * 5000.0
	_bay(at, 1, 1)
	var foe := _ship("fighter", at + Vector2(300.0, 0.0), 1)
	_long_work(foe)
	_watch(foe, foe.global_position)
	await _ticks(90)
	var hidden_seen := foe.visible_to(0)
	var hidden_mark := _on(foe)
	var eye := _ship("scout", foe.global_position + Vector2(0.0, 500.0))
	await _ticks(60)
	var found := foe.visible_to(0)
	var found_mark := _on(foe)
	var home := eye.global_position
	eye.global_position = Vector2(9000.0, 9000.0)
	world.registry.rebuild_hashes()
	await _ticks(60)
	var lost := foe.visible_to(0)
	var lost_mark := _on(foe)
	eye.global_position = home
	world.registry.rebuild_hashes()
	await _ticks(60)
	var again := foe.visible_to(0) and _on(foe)
	var ok := not hidden_seen and not hidden_mark and found and found_mark and not lost and not lost_mark and again
	_case("an enemy: the mark goes and comes with the sight of it", "" if ok else "unseen: %s/%s; seen: %s/%s; hidden: %s/%s; seen again %s" % [hidden_seen, hidden_mark, found, found_mark, lost, lost_mark, again])
	world.viewer_team = before
	await _clear()


## Where the bar is not drawn (a far camera) there is no mark either; the person's own ship has its bar, and the mark,
## at any zoom.
func _far_camera() -> void:
	var made: Array = await _mending_fighter(Vector2(9000.0, 9000.0))
	var s: Ship = made[1]
	var near_mark := _on(s)
	world.camera.zoom = Vector2(0.22, 0.22)
	await _ticks(10)
	var far_mark := _on(s)
	s.profile.is_human = true
	await _ticks(10)
	var own_mark := _on(s)
	s.profile.is_human = false
	_case("a far camera: no mark without a bar, the own ship keeps it", "" if near_mark and not far_mark and own_mark else "at zoom 1.0 %s, at 0.22 %s, the own ship %s" % [near_mark, far_mark, own_mark])
	await _clear()


## The mark's largest size ends above the name where the name is drawn, and above the shield line where it is not.
func _place() -> void:
	var made: Array = await _mending_fighter(Vector2(9000.0, 9000.0))
	var s: Ship = made[1]
	var bad := ""
	for z: float in [1.0, 1.6, 0.6, 0.38]:
		world.camera.zoom = Vector2(z, z)
		await _ticks(5)
		var m := _mark(s)
		if m == null or not m.is_visible_in_tree():
			bad += "no mark at zoom %s; " % z
			continue
		var px := 1.0 / z
		var by := -_visual(s).ring_radius_world(z) - 10.0 * px
		var top := by - (17.0 if z > 0.45 else 4.0) * px
		var low := m.position.y + 8.4 * px
		print("baysee1_check: PLACE zoom %s: the mark ends %.1f px above what is under it" % [z, (top - low) / px])
		if low > top or low < top - 8.0 * px or absf(m.position.x) > 0.5 * px:
			bad += "zoom %s: mark at %.1f px of the bar, %.1f aside; " % [z, (m.position.y - by) / px, m.position.x / px]
	_case("above the name, the bar and the shield line", bad)
	await _clear()


## 80 to 120 percent of its size, 2 times a second, while the bar stands unchanged and is not drawn anew.
func _pulse() -> void:
	var made: Array = await _mending_fighter(Vector2(9000.0, 9000.0))
	var s: Ship = made[1]
	var m := _mark(s)
	var low := 9.0
	var high := 0.0
	var ups := 0
	var t := 0.0
	var last := 1.0
	# The sizes seen while the bar's kept picture had each of its keys: two sizes under one key = it pulsed alone.
	var by_bar := {}
	# How often the bar's picture is drawn (its `draw` signal) and how often its key changes: drawn no more often than
	# changed means the pulse does not draw the bar anew.
	var bar := _visual(s)._gauges
	var draws := [0]
	bar.draw.connect(func() -> void: draws[0] += 1)
	var last_key: int = bar.bits
	var changes := 0
	# How often the plus itself is drawn: its drawn size changes only with the zoom, the pulse only scales the node.
	var plus := [0]
	if m != null:
		m.draw.connect(func() -> void: plus[0] += 1)
	while m != null and t < 2.0:
		await get_tree().process_frame
		t += get_process_delta_time() / maxf(0.01, Engine.time_scale)
		var v := m.scale.x
		low = minf(low, v)
		high = maxf(high, v)
		if last < 1.0 and v >= 1.0:
			ups += 1
		last = v
		var key: int = bar.bits
		if key != last_key:
			changes += 1
			last_key = key
		var seen: Vector2 = by_bar.get(key, Vector2(v, v))
		by_bar[key] = Vector2(minf(seen.x, v), maxf(seen.y, v))
	var widest := 0.0
	for seen: Vector2 in by_bar.values():
		widest = maxf(widest, seen.y - seen.x)
	var drawn: int = draws[0]
	# The count can see a drawing at all: one asked for shows.
	bar.queue_redraw()
	await get_tree().process_frame
	await get_tree().process_frame
	var counted: bool = draws[0] > drawn
	# Not drawn while the zoom stood; one change of zoom changes its size once, so one drawing.
	var plus_still: int = plus[0]
	world.camera.zoom = Vector2(0.8, 0.8)
	await get_tree().process_frame
	await get_tree().process_frame
	var plus_zoomed: int = plus[0] - plus_still
	var ok := m != null and low >= 0.79 and low <= 0.85 and high >= 1.15 and high <= 1.21 and ups >= 3 and ups <= 5 and widest > 0.3 and drawn <= changes and counted and plus_still == 0 and plus_zoomed == 1
	_case("it pulses between 80 and 120 percent, twice a second, by itself", "" if ok else "size %.2f to %.2f, %d beats in 2 s, %.2f under one bar picture, the bar drawn %d times for %d changes (count works %s), the plus drawn %d times at one zoom and %d for a new one" % [low, high, ups, widest, drawn, changes, counted, plus_still, plus_zoomed])
	await _clear()


## Where the mark of `s` sits at zoom `z`, against what is under it: "" when it is just above (its largest size ends at
## most 8 screen pixels above the name's top, or the shield line's when no name is drawn), else what is wrong.
func _sits(s: Ship, z: float, name_shown: bool) -> String:
	var m := _mark(s)
	if m == null or not m.is_visible_in_tree():
		return "no mark"
	var px := 1.0 / z
	var by := -_visual(s).ring_radius_world(z) - 10.0 * px
	var top := by - (17.0 if name_shown else 4.0) * px
	var low := m.position.y + 8.4 * px
	if low > top or low < top - 8.0 * px:
		return "the mark's middle at %.1f px of the bar" % ((m.position.y - by) / px)
	return ""


## The camera zooms while the match is paused (the painters draw again from the camera's call, not their frame): the
## mark takes the new size and place, goes with the bar and comes back with it.
func _paused_zoom() -> void:
	await _zoom_in_pause("a zoom in a pause: the mark follows", false, [0.5, 0.75, 0.25, 1.0])


## The same for a person's own ship, which keeps its bar and name at any zoom.
func _paused_zoom_own() -> void:
	await _zoom_in_pause("a zoom in a pause, the own ship: the mark follows", true, [0.22, 1.0])


## One case of a zoom in a pause: the match stands and the camera takes each zoom of `zooms`; at each the mark is drawn
## again and sits right, or is gone where the ship's bar is. `own`: the ship is a person's.
func _zoom_in_pause(case_name: String, own: bool, zooms: Array) -> void:
	var made: Array = await _mending_fighter(Vector2(9000.0, 9000.0))
	var s: Ship = made[1]
	s.profile.is_human = own
	await _ticks(5)
	var m := _mark(s)
	var draws := [0]
	var bad := "no mark"
	if m != null:
		bad = ""
		m.draw.connect(func() -> void: draws[0] += 1)
		get_tree().paused = true
		for z: float in zooms:
			var before: int = draws[0]
			world.camera.zoom = Vector2(z, z)
			world.camera._redraw_if_paused()
			for i in 3:
				await get_tree().process_frame
			if z < 0.3 and not own:
				if _on(s):
					bad += "zoom %s: the mark stays without a bar; " % z
				continue
			var where := _sits(s, z, own or z > 0.45)
			if where != "" or draws[0] == before or not is_equal_approx(m._zoom, z):
				bad += "zoom %s: %s, drawn %d times, for zoom %s; " % [z, where, draws[0] - before, m._zoom]
		get_tree().paused = false
	s.profile.is_human = false
	_case(case_name, bad)
	await _clear()


## At half speed the mark still goes within half a second of real time (30 physics frames) after the mending stops,
## and does not flicker while it lasts.
func _half_speed() -> void:
	world.speed.set_factor(0.5)
	var made: Array = await _mending_fighter(Vector2(9000.0, 9000.0))
	var bay: RepairBay = made[0]
	var s: Ship = made[1]
	# The drone needs twice the frames to get there: give it a second more before looking.
	await _ticks(60)
	var off := 0
	for i in 60:
		await _ticks(1)
		if not _on(s):
			off += 1
	for d: Variant in bay.drones:
		if is_instance_valid(d) and d.alive:
			world.combat.kill_silently(d)
	for i in 30:
		await get_tree().physics_frame
	await get_tree().process_frame
	await get_tree().process_frame
	var after := _on(s)
	world.speed.set_factor(1.0)
	_case("half speed: gone within half a second of real time", "" if off == 0 and not after else "off in %d of 60 looks, on 30 frames after the drone went %s" % [off, after])
	await _clear()


## With no bar shown the mark does not search the drones at all: mending() is not called.
func _no_bar_no_search() -> void:
	var made: Array = await _mending_fighter(Vector2(9000.0, 9000.0))
	var s: Ship = made[1]
	var was := _on(s)
	world.camera.zoom = Vector2(0.25, 0.25)
	await _ticks(2)
	var from := _asked()
	_mended = 0
	await _ticks(60)
	var far := _asked() - from
	world.camera.zoom = Vector2(1.0, 1.0)
	from = _asked()
	await _ticks(10)
	# Calls with the bar back show that the count works.
	var near := _asked() - from
	var back := _on(s)
	_case("no bar: no search for a drone", "" if was and back and _mended > 0 and far == 0 and near > 0 else "on before %s and back %s, mended %d, mending() called %d times without a bar and %d with it" % [was, back, _mended, far, near])
	await _clear()


## The mark ends where the bar does, at a zoom of 0.3.
func _ends_with_bar() -> void:
	var made: Array = await _mending_fighter(Vector2(9000.0, 9000.0))
	var s: Ship = made[1]
	world.camera.zoom = Vector2(0.31, 0.31)
	await _ticks(10)
	var above := _on(s)
	world.camera.zoom = Vector2(0.29, 0.29)
	await _ticks(10)
	var below := _on(s)
	_case("the mark ends with the bar: on at 0.31, off at 0.29", "" if above and not below else "at 0.31 %s, at 0.29 %s" % [above, below])
	await _clear()


## The person's own ship has its name at any zoom: at the camera's start zoom the mark is above "YOU".
func _own_name() -> void:
	var made: Array = await _mending_fighter(Vector2(9000.0, 9000.0))
	var s: Ship = made[1]
	s.profile.is_human = true
	world.camera.zoom = Vector2(0.22, 0.22)
	await _ticks(10)
	var where := _sits(s, 0.22, true)
	s.profile.is_human = false
	_case("the own ship at the start zoom: the mark above the name", where)
	await _clear()


## A corvette with two drones, one still flying to it and one mending, in both orders of the world's list: the mark
## shows.
func _two_on_one_ship() -> void:
	await _two_drones_on("two drones on one ship, one flying, one mending: the mark", false)
	await _two_drones_on("the same, the mending one first in the list: the mark", true)


## One case of two drones on one ship; `mender_first` puts the mending drone before the flying one.
func _two_drones_on(case_name: String, mender_first: bool) -> void:
	var at := Vector2(9000.0, 9000.0)
	var bay := _bay(at, 0)
	var s := _ship("support", at + Vector2(1200.0, 0.0))
	_long_work(s)
	# A drone that starts at the ship mends at once, one that starts at the bay is still on the way.
	var one: RepairDrone = world.spawn_repair_drone(bay, 0, s.global_position if mender_first else at, RepairDrone.MODE_BAY)
	var two: RepairDrone = world.spawn_repair_drone(bay, 0, at if mender_first else s.global_position, RepairDrone.MODE_BAY)
	bay.drones.append(one)
	bay.drones.append(two)
	var mender := one if mender_first else two
	var flyer := two if mender_first else one
	_watch(s, s.global_position)
	await _ticks(20)
	var listed := (world.repair_drones.find(mender) < world.repair_drones.find(flyer)) == mender_first
	var flying := flyer.target == s and not flyer.healing
	var mending := mender.target == s and mender.healing
	_case(case_name, "" if listed and flying and mending and _on(s) else "order in the list %s, one still flying %s, one mending %s, mark %s" % [listed, flying, mending, _on(s)])
	await _clear()
