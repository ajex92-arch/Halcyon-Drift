extends Node
## WHAT THIS IS: the check that the computer Admiral's bought big ships take part in its assault on the enemy mothership
## (the cases a1 to a12): who is ordered and with what, the release when the assault ends, the siege clock when only a
## yard crew's ship is there, the switch --no-siege-fleet, and a bought Destroyer turning its side to the mothership.
##
## HOW IT WORKS: real bought squadrons and real orders on a running world with no computer pilots and no computer
## Admiral; each case makes its own AdmiralFleet or AdmiralSiege and calls it by hand. The enemy's turrets and defense
## posts are taken away and the guns of the enemy units that stand about are held, so that nothing is shot down. "Seen"
## means a scout of ours stands by the enemy mothership. New members are reached by get, call and has_method only, so
## that the file also loads on a game without them, where the cases then fail.
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --all-ai --no-pilots --no-jungle --no-admiral-ai --seed=7 --test=aisiege2_check
## It prints one PASS or FAIL line a case and "aisiege2_check: N failures (M checks)" last.
##
## WHO USES IT: main.gd loads it for --test=aisiege2_check (it calls setup()).

## The running match.
var world: World
## How many cases failed.
var fails := 0
## How many cases were run.
var checks := 0
## True once the cases have been started.
var _started := false
## The enemy mothership.
var _ms: Mothership
## Where the enemy mothership started.
var _home := Vector2.ZERO
## Our team's notebook.
var _ts: TeamState
## The pilot ships a case made, taken away before the next one.
var _made: Array = []
## Units whose guns are held while the world runs.
var _quiet: Array = []
## Our ships that are kept whole while the world runs.
var _whole: Array = []


## main.gd calls this once: no minion waves.
func setup(w: World) -> void:
	world = w
	world.minion_director.next_wave = INF


## Start the cases on the first physics tick.
func _physics_process(_dt: float) -> void:
	if _started or world == null:
		return
	_started = true
	_run()


## Every case, then the result.
func _run() -> void:
	_prepare()
	await _a1_seen()
	await _a2_not_seen()
	await _a3_called_off()
	await _a4_fall_back()
	await _a5_controls()
	_a6_crew_alone()
	_a7_crew_late()
	_a8_pilot_after_crew()
	_a9_record_lost()
	_a10_switch()
	await _a11_unpark()
	await _a12_destroyer_side_on()
	await _reset()
	print("aisiege2_check: %d failures (%d checks)" % [fails, checks])
	get_tree().quit()


# --- helpers -------------------------------------------------------------------------

## Count one case and print its line.
func _check(label: String, ok: bool, detail: String = "") -> void:
	checks += 1
	if not ok:
		fails += 1
	print("%s aisiege2 %s | %s" % ["PASS" if ok else "FAIL", label, detail])


## No rocks, no enemy turrets or posts; keep the enemy mothership and its starting place.
func _prepare() -> void:
	world.asteroids.alive.fill(0)
	world.asteroids.queries.reset_clear()
	world.vision.rebuild_blocked()
	_ms = world.mothership(1)
	_home = _ms.global_position
	_ts = world.teams[0]
	for t in world.turrets.duplicate():
		if t.team == 1:
			world.combat.kill_silently(t)
	for t in world.posts.duplicate():
		if t.team == 1:
			world.combat.kill_silently(t)


## Run the world `n` ticks, the held guns held and the kept ships whole.
func _ticks(n: int) -> void:
	for i in n:
		for u: Variant in _quiet:
			if is_instance_valid(u):
				for m: WeaponMount in (u as Unit).get("mounts"):
					m.cd = 100.0
		for u: Variant in _whole:
			if is_instance_valid(u) and (u as Ship).alive:
				var s := u as Ship
				s.hull = s.hull_max
				if s.shields != null:
					s.shields.fill()
		await get_tree().physics_frame


