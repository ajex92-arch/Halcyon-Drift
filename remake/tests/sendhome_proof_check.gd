extends Node
## WHAT THIS IS: the proof cases of the computer Admiral's send-home step (scripts/ai/admiral_fleet.gd: _send_home, _going_home and the
## line in _play that leaves the squadrons just sent home out of the helper step). They are the cases the first check of the step
## (admiral_fleet_check.gd, H1 to H10) does not prove by a probe: each holds on the game as it stands and goes red when the one line
## it names is broken.
##   - H5: a lone short squadron (2 beside a full 3) is not merged and not sent home (a mutant that sends every short squadron home).
##   - H8A: the switch fleet_sendhome turned OFF after a merge made a mark: nobody is sent home while it is off.
##   - H8B: the switch turned ON after a merge was made with it off: no mark was made, so nobody is sent home.
##   - H8C: the switch turned OFF while a Retreat stands: the squadron is a free squadron again.
##   - H9 and H9G: a dropped Retreat is not sent again inside the resend gap (H9G) and is sent again after it (H9).
##   - HX: the helper step does not pick the squadron that was just sent home (it leaves the list `left` of _play).
## What HX does NOT prove: that the squadron is also left out of the attack step's list (`rest`); that has no effect to read in this
## world unless the lane front is past the lane's middle.
##
## HOW IT WORKS: setup() makes the world quiet; the cases all run in the first physics tick (the clock and the squadrons are written by
## hand and put back); no tick is stepped. It prints a PASS or FAIL line for each check, the REACHED line and
## "sendhome_proof_check: N failures (M checks)".
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --all-ai --no-pilots --no-jungle --test=sendhome_proof_check
##
## WHO USES IT: main.gd loads it for --test=sendhome_proof_check (it calls setup()).

## The defend point the scenes stand on.
const P := Vector2(20000.0, 15000.0)

## The labels of the cases (the key first, so that a FAIL line names its key).
const LABELS := {
	"H5": "H5: a lone short squadron is not merged and not sent home",
	"H8A": "H8A: with the switch turned off after a merge made a mark nobody is sent home",
	"H8B": "H8B: with the switch turned on after a merge made with it off nobody is sent home",
	"H8C": "H8C: with the switch turned off while a Retreat stands the squadron is free again",
	"H9": "H9: a Retreat dropped at the order cap is sent again after the resend gap",
	"H9G": "H9G: a dropped Retreat is not sent again inside the resend gap",
	"HX": "HX: the helper step does not pick the squadron just sent home",
}

## The running match (set by setup()).
var world: World
## How many checks failed, and how many were made.
var fails := 0
var checks := 0  # how many checks were made
## How many of the six scenes reached their own REACHED sentence.
var _reached := 0
## True once the cases have run.
var _ran := false


## A fleet whose help needs the case writes (the real help_needs reads pilot ships, which this world has none of).
class NeedFleet extends AdmiralFleet:
	var stub_needs := {}

	## The same as AdmiralFleet's.
	func _init(w: World, t: int, l: AdmiralLanes, r: AdmiralReactions, p: AdmiralProfile) -> void:
		super(w, t, l, r, p)

	## The needs the case wrote.
	func help_needs() -> Dictionary:
		return stub_needs


## main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w
	world.minion_director.next_wave = INF


## Run every case in the first physics tick, print the result and quit.
func _physics_process(_dt: float) -> void:
	if _ran or world == null:
		return
	_ran = true
	var saved_time := world.time
	var tv_saved := _ai().lanes.view.prof.raw("team_view")
	_case_h5()
	_case_h8a()
	_case_h8b()
	_case_h8c()
	_case_h9()
	_case_hx()
	_ai().lanes.view.prof.set_value("team_view", tv_saved)
	_ai().lanes.view.reset()
	_reset(0.0, 0.0)
	world.time = saved_time
	print("sendhome_proof_check REACHED proof_scene: %d of 6" % _reached)
	print("sendhome_proof_check: %d failures (%d checks)" % [fails, checks])
	get_tree().quit()


# --- helpers -------------------------------------------------------------------------

