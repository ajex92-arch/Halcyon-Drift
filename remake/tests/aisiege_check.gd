extends Node
## WHAT THIS IS: the check that a computer player knows the enemy mothership only where its team saw it last (the cases
## b1 to b17): the siege goals of a pilot, the push point of a squadron, what a pilot shoots at and keeps away from, a
## cached target, a squadron's Attack and the word at its end, the Admiral's view and its siege clock, a person's
## siege, and the switch --no-ms-memory.
##
## HOW IT WORKS: the world is stopped (no physics tick), the rocks, the enemy's turrets and defense posts are taken
## away, and each case calls the game's own functions by hand. "Moved unseen" means: the enemy mothership is put
## somewhere else, our team's "seen now" switch for it is cleared and the team's memory is asked to note it, as the
## end of a sight refresh does. New members are reached by get, call and has_method only, so that the file also loads
## on a game without them, where the cases then fail.
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --all-ai --no-pilots --no-jungle --no-admiral-ai --seed=7 --test=aisiege_check
## It prints one PASS or FAIL line a case and "aisiege_check: N failures (M checks)" last.
##
## WHO USES IT: main.gd loads it for --test=aisiege_check (it calls setup()).

## The running match.
var world: World
## How many cases failed.
var fails := 0
## How many cases were run.
var checks := 0
## The enemy mothership.
var _ms: Mothership
## Where the enemy mothership started.
var _home := Vector2.ZERO
## Our team's notebook.
var _ts: TeamState
## The pilot ships and minions a case made, taken away before the next one.
var _made: Array = []


## main.gd calls this once: stop the world and run the cases a few frames on.
func setup(w: World) -> void:
	world = w
	world.set_physics_process(false)
	_run.call_deferred()


## Every case, then the result.
func _run() -> void:
	for i in 5:
		await get_tree().process_frame
	_prepare()
	_b1_never_seen()
	_b2_seen_once()
	_b3_push_point()
	_b4_looked_and_empty()
	_b5_out_of_sight_in_reach()
	_b6_cached_target()
	_b7_squadron_attack()
	_b8_blocked_then_hidden()
	_b9_view_copies_the_record()
	_b10_view_made_late()
	_b11_siege_clock()
	_b12_switch()
	_b13_switch_off()
	_b14_leaves_a_lit_cell()
	_b15_really_gone()
	_b16_lost_attack_says_so()
	_b17_persons_siege()
	_b18_empty_siege_line()
	_b19_waypoint_asks_memory()
	_b20_empty_siege_row_goes()
	print("aisiege_check: %d failures (%d checks)" % [fails, checks])
	get_tree().quit()


# --- helpers -------------------------------------------------------------------------

## Count one case and print its line.
func _check(label: String, ok: bool, detail: String = "") -> void:
	checks += 1
	if not ok:
		fails += 1
	print("%s aisiege %s %s" % ["PASS" if ok else "FAIL", label, detail])


## No rocks, no enemy turrets or posts; keep the enemy mothership and its starting place.
func _prepare() -> void:
	world.asteroids.alive.fill(0)
	world.asteroids.queries.reset_clear()
	world.vision.rebuild_blocked()
	world.minion_director.next_wave = INF
	_ms = world.mothership(1)
	_home = _ms.global_position
	_ts = world.teams[0]
	for t in world.turrets.duplicate():
		if t.team == 1:
			world.combat.kill_silently(t)
	for t in world.posts.duplicate():
		if t.team == 1:
			world.combat.kill_silently(t)
	world.registry.rebuild_hashes()


## Take the last case's ships, squadrons and minions away, put the enemy mothership back, forget what our team
## remembers of it and end any siege and waypoint.
func _reset() -> void:
	for u: Variant in _made:
		if u != null and is_instance_valid(u) and (u as Unit).alive:
			world.combat.kill_silently(u as Unit)
	_made.clear()
	# Nothing stays lit from an earlier case's look (a lit spot would count as "looked and found it gone").
	world.vision.update_team(0, [])
	for s: Ship in world.ships.duplicate():
		if s.profile != null and s.profile.is_crew:
			world.combat.kill_silently(s)
	world.squads.clear()
	_ms.global_position = _home
	_ms.hull = _ms.hull_max
	# No enemy unit stays "seen now" from an earlier case's look (its mining drones would be picked as targets).
	for u: Unit in world.units:
		if u.team == 1:
			u.visible_mask &= ~1
	_ms.seen_mask &= ~1
	_ts.set("ems_t", -1.0)
	_ts.set("ems_lost", false)
	_ts.siege_lane = ""
	_ts.siege_phase = ""
	_ts.siege_by = ""
	_ts.waypoint = Vector2.INF
	_ts.defend_until = 0.0
	world.time = 700.0
	if world.has_meta("team_view_0"):
		world.remove_meta("team_view_0")
	world.registry.rebuild_hashes()


