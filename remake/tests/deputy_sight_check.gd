extends Node
## WHAT THIS IS: the check of the deputy's sight (scripts/ai/deputy.gd, Deputy._apply). The deputy is the computer helper that plays
## the human Admiral's fleet; the rule is that it knows only what the human's
## team sees or has seen, the same as a computer Admiral. So its Admiral reads the enemy through the team view (TeamView) with the
## switch team_view on, for every preset, present or away, and nothing else of its profile changes (it leaves
## the fleet as the human made it: no merge, no send-home, no reaction switches).
##
## HOW IT WORKS: setup() builds a match of its own for each scene (a fresh World in the seat of a human Admiral, paused, stepped
## by hand), one scene per sight case, so no scene reads a view another scene cached. A sight case puts one enemy ship near the
## human mothership, writes its sight bit for the human team (visible_mask) and calls view.refresh() with no tick between the write
## and the read (a tick recomputes the bit). The cases:
##   S01 and S02: the away deputy's Admiral has the team view on (the Admiral's own profile and the view's).
##   S03 and S04: a hidden enemy ship is not counted and not near anything; the same ship seen is.
##   S05: memory is team sight too: a ship seen at one place and then hidden somewhere else is still known where it was seen.
##   S06: every preset (balanced, attack, defend, economy) read the enemy through the view while the human is still there.
##   S07: the view stays on away, after the human's first input hands the seat back, and after a new preset is chosen.
##   S08: nothing beyond sight: the deputy's profile differs from its preset's own record only in team_view and fleet_play, and the
##        merge, send-home and reaction switches are 0.
##   S09: the away deputy sends no MERGE and no MOTHERSHIP_MOVE.
##   S10: the computer enemy Admiral is unchanged: view on and its match switches at 1.
##   S11: a match whose human keeps giving orders makes no deputy Admiral.
## The line "deputy_sight_check REACHED sight_scene: n of 3" counts the sight scenes (S03 with S04, S05, S07's away half) that were
## judged with the deputy away, its Admiral having thought at least once and the test ship alive after the refresh. It reads 3 of 3
## whether the asserts pass or fail (the scene was real); a lower number means a case judged an empty scene.
## The last line reads "deputy_sight_check: <K> failures (<N> checks)". The helpers are copies of the ones in deputy_check.gd.
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --role=admiral --seed=1 --no-jungle --test=deputy_sight_check
##
## WHO USES IT: main.gd loads it for --test=deputy_sight_check (it calls setup()); the list row for the test is added by the lead at the merge.

## The world scene a check builds its own matches from.
const WORLD_SCENE := "res://scenes/world/world.tscn"

## The labels of the cases, by case number.
const LABELS := {
	"S01": "sight: the away deputy's Admiral reads the enemy through the team view (the view is on)",
	"S02": "sight: the away deputy's profile and its view's profile both have team_view on",
	"S03": "sight: an enemy ship the human team does not see is not counted and is not near its own spot",
	"S04": "sight: the same ship seen is counted (one more than before) and is near its spot (the scene is real)",
	"S05": "sight: a ship seen at one place and then hidden elsewhere is remembered where it was seen and unknown where it is",
	"S06": "sight: every preset (balanced, attack, defend, economy) with the human present reads the enemy through the view",
	"S07": "sight: the view stays on away, after the human's first input hands the seat back and after a new preset is chosen",
	"S08": "nothing beyond sight: the profile differs from its preset only in team_view and fleet_play, and merge, send-home and reactions are 0",
	"S09": "nothing beyond sight: the away deputy sends orders and no MERGE and no MOTHERSHIP_MOVE",
	"S10": "the computer enemy is unchanged: its view is on and its eight match switches are 1",
	"S11": "no deputy, no change: a human who keeps giving orders gets no deputy Admiral",
}
## The presets the deputy can be given.
const WORDS := ["balanced", "attack", "defend", "economy"]
## The switches that must stay 0 on the deputy's profile (it leaves the human's fleet alone).
const OFF_KEYS := ["fleet_merge", "fleet_sendhome", "react_build_blocked", "react_cap_full", "react_ship_lost", "react_under_attack"]
## How far from the human mothership the test ship stands, and how far it moves in S05 (world units).
const SHIP_DIST := 6000.0
const MOVE_DIST := 8000.0
## How near counts as near (world units).
const NEAR_R := 3000.0

