extends Node
## WHAT THIS IS: the check of the alert list's row for a holed bought ship (damage_model "on"): "Breach" with the
## seconds the crew has left, or "Sealing" with the seconds until the ship's own crew shuts the hole.
## HOW IT WORKS: the match is frozen (the world's own physics is off) and each case builds its own ships, holes them by
## hand, polls the Admiral's alert feed and reads its rows. Ticks are run by hand: the clocks, the squadron thinks of the
## human's team and every ship's timers. The feed is taken off its own beat, and each case gets a new alert list and new
## rules. New members are reached by call() and has_method(), so the check also runs, red, on the game without the rows.
## WHO USES IT: main.gd with --test=damage6_check (the check list's damage6 row: the alert feed row's arguments and
## --variant=damage_model:on).

## One tick in seconds.
const DT := 1.0 / 60.0
## The cases that must run.
const EXPECTED_CHECKS := 15
## The alert kind of the row.
const KIND := "squadron_breach"
## The tips of the row, as the player reads them.
const BREACH_TIP := "This ship has a breach. If nobody helps, it is lost in the time shown."
const DOCK_TIP := " Order it home to dock, or send a ship with a repair drone."
const CAPITAL_TIP := " A repair drone or a Logistics ship can save it."
const SEALING_TIP := "Its crew seals the breach in the time shown, sooner with a repair drone."
## The work of one whole seal of a capital ship (percent-ticks).
const CAPITAL_SEAL := 90000

## The running match (set by setup()), its feed and the human Admiral's team.
var world: World
var hud: Hud
var feed: AlertFeed
var team := 0
## Cases counted and failed so far.
var checks := 0
var failures := 0
## The pilot profiles a case made.
var _pilots: Array = []


## main.gd calls this once, right after the World is built. Freeze the match and start the run on the next frame.
func setup(w: World) -> void:
	world = w
	process_mode = Node.PROCESS_MODE_ALWAYS
	world.minion_director.next_wave = INF
	for t in 2:
		world.teams[t].income_mult = 0.0
	world.set_physics_process(false)
	_run.call_deferred()


## Count one case: print "PASS name" when `what` is "", else "FAIL name: what"; then clear the field.
func _case(case_name: String, what: String) -> void:
	checks += 1
	if what == "":
		print("damage6_check: PASS %s" % case_name)
	else:
		failures += 1
		print("damage6_check: FAIL %s: %s" % [case_name, what])
	_reset()


## Wait for the feed, run the cases, print the verdict and quit.
func _run() -> void:
	for i in 600:
		hud = get_tree().root.find_child("Hud", true, false) as Hud
		if hud != null and hud.command_view != null and hud.command_view.alert_feed != null:
			break
		await get_tree().process_frame
	if hud == null or world.human_role != "admiral":
		print("damage6_check: FAIL no feed (use --force-hud --role=admiral)")
		get_tree().quit()
		return
	team = world.human_team
	feed = hud.command_view.alert_feed
	feed.set_process(false)
	for i in 3:
		await get_tree().process_frame
	var had := Game.variants.has("damage_model")
	var was: Variant = Game.variants.get("damage_model", null)
	_reset()
	_case("a1_one_hole", _a1())
	_case("a2_the_number_holds", _a2())
	_case("a3_two_rows", _a3())
	_case("a4_docked_and_lost", _a4())
	_case("a5_sealing", _a5())
	_case("a6_name", _a6())
	_case("a7_no_row", _a7())
	_case("a8_hidden_new_hole_click", _a8())
	_case("a9_only_looks", _a9())
	_case("a10_border", _a10())
	_case("a11_with_a_drone", _a11())
	_case("a12_twenty", await _a12())
	_case("a13_hidden_sealing_turns_breach", _a13())
	_case("a14_the_order_of_three", _a14())
	_case("a15_twice_a_second", _a15())
	if had:
		Game.variants["damage_model"] = was
	else:
		Game.variants.erase("damage_model")
	if checks != EXPECTED_CHECKS:
		failures += 1
		print("damage6_check: FAIL count: %d cases ran, want %d" % [checks, EXPECTED_CHECKS])
	print("damage6_check: %d checks, %d failures" % [checks, failures])
	if failures == 0:
		print("damage6_check: 0 failures")
	get_tree().quit()