## Take every ship and squadron away, put the enemy mothership back unseen, forget what our team remembers of it, end
## any siege and alarm, and let the view be made afresh.
func _reset() -> void:
	for s: Ship in world.ships.duplicate():
		if s.profile != null and (s.profile.is_crew or _made.has(s)):
			world.combat.kill_silently(s)
	_made.clear()
	_whole.clear()
	_quiet.clear()
	world.squads.clear()
	for t in 2:
		var p: Production = world.teams[t].production
		p.items.clear()
		p.repeat.clear()
		p.capacity.reserved = 0
		p._cap_blocked = false
		world.teams[t].treasury = 0.0
		world.teams[t].admiral = "ai"
	_ms.global_position = _home
	_ms.hull = _ms.hull_max
	_quiet.append(_ms)
	_ts.siege_lane = ""
	_ts.siege_phase = ""
	_ts.siege_by = ""
	_ts.defend_point = Vector2.INF
	_ts.defend_until = 0.0
	_ts.set("siege_fleet", true)
	await _ticks(40)
	_ts.set("ems_t", -1.0)
	_ts.set("ems_lost", false)
	world.time = maxf(world.time, 1500.0) + 100.0
	if world.has_meta("team_view_0"):
		world.remove_meta("team_view_0")


## A point `d` units up the middle lane from the enemy's end of it.
func _up_mid(d: float) -> Vector2:
	return Util.polyline_at(MapLayout.lane_points("mid", 1), d)


## A place `off` units from the side of the enemy mothership's hull where it started.
func _beside(off: float) -> Vector2:
	return _home + Vector2.from_angle(_ms.rotation + PI * 0.5) * (_ms.beam * 0.5 + off)


## Stand ship `s` at `at`, nose `rot`, at rest.
func _put(s: Ship, at: Vector2, rot: float) -> void:
	s.global_position = at
	s.rotation = rot
	s.velocity = Vector2.ZERO


## A pilot ship of `team` in a `hull` at seat `slot`, at `at`, with no brain: it only stands (and sees).
func _pilot(hull: String, team: int, slot: int, at: Vector2) -> Ship:
	var p := PilotProfile.new("siege2-" + hull, team, slot, false)
	p.hull_id = hull
	p.role = "mid"
	world.profiles.append(p)
	world.pilot_ai[p] = PilotAI.new(world, p)
	var s := world.launch(p)
	s.controller = null
	_put(s, at, 0.0)
	_made.append(s)
	return s


## A scout of ours by the enemy mothership, kept whole: our team sees it.
func _see() -> void:
	var s := _pilot("scout", 0, 3, _ms.global_position + Vector2.from_angle(_ms.rotation + PI * 0.5) * (_ms.beam * 0.5 + 900.0))
	# (Not a lane pilot: the fleet's help for outnumbered pilots must not count this one.)
	s.profile.role = "admiral"
	_whole.append(s)
	await _ticks(40)


## A bought squadron of `count` ships of `hull` for our team at `at`.
func _buy(hull: String, at: Vector2, count: int = 1) -> Squad:
	var it: Dictionary = world.teams[0].production.spawn_now(hull, count)
	var sq: Squad = world.squads.get(int(it["squad"])) as Squad
	for i in sq.member_uids.size():
		_put(world.by_uid.get(sq.member_uids[i]) as Ship, at + Vector2(float(i) * 120.0, 0.0), (_home - at).angle())
	return sq


## The first ship of squadron `sq`.
func _first(sq: Squad) -> Ship:
	return world.by_uid.get(sq.member_uids[0]) as Ship


## A fleet layer of our team: the standard profile with fleet_play on, the orders applied 18 ticks after they are sent,
## no merging, and the unpark row at `unpark_s` seconds (0 = off).
func _fleet(unpark_s: int = 0) -> AdmiralFleet:
	var prof := AdmiralProfile.make("standard", 0)
	prof.set_value("fleet_play", 1)
	prof.set_value("fleet_order_delay_ticks", 18000)
	prof.set_value("fleet_merge", 0)
	prof.set_value("fleet_unpark_s", unpark_s * 1000)
	return AdmiralFleet.new(world, 0, AdmiralLanes.new(world, 0), null, prof)


## One think of `fleet`, in the attack posture unless `retreat`, and the 18 ticks its orders take to land.
func _think(fleet: AdmiralFleet, retreat: bool = false) -> void:
	fleet.posture.state = AdmiralPosture.RETREAT if retreat else AdmiralPosture.ATTACK
	fleet.posture.switched_at = world.time - 1.0
	fleet.think(_ts)
	await _ticks(20)


## The kind of the standing order of `sq` ("" for none).
func _kind(sq: Squad) -> String:
	return str(sq.order.get("kind", ""))


## True when `sq` stands an Attack on the enemy mothership.
func _attacks_ms(sq: Squad) -> bool:
	return _kind(sq) == OrderKinds.ATTACK and int(sq.order.get("target", 0)) == _ms.uid