## The launched match (set by setup()).
var world: World
## How many checks failed and how many were made.
var _fails := 0
var _checks := 0
## How many sight scenes were judged away, thought, with the test ship alive and refreshed.
var _reached := 0
## The order records heard while a match is stepped: "team:seat:kind" -> count.
var _tally := {}


## main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w
	w.set_physics_process(false)
	Events.rts_event.connect(_on_event)
	_scene_a()
	_scene_b()
	_scene_c()
	_scene_d()
	_scene_e()
	_scene_f()
	_scene_g()
	print("deputy_sight_check REACHED sight_scene: %d of 3" % _reached)
	print("deputy_sight_check: %d failures (%d checks)" % [_fails, _checks])
	get_tree().quit()


# --- the scenes --------------------------------------------------------------------------------------------------------

## Scene A (one world for S01 to S04 and S10): the silent seat, the deputy away with Balanced on.
func _scene_a() -> void:
	var w := _away_world(true)
	var t := w.human_team
	var ai := w.admiral_ai[t] as AdmiralAI
	if ai == null:
		_check("S01", false, "no deputy Admiral after the away switch")
		_check("S02", false, "no deputy Admiral after the away switch")
		_check("S03", false, "no deputy Admiral")
		_check("S04", false, "no deputy Admiral")
		_check("S10", false, "no deputy Admiral")
		_drop(w)
		return
	var thought := _to_think(w, ai)
	_check("S01", thought and ai.view != null and ai.view.enabled(), "view on: %s, thought: %s" % [str(ai.view != null and ai.view.enabled()), str(thought)])
	_check("S02", ai.profile.on("team_view") and ai.view != null and ai.view.prof.on("team_view"), "profile %s, view profile %s" % [str(ai.profile.on("team_view")), str(ai.view != null and ai.view.prof.on("team_view"))])
	# S03 and S04: one enemy ship, hidden and then seen.
	var n0 := ai.view.enemy_ship_count()
	var ship := _big_ship(w, Rules.enemy_of(t))
	if ship == null:
		_check("S03", false, "no test ship")
		_check("S04", false, "no test ship")
		_drop(w)
		return
	var spot := w.mothership(t).global_position + Vector2(SHIP_DIST, 0.0)
	ship.global_position = spot
	_hide(ship, t)
	ai.view.refresh()
	var n_hidden := ai.view.enemy_ship_count()
	var near_hidden := ai.view.enemy_near(spot, NEAR_R)
	_check("S03", n_hidden == n0, "count %d, expected %d (the baseline)" % [n_hidden, n0])
	_check("S03", near_hidden == 0, "enemy_near %d, expected 0" % near_hidden)
	_show(ship, t)
	ai.view.refresh()
	var n_seen := ai.view.enemy_ship_count()
	var near_seen := ai.view.enemy_near(spot, NEAR_R)
	_check("S04", n_seen == n0 + 1 and near_seen > 0, "count %d (expected %d), enemy_near %d (expected above 0)" % [n_seen, n0 + 1, near_seen])
	_count_scene(w, ai, ship)
	# S10: the computer enemy's Admiral is the ordinary one.
	var eai := w.admiral_ai[Rules.enemy_of(t)] as AdmiralAI
	var ok10 := eai != null and eai.view != null and eai.view.enabled()
	var bad := ""
	if eai != null:
		for key: String in AdmiralProfileData.MATCH_DEFAULTS:
			if eai.profile.raw(key) != 1:
				bad += key + " "
	_check("S10", ok10 and bad == "", "view on: %s, switches not 1: %s" % [str(ok10), bad])
	_drop(w)