# --- helpers -----------------------------------------------------------------------

## Take every ship out quietly, forget the records, the pilots a case made and the group and key changes, and give the
## team a new alert list and the feed new rules.
func _reset() -> void:
	for s: Ship in world.ships.duplicate():
		world.combat.kill_silently(s)
	for p: PilotProfile in world.profiles.duplicate():
		if p.is_crew or _pilots.has(p):
			world.profiles.erase(p)
	_pilots.clear()
	for t in 2:
		var prod: Production = world.teams[t].production
		prod.items.clear()
		prod.repeat.clear()
		prod.standins.clear()
		prod.capacity.reserved = 0
		prod._cap_blocked = false
		Game.team_variants[t] = {}
	world.squads.clear()
	world.orders.queue.clear()
	AiSet.clear()
	Game.variants["damage_model"] = "on"
	world.registry.rebuild_hashes()
	var none: Array[int] = []
	hud.command_view.groups.set_group(2, none)
	hud.command_view.groups.set_group(8, none)
	KeyMap.reset_to_defaults()
	world.alerts[team] = AlertList.new(team)
	feed.rules = AlertRules.new()
	feed.rules.setup(world, team)
	feed._hidden.clear()
	feed._open = false
	feed._has_origin = false
	feed.refresh()


## The reading "want x, got y" when `got` is not `want`, else "".
func _eq(label: String, got: Variant, want: Variant) -> String:
	return "" if got == want else " %s: %s, want %s;" % [label, str(got), str(want)]


## The point `d` from team `t`'s mothership toward the other one.
func _at(t: int, d: float) -> Vector2:
	var home := world.mothership(t).global_position
	return home + (world.mothership(1 - t).global_position - home).normalized() * d


## Stand ship `s` still at `at`.
func _put(s: Ship, at: Vector2) -> void:
	s.global_position = at
	s.velocity = Vector2.ZERO
	world.registry.rebuild_hashes()


## `count` bought ships of `hull` for team `t`, made at once: the record.
func _squad(hull: String, count: int, t: int) -> Squad:
	var prod: Production = world.teams[t].production
	prod.capacity.reserved = 0
	var it: Dictionary = prod.spawn_now(hull, count)
	return world.squads.get(int(it["squad"])) as Squad


## One bought ship of `hull`, `d` from its mothership.
func _one(hull: String, d: float = 15000.0, t: int = -1) -> Ship:
	var side := team if t < 0 else t
	var s: Ship = SquadronThink.live_ships(world, _squad(hull, 1, side))[0]
	_put(s, _at(side, d))
	return s


## The record ship `s` is a member of.
func _rec(s: Ship) -> Squad:
	for sq: Squad in world.squads.values():
		if sq.member_uids.has(s.uid):
			return sq
	return null


## Open a breach in section `sec` of `s`.
func _hole(s: Ship, sec: int = 0) -> void:
	s.air_crew.open_breach(sec, 71, null)


## Leave `pct` percent of the crew aboard `s`.
func _crew(s: Ship, pct: int) -> void:
	s.air_crew.set_alive(s.air_crew.full * pct / 100)
	s.follow_meter()


## `n` ticks by hand.
func _tick(n: int = 1) -> void:
	for i in n:
		world.tick_count += 1
		world.time += DT
		SquadronThink.tick_team(world, team)
		for s: Ship in world.ships.duplicate():
			if s.alive:
				s._timers(DT)


## One look of the feed, and its rows written.
func _poll() -> void:
	feed.poll()
	feed.refresh()