## A point `d` units up the middle lane from the enemy's end of it.
func _up_mid(d: float) -> Vector2:
	return Util.polyline_at(MapLayout.lane_points("mid", 1), d)


## Ask our team's memory to note the enemy mothership, as the end of a sight refresh does.
func _note() -> void:
	if _ts.has_method("note_enemy_ms"):
		_ts.call("note_enemy_ms")


## The enemy mothership is at `at` and our team sees it there.
func _seen_at(at: Vector2) -> void:
	_ms.global_position = at
	_ms.visible_mask |= 1
	_ms.seen_mask |= 1
	_note()


## The enemy mothership is at `at` and our team does not see it.
func _moved_unseen(at: Vector2) -> void:
	_ms.global_position = at
	_ms.visible_mask &= ~1
	_note()


## Our team lights the place `at` with a scout and finds what is there, by the game's own sight update.
func _look_at(at: Vector2) -> void:
	var scout := _pilot("scout", 0, 3)
	_put(scout, at, 0.0)
	world.vision.update_team(0, world.visibility.viewers(0))
	world.visibility.refresh(0)
	world.combat.kill_silently(scout)
	world.registry.rebuild_hashes()


## A computer pilot of `team` in a `hull` at seat `slot`, launched, with its controller off so only the case moves it.
func _pilot(hull: String, team: int, slot: int) -> Ship:
	var p := PilotProfile.new("siege-" + hull, team, slot, false)
	p.hull_id = hull
	p.role = "mid"
	world.profiles.append(p)
	world.pilot_ai[p] = PilotAI.new(world, p)
	var s := world.launch(p)
	s.controller = null
	if s.shields != null:
		s.shields.fill()
	s.fill_energy()
	_made.append(s)
	return s


## The brain of a pilot ship made by _pilot(), out of its opening and in the lane state.
func _brain(s: Ship) -> PilotAI:
	var b := world.pilot_ai[s.profile] as PilotAI
	b.opening_done = true
	b.state = "lane"
	b.fallback_t = 0.0
	return b


## Stand ship `s` at `at`, nose `rot`, at rest, every gun ready.
func _put(s: Ship, at: Vector2, rot: float) -> void:
	s.global_position = at
	s.rotation = rot
	s.velocity = Vector2.ZERO
	for m: WeaponMount in s.mounts:
		m.cd = 0.0
		m.hold = false
	world.registry.rebuild_hashes()


## A bought squadron of one `hull` for our team, its ship at `at`.
func _squad(hull: String, at: Vector2) -> Squad:
	var it: Dictionary = world.teams[0].production.spawn_now(hull, 1)
	var sq: Squad = world.squads.get(int(it["squad"])) as Squad
	for s: Ship in world.ships:
		if s.alive and s.profile != null and s.profile.is_crew and s.profile.squad_id == sq.id:
			_put(s, at, 0.0)
	sq.rally = Vector2i(at)
	return sq


## The first living ship of squadron `sq`.
func _guide(sq: Squad) -> Ship:
	return SquadronThink.live_ships(world, sq)[0]


## An order from our Admiral's seat for squadron `sq`, stamped with this tick.
func _order(kind: String, sq: Squad, target_kind: String, target: Variant) -> Dictionary:
	var o := Order.make(kind, 0, Rules.ADMIRAL_SEAT, true, {}, [sq.id], target_kind, target)
	o["tick"] = world.tick_count
	return o


## The goal a computer pilot's lane think gives ship `s` now.
func _goal(s: Ship) -> Vector2:
	var b := _brain(s)
	b.target = null
	b.lock_target = null
	b.goals.think_lane(s)
	return b.goal


## Our side of the middle lane, where the pilot ships of the goal cases wait.
func _wait_place() -> Vector2:
	var pts := MapLayout.lane_points("mid", 0)
	return Util.polyline_at(pts, Util.polyline_length(pts) * 0.45)


## A frigate of ours under an assault siege on the middle lane.
func _siege_frigate() -> Ship:
	_ts.siege_lane = "mid"
	_ts.siege_phase = "assault"
	var s := _pilot("flak", 0, 1)
	_put(s, _wait_place(), 0.0)
	return s


# --- the cases -------------------------------------------------------------------------

## b1: never seen, moved unseen: the assault goal stays where it was with the mothership at home.
func _b1_never_seen() -> void:
	_reset()
	var s := _siege_frigate()
	var at_home := _goal(s)
	_moved_unseen(_up_mid(6000.0))
	var after := _goal(s)
	_check("b1 never seen, moved unseen: the assault goal is where it was", after.distance_to(at_home) <= 200.0, "moved %.0f" % after.distance_to(at_home))