## Scene B (S05): a ship seen at spot A is remembered there; moved to spot B and hidden it is unknown there.
func _scene_b() -> void:
	var w := _away_world(true)
	var t := w.human_team
	var ai := w.admiral_ai[t] as AdmiralAI
	if ai == null:
		_check("S05", false, "no deputy Admiral after the away switch")
		_drop(w)
		return
	_to_think(w, ai)
	var ship := _big_ship(w, Rules.enemy_of(t))
	if ship == null:
		_check("S05", false, "no test ship")
		_drop(w)
		return
	var spot_a := w.mothership(t).global_position + Vector2(SHIP_DIST, 0.0)
	var spot_b := spot_a + Vector2(0.0, MOVE_DIST)
	ship.global_position = spot_a
	_show(ship, t)
	ai.view.refresh()
	ship.global_position = spot_b
	_hide(ship, t)
	ai.view.refresh()
	var at_a := ai.view.enemy_near(spot_a, NEAR_R)
	var at_b := ai.view.enemy_near(spot_b, NEAR_R)
	_check("S05", at_a > 0, "enemy_near at A (where it was seen) %d, expected above 0" % at_a)
	_check("S05", at_b == 0, "enemy_near at B (where it is, unseen) %d, expected 0" % at_b)
	_count_scene(w, ai, ship)
	_drop(w)


## Scene C (S06): one fresh world per preset, the human's DEPUTY order, the deputy present.
func _scene_c() -> void:
	var bad := ""
	for word: String in WORDS:
		var w := _new_world(true)
		_human_deputy(w, word)
		_step(w, 6)
		var ai := w.admiral_ai[w.human_team] as AdmiralAI
		if ai == null or ai.view == null or not ai.view.enabled():
			bad += word + " "
		_drop(w)
	_check("S06", bad == "", "view not on for: %s" % bad)


## Scene D (S07): attack, away with a seen enemy ship, then the first input, then a new preset.
func _scene_d() -> void:
	var w := _away_world(true, "attack")
	var t := w.human_team
	var ai := w.admiral_ai[t] as AdmiralAI
	if ai == null:
		_check("S07", false, "no deputy Admiral after the away switch")
		_drop(w)
		return
	_to_think(w, ai)
	var ship := _big_ship(w, Rules.enemy_of(t))
	if ship == null:
		_check("S07", false, "no test ship")
		_drop(w)
		return
	ship.global_position = w.mothership(t).global_position + Vector2(SHIP_DIST, 0.0)
	_show(ship, t)
	ai.view.refresh()
	_check("S07", _dep(w).away and ai.view.enabled(), "away %s, view on %s" % [str(_dep(w).away), str(ai.view.enabled())])
	_count_scene(w, ai, ship)
	# The hand-back: the human's first input (a drone order) ends the absence; the Admiral stays and so does its view.
	_human_drone(w)
	_step(w, 3)
	var back := w.admiral_ai[t] as AdmiralAI
	_check("S07", not _dep(w).away and back != null and back.view != null and back.view.enabled(), "after the hand-back: away %s, Admiral %s" % [str(_dep(w).away), str(back != null)])
	# A new preset: the Defend order is queued and applied a few ticks on; the Admiral is a new one.
	_human_deputy(w, "defend")
	_step(w, 6)
	var next := w.admiral_ai[t] as AdmiralAI
	# The view is cached on the world by the first Admiral, so `next.view` alone would pass even if the Defend order were never applied: the new Admiral and its profile are read too.
	var next_ok := next != null and next.profile != null
	_check("S07", next_ok and next != back and next.view != null and next.view.enabled() and next.profile.profile_name == "defend" and next.profile.on("team_view"), "after the Defend order: new Admiral %s, profile %s, team_view %s" % [str(next_ok and next != back), next.profile.profile_name if next_ok else "none", str(next.profile.on("team_view")) if next_ok else "none"])
	_drop(w)