## Print one PASS or FAIL line for the case `key` (a key of LABELS) and count it.
func _check(key: String, ok: bool, detail: String = "") -> void:
	var name := str(LABELS.get(key, key))
	checks += 1
	if ok:
		print("sendhome_proof_check: PASS %s" % name)
	else:
		fails += 1
		print("sendhome_proof_check: FAIL %s: %s" % [name, detail])


## Team 0's state.
func _ts() -> TeamState:
	return world.teams[0]


## Team 0's yard.
func _prod() -> Production:
	return world.teams[0].production


## Team 0's Admiral.
func _ai() -> AdmiralAI:
	return world.admiral_ai[0]


## Team 0 back to an empty yard, no squadrons, no defend call, no siege, the clock at `at`, `money` credits.
func _reset(money: float, at: float = 500.0) -> void:
	var ts := _ts()
	var prod := ts.production
	prod.items.clear()
	prod.repeat.clear()
	prod.capacity.reserved = 0
	prod._cap_blocked = false
	ts.research.clear()
	ts.building.clear()
	ts.drone_queue.clear()
	ts.treasury = money
	for id: int in world.squads.keys():
		if (world.squads[id] as Squad).team == 0:
			world.squads.erase(id)
	ts.defend_point = Vector2.INF
	ts.defend_until = 0.0
	ts.siege_lane = ""
	ts.siege_phase = ""
	Game.unlock_everything = false
	ts.admiral = "ai"
	world.time = at


## The profile of a standard Admiral with the fleet layer on and the switches `on` turned on too. The outbox's order delay
## is `delay` ticks (0 unless a case passes one, so a case may read a squadron's order straight after a think).
func _prof(on: Array = [], delay: int = 0) -> AdmiralProfile:
	var p := AdmiralProfile.make("standard", 0)
	p.set_value("fleet_play", 1)
	p.set_value("fleet_order_delay_ticks", delay * 1000)
	for key: String in on:
		p.set_value(key, 1)
	return p


## A bought squad of `count` ships of `hull` at once (null when the fleet has no room).
func _squad(hull: String, count: int) -> Squad:
	var it := _prod().spawn_now(hull, count)
	if it.is_empty():
		return null
	return world.squads.get(int(it["squad"])) as Squad


## Put every ship of `rec` at `p` (spread a little so they do not stack).
func _place(rec: Squad, p: Vector2) -> void:
	var i := 0
	for uid: int in rec.member_uids:
		var s: Variant = world.by_uid.get(uid)
		if s != null and is_instance_valid(s):
			(s as Ship).global_position = p + Vector2(float(i) * 60.0, 0.0)
		i += 1


## One think of the scene's fleet at world time `at`: the view is brought up to date, then the fleet thinks.
func _mg_think(sc: Dictionary, at: float) -> void:
	var fleet: AdmiralFleet = sc["fleet"]
	world.time = at
	fleet.view.refresh()
	fleet.think(_ts())


## How many Merge orders the scene's outbox has sent (carried out or refused).
func _mg_sent(sc: Dictionary) -> int:
	var st: Dictionary = (sc["fleet"] as AdmiralFleet).outbox.stats()
	return int(st.get("merge_ok", 0)) + int(st.get("merge_fail", 0))


## True when the scene's fleet sent no Merge order and counted none.
func _mg_none(sc: Dictionary) -> bool:
	return _mg_sent(sc) == 0 and not (sc["fleet"] as AdmiralFleet).counters.has("merge_orders")


## The kind of `rec`'s standing order ("" for none).
func _mg_kind(rec: Squad) -> String:
	return str(rec.order.get("kind", ""))


## End a scene: the ships of every squadron it made die, so the next scene starts with a clean world.
func _mg_end(sc: Dictionary) -> void:
	var recs: Array = sc["recs"]
	for rec: Squad in recs:
		for uid: int in rec.member_uids:
			var s: Variant = world.by_uid.get(uid)
			if s != null and is_instance_valid(s):
				(s as Unit).alive = false