## b2: seen once, moved unseen: the goal stays at the seen place; seen again, it follows.
func _b2_seen_once() -> void:
	_reset()
	var s := _siege_frigate()
	_seen_at(_up_mid(3000.0))
	var at_seen := _goal(s)
	_moved_unseen(_up_mid(6000.0))
	var hidden := _goal(s)
	_seen_at(_up_mid(6000.0))
	var again := _goal(s)
	_check("b2 seen once, moved unseen: the goal stays at the seen place, and follows on sight", hidden.distance_to(at_seen) <= 200.0 and again.distance_to(at_seen) > 1000.0,
		"unseen %.0f, seen again %.0f" % [hidden.distance_to(at_seen), again.distance_to(at_seen)])


## b3: no enemy structure on the lane and our minions far up it: the push point ignores an unseen move.
func _b3_push_point() -> void:
	_reset()
	var pts := MapLayout.lane_points("mid", 0)
	var total := Util.polyline_length(pts)
	_made.append(world.spawn_minion(0, "fighter", "mid", Util.polyline_at(pts, total - 1500.0)))
	var before := GoalPoints.push_point(world, 0, "mid")
	_moved_unseen(_up_mid(6000.0))
	var after := GoalPoints.push_point(world, 0, "mid")
	var kept := before.distance_to(_home) >= SquadronRules.MOTHERSHIP_KEEP and before.distance_to(Util.polyline_at(pts, total - 900.0)) > 300.0
	_check("b3 the push point is the same before and after an unseen move", kept and after.distance_to(before) < 1.0,
		"moved %.0f; held off the mothership %s" % [after.distance_to(before), kept])


## b4: the spot is lit and empty, with a distant computer waypoint up: a mid pilot's goal is its goal with no siege and
## no waypoint; while gathering the stage goal stays; a sighting clears it.
func _b4_looked_and_empty() -> void:
	_reset()
	var s := _siege_frigate()
	var plain_lane := _ts.siege_lane
	_ts.siege_lane = ""
	var plain := _goal(s)
	_ts.siege_lane = plain_lane
	var top := MapLayout.lane_points("top", 0)
	_ts.set_waypoint(Util.polyline_at(top, 4000.0), false)
	_moved_unseen(_up_mid(9000.0))
	_look_at(_home + Vector2(0.0, 900.0))
	var lost := _goal(s)
	var lost_ok := lost.distance_to(plain) <= 1.0
	_ts.siege_phase = "gather"
	var gather := _goal(s)
	var stage := _ts.siege_stage_point("mid") + Vector2.from_angle(float(s.profile.slot) * 1.3) * 400.0
	var gather_ok := gather.distance_to(stage) <= 1.0
	_ts.siege_phase = "assault"
	_ts.waypoint = Vector2.INF
	_seen_at(_up_mid(9000.0))
	var found := _goal(s)
	var found_ok := found.distance_to(plain) > 1000.0
	_check("b4 looked and empty: the goal is the plain one; gathering keeps the stage goal; a sighting clears it",
		lost_ok and gather_ok and found_ok, "lost %.0f off plain, gather %.0f off stage, found %.0f off plain" % [lost.distance_to(plain), gather.distance_to(stage), found.distance_to(plain)])


## b5: unseen but in reach: it is not picked as a target, adds nothing to a torpedo's cover count, and a pilot farming
## minions keeps out of the guns' circle where the team knows them.
func _b5_out_of_sight_in_reach() -> void:
	_reset()
	var s := _pilot("flak", 0, 1)
	var near := _home + Vector2.from_angle(_ms.rotation + PI * 0.5) * (_ms.beam * 0.5 + 60.0)
	_put(s, near, _ms.rotation - PI * 0.5)
	var b := _brain(s)
	var r := PilotTargeting.engage_range(s)
	_ms.visible_mask |= 1
	var seen_pick: Unit = b.targeting.pick_target(s, r)
	var seen_cover: int = b.run._pd_cover(s, near)
	_ms.visible_mask &= ~1
	var unseen_pick: Unit = b.targeting.pick_target(s, r)
	var unseen_cover: int = b.run._pd_cover(s, near)
	_check("b5a in reach and unseen: not picked as a target", seen_pick == _ms and unseen_pick != _ms, "picked when seen %s, when unseen %s, the pick when seen: %s (reach %.0f, hull %.0f)" % [seen_pick == _ms, unseen_pick == _ms,
		"nothing" if seen_pick == null else "kind %d team %d at %.0f" % [seen_pick.kind, seen_pick.team, seen_pick.global_position.distance_to(near)], r, _ms.hull_dist(near)])
	_check("b5b in reach and unseen: no cover counted for it", seen_cover - unseen_cover == 2, "seen %d, unseen %d" % [seen_cover, unseen_cover])
	# The farm: the mothership has gone elsewhere unseen; a minion stands inside the reach of the guns where it was.
	var out := (_up_mid(9000.0) - _home).normalized()
	var at := _home + out * (_ms.half_len + Weapons.reach(Weapons.get_def("ms_ion")) * 0.5)
	_moved_unseen(_up_mid(9000.0))
	var foe := world.spawn_minion(1, "fighter", "mid", at)
	var front := world.spawn_minion(0, "fighter", "mid", at + out * 250.0)
	_made.append(foe)
	_made.append(front)
	foe.visible_mask |= 1
	_put(s, at + out * 500.0, out.angle() + PI)
	var farm: Unit = b.targeting.farm_target(s, front)
	_check("b5c the farm keeps out of the guns' circle where the team knows it", farm != foe, "picked the minion %s" % (farm == foe))