## The rows of the feed that show a breach.
func _rows() -> Array:
	return feed._rows.filter(func(r: AlertFeed.AlertRow) -> bool: return r.visible and str(r.alert.get("kind", "")) == KIND)


## How many breach alerts the list keeps among its ended ones (a build's own row also ends there, after a while).
func _recent() -> int:
	return (world.alerts[team] as AlertList).recent.filter(func(a: Dictionary) -> bool: return str(a["kind"]) == KIND).size()


## The text of the only breach row, or how many rows there are.
func _text() -> String:
	var rows := _rows()
	return (rows[0] as AlertFeed.AlertRow)._text.text if rows.size() == 1 else "%d rows" % rows.size()


## The seconds the only breach row shows, -1 for none.
func _secs() -> int:
	var rows := _rows()
	if rows.size() != 1:
		return -1
	var age: String = (rows[0] as AlertFeed.AlertRow)._age.text
	return int(age.trim_suffix(" s")) if age.ends_with(" s") else -1


## The whole seconds, rounded up, until `s` has no crew left if nothing changes.
func _left(s: Ship) -> int:
	return (HurtRule.until(s, 0) + 59) / 60


## The name a row gives hull `hull`.
func _name(hull: String) -> String:
	return Formations.short_hull(hull)


# --- the cases ---------------------------------------------------------------------

## a1: one hole, no crew's seal: the row names the ship, gives the seconds and the place, and counts down.
func _a1() -> String:
	var what := ""
	for row: Array in [["support", 125], ["flak", 135], ["destroyer", 145], ["battlecruiser", 155]]:
		var hull: String = row[0]
		AiSet.take("crew_seal_s=0")
		var s := _one(hull)
		_hole(s)
		_poll()
		what += _eq(hull + ": text", _text(), "Breach: " + _name(hull))
		what += _eq(hull + ": seconds", _secs(), row[1])
		if _rows().size() == 1:
			var r: AlertFeed.AlertRow = _rows()[0]
			what += _eq(hull + ": place", r.alert["pos"], RtsEvents.point_of(s.global_position))
			what += _eq(hull + ": tip", r.tooltip_text, BREACH_TIP + (CAPITAL_TIP if RtsHulls.is_capital(hull) else DOCK_TIP))
		_tick(600)
		_poll()
		what += _eq(hull + ": 10 s later", _secs(), int(row[1]) - 10)
		_reset()
	return what


## a2: the number is true to a second: one hole or two, at the start, after 30 s, without air.
func _a2() -> String:
	var what := ""
	var worst := 0
	for hull: String in ["flak", "destroyer"]:
		for n: int in [1, 2]:
			for moment: String in ["start", "30 s", "no air"]:
				var label := "%s %d holes, %s" % [hull, n, moment]
				AiSet.take("crew_seal_s=0")
				var s := _one(hull)
				for i in n:
					_hole(s, i)
				if moment == "30 s":
					_tick(1800)
				elif moment == "no air":
					s.air_crew.air = 0
				_poll()
				var shown := _secs()
				var t := 0
				while s.alive and s.air_crew.alive > 0 and t < 20000:
					_tick()
					t += 1
				var gap := absi(t - shown * 60)
				worst = maxi(worst, gap)
				what += _eq("%s: dead after %d ticks, row %d s: within 1 s" % [label, t, shown], shown > 0 and gap <= 60, true)
				_reset()
	print("damage6_check: a2 worst gap %d ticks" % worst)
	return what