## A fresh send-home scene: `na` Fighters in "a" (the lower id, the host of a merge) and `nb` Fighters in "b", 500 units apart at P, a
## fleet made afresh on the Admiral's view with `prof` (null: fleet_play, fleet_merge and fleet_sendhome on, no order delay), and a goal
## on the bot lane so that a free squadron has an attack to be sent on. The Dictionary holds "ok", "label", "a", "b", "react", "fleet",
## "prof" and "recs"; no think has run.
func _sh_scene(label: String, na: int, nb: int, prof: AdmiralProfile = null) -> Dictionary:
	var gap := 500.0
	var ai := _ai()
	var sc := {"ok": false, "label": label, "recs": []}
	_reset(9000.0, 500.0)
	ai.lanes.view.prof.set_value("team_view", 1)
	ai.lanes.view.reset()
	var p: AdmiralProfile = prof if prof != null else _prof(["fleet_merge", "fleet_sendhome"])
	var a := _squad("fighter", na)
	var b := _squad("fighter", nb)
	if a != null:
		(sc["recs"] as Array).append(a)
	if b != null:
		(sc["recs"] as Array).append(b)
	if a == null or b == null:
		_check(label, false, "set-up: the two squadrons were not made")
		return sc
	_place(a, P)
	_place(b, P + Vector2(gap, 0.0))
	var react := AdmiralReactions.new(world, 0, ai.lanes, ai.field, _prof())
	sc["a"] = a
	sc["b"] = b
	sc["react"] = react
	sc["prof"] = p
	sc["fleet"] = AdmiralFleet.new(world, 0, ai.lanes, react, p)
	(sc["fleet"] as AdmiralFleet).replay_goal("bot")
	sc["ok"] = true
	return sc


## How many Retreat orders of the send-home step the scene's outbox has carried out.
func _sh_ok(sc: Dictionary) -> int:
	return int((sc["fleet"] as AdmiralFleet).outbox.stats().get("sendhome_ok", 0))


## True when the scene's fleet sent no send-home Retreat and counted none.
func _sh_none(sc: Dictionary) -> bool:
	return _sh_ok(sc) == 0 and not (sc["fleet"] as AdmiralFleet).counters.has("sendhome_orders")


## True when a Retreat stands on `rec`.
func _sh_retreat(rec: Squad) -> bool:
	return _mg_kind(rec) == OrderKinds.RETREAT


## True when the scene fleet's free_squads holds a record with `rec`'s id.
func _sh_free_has(sc: Dictionary, rec: Squad) -> bool:
	for r: Squad in (sc["fleet"] as AdmiralFleet).free_squads():
		if r.id == rec.id:
			return true
	return false


## The scene fleet's merge marks (null when the fleet has no such member).
func _sh_marks(sc: Dictionary) -> Variant:
	return (sc["fleet"] as Object).get("_merge_marks")


## The scene fleet's outbox counters as text (for a FAIL line).
func _sh_stats(sc: Dictionary) -> String:
	return str((sc["fleet"] as AdmiralFleet).outbox.stats())


# --- the cases -------------------------------------------------------------------------

## H5 (a lone short squadron stays out): 2 Fighters beside a full 3, three thinks: no merge, no Retreat, nobody sent home.
func _case_h5() -> void:
	var sc := _sh_scene("H5", 2, 3)
	if bool(sc["ok"]):
		var a: Squad = sc["a"]
		var b: Squad = sc["b"]
		var fleet: AdmiralFleet = sc["fleet"]
		_mg_think(sc, 500.0)
		_mg_think(sc, 507.0)
		_mg_think(sc, 514.0)
		var c1 := _mg_none(sc)
		var c2 := not _sh_retreat(a) and not _sh_retreat(b)
		var c3 := _sh_none(sc)
		_check("H5", c1, "a lone short squadron was merged: %s" % _sh_stats(sc))
		_check("H5", c2, "a Retreat stands: %s %s" % [_mg_kind(a), _mg_kind(b)])
		_check("H5", c3, "a squadron was sent home: %s" % _sh_stats(sc))
		if fleet.thinks == 3 and a.member_uids.size() == 2 and b.member_uids.size() == 3:
			_reached += 1
	_mg_end(sc)