## b6: a pilot and a crew hold the mothership as their target; it goes out of sight: after two ticks neither has it as
## target or lock, and nobody fires at it.
func _b6_cached_target() -> void:
	_reset()
	var near := _home + Vector2.from_angle(_ms.rotation + PI * 0.5) * (_ms.beam * 0.5 + 500.0)
	var s := _pilot("flak", 0, 1)
	_put(s, near, _ms.rotation)
	var b := _brain(s)
	_ms.visible_mask |= 1
	b.target = _ms
	b.lock_target = _ms
	b.combat.steer(s)
	var fired_seen := s.controls.fire
	_put(s, near, _ms.rotation)
	_ms.visible_mask &= ~1
	b.target = _ms
	b.lock_target = _ms
	b.combat.steer(s)
	b.combat.steer(s)
	_check("b6a a pilot lets the unseen mothership go and does not fire", fired_seen and b.target == null and b.lock_target == null and not s.controls.fire,
		"fired when seen %s; unseen: target %s, lock %s, fire %s" % [fired_seen, b.target != null, b.lock_target != null, s.controls.fire])
	# A target removed from the game while the brain still holds it must not cut the tick short: the lock on the
	# unseen mothership, forgotten further down, is still forgotten.
	var gone := Unit.new()
	b.target = gone
	b.lock_target = _ms
	gone.free()
	b.combat.steer(s)
	_check("b6c a removed target left in the brain does not cut the tick short", b.lock_target == null, "lock still held %s" % (b.lock_target != null))
	_reset()
	var sq := _squad("flak", near)
	var g := _guide(sq)
	_ms.visible_mask |= 1
	SquadronThink.think(world, sq)
	var crew: Object = g.controller
	var engine := sq.engine
	engine["mode"] = "attack"
	engine["target"] = _ms.uid
	_put(g, near, _ms.rotation)
	crew.call("_steer", g)
	var crew_fired_seen := g.controls.fire
	_put(g, near, _ms.rotation)
	_ms.visible_mask &= ~1
	engine["mode"] = "attack"
	engine["target"] = _ms.uid
	crew.call("_steer", g)
	crew.call("_steer", g)
	var held: bool = crew.get("target") == _ms or crew.get("lock_target") == _ms
	_check("b6b a crew lets the unseen mothership go and does not fire", crew_fired_seen and not held and not g.controls.fire,
		"fired when seen %s; unseen: held %s, fire %s" % [crew_fired_seen, held, g.controls.fire])


## b7: a bought frigate under an Attack on the mothership with a Move listed: hidden, it moves to the seen place; seen,
## it attacks; the spot lit and empty, the listed Move stands.
func _b7_squadron_attack() -> void:
	_reset()
	var sq := _squad("flak", _wait_place())
	var goal := Vector2i(_wait_place() + Vector2(0.0, 3000.0))
	_seen_at(_up_mid(3000.0))
	sq.order = _order(OrderKinds.ATTACK, sq, "unit", _ms.uid)
	sq.order_list = [_order(OrderKinds.MOVE, sq, "point", goal)]
	SquadronThink.think(world, sq)
	var first := str(sq.engine.get("mode", ""))
	_moved_unseen(_up_mid(6000.0))
	SquadronThink.think(world, sq)
	var hidden_mode := str(sq.engine.get("mode", ""))
	var hidden_off := (sq.engine.get("anchor", Vector2.ZERO) as Vector2).distance_to(_up_mid(3000.0))
	_check("b7a hidden: the squadron moves to the seen place", first == "attack" and hidden_mode == "move" and hidden_off <= 1.0, "%s, then %s %.0f off the seen place" % [first, hidden_mode, hidden_off])
	_seen_at(_up_mid(6000.0))
	SquadronThink.think(world, sq)
	var seen_mode := str(sq.engine.get("mode", ""))
	_moved_unseen(_up_mid(12000.0))
	# (A last sight counts for some seconds, TeamState.LOST_AFTER_S: the look comes after them.)
	world.time += 9.0
	_look_at(_up_mid(6000.0))
	SquadronThink.think(world, sq)
	var kind := str(sq.order.get("kind", ""))
	_check("b7b seen: it attacks; the spot lit and empty: the listed Move stands", seen_mode == "attack" and kind == OrderKinds.MOVE and Vector2i(sq.order.get("target")) == goal,
		"seen %s, then order %s" % [seen_mode, kind])