## a3: two squadrons make two rows, the one with less time first; a shut hole takes its row out; a record of several
## ships has one row, with the lesser number.
func _a3() -> String:
	var what := ""
	var a := _one("support", 15000.0)
	var b := _one("support", 14000.0)
	_hole(a)
	_tick(600)
	_hole(b)
	_poll()
	var rows := _rows()
	what += _eq("two rows", rows.size(), 2)
	if rows.size() == 2:
		what += _eq("the lesser first", int(rows[0].alert.get("squad", -1)), _rec(a).id)
		what += _eq("its number", rows[0]._age.text, "%d s" % _left(a))
		what += _eq("the other's number", rows[1]._age.text, "%d s" % _left(b))
	a.air_crew.seal(0)
	_tick(15)
	_poll()
	what += _eq("one sealed: rows", _rows().size(), 1)
	what += _eq("one sealed: breach rows kept in recent", _recent(), 0)
	_reset()
	# Staged: three ships in one record.
	var first := _one("support", 15000.0)
	var rec := _rec(first)
	var others: Array[Ship] = []
	for i in 2:
		var o := _one("support", 14000.0 - float(i) * 500.0)
		var old := _rec(o)
		old.member_uids.erase(o.uid)
		world.squads.erase(old.id)
		rec.member_uids.append(o.uid)
		others.append(o)
	_hole(first)
	_tick(600)
	_hole(others[0])
	_poll()
	what += _eq("three in a record: rows", _rows().size(), 1)
	what += _eq("three in a record: the lesser number", _secs(), _left(first))
	return what


## a4: a docked ship and a killed ship lose their rows at the next poll.
func _a4() -> String:
	var a := _one("support", 1000.0)
	_hole(a)
	_poll()
	var what := _eq("before docking", _rows().size(), 1)
	DockRefit.dock_ship(world, _rec(a), a)
	_poll()
	what += _eq("docked", _rows().size(), 0)
	var b := _one("flak")
	_hole(b)
	_poll()
	what += _eq("before the kill", _rows().size(), 1)
	world.combat.kill_silently(b)
	_poll()
	return what + _eq("killed", _rows().size(), 0) + _eq("breach rows kept in recent", _recent(), 0)


## a5: a hole the crew will shut reads "Sealing" and counts to the seal; a second hole or too little crew makes it
## "Breach".
func _a5() -> String:
	var s := _one("destroyer")
	_hole(s)
	_poll()
	var what := _eq("text", _text(), "Sealing: " + _name("destroyer"))
	what += _eq("seconds", _secs(), 60)
	if _rows().size() == 1:
		what += _eq("tip", _rows()[0].tooltip_text, SEALING_TIP)
	var t := 0
	while not s.air_crew.open.is_empty() and t < 5000:
		_tick()
		t += 1
	what += _eq("shut after %d ticks, within 1 s of 60 s" % t, absi(t - 3600) <= 60 and s.alive, true)
	_poll()
	what += _eq("gone when shut", _rows().size(), 0)
	_reset()
	s = _one("destroyer")
	_hole(s)
	_poll()
	_hole(s, 1)
	_tick(15)
	_poll()
	what += _eq("a second hole: text", _text(), "Breach: " + _name("destroyer")) + _eq("a second hole: seconds", _secs(), _left(s))
	_reset()
	s = _one("destroyer")
	_hole(s)
	s.air_crew.air = 0
	_crew(s, 90)
	_poll()
	what += _eq("90% without air: text", _text(), "Breach: " + _name("destroyer")) + _eq("90% without air: seconds", _secs(), _left(s))
	return what