## Scene E (S08): for every preset, present and away, the profile is the preset's own record but for the two switches.
func _scene_e() -> void:
	var bad := ""
	for word: String in WORDS:
		for away in [false, true]:
			var w: World
			if away:
				w = _away_world(true, word)
			else:
				w = _new_world(true)
				_human_deputy(w, word)
				_step(w, 6)
			var t := w.human_team
			var ai := w.admiral_ai[t] as AdmiralAI
			var tag := "%s/%s" % [word, "away" if away else "present"]
			if ai == null:
				bad += tag + ": no Admiral; "
			else:
				var own := AdmiralProfile.make(word, t)
				for key: String in ai.profile.values():
					if key != "team_view" and key != "fleet_play" and ai.profile.raw(key) != own.raw(key):
						bad += "%s: %s differs; " % [tag, key]
				for key: String in OFF_KEYS:
					if ai.profile.raw(key) != 0:
						bad += "%s: %s is on; " % [tag, key]
			_drop(w)
	_check("S08", bad == "", bad)


## Scene F (S09): the away deputy for AWAY_TICKS + 2,700 ticks sends orders but no merge and no mothership move.
## A smoke check only: the deputy is away for about 2,700 of them, too short to prove the rule.
## The proofs of "no merge" are S08 (the merge switches are 0) and admiral_fleet_check M10.
func _scene_f() -> void:
	var w := _new_world(false)
	var t := w.human_team
	_step(w, Absence.AWAY_TICKS + 2700)
	var sent := _seat_total(t, OrderKinds.DEPUTY_SEAT)
	var merges := _n(t, OrderKinds.DEPUTY_SEAT, OrderKinds.MERGE)
	var moves := _n(t, OrderKinds.DEPUTY_SEAT, OrderKinds.MOTHERSHIP_MOVE)
	_check("S09", sent > 0 and merges == 0 and moves == 0, "orders sent %d, MERGE %d, MOTHERSHIP_MOVE %d" % [sent, merges, moves])
	_drop(w)


## Scene G (S11): the human keeps giving orders, so the deputy stays off and makes no Admiral.
func _scene_g() -> void:
	var w := _new_world(true)
	var t := w.human_team
	var installed := _dep(w) != null
	# Longer than AWAY_TICKS, so ignored input would show.
	for i in 10:
		_human_drone(w)
		_step(w, 600)
	_check("S11", installed and w.admiral_ai[t] == null, "Deputy installed %s, Admiral %s" % [str(installed), str(w.admiral_ai[t])])
	_drop(w)


# --- helpers (copies of the ones in deputy_check.gd, and the sight writes of teamview_check.gd) -----------------------------

## Print one PASS or FAIL line for the case `key` (a key of LABELS).
func _check(key: String, ok: bool, detail: String = "") -> void:
	var text := str(LABELS.get(key, key))
	_checks += 1
	if ok:
		print("deputy_sight_check: PASS %s %s" % [key, text])
	else:
		_fails += 1
		print("deputy_sight_check: FAIL %s %s: %s" % [key, text, detail])


## One more sight scene reached: the deputy is away, its Admiral thought at least once and the ship is alive (the view was
## refreshed just before).
func _count_scene(w: World, ai: AdmiralAI, ship: Ship) -> void:
	if _dep(w).away and ai.think_count >= 1 and ship != null and ship.alive:
		_reached += 1


## Make the enemy ship seen by team `t` (no tick may be stepped before the read).
func _show(s: Ship, t: int) -> void:
	s.visible_mask |= 1 << t


## Make the enemy ship not seen by team `t`.
func _hide(s: Ship, t: int) -> void:
	s.visible_mask &= ~(1 << t)