## b8: blocked on the way under the move, then seen, then hidden elsewhere before the retry: it goes to the new known
## place at once.
func _b8_blocked_then_hidden() -> void:
	_reset()
	var sq := _squad("flak", _wait_place())
	_seen_at(_up_mid(3000.0))
	sq.order = _order(OrderKinds.ATTACK, sq, "unit", _ms.uid)
	SquadronThink.think(world, sq)
	_moved_unseen(_up_mid(6000.0))
	SquadronThink.think(world, sq)
	sq.engine["blocked_until"] = world.tick_count + SquadronRules.RETRY_TICKS
	sq.engine["blocked_at"] = _guide(sq).global_position
	_seen_at(_up_mid(4500.0))
	SquadronThink.think(world, sq)
	_moved_unseen(_up_mid(1500.0))
	SquadronThink.think(world, sq)
	var off := (sq.engine.get("anchor", Vector2.ZERO) as Vector2).distance_to(_up_mid(4500.0))
	_check("b8 blocked, seen, hidden again: the anchor is the new known place", off <= 1.0, "%.0f off it, blocked %s" % [off, sq.engine.get("blocked", false)])


## b9: sighted by a refresh, then moved and the last scout killed before the next one: the Admiral's view has the
## record, not the newer place.
func _b9_view_copies_the_record() -> void:
	_reset()
	var at := _up_mid(3000.0)
	_ms.global_position = at
	var scout := _pilot("scout", 0, 3)
	_put(scout, at + Vector2(0.0, 900.0), 0.0)
	world.vision.update_team(0, world.visibility.viewers(0))
	world.visibility.refresh(0)
	var view := TeamView.new(world, 0, AdmiralProfile.for_team(0, Game.options))
	view.refresh()
	var first := view.enemy_ms_pos()
	_ms.global_position = _up_mid(6000.0)
	world.combat.kill_silently(scout)
	world.time += 1.0
	view.refresh()
	_check("b9 the view keeps the record, not a place nobody saw", view.enabled() and first == at and view.enemy_ms_pos() == at,
		"first %.0f off, then %.0f off" % [first.distance_to(at), view.enemy_ms_pos().distance_to(at)])


## b10: a view first made after the mothership moved unseen has the starting place.
func _b10_view_made_late() -> void:
	_reset()
	_moved_unseen(_up_mid(6000.0))
	var view := TeamView.new(world, 0, AdmiralProfile.for_team(0, Game.options))
	var at := view.enemy_ms_pos()
	_check("b10 a view made late has the starting place", view.enabled() and at.distance_to(world.map.mothership_pos[1]) < 1.0, "%.0f off it" % at.distance_to(world.map.mothership_pos[1]))


## b11: the record lost and a big ship at the remembered spot: no contact starts; an assault that had taken 15% of the
## hull is off just after 300 s lost, not before.
func _b11_siege_clock() -> void:
	for taken: bool in [false, true]:
		_reset()
		var big := _pilot("destroyer", 0, 1)
		_put(big, _home + Vector2(0.0, 900.0), 0.0)
		if taken:
			_ms.hull = _ms.hull_max * 0.8
			_seen_at(_home)
		var prof := AdmiralProfile.for_team(0, Game.options)
		var siege := AdmiralSiege.new(world, 0, AdmiralLanes.new(world, 0), prof)
		_ts.siege_lane = "mid"
		_ts.siege_phase = "assault"
		_ts.siege_by = "ai"
		_ts.siege_t = world.time
		# The view is brought up to date while the mothership is still where it was last seen.
		siege.view.refresh()
		if taken:
			# Contact was made before, at full hull; the view has read the hull as it is now.
			siege.set("contact_t", world.time - 10.0)
			siege.set("contact_ms_hp", 1.0)
		_moved_unseen(_up_mid(9000.0))
		# (A last sight counts for some seconds: the look comes after them.)
		world.time += 9.0
		_look_at(_home + Vector2(0.0, 1500.0))
		# (The game runs the clock only while a siege is on, so the case does too.)
		var from := world.time
		siege._run_siege(_ts, 1)
		var contact := float(siege.get("contact_t"))
		world.time = from + 299.0
		if _ts.siege_lane != "":
			siege._run_siege(_ts, 1)
		var on_at_299 := _ts.siege_lane != ""
		world.time = from + 301.0
		if _ts.siege_lane != "":
			siege._run_siege(_ts, 1)
		var off_at_301 := _ts.siege_lane == ""
		if not taken:
			_check("b11a lost: a big ship at the remembered spot makes no contact", contact == 0.0, "contact_t %.0f" % contact)
		else:
			_check("b11b lost with 15% of the hull taken: off just after 300 s, not before", on_at_299 and off_at_301, "on at 299 s %s, off at 301 s %s" % [on_at_299, off_at_301])