## a6: the name carries the key of the squadron's group, and the longest texts fit their labels.
func _a6() -> String:
	AiSet.take("crew_seal_s=0")
	var s := _one("destroyer")
	_hole(s)
	_poll()
	var what := _eq("no group", _text(), "Breach: " + _name("destroyer"))
	var ids: Array[int] = [_rec(s).id]
	hud.command_view.groups.set_group(2, ids)
	_poll()
	what += _eq("group 2", _text(), "Breach: %s F2" % _name("destroyer"))
	KeyMap.set_keys("shared", "group_2", ["F10"])
	_poll()
	what += _eq("its key changed", _text(), "Breach: %s F10" % _name("destroyer"))
	_reset()
	var b := _one("battlecruiser")
	_hole(b)
	var bids: Array[int] = [_rec(b).id]
	hud.command_view.groups.set_group(8, bids)
	_poll()
	what += _eq("the longest text", _text(), "Sealing: %s F8" % _name("battlecruiser"))
	if _rows().size() == 1:
		var r: AlertFeed.AlertRow = _rows()[0]
		for pair: Array in [[r._text, r._text.text], [r._age, "155 s"]]:
			var label: Label = pair[0]
			var font := label.get_theme_font("font")
			var wide := font.get_string_size(str(pair[1]), HORIZONTAL_ALIGNMENT_LEFT, -1, label.get_theme_font_size("font_size")).x
			what += _eq("'%s' is %d of %d pixels" % [pair[1], ceili(wide), int(label.size.x)], wide <= label.size.x, true)
	return what


## a7: no row with the model off, for the other team's ships, a pilot's ship or a wingman's.
func _a7() -> String:
	var s := _one("destroyer")
	_hole(s)
	Game.variants["damage_model"] = "off"
	_poll()
	var what := _eq("model off", _rows().size(), 0)
	_reset()
	Game.team_variants[team]["damage_model"] = "off"
	Game.team_variants[1 - team]["damage_model"] = "on"
	_hole(_one("destroyer", 15000.0, 1 - team))
	_poll()
	what += _eq("on for the enemy only", _rows().size(), 0)
	_reset()
	_hole(_one("destroyer", 15000.0, 1 - team))
	_poll()
	what += _eq("an enemy's ship", _rows().size(), 0)
	_reset()
	var p := PilotProfile.new("Check 7", team, 7, false)
	p.role = "mid"
	p.hull_id = "destroyer"
	world.profiles.append(p)
	_pilots.append(p)
	var mine := world.launch(p)
	mine.controller = null
	_put(mine, _at(team, 12000.0))
	_hole(mine)
	_poll()
	what += _eq("a pilot's ship", _rows().size(), 0)
	_reset()
	var w := _one("flak")
	_rec(w).kind = "wingman"
	_hole(w)
	_poll()
	return what + _eq("a crewed wingman (staged)", _rows().size(), 0)


## a8: the x hides a row; a seal and a new hole between two looks make a new row; a click goes to the ship.
func _a8() -> String:
	AiSet.take("crew_seal_s=0")
	var s := _one("destroyer")
	_hole(s)
	_poll()
	if _rows().size() != 1:
		return " rows %d, want 1;" % _rows().size()
	feed.hide_alert(_rows()[0].alert)
	_tick(15)
	_poll()
	var what := _eq("hidden", _rows().size(), 0)
	s.air_crew.seal(0)
	_hole(s, 1)
	_tick(15)
	_poll()
	what += _eq("another section: a new row", _rows().size(), 1)
	if _rows().size() != 1:
		return what
	var before: Dictionary = _rows()[0].alert
	s.repair.mend(s, 1000)
	_tick(15)
	_poll()
	what += _eq("work on it: the same row", _rows().size() == 1 and is_same(_rows()[0].alert, before), true)
	s.repair.mend(s, CAPITAL_SEAL - 1000)
	what += _eq("the seal is done", s.air_crew.open.size(), 0)
	_hole(s, 1)
	_tick(15)
	_poll()
	what += _eq("the same section: a new row", _rows().size() == 1 and not is_same(_rows()[0].alert, before), true)
	_put(s, _at(team, 9000.0))
	_poll()
	if _rows().size() == 1:
		feed._row_chosen(_rows()[0])
		what += _eq("a click goes to the ship", feed._target, Vector2(RtsEvents.point_of(s.global_position)))
	return what