## The point of the standing Move of `sq` (INF when it stands no Move).
func _move_to(sq: Squad) -> Vector2:
	if _kind(sq) != OrderKinds.MOVE or not (sq.order.get("target") is Vector2i):
		return Vector2.INF
	return Vector2(sq.order["target"] as Vector2i)


## An assault on the middle lane, the enemy mothership seen (unless `seen` is false), and bought ships of ours waiting
## far down the lane: {"des" (a Destroyer), "flak" (a Flak Frigate), "fig" (a fighter squadron), "cor" (a corvette)}.
func _scene(seen: bool = true) -> Dictionary:
	await _reset()
	var at := _up_mid(16000.0)
	var out := {"des": _buy("destroyer", at), "flak": _buy("flak", at + Vector2(400.0, 0.0)),
		"fig": _buy("fighter", at + Vector2(0.0, 500.0), 4), "cor": _buy("logistics", at + Vector2(400.0, 500.0))}
	_ts.siege_lane = "mid"
	_ts.siege_phase = "assault"
	_ts.siege_by = "ai"
	_ts.siege_t = world.time
	if seen:
		await _see()
	return out


# --- the cases -------------------------------------------------------------------------

## a1: a computer team in an assault that sees the mothership: a free Destroyer and a Flak Frigate get an Attack on it,
## the fighters and the corvette get the goal lane's Move, and no big ship joins a helper group.
func _a1_seen() -> void:
	var c: Dictionary = await _scene()
	# Pilots of ours outnumbered on the top lane, beside the waiting squadrons: a helper group is called for.
	var top := Util.polyline_at(MapLayout.lane_points("top", 0), 9000.0)
	_whole.append(_pilot("scout", 0, 4, top))
	for i in 3:
		var foe := _pilot("destroyer", 1, i, top + Vector2(1200.0, float(i) * 300.0))
		_quiet.append(foe)
		_whole.append(foe)
	for key: String in ["des", "flak"]:
		for uid: int in (c[key] as Squad).member_uids:
			_put(world.by_uid.get(uid) as Ship, top + Vector2(-2500.0, 0.0 if key == "des" else 400.0), 0.0)
	await _ticks(40)
	var fleet := _fleet()
	await _think(fleet)
	var seen := _ms.visible_to(0)
	_check("a1a a Destroyer and a Flak Frigate get an Attack on the mothership", seen and _attacks_ms(c["des"]) and _attacks_ms(c["flak"]),
		"seen %s, destroyer %s, flak %s" % [seen, _kind(c["des"]), _kind(c["flak"])])
	_check("a1b fighters and the corvette get a Move", _kind(c["fig"]) == OrderKinds.MOVE and _kind(c["cor"]) == OrderKinds.MOVE, "%s %s" % [_kind(c["fig"]), _kind(c["cor"])])
	var help: Array = (fleet.get("_help") as Dictionary).get("ids", [])
	_check("a1c a helper group is out and no big ship is in it", not help.is_empty() and not help.has((c["des"] as Squad).id) and not help.has((c["flak"] as Squad).id),
		"helpers %s, big %d %d, needs %s, posture %s, goal '%s'" % [help, (c["des"] as Squad).id, (c["flak"] as Squad).id, fleet.help_needs(), fleet.posture.state, fleet.influence.goal])
	var tick_was := int((c["des"] as Squad).order.get("tick", -1))
	world.time += 6.0
	await _think(fleet)
	_check("a1d past the resend gap the Attack stands and is not sent again", _attacks_ms(c["des"]) and int((c["des"] as Squad).order.get("tick", -1)) == tick_was,
		"%s, tick %d was %d" % [_kind(c["des"]), int((c["des"] as Squad).order.get("tick", -1)), tick_was])