## b12: --no-ms-memory is carried by a recording's header; given as "0" it is not, and the memory is on.
func _b12_switch() -> void:
	_reset()
	var had: Variant = Game.options.get("no-ms-memory")
	Game.options["no-ms-memory"] = true
	var word := OrderLog.opts_word()
	var back := {}
	ReplayOptions._sim_options(back, word)
	var off_state: Variant = TeamState.new(0, world).get("ms_memory")
	Game.options["no-ms-memory"] = "0"
	var word0 := OrderLog.opts_word()
	var on_state: Variant = TeamState.new(0, world).get("ms_memory")
	if had == null:
		Game.options.erase("no-ms-memory")
	else:
		Game.options["no-ms-memory"] = had
	_check("b12 the switch is in the recording's header and turns the memory off; \"0\" leaves it on",
		word.contains("no-ms-memory") and back.get("no-ms-memory") == true and off_state == false and not word0.contains("no-ms-memory") and on_state == true,
		"header %s, given back %s, memory %s; with 0: header %s, memory %s" % [word, back.get("no-ms-memory"), off_state, word0, on_state])


## b13 (a control): with --no-ms-memory the goal after an unseen move is the goal at the live place.
func _b13_switch_off() -> void:
	_reset()
	var had: Variant = _ts.get("ms_memory")
	_ts.set("ms_memory", false)
	var s := _siege_frigate()
	_seen_at(_up_mid(6000.0))
	var live := _goal(s)
	_seen_at(_home)
	_moved_unseen(_up_mid(6000.0))
	var unseen := _goal(s)
	if had != null:
		_ts.set("ms_memory", had)
	_check("b13 with the memory off the goal is the live one (control)", unseen.distance_to(live) <= 200.0, "%.0f off" % unseen.distance_to(live))


## b14: the mothership moves out of sight while the place of the last sight is still lit (it stepped into a dark
## cell): the Attack stands, the squadron moves to that place, sees the ship again and fires.
func _b14_leaves_a_lit_cell() -> void:
	_reset()
	var sq := _squad("flak", _wait_place())
	var at := _up_mid(3000.0)
	_seen_at(at)
	sq.order = _order(OrderKinds.ATTACK, sq, "unit", _ms.uid)
	SquadronThink.think(world, sq)
	_moved_unseen(_up_mid(12000.0))
	world.time += 0.2
	_look_at(at)
	SquadronThink.think(world, sq)
	var kind := str(sq.order.get("kind", ""))
	var mode := str(sq.engine.get("mode", ""))
	var off := (sq.engine.get("anchor", Vector2.ZERO) as Vector2).distance_to(at)
	_seen_at(_up_mid(3400.0))
	SquadronThink.think(world, sq)
	var seen_mode := str(sq.engine.get("mode", ""))
	var g := _guide(sq)
	_put(g, _ms.global_position + Vector2.from_angle(_ms.rotation + PI * 0.5) * (_ms.beam * 0.5 + 500.0), _ms.rotation)
	sq.engine["target"] = _ms.uid
	var crew: Object = g.controller
	crew.call("_steer", g)
	crew.call("_steer", g)
	_check("b14 out of a lit cell: the Attack stands, it moves to the last seen place, sees the ship again and fires",
		kind == OrderKinds.ATTACK and mode == "move" and off <= 1.0 and seen_mode == "attack" and g.controls.fire,
		"order %s, mode %s %.0f off; seen again: %s, fire %s" % [kind, mode, off, seen_mode, g.controls.fire])


## b15: really gone: the Attack ends, not earlier than 8 seconds after the last sight. Never seen in the match, a
## look at the starting place says "lost" at once.
func _b15_really_gone() -> void:
	_reset()
	var sq := _squad("flak", _wait_place())
	var at := _up_mid(3000.0)
	_seen_at(at)
	var seen_t := world.time
	sq.order = _order(OrderKinds.ATTACK, sq, "unit", _ms.uid)
	SquadronThink.think(world, sq)
	_moved_unseen(_up_mid(12000.0))
	var kinds: Array[String] = []
	for after: float in [0.2, 7.9, 8.1]:
		world.time = seen_t + after
		_look_at(at)
		SquadronThink.think(world, sq)
		kinds.append(str(sq.order.get("kind", "")))
	_reset()
	_moved_unseen(_up_mid(12000.0))
	_look_at(_home + Vector2(0.0, 900.0))
	var never := bool(_ts.known_ems()["lost"])
	_check("b15 really gone: the Attack stands at 0.2 and 7.9 s after the last sight and ends at 8.1; never seen: lost at once",
		kinds == [OrderKinds.ATTACK, OrderKinds.ATTACK, OrderKinds.STOP] and never, "orders %s, never seen lost %s" % [str(kinds), never])