## a9: looking changes nothing: no event, no order, one raise, and the number stands without a tick.
func _a9() -> String:
	var s := _one("flak")
	_hole(s)
	_poll()
	var events := world.events_rts.next_index(team)
	var orders := world.orders.queue.size()
	var shown := _secs()
	for i in 100:
		_poll()
	var what := _eq("events", world.events_rts.next_index(team), events) + _eq("orders", world.orders.queue.size(), orders)
	what += _eq("the number", _secs(), shown) + _eq("a number", shown > 0, true)
	if _rows().size() == 1:
		what += _eq("count", int(_rows()[0].alert["count"]), 1)
	return what


## a10 (staged): one turn of work left and no air: "Sealing" when the turn comes before the crew is under the share that
## may repair, and then it is shut; one tick less and it is "Breach", and the ship dies.
func _a10() -> String:
	var what := ""
	var w := 10
	for row: Array in [[w - 1, "Sealing", true], [w - 2, "Breach", false]]:
		var k: int = row[0]
		var s := _one("destroyer")
		var rec := _rec(s)
		_hole(s)
		s.repair.seal_work = CAPITAL_SEAL - 375
		s.air_crew.air = 0
		s.air_crew.drain_acc = 0
		s.air_crew.set_alive(s.air_crew.full * CrewData.REPAIR_STOP_PCT / 100 + (k * s.air_crew.full + 5999) / 6000)
		s.follow_meter()
		world.tick_count = 15 * (world.tick_count / 15 + 2) + posmod(rec.id - w, 15)
		what += _eq("%d: staged ticks to 40%%" % k, HurtRule.until(s, CrewData.REPAIR_STOP_PCT), k)
		_poll()
		what += _eq("%d: text" % k, _text(), "%s: %s" % [row[1], _name("destroyer")])
		var t := 0
		while s.alive and s.air_crew.alive > 0 and not s.air_crew.open.is_empty() and t < 5000:
			_tick()
			t += 1
		what += _eq("%d: shut" % k, s.alive and s.air_crew.open.is_empty(), row[2])
		_reset()
	return what


## a11: with a drone beside the crew the hole is shut in about 12 s and the number never rises; with too little crew, or
## under another controller, the row is "Breach" at the next look.
func _a11() -> String:
	var s := _one("destroyer")
	_hole(s)
	_poll()
	var what := ""
	var last := _secs()
	var t := 0
	var rose := 0
	var other := 0
	while not s.air_crew.open.is_empty() and t < 3000:
		s.repair.mend(s, 100)
		_tick()
		t += 1
		if t % 15 == 0 and not s.air_crew.open.is_empty():
			_poll()
			var now := _secs()
			if now > last or now < 0:
				rose += 1
			if not _text().begins_with("Sealing: "):
				other += 1
			last = now
	what += _eq("shut after %d ticks, about 12 s" % t, t >= 660 and t <= 780, true) + _eq("rises", rose, 0) + _eq("not Sealing", other, 0)
	_poll()
	what += _eq("gone when shut", _rows().size(), 0)
	_reset()
	for way: String in ["39% crew", "another controller"]:
		s = _one("destroyer")
		_hole(s)
		_poll()
		_tick(1800)
		_poll()
		what += _eq(way + ": before", _text(), "Sealing: " + _name("destroyer"))
		if way == "39% crew":
			_crew(s, 39)
		else:
			s.controller = PilotAI.new(world, s.profile)
		_poll()
		what += _eq(way + ": text", _text(), "Breach: " + _name("destroyer")) + _eq(way + ": seconds", _secs(), _left(s))
		_reset()
	return what