## A new match in the seat of a human Admiral, built from the world scene and paused. `quiet` leaves the computer pilots out.
func _new_world(quiet: bool) -> World:
	if quiet:
		Game.options["no-pilots"] = true
	seed(7)
	var w := (load(WORLD_SCENE) as PackedScene).instantiate() as World
	add_child(w)
	w.set_physics_process(false)
	w.setup("admiral")
	if quiet:
		Game.options.erase("no-pilots")
	Game.world = world
	_tally.clear()
	return w


## Free a match the check built.
func _drop(w: World) -> void:
	remove_child(w)
	w.free()
	Game.world = world


## Step `w` by `n` ticks.
func _step(w: World, n: int) -> void:
	for i in n:
		w._physics_process(1.0 / 60.0)


## The human gives an order of the Admiral's seat (a drone) from the screen's door; returns the queue's answer.
func _human_drone(w: World) -> String:
	return w.orders.submit(Order.make(OrderKinds.DRONE, w.human_team, Rules.ADMIRAL_SEAT, true, {"node": ""}))


## The human sets the deputy through the DEPUTY order.
func _human_deputy(w: World, word: String) -> String:
	return w.orders.submit(Order.make(OrderKinds.DEPUTY, w.human_team, Rules.ADMIRAL_SEAT, true, {"preset": word}))


## Count a record of the stream (order_done, order_refused) while a match is stepped.
func _on_event(rec: Dictionary) -> void:
	var k := str(rec.get("kind", ""))
	var data: Dictionary = rec.get("data", {})
	if k == "order_done" or k == "order_refused":
		var key := "%d:%d:%s" % [int(rec.get("team", -1)), int(data.get("seat", 0)), str(data.get("kind", ""))]
		_tally[key] = int(_tally.get(key, 0)) + 1


## How many orders of `kind` the records heard so far show for `team` and `seat`.
func _n(team: int, seat: int, kind: String) -> int:
	return int(_tally.get("%d:%d:%s" % [team, seat, kind], 0))


## The kinds of the orders heard for `team` and `seat`, sorted.
func _kinds(team: int, seat: int) -> Array:
	var out := []
	for key: String in _tally:
		var parts := key.split(":")
		if parts.size() == 3 and int(parts[0]) == team and int(parts[1]) == seat:
			out.append(parts[2])
	out.sort()
	return out


## How many orders of every kind heard for `team` and `seat`.
func _seat_total(team: int, seat: int) -> int:
	var n := 0
	for k: String in _kinds(team, seat):
		n += _n(team, seat, k)
	return n


## The deputy of match `w`.
func _dep(w: World) -> Deputy:
	return w.orders.deputy


## A match in the seat of a human Admiral, stepped until the deputy is away (no input for 5,400 ticks). With `word` the human
## first picks that preset (a DEPUTY order, which is input, so the absence starts after it).
func _away_world(quiet: bool, word: String = "") -> World:
	var w := _new_world(quiet)
	var d := _dep(w)
	if word != "":
		_human_deputy(w, word)
		_step(w, 6)
	for i in Absence.AWAY_TICKS + 20:
		if d.away:
			break
		w._physics_process(1.0 / 60.0)
	return w


## Step `w` until the Admiral `ai` has just made one more think (at most 200 ticks); returns whether it did.
func _to_think(w: World, ai: AdmiralAI) -> bool:
	var n := ai.think_count
	for i in 200:
		if ai.think_count != n:
			return true
		w._physics_process(1.0 / 60.0)
	return ai.think_count != n


## Launch one flak frigate (a big ship) for a made-up pilot of `team` and hold it still; returns the ship.
func _big_ship(w: World, team: int) -> Ship:
	var p := PilotProfile.new("Test frigate", team, 60 + w.profiles.size(), false)
	p.hull_id = "flak"
	w.profiles.append(p)
	var s := w.launch(p)
	if s != null:
		s.velocity = Vector2.ZERO
		s.controller = null
	return s