## a2: not seen: the big ships get a Move within 500 of where it is remembered, also a jammed frigate that holds a Move
## 1,500 from there; once it is seen they get the Attack.
func _a2_not_seen() -> void:
	var c: Dictionary = await _scene(false)
	_ms.global_position = _up_mid(7000.0)
	await _ticks(40)
	var flak: Squad = c["flak"]
	var old := _home + (_up_mid(16000.0) - _home).normalized() * 1500.0
	world.orders.submit(Order.make(OrderKinds.MOVE, 0, Rules.ADMIRAL_SEAT, true, {}, [flak.id], "point", Order.point(old)))
	await _ticks(20)
	var held := _move_to(flak).distance_to(_home)
	world.time += 6.0
	var fleet := _fleet()
	await _think(fleet)
	var d_des := _move_to(c["des"]).distance_to(_home)
	var d_flak := _move_to(flak).distance_to(_home)
	_check("a2a unseen: the big ships are moved to where it is remembered", not _ms.visible_to(0) and d_des <= 500.0 and d_flak <= 500.0 and held > 500.0 and held < 2000.0,
		"destroyer %.0f, flak %.0f off it (flak held a Move %.0f off)" % [d_des, d_flak, held])
	_ms.global_position = _home
	await _see()
	world.time += 6.0
	await _think(fleet)
	_check("a2b seen: they get the Attack", _attacks_ms(c["des"]) and _attacks_ms(flak), "destroyer %s, flak %s" % [_kind(c["des"]), _kind(flak)])


## a3: the siege is called off while the home alarm is on, inside the resend gap: each big ship gets one Move to its
## rally point at the first think, and no Attack stands.
func _a3_called_off() -> void:
	var c: Dictionary = await _scene()
	var fleet := _fleet()
	await _think(fleet)
	var was := _attacks_ms(c["des"]) and _attacks_ms(c["flak"])
	_ts.siege_lane = ""
	_ts.siege_phase = ""
	_ts.defend_point = MapLayout.mothership_pos(0)
	_ts.defend_until = world.time + 60.0
	world.time += 1.0
	await _think(fleet)
	var des: Squad = c["des"]
	var flak: Squad = c["flak"]
	var home_ok := _move_to(des) == Vector2(des.rally) and _move_to(flak) == Vector2(flak.rally)
	var tick_was := int(des.order.get("tick", -1))
	world.time += 6.0
	await _think(fleet)
	_check("a3 called off in an alarm: one Move to the rally point, no Attack left", was and home_ok and int(des.order.get("tick", -1)) == tick_was,
		"attacked before %s; destroyer %s, flak %s, at its rally %s" % [was, _kind(des), _kind(flak), home_ok])


## a4: the fleet's posture turns to retreat: the Attack still stands inside the resend gap, the fall-back Move replaces it
## after the gap, and the Attack is not put back.
func _a4_fall_back() -> void:
	var c: Dictionary = await _scene()
	var fleet := _fleet()
	await _think(fleet)
	world.time += 1.0
	await _think(fleet, true)
	var des: Squad = c["des"]
	var inside := _attacks_ms(des)
	world.time += 6.0
	await _think(fleet, true)
	var after := _kind(des)
	world.time += 6.0
	await _think(fleet, true)
	_check("a4 fall-back: the Attack inside the gap, the fall-back Move after it, not put back", inside and after == OrderKinds.MOVE and _kind(des) == OrderKinds.MOVE,
		"inside %s, after %s, later %s" % [inside, after, _kind(des)])


## a5 (controls): no order of the siege while gathering, on a person's team (the deputy playing), with the record lost, or
## with --no-siege-fleet; and a person's own Attack on the mothership is left alone.
func _a5_controls() -> void:
	for which: String in ["gather", "person", "lost", "off"]:
		var c: Dictionary = await _scene(which != "lost")
		if which == "gather":
			_ts.siege_phase = "gather"
		elif which == "person":
			world.teams[0].admiral = "human"
		elif which == "lost":
			_ts.set("ems_lost", true)
		else:
			_ts.set("siege_fleet", false)
		var fleet := _fleet()
		await _think(fleet)
		var des: Squad = c["des"]
		var ids: Variant = fleet.get("_siege_ids")
		var none := not _attacks_ms(des) and not _attacks_ms(c["flak"]) and (ids == null or (ids as Dictionary).is_empty())
		_check("a5 %s: nothing of the siege, the goal lane's Move" % which, none and _move_to(des) != Vector2.INF and _move_to(des) == _move_to(c["fig"]),
			"destroyer %s, to the fighters' point %s" % [_kind(des), _move_to(des) == _move_to(c["fig"])])
	var c2: Dictionary = await _scene()
	world.teams[0].admiral = "human"
	var own: Squad = c2["des"]
	world.orders.submit(Order.make(OrderKinds.ATTACK, 0, Rules.ADMIRAL_SEAT, true, {}, [own.id], "unit", _ms.uid))
	await _ticks(20)
	var fleet2 := _fleet(10)
	var stood := _attacks_ms(own)
	world.time += 11.0
	await _think(fleet2)
	_ts.siege_lane = ""
	_ts.siege_phase = ""
	world.time += 6.0
	await _think(fleet2)
	_check("a5 a person's own Attack on the mothership is left as it is, also when the assault ends", stood and _attacks_ms(own), "stood %s, now %s" % [stood, _kind(own)])
	# A person takes the Admiral's seat while our ships are on the assault: what they stand is the person's from then on.
	var c3: Dictionary = await _scene()
	var fleet3 := _fleet()
	await _think(fleet3)
	var des: Squad = c3["des"]
	var was := int(des.order.get("tick", -1))
	var on_it := _attacks_ms(des)
	world.teams[0].admiral = "human"
	_ts.siege_lane = ""
	_ts.siege_phase = ""
	_ts.defend_point = MapLayout.mothership_pos(0)
	_ts.defend_until = world.time + 60.0
	world.time += 6.0
	await _think(fleet3)
	_check("a5 a person takes the seat mid-assault: the assault's end sends them nothing", on_it and int(des.order.get("tick", -1)) == was,
		"on it %s, then %s, order tick %d was %d" % [on_it, _kind(des), int(des.order.get("tick", -1)), was])