## a12: of twenty holed ships the rows are the ones with the least time, docked and in flight; and what one look costs.
func _a12() -> String:
	var ships: Array[Ship] = []
	for i in 20:
		ships.append(_one("support", 15000.0 - float(i) * 300.0))
	var order: Array = []
	for i in 20:
		var s := ships[i]
		_hole(s)
		s.air_crew.air = 60 * ((i * 7) % 20 + 1)
		order.append([s.air_crew.air, _rec(s).id])
	order.sort_custom(func(x: Array, y: Array) -> bool: return int(x[0]) < int(y[0]))
	_poll()
	var what := _eq("docked: the rows", _ids(), _first(order, RtsUiCalls.ALERT_ROWS))
	var docked: bool = world.teams[team].admiral_docked
	var view_open := world.view_open
	var board_open := world.board_open
	world.teams[team].admiral_docked = false
	world.view_open = false
	world.board_open = false
	for i in 4:
		await get_tree().process_frame
	_poll()
	what += _eq("in flight: slim", hud.command_view.is_slim(), true)
	what += _eq("in flight: the rows", _ids(), _first(order, RtsUiCalls.FIELD_ALERT_ROWS))
	world.teams[team].admiral_docked = docked
	world.view_open = view_open
	world.board_open = board_open
	for i in 4:
		await get_tree().process_frame
	if feed.rules.has_method("_breaches"):
		var start := Time.get_ticks_usec()
		for i in 100:
			feed.rules.call("_breaches")
		print("damage6_check: a12 _breaches() %d microseconds (mean of 100 calls, 20 holed)" % ((Time.get_ticks_usec() - start) / 100))
	return what


## a13: a "Sealing" row the player clicked away comes back as a new row when it turns to "Breach".
func _a13() -> String:
	var s := _one("destroyer")
	_hole(s)
	_poll()
	if _text() != "Sealing: " + _name("destroyer"):
		return " before: %s;" % _text()
	feed.hide_alert(_rows()[0].alert)
	_tick(15)
	_poll()
	var what := _eq("hidden while sealing", _rows().size(), 0)
	_hole(s, 1)
	_tick(15)
	_poll()
	return what + _eq("it turned to breach", _text(), "Breach: " + _name("destroyer"))


## a14: a breach stands before a squadron under attack, and that before a crew that is sealing, which is no danger.
func _a14() -> String:
	var d := _one("destroyer", 14000.0)
	_hole(d)
	var f := _one("flak", 15000.0)
	_hole(f)
	var list: AlertList = world.alerts[team]
	list.on_event({"kind": "squadron_under_attack", "team": team, "pos": Vector2i(9000, 9000), "uid": 5, "data": {"squad": 5}}, world.tick_count)
	_poll()
	var got := PackedStringArray()
	var ranks := PackedStringArray()
	for r: AlertFeed.AlertRow in feed._rows:
		var kind := str(r.alert.get("kind", "")) if r.visible else ""
		if kind == "squadron_under_attack":
			got.append(kind)
		elif kind == KIND:
			got.append(r._text.text)
			ranks.append(str(r.alert["priority"]))
	var want := "Breach: %s | squadron_under_attack | Sealing: %s" % [_name("flak"), _name("destroyer")]
	return _eq("the three rows", " | ".join(got), want) + _eq("their priorities (the minimap rings 1 to 4 in the danger colour)", ",".join(ranks), "2,5")


## a15: the holed ships are looked at twice a second: of eight beats of the feed, four rewrite the number.
func _a15() -> String:
	AiSet.take("crew_seal_s=0")
	var s := _one("flak")
	_hole(s)
	_poll()
	var last := _secs()
	var changes := 0
	for i in 8:
		_tick(60)
		feed._process(RtsBeat.PERIOD)
		var now := _secs()
		if now != last:
			changes += 1
		last = now
	return _eq("rewrites in 8 beats", changes, 4)


## The squadron ids of the breach rows, top first.
func _ids() -> Array:
	var out: Array = []
	for r: AlertFeed.AlertRow in _rows():
		out.append(int(r.alert.get("squad", -1)))
	return out


## The ids of the first `n` of `order` ([air, id] pairs).
func _first(order: Array, n: int) -> Array:
	return order.slice(0, n).map(func(e: Array) -> int: return int(e[1]))