## b16: the end of an Attack on a lost mothership says so to a human Admiral, once for one order: two squadrons
## under the same Attack file one "order_refused" event (reason "gone", marked as an ended Attack), one alert
## "Attack ended"; a computer Admiral's team gets none. An order that is really refused still says "Order refused".
func _b16_lost_attack_says_so() -> void:
	var said := {}
	for seat: String in ["human", "ai"]:
		_reset()
		var had: String = world.teams[0].admiral
		world.teams[0].admiral = seat
		var a := _squad("flak", _wait_place())
		var b := _squad("flak", _wait_place() + Vector2(0.0, 600.0))
		_seen_at(_up_mid(3000.0))
		a.order = _order(OrderKinds.ATTACK, a, "unit", _ms.uid)
		b.order = a.order.duplicate()
		SquadronThink.think(world, a)
		SquadronThink.think(world, b)
		_moved_unseen(_up_mid(12000.0))
		world.time += 9.0
		_look_at(_up_mid(3000.0))
		var cursor := world.events_rts.next_index(0)
		SquadronThink.think(world, a)
		SquadronThink.think(world, b)
		var list := AlertList.new(0)
		var n := 0
		for rec: Dictionary in world.events_rts.read_from(0, cursor):
			if str(rec["kind"]) == "order_refused" and str((rec["data"] as Dictionary).get("reason", "")) == "gone":
				n += 1
				list.on_event(rec, int(rec["tick"]))
		var lines := list.live(world.tick_count)
		said[seat] = [n, lines.size(), "" if lines.is_empty() else str((lines[0] as Dictionary)["text"]), str(a.order.get("kind", "")), str(b.order.get("kind", ""))]
		world.teams[0].admiral = had
	_check("b16 the lost Attack of a human Admiral is said once for one order; a computer Admiral's is not said",
		said["human"] == [1, 1, "Attack ended", OrderKinds.STOP, OrderKinds.STOP] and said["ai"] == [0, 0, "", OrderKinds.STOP, OrderKinds.STOP],
		"events, lines, text, orders: human %s, computer %s" % [str(said["human"]), str(said["ai"])])
	# The line under the headline, and an order that is really refused (a waiting Attack on a unit that is gone).
	var tips: Dictionary = (load("res://scripts/ui/rts/alert_feed.gd") as Script).get_script_constant_map().get("PLAIN_TIPS", {})
	_check("b16 the headline's line says what was seen",
		str(tips.get("attack_ended", "")) == "The enemy mothership is not where it was last seen.", str(tips.get("attack_ended", "")))
	_reset()
	var had_seat: String = world.teams[0].admiral
	world.teams[0].admiral = "human"
	var c := _squad("flak", _wait_place())
	c.order = {}
	c.order_list = [{"kind": OrderKinds.ATTACK, "target_kind": "unit", "target": 999999, "tick": 0, "settings": {}}]
	var from := world.events_rts.next_index(0)
	SquadronThink.think(world, c)
	var refused := AlertList.new(0)
	for rec: Dictionary in world.events_rts.read_from(0, from):
		refused.on_event(rec, int(rec["tick"]))
	var rows := refused.live(world.tick_count)
	var shown := "" if rows.is_empty() else str((rows[0] as Dictionary)["text"])
	_check("b16 a really refused order still says Order refused", shown == "Order refused", shown)
	world.teams[0].admiral = had_seat


## b17: a person's siege is not dropped by the pilots for a lost mothership; a computer Admiral's is.
func _b17_persons_siege() -> void:
	_reset()
	var s := _siege_frigate()
	_ts.siege_lane = ""
	var plain := _goal(s)
	_ts.siege_lane = "mid"
	_moved_unseen(_up_mid(9000.0))
	_look_at(_home + Vector2(0.0, 900.0))
	_ts.siege_by = "ai"
	var ai_off := _goal(s).distance_to(plain)
	_ts.siege_by = "human"
	var human_off := _goal(s).distance_to(plain)
	_check("b17 lost: a computer Admiral's siege is left, a person's is flown on", ai_off <= 1.0 and human_off > 1000.0,
		"off the plain goal: computer %.0f, person %.0f" % [ai_off, human_off])


## b18: a person's siege on an empty place says so in the Admiral's feed, once for each siege, and a waypoint away
## from the enemy mothership ends it; a computer Admiral's siege and the deputy's say nothing.
func _b18_empty_siege_line() -> void:
	_reset()
	var had: String = world.teams[0].admiral
	world.teams[0].admiral = "human"
	_siege_frigate()
	_ts.siege_by = "human"
	_ts.siege_t = world.time
	var rules := AlertRules.new()
	rules.setup(world, 0)
	rules.poll()
	var said := [_siege_count()]
	_moved_unseen(_up_mid(9000.0))
	world.time += 9.0
	_look_at(_home + Vector2(0.0, 900.0))
	rules.poll()
	rules.poll()
	said.append(_siege_count())
	_ts.siege_t = world.time + 1.0
	rules.poll()
	said.append(_siege_count())
	_ts.siege_t = world.time + 2.0
	_ts.siege_by = "deputy"
	rules.poll()
	world.teams[0].admiral = "ai"
	_ts.siege_by = "ai"
	rules.poll()
	said.append(_siege_count())
	_check("b18 the empty siege is said once for each siege, and only a person's", said == [0, 1, 2, 2],
		"raises after: not lost, lost polled twice, a new siege, deputy's and computer's: %s" % str(said))
	var tips: Dictionary = (load("res://scripts/ui/rts/alert_feed.gd") as Script).get_script_constant_map().get("PLAIN_TIPS", {})
	_check("b18 the line says how to end it", str(tips.get("siege_empty", "")) == "Your siege found no mothership here. Move the waypoint to end it.",
		str(tips.get("siege_empty", "")))
	world.teams[0].admiral = "human"
	_ts.siege_by = "human"
	var msg: String = world.command.set_waypoint(0, world.mothership(0).global_position, true, true)
	_check("b18 moving the waypoint ends the siege", msg == "" and _ts.siege_lane == "" and _ts.siege_phase == "", "'%s', lane '%s'" % [msg, _ts.siege_lane])
	world.teams[0].admiral = had