## Start an assault now for the clock cases and give the siege planner that runs it.
func _clock() -> AdmiralSiege:
	_ts.siege_lane = "mid"
	_ts.siege_phase = "assault"
	_ts.siege_by = "ai"
	_ts.siege_t = world.time
	return AdmiralSiege.new(world, 0, AdmiralLanes.new(world, 0), AdmiralProfile.for_team(0, Game.options))


## Run the siege clock `t` seconds after the assault order (the game runs it only while a siege is on); true when the
## siege is still on afterwards.
func _at(siege: AdmiralSiege, t: float) -> bool:
	world.time = _ts.siege_t + t
	if _ts.siege_lane != "":
		siege._run_siege(_ts, 1)
	return _ts.siege_lane != ""


## Clear the board for a clock case without running the world.
func _clock_reset() -> void:
	for s: Ship in world.ships.duplicate():
		if s.profile != null and (s.profile.is_crew or _made.has(s)):
			world.combat.kill_silently(s)
	_made.clear()
	world.squads.clear()
	world.teams[0].production.capacity.reserved = 0
	world.teams[0].admiral = "ai"
	_ms.global_position = _home
	_ms.hull = _ms.hull_max
	_ms.visible_mask &= ~1
	_ts.set("siege_fleet", true)
	_ts.set("ems_t", -1.0)
	_ts.set("ems_lost", false)
	world.time += 100.0
	if world.has_meta("team_view_0"):
		world.remove_meta("team_view_0")


## a6: only a yard crew's frigate is in contact, from 60 s after the order, the hull untouched: still on at 181 s, off
## just after 300 s.
func _a6_crew_alone() -> void:
	_clock_reset()
	var siege := _clock()
	_at(siege, 30.0)
	_buy("flak", _beside(2000.0))
	_at(siege, 60.0)
	var on_181 := _at(siege, 181.0)
	var on_299 := _at(siege, 299.0)
	var on_301 := _at(siege, 301.0)
	_check("a6 a crew ship alone does not start the clock early", on_181 and on_299 and not on_301, "on at 181 %s, at 299 %s, at 301 %s" % [on_181, on_299, on_301])


## a7 (a control; a rule that left crews out would fail it): a crew's contact at 240 s: on at 301 s, off after 360 s.
func _a7_crew_late() -> void:
	_clock_reset()
	var siege := _clock()
	_at(siege, 100.0)
	_buy("flak", _beside(2000.0))
	_at(siege, 240.0)
	var on_301 := _at(siege, 301.0)
	var on_361 := _at(siege, 361.0)
	_check("a7 a crew's late contact still counts (control)", on_301 and not on_361, "on at 301 %s, at 361 %s" % [on_301, on_361])


## a8: a crew's contact at 100 s and a pilot's big ship at 200 s: the clock runs from 200 s: on at 310 s, off just after
## 320 s.
func _a8_pilot_after_crew() -> void:
	_clock_reset()
	var siege := _clock()
	_buy("flak", _beside(2000.0))
	_at(siege, 100.0)
	_pilot("destroyer", 0, 1, _beside(1800.0))
	_at(siege, 200.0)
	var on_310 := _at(siege, 310.0)
	var on_321 := _at(siege, 321.0)
	_check("a8 a pilot's big ship arriving later starts the clock anew", on_310 and not on_321, "on at 310 %s, at 321 %s" % [on_310, on_321])