## H8A (switch off after a merge made a mark): the merge at 500 makes a mark; the switch goes off; two thinks send nobody home; the
## switch goes on again and the next think acts on the kept mark (the scene is real).
func _case_h8a() -> void:
	var sc := _sh_scene("H8A", 1, 1)
	if bool(sc["ok"]):
		var a: Squad = sc["a"]
		var b: Squad = sc["b"]
		var fleet: AdmiralFleet = sc["fleet"]
		var p: AdmiralProfile = sc["prof"]
		_mg_think(sc, 500.0)
		var marks: Variant = _sh_marks(sc)
		var ctl1 := _mg_sent(sc) == 1 and a.member_uids.size() == 2 and marks is Dictionary and (marks as Dictionary).has(a.id)
		_check("H8A", ctl1, "control: the merge did not make a mark: %s %s" % [str(marks), _sh_stats(sc)])
		p.set_value("fleet_sendhome", 0)
		_mg_think(sc, 501.0)
		_mg_think(sc, 507.0)
		_check("H8A", not _sh_retreat(a) and not _sh_retreat(b) and _sh_none(sc), "sent home with the switch off: %s %s" % [_mg_kind(a), _sh_stats(sc)])
		p.set_value("fleet_sendhome", 1)
		_mg_think(sc, 514.0)
		var ctl2 := _sh_retreat(a) and _sh_ok(sc) == 1
		_check("H8A", ctl2, "control: the kept mark was not acted on with the switch on: %s %s" % [_mg_kind(a), _sh_stats(sc)])
		if fleet.thinks == 4 and ctl1 and ctl2:
			_reached += 1
	_mg_end(sc)


## H8B (switch on after a merge made with it off): no mark is made while the switch is off, so turning it on sends nobody home.
func _case_h8b() -> void:
	var sc := _sh_scene("H8B", 1, 1, _prof(["fleet_merge"]))
	if bool(sc["ok"]):
		var a: Squad = sc["a"]
		var b: Squad = sc["b"]
		var fleet: AdmiralFleet = sc["fleet"]
		var p: AdmiralProfile = sc["prof"]
		_mg_think(sc, 500.0)
		var marks: Variant = _sh_marks(sc)
		var ctl := _mg_sent(sc) == 1 and a.member_uids.size() == 2
		_check("H8B", ctl, "control: the merge did not land: %s %d" % [_sh_stats(sc), a.member_uids.size()])
		_check("H8B", marks == null or (marks as Dictionary).is_empty(), "a mark was made with the switch off: %s" % str(marks))
		p.set_value("fleet_sendhome", 1)
		_mg_think(sc, 501.0)
		_mg_think(sc, 507.0)
		_mg_think(sc, 514.0)
		_check("H8B", not _sh_retreat(a) and not _sh_retreat(b) and _sh_none(sc), "sent home after the switch went on: %s %s" % [_mg_kind(a), _sh_stats(sc)])
		if fleet.thinks == 4 and ctl and p.on("fleet_sendhome"):
			_reached += 1
	_mg_end(sc)


## H8C (switch off while a Retreat stands): the host is out of free_squads while the switch is on and the Retreat stands, and back in
## it the moment the switch is off (no think is run; free_squads is read as H10 reads it).
func _case_h8c() -> void:
	var sc := _sh_scene("H8C", 1, 1)
	if bool(sc["ok"]):
		var a: Squad = sc["a"]
		var fleet: AdmiralFleet = sc["fleet"]
		var p: AdmiralProfile = sc["prof"]
		_mg_think(sc, 500.0)
		_mg_think(sc, 501.0)
		var ctl := _sh_retreat(a) and not _sh_free_has(sc, a)
		_check("H8C", ctl, "control: no Retreat stands or the host is free: %s %s" % [_mg_kind(a), _sh_stats(sc)])
		p.set_value("fleet_sendhome", 0)
		_check("H8C", _sh_free_has(sc, a), "the host is not free with the switch off")
		if fleet.thinks == 2 and ctl:
			_reached += 1
	_mg_end(sc)