## b19: a person's waypoint starts a siege by where the team last saw the enemy mothership, never by where it really is,
## and none once that place has been looked at and found empty. A computer's waypoint reads the live hull as before.
func _b19_waypoint_asks_memory() -> void:
	_reset()
	var had: String = world.teams[0].admiral
	world.teams[0].admiral = "human"
	var mark: Vector2 = world.map.mothership_pos[1]
	# It has left its start unseen: a waypoint on the mark still starts a siege.
	_moved_unseen(_up_mid(12000.0))
	var apart := _ms.hull_dist(mark)
	world.command.set_waypoint(0, mark, true, true)
	var on_mark := _ts.siege_phase
	# A waypoint tried where it really is, unseen, starts none (and tells nothing).
	world.command.set_waypoint(0, _ms.global_position, true, true)
	var on_real := _ts.siege_phase
	_check("b19 the siege starts on the last known place, not on the unseen real one", apart > 6000.0 and on_mark == "assault" and on_real == "",
		"real hull %.0f from the mark: on the mark '%s', on the real place '%s'" % [apart, on_mark, on_real])
	# Looked at the known place and found it gone: no waypoint starts a siege, and it ends the empty one.
	_reset()
	_moved_unseen(_up_mid(5000.0))
	world.time += 9.0
	_look_at(_home + Vector2(0.0, 900.0))
	var lost := bool(_ts.known_ems()["lost"])
	_ts.siege_lane = "mid"
	_ts.siege_phase = "assault"
	_ts.siege_by = "human"
	var near := _ms.hull_dist(mark)
	world.command.set_waypoint(0, mark, true, true)
	_check("b19 looked for and not found: a new waypoint ends the empty siege and starts none", lost and near < 6000.0 and _ts.siege_phase == "" and _ts.siege_lane == "",
		"lost %s, real hull %.0f from the point, phase '%s'" % [lost, near, _ts.siege_phase])
	# A computer's waypoint that declares a siege asks the live hull, as before.
	_reset()
	_moved_unseen(_up_mid(12000.0))
	world.command.set_waypoint(0, _ms.global_position, true, false)
	_check("b19 a computer's waypoint still reads the live hull", _ts.siege_phase == "assault", "phase '%s'" % _ts.siege_phase)
	world.teams[0].admiral = had


## b20: the "Siege empty" row goes at the next look once the siege has ended or the mothership is seen again.
func _b20_empty_siege_row_goes() -> void:
	var list := world.alerts[0] as AlertList
	var had: String = world.teams[0].admiral
	var seen := []
	for how: String in ["a waypoint ends the siege", "the mothership is seen again"]:
		_reset()
		list.drop_in_cell("siege_empty", null)
		world.teams[0].admiral = "human"
		_siege_frigate()
		_ts.siege_by = "human"
		_ts.siege_t = world.time + 3.0 + float(seen.size())
		var rules := AlertRules.new()
		rules.setup(world, 0)
		_moved_unseen(_up_mid(9000.0))
		world.time += 9.0
		_look_at(_home + Vector2(0.0, 900.0))
		rules.poll()
		var up := _siege_count()
		if how == "the mothership is seen again":
			_seen_at(_up_mid(9000.0))
		else:
			world.command.set_waypoint(0, world.mothership(0).global_position, true, true)
		rules.poll()
		seen.append([up, _siege_count()])
	_check("b20 the empty siege row goes once the siege ends or the mothership is seen again", seen == [[1, 0], [1, 0]],
		"rows before and after, waypoint then seen: %s" % str(seen))
	list.drop_in_cell("siege_empty", null)
	world.teams[0].admiral = had


## How often the "no mothership here" alert of team 0 was raised (the list merges one kind of the team into one alert).
func _siege_count() -> int:
	for a: Dictionary in (world.alerts[0] as AlertList).live(world.tick_count):
		if str(a["kind"]) == "siege_empty":
			return int(a["count"])
	return 0