## a9 (a control): the record lost and only a crew's frigate at the spot: no contact, off just after 300 s lost.
func _a9_record_lost() -> void:
	_clock_reset()
	var siege := _clock()
	_buy("flak", _beside(2000.0))
	_ts.set("ems_lost", true)
	_at(siege, 0.0)
	var contact := float(siege.get("contact_t"))
	var on_299 := _at(siege, 299.0)
	var on_301 := _at(siege, 301.0)
	_check("a9 lost: no contact, off just after 300 s lost (control)", contact == 0.0 and on_299 and not on_301, "contact_t %.0f, on at 299 %s, at 301 %s" % [contact, on_299, on_301])


## a10: --no-siege-fleet is carried by a recording's header and turns the rule off; given as "0" it is not, and it is on.
func _a10_switch() -> void:
	var had: Variant = Game.options.get("no-siege-fleet")
	Game.options["no-siege-fleet"] = true
	var word := OrderLog.opts_word()
	var back := {}
	ReplayOptions._sim_options(back, word)
	var off_state: Variant = TeamState.new(0, world).get("siege_fleet")
	Game.options["no-siege-fleet"] = "0"
	var word0 := OrderLog.opts_word()
	var on_state: Variant = TeamState.new(0, world).get("siege_fleet")
	if had == null:
		Game.options.erase("no-siege-fleet")
	else:
		Game.options["no-siege-fleet"] = had
	_check("a10 the switch is in the recording's header and turns the rule off; \"0\" leaves it on",
		word.contains("no-siege-fleet") and back.get("no-siege-fleet") == true and off_state == false and not word0.contains("no-siege-fleet") and on_state == true,
		"header %s, given back %s, rule %s; with 0: header %s, rule %s" % [word, back.get("no-siege-fleet"), off_state, word0, on_state])


## a11: with the unpark row at 10 s the squadron is under the Attack and stays so past 10 s; the assault ends in a quiet
## think; it is released to its rally point and after the gap stands the goal lane's Move.
func _a11_unpark() -> void:
	var c: Dictionary = await _scene()
	var fleet := _fleet(10)
	await _think(fleet)
	var des: Squad = c["des"]
	var first := _attacks_ms(des)
	world.time += 11.0
	await _think(fleet)
	var stayed := _attacks_ms(des)
	_ts.siege_lane = ""
	_ts.siege_phase = ""
	world.time += 6.0
	await _think(fleet)
	var released := _move_to(des) == Vector2(des.rally)
	world.time += 6.0
	await _think(fleet)
	var goal := _move_to(des)
	_check("a11 under Attack past the unpark time, released, then the goal lane's Move", first and stayed and released and goal != Vector2.INF and goal != Vector2(des.rally) and goal == _move_to(c["fig"]),
		"first %s, stayed %s, released %s, then %s" % [first, stayed, released, _kind(des)])


## a12: a bought Destroyer ordered into the assault flies as a captain and turns a side of guns to the mothership.
func _a12_destroyer_side_on() -> void:
	await _reset()
	var at := _beside(2200.0)
	var sq := _buy("destroyer", at)
	var s := _first(sq)
	_put(s, at, (_home - at).angle())
	_whole.append(s)
	_ts.siege_lane = "mid"
	_ts.siege_phase = "assault"
	_ts.siege_by = "ai"
	_ts.siege_t = world.time
	await _see()
	var fleet := _fleet()
	await _think(fleet)
	var ordered := _attacks_ms(sq)
	await _ticks(2400)
	var f := Vector2.from_angle(_ms.rotation) * _ms.half_len
	var near := Util.closest_on_segment(s.global_position, _home + f, _home - f)
	var rel := Util.wrap_angle((near - s.global_position).angle() - s.rotation)
	var guns := 0
	for m: WeaponMount in s.mounts:
		if m.battery and m.in_swing(rel, 0.0):
			guns += 1
	_check("a12 a bought Destroyer in the assault bears on the mothership with its side", ordered and guns > 0,
		"ordered %s, side guns on it %d, bearing %.2f, %.0f from the hull" % [ordered, guns, rel, _ms.hull_dist(s.global_position)])