## H9 and H9G (a dropped Retreat): with a cap of one order the Retreat at 501 is dropped; one second after the drop (inside the 5 s
## resend gap) it is not sent again; six seconds after it is.
func _case_h9() -> void:
	var p9 := _prof(["fleet_merge", "fleet_sendhome"])
	p9.set_value("fleet_cap_orders", 1000)
	var sc := _sh_scene("H9", 1, 1, p9)
	if bool(sc["ok"]):
		var a: Squad = sc["a"]
		var fleet: AdmiralFleet = sc["fleet"]
		_mg_think(sc, 500.0)
		_mg_think(sc, 501.0)
		var dropped := int(fleet.outbox.stats().get("dropped_retreat", 0))
		_check("H9", not _sh_retreat(a) and dropped >= 1, "the Retreat over the cap was not dropped: %s %s" % [_mg_kind(a), _sh_stats(sc)])
		p9.set_value("fleet_cap_orders", 20000)
		_mg_think(sc, 502.0)
		_check("H9G", not _sh_retreat(a) and _sh_ok(sc) == 0, "the dropped Retreat was sent again inside the gap: %s %s" % [_mg_kind(a), _sh_stats(sc)])
		_mg_think(sc, 507.0)
		var stands := _sh_retreat(a) and _sh_ok(sc) == 1
		_check("H9", stands, "the dropped Retreat was not sent again after the gap: %s %s" % [_mg_kind(a), _sh_stats(sc)])
		if fleet.thinks == 4 and dropped >= 1 and stands:
			_reached += 1
	_mg_end(sc)


## The HX scene: _sh_scene's, with its fleet replaced by a NeedFleet (the same profile and reactions, the goal on the bot lane).
func _hx_scene() -> Dictionary:
	var sc := _sh_scene("HX", 1, 1)
	if not bool(sc["ok"]):
		return sc
	var ai := _ai()
	var fleet: NeedFleet = NeedFleet.new(world, 0, ai.lanes, sc["react"] as AdmiralReactions, sc["prof"] as AdmiralProfile)
	fleet.replay_goal("bot")
	sc["fleet"] = fleet
	return sc


## HX (the helper step leaves the squadron just sent home alone): a (2 ships after the merge) is sent home at the think that sees the
## merge land; a full third squadron c stands farther from the helper point than a; with a need on the bot lane the helper is c, not a.
## Without the line in _play that leaves `homed` out of `left`, a, the nearer one, is the helper.
func _case_hx() -> void:
	var sc := _hx_scene()
	if bool(sc["ok"]):
		var a: Squad = sc["a"]
		var fleet: NeedFleet = sc["fleet"]
		var p: AdmiralProfile = sc["prof"]
		var lane_pt := _ai().lanes.lane_point("bot", 0.4)
		_mg_think(sc, 500.0)
		var merged := a.member_uids.size() == 2
		var dest := AdmiralPosture.clear_of_reach(lane_pt, fleet.view.enemy_turret_points(), [], p.f("fleet_turret_reach"), MapLayout.mothership_pos(0))
		var c := _squad("fighter", 3)
		_check("HX", c != null and merged and _mg_sent(sc) == 1, "control: the merge did not land or c was not made: %d" % a.member_uids.size())
		if c == null:
			_mg_end(sc)
			return
		(sc["recs"] as Array).append(c)
		var away := (P - dest).normalized() * 1500.0
		for uid: int in c.member_uids:
			var s: Variant = world.by_uid.get(uid)
			if s != null and is_instance_valid(s):
				(s as Ship).global_position = P + away
		fleet.stub_needs = {"bot": {"need": 4.0, "centre": lane_pt, "human": false}}
		_mg_think(sc, 501.0)
		var homed := _sh_retreat(a) and _sh_ok(sc) == 1
		_check("HX", homed, "control: a was not sent home: %s %s" % [_mg_kind(a), _sh_stats(sc)])
		var far_ok := fleet._centre_of(fleet._ships_of(c)).distance_to(dest) > fleet._centre_of(fleet._ships_of(a)).distance_to(dest)
		_check("HX", far_ok, "control: c does not stand farther from the helper point than a")
		var point: Vector2 = fleet._help.get("point", Vector2.INF)
		_check("HX", point.distance_to(dest) < 1.0, "control: the helper point is not the predicted one: %s %s" % [str(point), str(dest)])
		var ids: Array = fleet._help.get("ids", [])
		_check("HX", ids.has(c.id) and not ids.has(a.id), "the helpers are %s (c %d, a %d)" % [str(ids), c.id, a.id])
		if fleet.thinks == 2 and merged and not fleet._help.is_empty() and homed:
			_reached += 1
	_mg_end(sc)
