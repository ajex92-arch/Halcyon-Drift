extends Node
## WHAT THIS IS: the check of the computer captains of the two ships of the line (the Destroyer and the
## Battlecruiser): the approach on a slant, the early turn, the held broadside, the side choice, the
## side shown under an enemy broadside, the small ship left alone across the bow, the target in arc
## preferred, the post held across the lane, the siege spread by seat (the two captains of a team on
## opposite sides) and the gather that waits for the slowest ship. It also has a measuring mode that only reads a whole match and prints the numbers the
## captains are judged by.
##
## HOW IT WORKS: in its normal mode setup() freezes the match, launches real ships (our captain, enemy
## ships of the other team) with a computer pilot's brain, puts them at set places, sets the brain's
## target and goal, calls the real fight(), steer(), pick_target() and siege functions by hand and
## reads the controls and the answers. Each case prints "captain_check: PASS <label>" or "captain_check:
## FAIL <label>: <what>", then "captain_check: <n> checks, <k> failures" and, only when k is 0,
## "captain_check: 0 failures". Every member that the captains' build adds is reached through the
## script's own list of methods and constants, through call(), get() and set(), never by name in code,
## so the same file runs on a tree that lacks the build and prints FAIL lines there instead of failing to
## parse. The ships of the flown cases are kept unharmed tick by tick (_keep_whole()), with the damage
## model on or off: a ship that died in a case would end its case function early, and the run would count
## fewer than CHECKS cases, which is itself a failure. In its measuring mode (--bars) the match is not frozen: setup() prepares a late game like the
## audit's (--late), every half second it looks at each live ship of the line flown by a computer pilot
## and counts samples with a target in reach, samples with it inside a main arc, the seconds from first
## sight of a target to the first broadside, and the time enemy ships of the line spend with their guns
## bearing on a ship that has its bow to them. It also notes the speed at which a ship closes on its
## target when a hold starts, and how many samples the siege goal of a ship of the line lies inside a rock
## or off the open lane. At the end it prints one CAPTAIN_JSON line and quits.
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --all-ai --no-pilots --no-jungle --no-admiral-ai --test=captain_check
##   godot --headless --path remake --fixed-fps 60 -- --all-ai --seed=301 --skill-jitter --late --bars --sim-only --secs=300 --test=captain_check
## --late takes Cinder's three middle turrets away unless --symmetric is given too.
##
## WHO USES IT: main.gd loads it for --test=captain_check. In its normal mode it changes only units of a
## frozen match that is thrown away; in its measuring mode it changes nothing.

## How far from the home mothership's centre the test place is (world units): inside the base clearing.
const SPOT_OFFSET := 3800.0
## The most a measured angle may differ from the expected one (radians): half a degree.
const ANGLE_TOL := 0.0087266
## How long a ship may have no target before a new first-sight episode starts (seconds).
const EPISODE_GAP := 4.0
## Seconds between two looks of the measuring mode.
const LOOK_EVERY := 0.5
## How many cases a full run counts.
const CHECKS := 144

## The running match (set by setup()).
var world: World
## How many cases ran.
var checks := 0
## How many of them failed.
var fails := 0
## True in the measuring mode.
var _bars := false
## The test place: open ground in the home base clearing.
var _spot := Vector2.ZERO
## The test heading (a unit vector): from the home mothership toward the enemy's.
var _dir := Vector2.RIGHT
## The pilot_combat.gd script, whose new members are reached through it.
var PC: Script
## The ships made so far (so that a case can take them out of the way).
var _made: Array[Ship] = []
## Game time (seconds) at which the measuring mode stops.
var secs := 1500.0
## Seconds until the next look of the measuring mode.
var _look_t := 0.0
## The counters of the measuring mode.
var _count := {"capital_samples": 0, "fight_samples": 0, "arc_samples": 0, "sight_sum": 0.0, "sight_n": 0, "bow_on_samples": 0, "bow_on_episodes": 0,
	"hold_starts": 0, "hold_closing_sum": 0.0, "hold_closing_over_60": 0, "hold_closing_max": -1.0e9,
	"siege_goal_samples": 0, "siege_goal_in_rock": 0, "siege_goal_off_lane": 0}
## The captain's phase of each ship of the line at the last look (a tree without the captain reports none).
var _phase_prev := {}
## The first-sight episode of each ship of the line: id -> {tid, sight_t, done, last_t}.
var _episodes := {}
## Whether each (our ship, enemy ship) pair was bow-on at the last look: "id:id" -> bool.
var _bow_prev := {}


## main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w
	if Game.opt("bars", false):
		_bars = true
		secs = float(Game.opt("secs", 1500.0))
		if Game.opt("late", false):
			LateGame.apply(world, Game.opt("symmetric") != null)
			secs += LateGame.START
		return
	world.set_physics_process(false)
	_run.call_deferred()


# --- the cases ------------------------------------------------------------------------------

## Run every group of cases, print the verdict and quit.
func _run() -> void:
	for _i in 5:
		await get_tree().process_frame
	PC = load("res://scripts/ai/pilot_combat.gd")
	_prepare()
	_case_slant()
	_case_turn_in()
	_case_turn_once()
	_case_hold()
	_case_side()
	_case_exposed()
	_case_no_chase()
	_case_arc()
	_case_post()
	_case_siege_point()
	_case_siege_captains()
	_case_gather()
	_case_controls()
	_case_cruise()
	await _case_sailing()
	await _case_post_held()
	_case_flag_forgotten()
	await _case_hull_between()
	await _case_post_moved()
	await _case_hull_attack()
	await _case_own_hull()
	await _case_near_hull()
	await _case_end_kept()
	await _case_new_trip()
	await _case_far_side()
	await _case_edge_own()
	await _case_off_tip()
	await _case_side_kept()
	await _case_end_asked_again()
	await _case_no_contact()
	await _case_hull_cost()
	if checks != CHECKS:
		fails += 1
		print("captain_check: FAIL count: %d cases ran, want %d (a case function stopped early, or a case was added)" % [checks, CHECKS])
	print("captain_check: %d checks, %d failures" % [checks, fails])
	if fails == 0:
		print("captain_check: 0 failures")
	get_tree().quit()


## Count one case and print its line.
func _case(label: String, ok: bool, detail: String = "") -> void:
	checks += 1
	if ok:
		print("captain_check: PASS %s%s" % [label, (" | " + detail) if detail != "" else ""])
	else:
		fails += 1
		print("captain_check: FAIL %s: %s" % [label, detail])


## Work out the test place and heading, and take every rock out of the field.
func _prepare() -> void:
	world.asteroids.alive.fill(0)
	world.asteroids.queries.reset_clear()
	var mp0: Vector2 = world.map.mothership_pos[0]
	var mp1: Vector2 = world.map.mothership_pos[1]
	_dir = (mp1 - mp0).normalized()
	_spot = mp0 + _dir * SPOT_OFFSET
	print("captain_check: test place open lane %s, heading %.3f" % [str(world.map.in_open_lane(_spot)), _dir.angle()])


## Does script `sc` have a method named `fname` (a static one included)?
func _has(sc: Script, fname: String) -> bool:
	for m: Dictionary in sc.get_script_method_list():
		if m["name"] == fname:
			return true
	return false


## The constant `cname` of script `sc`, or `missing` when it has none.
func _const(sc: Script, cname: String, missing: float = -1.0) -> float:
	var map: Dictionary = sc.get_script_constant_map()
	return float(map[cname]) if map.has(cname) else missing


## Launch a ship of hull `hid` for `team` with a computer pilot's brain (controller off), shields and
## energy full and every gun ready. `slot` is its pilot's seat number (-1: any, kept below the seat numbers of a yard crew's ships).
## `role` is the pilot's role, written before its brain is made.
func _make(hid: String, team: int, slot: int = -1, role: String = "mid") -> Ship:
	var seat := 20 + world.profiles.size() % 60 if slot < 0 else slot
	var p := PilotProfile.new("cap-" + hid, team, seat, false)
	p.hull_id = hid
	p.role = role
	world.profiles.append(p)
	world.pilot_ai[p] = PilotAI.new(world, p)
	var s := world.launch(p)
	s.controller = null
	if s.shields != null:
		s.shields.fill()
		s.shields.since_hit = 999.0
	s.fill_energy()
	_made.append(s)
	return s


## The brain that flies ship `s`.
func _brain(s: Ship) -> PilotAI:
	return world.pilot_ai[s.profile] as PilotAI


## Put ship `s` at `at`, nose `rot`, moving `vel`, and clear its brain's flying state.
func _put(s: Ship, at: Vector2, rot: float, vel: Vector2) -> void:
	s.global_position = at
	s.rotation = rot
	s.velocity = vel
	s.recompute_stats(true)
	var b := _brain(s)
	b.path = PackedVector2Array()
	b.path_i = 0
	b.path_goal = Vector2.INF
	var f := b.flight
	f.reset_progress()
	f._unstick_t = 0.0
	f._line_t = 0
	f._group_t = 0
	f._group_cap = INF
	for m: WeaponMount in s.mounts:
		m.cd = 0.0
		m.hold = false
	if s.shields != null:
		s.shields.fill()


## Make an enemy of hull `hid` that our team sees, at `at`, nose `rot`, at rest.
func _enemy(hid: String, at: Vector2, rot: float) -> Ship:
	var e := _make(hid, Rules.CINDER)
	_put(e, at, rot, Vector2.ZERO)
	e.visible_mask |= 1 << Rules.HALCYON
	return e


## Keep ship `u` unharmed through one more tick: full hull and shields and, where it dies by function (the damage
## model on, so the hull decides nothing), every armour section and every part whole and a full crew and air with no
## breach. With the model off only the hull and the shields are filled.
func _keep_whole(u: Ship) -> void:
	u.hull = u.hull_max
	u.shields.fill()
	if not u.by_function:
		return
	for i in u.armour.count:
		u.armour.repair_armour(i, 1.0e6)
	if u.parts != null:
		for i in u.parts.count():
			u.parts.mend(i, 1000000)
	var crew := u.air_crew
	if crew != null and (crew.alive < crew.full or crew.air < crew.air_full or not crew.open.is_empty()):
		u.air_crew = ShipCrew.make(u.profile.hull_id)
		u.air_crew.dirty = true
		u.leaking = false


## Take the ships of `list` out of the match (dead, far away) so they never meet another case.
func _retire(list: Array) -> void:
	var k := 0
	for u: Unit in list:
		k += 1
		u.global_position = Vector2(-9000.0 - 400.0 * float(k), -9000.0)
		u.alive = false
	_made.clear()
	world.registry.rebuild_hashes()


## A duel: our `hid` ship at the test place, nose `rot`, moving `frac` of its top speed along the test
## heading, and a visible enemy `thid` `d` ahead of it with the brain aimed at it (its goal on the
## enemy, so that the plain rule's hold spot is the one at three quarters of the first gun's reach).
## Returns {"s": our ship, "t": the enemy, "b": its brain}.
func _duel(hid: String, rot: float, frac: float, thid: String, d: float) -> Dictionary:
	var s := _make(hid, Rules.HALCYON)
	_put(s, _spot, rot, _dir * frac * s.f_max)
	var t := _enemy(thid, _spot + _dir * d, (-_dir).angle())
	var b := _brain(s)
	b.target = t
	b.goal = t.global_position
	b.intent = ""
	b.state = "lane"
	world.registry.rebuild_hashes()
	return {"s": s, "t": t, "b": b}


## The angle of the face point of ship `s` as seen from the ship.
func _face_angle(s: Ship) -> float:
	return (s.controls.face_point - s.global_position).angle()


## The distance from ship `s` to the point where its target would sit three quarters of the first
## gun's reach away (the plain rule's hold spot).
func _hold_gap(s: Ship) -> float:
	return 0.75 * float(s.mounts[0].reach) * s.range_mult


## How far the shortest-reaching battery gun of `s` reaches (world units, with its range bonus): the
## distance inside which every battery gun can hit. The main reach when `s` has no battery gun.
func _battery_reach(s: Ship) -> float:
	var r := INF
	for m: WeaponMount in s.mounts:
		if m.battery:
			r = minf(r, m.reach * s.range_mult)
	return r if r < INF else PilotTargeting.main_reach(s)


## The side (+1 starboard, -1 port) whose beam the face point of `s` is turned to, read from the
## face point: the sign of the cross product of the line to `tp` and the direction of the face point.
func _side_read(s: Ship, tp: Vector2) -> float:
	var to_t := (tp - s.global_position).normalized()
	var fd := (s.controls.face_point - s.global_position).normalized()
	return -signf(to_t.cross(fd))


## The side that needs the smaller turn from the nose to put `tp` on its beam (starboard on a tie),
## by the rule the plain face_toward() uses.
func _smaller_turn_side(s: Ship, tp: Vector2) -> float:
	var bearing := (tp - s.global_position).angle()
	var turn_stbd := absf(Util.ang_diff(s.rotation, bearing - PI * 0.5))
	var turn_port := absf(Util.ang_diff(s.rotation, bearing + PI * 0.5))
	return 1.0 if turn_stbd <= turn_port else -1.0


## Every battery gun of `s` on `side` cooled down (not ready), the others ready.
func _cool_side(s: Ship, side: float) -> void:
	for m: WeaponMount in s.mounts:
		if m.battery and signf(m.offset.y) == side:
			m.cd = 5.0


## Case C01: the slant point holds the course 37.5 degrees off the line of sight, on the chosen side.
func _case_slant() -> void:
	var label := "C01 slant: the slant point holds the course 37.5 degrees off the line of sight, on the chosen side"
	if not _has(PC, "slant_point"):
		_case(label, false, "no slant_point function")
		return
	var alpha := _const(PC, "SLANT")
	_case(label + " / the constant lies in the 30 to 45 degree band", alpha >= deg_to_rad(30.0) and alpha <= deg_to_rad(45.0), "SLANT %.4f rad" % alpha)
	for hid: String in ["destroyer", "battlecruiser"]:
		var s := _make(hid, Rules.HALCYON)
		var reach := PilotTargeting.main_reach(s)
		for side: float in [1.0, -1.0]:
			for mult: float in [1.0, 2.0, 4.0]:
				var tp := _spot + _dir * 100.0
				var pos := tp - _dir * reach * mult
				var pt: Vector2 = PC.callv("slant_point", [pos, tp, side, alpha])
				var heading := (pt - pos).angle()
				var los := (tp - pos).angle()
				var off := Util.ang_diff(heading, los)
				_case(label + " / %s side %+.0f at %.0f times reach" % [hid, side, mult], absf(absf(off) - alpha) <= ANGLE_TOL and signf(off) == side, "angle %.4f rad, wanted %.4f on side %+.0f" % [off, alpha, side])
	_retire(_made.duplicate())


## Case C02: the turn begins when the gap to main reach falls under speed x quarter-turn time plus the margin.
func _case_turn_in() -> void:
	var label := "C02 turn-in: the turn begins when the gap to main reach falls under speed x quarter-turn time plus the margin"
	var margin := _const(PC, "TURN_MARGIN", 300.0)
	var probe := _make("battlecruiser", Rules.HALCYON)
	var probe_brain := _brain(probe)
	var have_fn := probe_brain.flight.has_method("line_quarter_turn_s")
	for hid: String in ["destroyer", "battlecruiser"]:
		var s := _make(hid, Rules.HALCYON)
		var qt := float(_brain(s).flight.call("line_quarter_turn_s", s)) if have_fn else -1.0
		var times: Dictionary = FlightTimes.TIMES[hid]
		_case(label + " / %s quarter-turn time next to the published half of turn180" % hid, true, "line_quarter_turn_s %.2f s, turn180 / 2 = %.2f s" % [qt, float(times["turn180"]) / 2.0])
	var speed_frac := 0.6
	var qt_s := float(probe_brain.flight.call("line_quarter_turn_s", probe)) if have_fn else (PI / 2.0) / maxf(0.05, probe.f_turn * (1.0 - probe.f_bleed))
	var lead := speed_frac * probe.f_max * qt_s + margin
	_retire(_made.duplicate())
	for pair: Array in [[lead + 200.0, false], [lead - 200.0, true]]:
		var gap: float = pair[0]
		var beam_wanted: bool = pair[1]
		var probe2 := _make("battlecruiser", Rules.HALCYON)
		var reach := _battery_reach(probe2)
		var tgt_r := 0.0
		var duel := _duel("battlecruiser", _dir.angle(), speed_frac, "flak", 5000.0)
		var s2: Ship = duel["s"]
		var t2: Ship = duel["t"]
		tgt_r = t2.hit_radius()
		t2.global_position = _spot + _dir * (gap + tgt_r + reach)
		(duel["b"] as PilotAI).goal = t2.global_position
		world.registry.rebuild_hashes()
		(duel["b"] as PilotAI).combat.fight(s2)
		var off := absf(rad_to_deg(absf(Util.ang_diff((t2.global_position - s2.global_position).angle(), _face_angle(s2)))) - 90.0)
		if beam_wanted:
			_case(label + " / at the lead minus 200 the face is the beam point", off <= 1.0, "gap %.0f, lead %.0f, face %.1f degrees from a beam" % [gap, lead, off])
		else:
			_case(label + " / at the lead plus 200 the face is not the beam point", off > 10.0, "gap %.0f, lead %.0f, face %.1f degrees from a beam" % [gap, lead, off])
		_retire(_made.duplicate())


## Case C03: inside 25 degrees of the beam the heading is kept, outside it the hull turns to the beam.
func _case_turn_once() -> void:
	var label := "C03 turn once: inside 25 degrees of the beam the heading is kept, outside it the hull turns to the beam"
	for hid: String in ["destroyer", "battlecruiser"]:
		for off_deg: float in [10.0, 30.0]:
			var probe := _make(hid, Rules.HALCYON)
			var gap := _hold_gap(probe)
			_retire(_made.duplicate())
			var nose := _dir.angle() - PI * 0.5 + deg_to_rad(off_deg)
			var duel := _duel(hid, nose, 0.0, "flak", gap)
			var s: Ship = duel["s"]
			(duel["b"] as PilotAI).combat.fight(s)
			var along_nose := absf(Util.ang_diff(s.rotation, _face_angle(s)))
			var along_beam := absf(Util.ang_diff(_dir.angle() - PI * 0.5, _face_angle(s)))
			if off_deg < 20.0:
				_case(label + " / %s %.0f degrees off the beam keeps the heading" % [hid, off_deg], along_nose <= deg_to_rad(1.0), "face %.2f degrees off the nose" % rad_to_deg(along_nose))
			else:
				_case(label + " / %s %.0f degrees off the beam turns to the beam" % [hid, off_deg], along_beam <= deg_to_rad(1.0), "face %.2f degrees off the beam point" % rad_to_deg(along_beam))
			_retire(_made.duplicate())


## Case C04: with the target in reach the ship does not thrust toward it; out of reach it moves.
func _case_hold() -> void:
	var label := "C04 hold: with the target in reach the ship does not thrust toward it; out of reach it moves"
	for hid: String in ["destroyer", "battlecruiser"]:
		var probe := _make(hid, Rules.HALCYON)
		var reach := _battery_reach(probe)
		_retire(_made.duplicate())
		for pair: Array in [[-0.15 * reach - 50.0, "in"], [150.0, "edge"], [0.3 * reach, "out"]]:
			var gap: float = pair[0]
			var kind: String = pair[1]
			var probe_t := _make("flak", Rules.CINDER)
			var d := probe_t.hit_radius() + reach + gap
			_retire(_made.duplicate())
			var duel := _duel(hid, _dir.angle(), 0.0, "flak", d)
			var s: Ship = duel["s"]
			(duel["b"] as PilotAI).combat.fight(s)
			var fwd := s.controls.forward
			if kind == "in":
				_case(label + " / %s inside the shortest gun's reach: no thrust toward the target" % hid, fwd <= 0.0, "forward %.2f at gap %.0f of the shortest battery gun's reach %.0f" % [fwd, gap, reach])
			elif kind == "edge":
				_case(label + " / %s just outside the shortest gun's reach: it keeps closing" % hid, fwd > 0.0, "forward %.2f at gap %.0f of the shortest battery gun's reach %.0f" % [fwd, gap, reach])
			else:
				var off := absf(rad_to_deg(absf(Util.ang_diff((_spot + _dir * d - s.global_position).angle(), _face_angle(s)))) - 90.0)
				_case(label + " / %s out of reach: it moves (control)" % hid, fwd > 0.0 or off > 10.0, "forward %.2f, face %.1f degrees from a beam at gap %.0f" % [fwd, off, gap])
			_retire(_made.duplicate())


## Case C05: ready guns, then fuller shields, then the smaller turn; the side holds inside the band.
func _case_side() -> void:
	var label := "C05 side: ready guns, then fuller shields, then the smaller turn; the side holds inside the band"
	for hid: String in ["destroyer", "battlecruiser"]:
		var probe := _make(hid, Rules.HALCYON)
		var gap := _hold_gap(probe)
		_retire(_made.duplicate())
		var th := _dir.angle()
		var stbd_near := th - PI * 0.5 + 0.3
		var port_near := th + PI * 0.5 - 0.3
		var lines := [
			["(1) starboard guns cooled, the starboard beam needs the smaller turn: port", stbd_near, "cool_stbd", -1.0],
			["(2) port guns cooled, the port beam needs the smaller turn: starboard", port_near, "cool_port", 1.0],
			["(3) equal guns, the starboard shield lowered, the starboard beam needs the smaller turn: port", stbd_near, "low_stbd", -1.0],
			["(4) equal guns, the port shield lowered, the port beam needs the smaller turn: starboard", port_near, "low_port", 1.0],
			["(5) everything equal: the smaller turn (control)", port_near, "equal", -1.0],
		]
		for row: Array in lines:
			var duel := _duel(hid, float(row[1]), 0.0, "flak", gap)
			var s: Ship = duel["s"]
			match String(row[2]):
				"cool_stbd":
					_cool_side(s, 1.0)
				"cool_port":
					_cool_side(s, -1.0)
				"low_stbd":
					s.shields.values[Rules.ZONE_RIGHT] = maxf(0.0, s.shields.values[Rules.ZONE_RIGHT] - 100.0)
				"low_port":
					s.shields.values[Rules.ZONE_LEFT] = maxf(0.0, s.shields.values[Rules.ZONE_LEFT] - 100.0)
			var tp := (duel["t"] as Ship).global_position
			(duel["b"] as PilotAI).combat.fight(s)
			var got := _side_read(s, tp)
			var want := float(row[3])
			if String(row[2]) == "equal":
				want = _smaller_turn_side(s, tp)
			_case("%s / %s %s" % [label, hid, String(row[0])], got == want, "side %+.0f, wanted %+.0f" % [got, want])
			_retire(_made.duplicate())
		# (6) and (7): after the pick, flipping the readiness does not flip the side.
		for row: Array in [["(6) inside the band", 0.1], ["(7) between the band and a quarter turn", 0.7]]:
			var duel := _duel(hid, th - PI * 0.5 + float(row[1]), 0.0, "flak", gap)
			var s: Ship = duel["s"]
			var tp := (duel["t"] as Ship).global_position
			var brain: PilotAI = duel["b"]
			brain.combat.fight(s)
			var first := _side_read(s, tp)
			_cool_side(s, first)
			brain.combat.fight(s)
			var second := _side_read(s, tp)
			_case("%s / %s %s: flipping the readiness does not flip the side (control)" % [label, hid, String(row[0])], first == second, "side %+.0f then %+.0f" % [first, second])
			_retire(_made.duplicate())


## Case C06: bow-on under an enemy broadside the hull turns to show its side at once.
func _case_exposed() -> void:
	var label := "C06 exposed: bow-on under an enemy broadside the hull turns to show its side at once"
	var duel := _duel("battlecruiser", _dir.angle(), 0.0, "flak", 7000.0)
	var s: Ship = duel["s"]
	var to_e := _dir.angle() + 0.3
	var e_at := _spot + Vector2.from_angle(to_e) * 1000.0
	var e := _enemy("destroyer", e_at, to_e + PI - PI * 0.5)
	world.registry.rebuild_hashes()
	(duel["b"] as PilotAI).combat.fight(s)
	var fa := _face_angle(s)
	var d_stbd := absf(Util.ang_diff(fa, to_e - PI * 0.5))
	var d_port := absf(Util.ang_diff(fa, to_e + PI * 0.5))
	_case(label, minf(d_stbd, d_port) <= deg_to_rad(1.0), "face %.1f degrees off the nearest beam point toward the enemy ship at %.0f" % [rad_to_deg(minf(d_stbd, d_port)), e.global_position.distance_to(s.global_position)])
	_retire(_made.duplicate())


## Case C07: a small ship across the bow is left alone; one in the stern arc with no point defence is chased; one in a main arc is taken.
func _case_no_chase() -> void:
	var label := "C07 no chase: a small ship across the bow is left alone; one in the stern arc with no point defence is chased; one in a main arc is taken"
	var th := _dir.angle()
	for row: Array in [
			["+20 degrees off the bow is left alone", 20.0, false, false],
			["+160 degrees, every point defence gun off, is chased (control)", 160.0, true, true],
			["+160 degrees under the point defence is left alone", 160.0, false, false],
			["+90 degrees (abeam) is taken (control)", 90.0, false, true]]:
		var s := _make("destroyer", Rules.HALCYON)
		_put(s, _spot, th, Vector2.ZERO)
		var f := _enemy("fighter", _spot + Vector2.from_angle(th + deg_to_rad(float(row[1]))) * 800.0, 0.0)
		world.registry.rebuild_hashes()
		var saved: Array = []
		if bool(row[2]):
			for m: WeaponMount in s.mounts:
				if m.id.begins_with("pd_"):
					saved.append([m, m.arc])
					m.arc = -1.0
		var got: Unit = _brain(s).targeting.pick_target(s, PilotTargeting.engage_range(s))
		for pair: Array in saved:
			(pair[0] as WeaponMount).arc = float(pair[1])
		var taken := got == f
		_case("%s / %s" % [label, String(row[0])], taken == bool(row[3]), "pick_target returned %s" % ("the fighter" if taken else "nothing or another ship"))
		_retire(_made.duplicate())


## Case C08: a target inside a main arc beats a nearer one outside.
func _case_arc() -> void:
	var label := "C08 arc: a target inside a main arc beats a nearer one outside"
	var th := _dir.angle()
	var s := _make("destroyer", Rules.HALCYON)
	_put(s, _spot, th, Vector2.ZERO)
	var abeam := _enemy("flak", _spot + Vector2.from_angle(th + PI * 0.5) * 1000.0, 0.0)
	var ahead := _enemy("flak", _spot + Vector2.from_angle(th) * 900.0, 0.0)
	world.registry.rebuild_hashes()
	var got: Unit = _brain(s).targeting.pick_target(s, PilotTargeting.engage_range(s))
	_case(label, got == abeam, "picked the %s ship" % ("abeam" if got == abeam else ("dead-ahead" if got == ahead else "other")))
	_retire(_made.duplicate())


## Case C09: a ship of the line at its lane post with no target lies across the lane.
func _case_post() -> void:
	var label := "C09 post: a ship of the line at its lane post with no target lies across the lane"
	var s := _make("destroyer", Rules.HALCYON, 2)
	var brain := _brain(s)
	brain.opening_done = true
	brain.goals._pick_station(s, world.teams[Rules.HALCYON])
	var across: Variant = brain.goals.get("post_across")
	if across == null or across == Vector2.ZERO:
		_case(label, false, "_pick_station left no post_across (%s)" % str(across))
		_retire(_made.duplicate())
		return
	var lane := brain.goals.lane_id()
	var pts := MapLayout.lane_points(lane, Rules.HALCYON)
	var pr: Dictionary = Util.project_on_polyline(brain.goal, pts)
	var s_at := float(pr["s"])
	var tangent := Util.polyline_at(pts, s_at + 50.0) - Util.polyline_at(pts, s_at)
	var lane_angle := tangent.angle()
	_put(s, brain.goal + tangent.normalized() * 100.0, lane_angle, Vector2.ZERO)
	brain.target = null
	brain.state = "lane"
	world.registry.rebuild_hashes()
	brain.combat.steer(s)
	var off := absf(rad_to_deg(absf(Util.ang_diff(lane_angle, _face_angle(s)))) - 90.0)
	_case(label, off <= 5.0, "the face point is %.1f degrees from perpendicular to the lane" % off)
	_retire(_made.duplicate())


## The point the plain siege rule gives ship `s` on `lane`, worked out here the way PilotGoals.siege_point() does.
func _unspread_siege_point(s: Ship, lane: String) -> Vector2:
	var ems := world.mothership(1 - s.team)
	var pts := MapLayout.lane_points(lane, s.team)
	var want := PilotTargeting.main_reach(s) * 0.8
	var on: Dictionary = world.teams[s.team].enemy_ms_on_lane(lane)
	if float(on["dist"]) > 4000.0:
		return ems.global_position + (s.global_position - ems.global_position).normalized() * (want + ems.half_len)
	var hi: float = on["s"]
	var lo := maxf(0.0, hi - 15000.0)
	for _i in 12:
		var mid := (lo + hi) * 0.5
		if ems.hull_dist(Util.polyline_at(pts, mid)) >= want:
			lo = mid
		else:
			hi = mid
	return Util.polyline_at(pts, lo)


## Case C10: siege_point puts two ships on opposite sides, each at the same distance from the mothership; the assault goal does the same; a ship that has just fought faces its post.
func _case_siege_point() -> void:
	var label := "C10 siege: siege_point puts two ships on opposite sides, each at the same distance from the mothership"
	var ts := world.teams[Rules.HALCYON]
	var ems := world.mothership(Rules.CINDER)
	var lane: String = world.map.lane_for(ems.global_position)
	var a := _make("destroyer", Rules.HALCYON, 0)
	var b := _make("destroyer", Rules.HALCYON, 1)
	var f := _make("flak", Rules.HALCYON, 2)
	for s: Ship in [a, b, f]:
		_put(s, _spot, _dir.angle(), Vector2.ZERO)
	var base_pt := _unspread_siege_point(a, lane)
	var pa: Vector2 = _brain(a).goals.siege_point(lane, a)
	var pb: Vector2 = _brain(b).goals.siege_point(lane, b)
	var pf: Vector2 = _brain(f).goals.siege_point(lane, f)
	var c := ems.global_position
	var axis := base_pt - c
	var cross_a := axis.cross(pa - c)
	var cross_b := axis.cross(pb - c)
	var opposite := cross_a * cross_b < 0.0 and absf(cross_a) > 1.0 and absf(cross_b) > 1.0
	var same_r := absf(pa.distance_to(c) - base_pt.distance_to(c)) <= 1.0 and absf(pb.distance_to(c) - base_pt.distance_to(c)) <= 1.0
	_case(label + " / two sides", opposite and same_r, "cross %.0f and %.0f, centre distances %.1f, %.1f against %.1f" % [cross_a, cross_b, pa.distance_to(c), pb.distance_to(c), base_pt.distance_to(c)])
	var f_base := _unspread_siege_point(f, lane)
	_case(label + " / a Flak Frigate's point is the plain rule's (control)", pf.distance_to(f_base) <= 0.01, "distance %.4f" % pf.distance_to(f_base))
	_retire(_made.duplicate())
	# The assault step of think_lane: two ships of the line at main reach of the mothership.
	ts.siege_phase = "assault"
	ems.visible_mask |= 1 << Rules.HALCYON
	var goals: Array[Vector2] = []
	var bases: Array[Vector2] = []
	for slot in [0, 1]:
		var s := _make("destroyer", Rules.HALCYON, slot)
		var brain := _brain(s)
		brain.opening_done = true
		var at := ems.global_position + Vector2.from_angle(ems.rotation + PI * 0.5) * (ems.beam * 0.5 + 600.0)
		_put(s, at, _dir.angle(), Vector2.ZERO)
		world.registry.rebuild_hashes()
		brain.goals._pick_station(s, ts)
		var station := brain.goal
		brain.goals.think_lane(s)
		goals.append(brain.goal)
		bases.append(PilotTargeting.standoff(s, ems, station))
	ts.siege_phase = ""
	var axis2 := bases[0] - c
	var x0 := axis2.cross(goals[0] - c)
	var x1 := axis2.cross(goals[1] - c)
	var ok2 := x0 * x1 < 0.0 and absf(goals[0].distance_to(c) - bases[0].distance_to(c)) <= 1.0 and absf(goals[1].distance_to(c) - bases[1].distance_to(c)) <= 1.0
	_case(label + " / the assault goals lie on opposite sides at the standoff's centre distance", ok2, "cross %.0f and %.0f, distances %.1f and %.1f against %.1f and %.1f" % [x0, x1, goals[0].distance_to(c), goals[1].distance_to(c), bases[0].distance_to(c), bases[1].distance_to(c)])
	_retire(_made.duplicate())
	# A ship of the line that has just fought, with exposure latched, faces its post when it flies there.
	var s3 := _make("destroyer", Rules.HALCYON, 2)
	var brain3 := _brain(s3)
	brain3.opening_done = true
	brain3.goals._pick_station(s3, ts)
	var pts := MapLayout.lane_points(brain3.goals.lane_id(), Rules.HALCYON)
	var s_at := float(Util.project_on_polyline(brain3.goal, pts)["s"])
	var tangent := Util.polyline_at(pts, s_at + 50.0) - Util.polyline_at(pts, s_at)
	_put(s3, brain3.goal + tangent.normalized() * 100.0, tangent.angle(), Vector2.ZERO)
	brain3.target = null
	brain3.state = "lane"
	brain3.combat.set("_expo_on", true)
	brain3.combat.set("_expo_hold", true)
	world.registry.rebuild_hashes()
	brain3.combat.steer(s3)
	var cleared: bool = brain3.combat.get("_expo_on") == false and brain3.combat.get("_expo_hold") == false
	var off3 := absf(rad_to_deg(absf(Util.ang_diff(tangent.angle(), _face_angle(s3)))) - 90.0)
	_case(label + " / a ship that has just fought, exposure latched, faces its post", cleared and off3 <= 5.0, "exposure flags cleared %s, face %.1f degrees from perpendicular to the lane" % [str(cleared), off3])
	_retire(_made.duplicate())


## Cases B1 and B2: the two computer captains of a team, the pilot of seat 1 and the Admiral in seat 5, take opposite sides of a
## declared siege, on the way and in the assault; a plain pilot in seat 5 keeps the side of its seat number.
func _case_siege_captains() -> void:
	var label := "B1 siege: the captain in seat 1 and the Admiral in seat 5 stand on opposite sides"
	var ts := world.teams[Rules.HALCYON]
	var ems := world.mothership(Rules.CINDER)
	var lane: String = world.map.lane_for(ems.global_position)
	var c := ems.global_position
	var close := c + Vector2.from_angle(ems.rotation + PI * 0.5) * (ems.beam * 0.5 + 600.0)
	ts.siege_lane = lane
	for phase: String in ["", "assault"]:
		ts.siege_phase = phase
		ems.visible_mask |= 1 << Rules.HALCYON
		var goals: Array[Vector2] = []
		var base := Vector2.ZERO
		var intents: Array[String] = []
		for row: Array in [[1, "mid"], [5, "admiral"]]:
			var s := _make("destroyer", Rules.HALCYON, int(row[0]), String(row[1]))
			var brain := _brain(s)
			brain.opening_done = true
			_put(s, _spot if phase == "" else close, _dir.angle(), Vector2.ZERO)
			world.registry.rebuild_hashes()
			base = _unspread_siege_point(s, lane)
			if phase == "":
				brain.goals._pick_station(s, ts)
			else:
				brain.goals.think_lane(s)
			goals.append(brain.goal)
			intents.append(brain.intent)
		var axis := base - c
		var x0 := axis.cross(goals[0] - c)
		var x1 := axis.cross(goals[1] - c)
		var ran := phase == "" or (intents[0] == "push" and intents[1] == "push")
		_case("%s / %s firing range" % [label, "from outside" if phase == "" else "from inside"], ran and x0 * x1 < 0.0 and absf(x0) > 1.0 and absf(x1) > 1.0, "cross %.0f and %.0f, intents %s" % [x0, x1, str(intents)])
		_retire(_made.duplicate())
	ts.siege_lane = ""
	ts.siege_phase = ""
	var mid := _make("destroyer", Rules.HALCYON, 5)
	var side: float = PC.siege_side(mid)
	_case("B2 siege: a plain pilot in seat 5 keeps the side of an odd seat (control)", side == -1.0, "side %.1f" % side)
	_retire(_made.duplicate())


## Case C11: the assault waits for a straggler that can still arrive and goes at the time limit.
func _case_gather() -> void:
	var label := "C11 gather: the assault waits for a straggler that can still arrive and goes at the time limit"
	var team := Rules.HALCYON
	var lane: String = world.map.lane_for(world.mothership(Rules.CINDER).global_position)
	var ts := world.teams[team]
	var siege := AdmiralSiege.new(world, team, AdmiralLanes.new(world, team), null)
	var limit := float(Rules.tune("siege_gather_time", siege.prof.f("siege_gather_time_s")))
	var rows := [
		["a line ship that can arrive in the time left holds the assault", "destroyer", 5.0, "gather"],
		["a line ship that cannot arrive in the time left does not hold it", "destroyer", limit - 0.1, "assault"],
		["the time limit passed starts the assault whatever is on the way", "destroyer", limit + 1.0, "assault"],
		["a frigate on the way does not hold the assault (control)", "flak", 5.0, "assault"],
	]
	for row: Array in rows:
		var a := _make("destroyer", team, 0)
		var b := _make("destroyer", team, 1)
		var c := _make(String(row[1]), team, 2)
		ts.siege_lane = lane
		ts.siege_phase = "gather"
		ts.siege_t = world.time
		var stage := ts.siege_stage_point(lane)
		_put(a, stage + Vector2(100.0, 0.0), 0.0, Vector2.ZERO)
		_put(b, stage + Vector2(-100.0, 0.0), 0.0, Vector2.ZERO)
		_put(c, stage + Vector2(0.0, 4000.0), 0.0, Vector2.ZERO)
		var left := limit - float(row[2])
		var arrive := 4000.0 / maxf(1.0, c.f_max)
		world.time = ts.siege_t + float(row[2])
		var bigs := siege.view.own_bigs().size()
		siege._run_siege(ts, bigs)
		var phase := ts.siege_phase
		var want := String(row[3])
		_case("%s / %s" % [label, String(row[0])], phase == want, "phase %s, wanted %s, arrival %.1f s, time left %.1f s, %d big ships" % [phase, want, arrive, left, bigs])
		world.time = ts.siege_t
		ts.siege_lane = ""
		ts.siege_phase = ""
		_retire(_made.duplicate())


## Case C13: a ship of the line cruising on its last leg (the speed it should have is its top speed) pushes
## when its nose is within the cruise cone of the goal direction, even while the velocity error lies 0.6 rad
## or more off the nose; it does not push with the nose outside the cone, at top speed, or on the stop
## profile near its goal (three controls). It calls the flight's _guide_line by hand and reads the forward.
func _case_cruise() -> void:
	var label := "C13 cruise: a ship of the line far from its goal pushes when its nose is near the goal direction"
	var th := _dir.angle()
	for hid: String in ["destroyer", "battlecruiser"]:
		for row: Array in [["push", -0.3, 0.75, 1000000.0, true], ["cone", -0.8, 0.75, 1000000.0, false], ["cap", -0.3, 0.97, 1000000.0, false], ["stop", -0.3, 0.0, 1.0, false]]:
			var kind: String = row[0]
			var s := _make(hid, Rules.HALCYON)
			var vel: Vector2 = Vector2.from_angle(th - 0.25) * float(row[2]) * s.f_max
			if kind == "stop":
				vel = Vector2.from_angle(th - PI * 0.5) * 40.0
			_put(s, _spot, th + float(row[1]), vel)
			var rev: float = maxf(40.0, s.f_brake)
			_brain(s).flight._guide_line(s, _dir * 6000.0, 6000.0, float(row[3]), rev)
			var fwd: float = s.controls.forward
			var want_push: bool = row[4]
			var ok: bool = fwd > 0.0 if want_push else fwd <= 0.0
			var what: String = "pushes" if want_push else "does not push (control)"
			_case(label + " / %s %s: %s" % [hid, kind, what], ok, "forward %.2f, top speed %.1f, brake %.1f, brake lag %.2f, speed %.1f" % [fwd, s.f_max, s.f_brake, s.f_brake_lag, s.velocity.length()])
			_retire(_made.duplicate())


## Case C12: every other hull flies and picks as before.
func _case_controls() -> void:
	var label := "C12 controls: every other hull flies and picks as before"
	var th := _dir.angle()
	for hid: String in ["flak", "fighter"]:
		var s := _make(hid, Rules.HALCYON)
		_put(s, _spot, th, Vector2.ZERO)
		var tp := _spot + Vector2.from_angle(th + 1.0) * 900.0
		var got: Vector2 = PilotCombat.face_toward(s, tp)
		_case(label + " / %s: face_toward returns the target point (control)" % hid, got == tp, "returned %s" % str(got))
	_retire(_made.duplicate())
	var s2 := _make("flak", Rules.HALCYON)
	_put(s2, _spot, th, Vector2.ZERO)
	var f := _enemy("fighter", _spot + Vector2.from_angle(th) * 800.0, 0.0)
	world.registry.rebuild_hashes()
	var got2: Unit = _brain(s2).targeting.pick_target(s2, PilotTargeting.engage_range(s2))
	_case(label + " / a small enemy dead ahead is picked (control)", got2 == f, "picked %s" % ("the fighter" if got2 == f else "something else"))
	_retire(_made.duplicate())
	var s3 := _make("flak", Rules.HALCYON)
	_put(s3, _spot, th, Vector2.ZERO)
	var near_f := _enemy("flak", _spot + Vector2.from_angle(th + PI * 0.5) * 900.0, 0.0)
	var far_f := _enemy("flak", _spot + Vector2.from_angle(th) * 1100.0, 0.0)
	world.registry.rebuild_hashes()
	var got3: Unit = _brain(s3).targeting.pick_target(s3, PilotTargeting.engage_range(s3))
	_case(label + " / two equal frigates: the nearer is picked (control)", got3 == near_f, "picked the %s one" % ("nearer" if got3 == near_f else ("farther" if got3 == far_f else "other")))
	_retire(_made.duplicate())


# --- captains flown for real (the world steps) ----------------------------------------------

## Cases C14 to C16: a captain at rest just outside its battery reach, and one that closes from far, on a standing
## target. A computer pilot's captain and the crew of a bought ship under an Attack order, both hulls.
func _case_sailing() -> void:
	world.minion_director.next_wave = INF
	world.set_physics_process(true)
	for hid: String in ["destroyer", "battlecruiser"]:
		var shortest := INF
		for bought: bool in [false, true]:
			var who := "%s, %s" % [hid, "bought crew under Attack" if bought else "computer pilot"]
			var r: Dictionary = await _sail(hid, 150.0, PI * 0.5, 3600, false, bought)
			print("captain_check: REACHED rest %s: gap at the end %.0f, speed %.0f, first battery shot at %.1f s" % [who, r["gap"], r["speed"], float(r["first_fire"]) / 60.0])
			_case("C14 rest: side on 150 outside its battery reach it has fired within 60 s / " + who, r["first_fire"] >= 0, "gap at the end %.0f" % r["gap"])
			shortest = minf(shortest, r["min_change"])
			for start: float in [700.0, 1400.0, 2400.0]:
				r = await _sail(hid, start, 0.0, 9000, true, bought)
				# A captain that closes nose on has to turn its side on a second time, so the limit gives it one more
				# quarter turn of its own hull.
				var limit: float = 20.0 + float(r["quarter_s"])
				var times := "first inside reach %s, first battery shot from inside %s, limit %.2f s (20 s + quarter turn %.2f s)" % [_after(r["in_s"]), _after(r["shot_s"]), limit, r["quarter_s"]]
				print("captain_check: REACHED closing %s from gap %.0f: first turned at gap %.0f, came to rest at gap %.0f; after the first turn %s" % [who, start, r["turn_gap"], r["rest_gap"], times])
				_case("C15 closing: within 20 s and one quarter turn of its first turn it is inside its battery reach and has fired from there / %s from %.0f" % [who, start], r["turned"] and float(r["shot_s"]) >= 0.0 and float(r["shot_s"]) <= limit, times)
				shortest = minf(shortest, r["min_change"])
		_case("C16 no flip-flop: two changes of the captain's phase are never closer than 2 s / " + hid, shortest >= 120.0, "closest two %.0f ticks apart" % shortest)
	await _report_exposed("destroyer")
	await _report_exposed("battlecruiser")


## One captain flown for real from `gap` outside its battery reach of a standing, silent, unharmed flak frigate, its nose
## `nose_off` off the line to it, at rest. `bought`: the crew of a bought ship under a real Attack order, else a computer
## pilot's captain steered each tick as its brain does at war. It runs `ticks` ticks, or, with `from_turn`, until 60 s
## after its first turn. Returns what happened; "in_s" and "shot_s" are the seconds after the first turn at which it was
## first inside its battery reach and first fired a battery gun from inside it (-1 for never), "quarter_s" the seconds its
## hull needs for a quarter turn, as the game works it out.
func _sail(hid: String, gap: float, nose_off: float, ticks: int, from_turn: bool, bought: bool) -> Dictionary:
	var t := _enemy("flak", _spot + _dir * 4500.0, (-_dir).angle())
	var s: Ship = _buy_crew(hid) if bought else _make(hid, Rules.HALCYON)
	var reach := _battery_reach(s)
	var at := t.global_position - _dir * (t.hit_radius() + reach + gap)
	s.global_position = at
	s.rotation = _dir.angle() + nose_off
	s.velocity = Vector2.ZERO
	var b: PilotAI = (s.controller as PilotAI) if bought else _brain(s)
	world.registry.rebuild_hashes()
	if bought:
		t.visible_mask |= 1 << Rules.HALCYON
		world.orders.submit(Order.make(OrderKinds.ATTACK, Rules.HALCYON, Rules.ADMIRAL_SEAT, true, {}, [s.profile.squad_id], "unit", t.uid))
	var r := {"turned": false, "turn_gap": -9999.0, "rest_gap": -9999.0, "gap": 0.0, "speed": 0.0, "first_fire": -1, "min_change": INF,
		"in_s": -1.0, "shot_s": -1.0, "quarter_s": float(b.flight.line_quarter_turn_s(s))}
	var turned_at := -1
	var phase := 0
	var changed_at := -1
	var cds: Array[float] = []
	for i in ticks:
		for u: Ship in [t, s]:
			_keep_whole(u)
		t.overload_left = 100.0
		t.visible_mask |= 1 << Rules.HALCYON
		if not bought:
			b.target = t
			b.goal = t.global_position
			b.intent = ""
			b.state = "lane"
			b.combat.steer(s)
		cds.clear()
		for m: WeaponMount in s.mounts:
			cds.append(m.cd)
		await get_tree().physics_frame
		var d := s.global_position.distance_to(t.global_position)
		var now := d - t.hit_radius() - reach
		var shot := _battery_shot(s, t, cds)
		if shot and int(r["first_fire"]) < 0:
			r["first_fire"] = i
		var p := int(b.combat.get("_phase"))
		if p != phase:
			if changed_at >= 0:
				r["min_change"] = minf(r["min_change"], float(i - changed_at))
			changed_at = i
			phase = p
		if turned_at < 0 and p != 0:
			turned_at = i
			r["turned"] = true
			r["turn_gap"] = now
		if turned_at >= 0 and float(r["rest_gap"]) == -9999.0 and s.velocity.length() < 10.0:
			r["rest_gap"] = now
		r["gap"] = now
		r["speed"] = s.velocity.length()
		if turned_at >= 0 and now <= 0.0:
			var after := float(i - turned_at) / 60.0
			if float(r["in_s"]) < 0.0:
				r["in_s"] = after
			if shot and float(r["shot_s"]) < 0.0:
				r["shot_s"] = after
		if from_turn and turned_at >= 0 and i >= turned_at + 3600:
			break
	_sweep(s)
	return r


## Case C17: a captain at rest on its goal (a post, a ring, a waypoint) with a silent enemy just outside its battery
## reach, the goal too far from the enemy to be left: it stays at its goal, also while the enemy backs off.
func _case_post_held() -> void:
	for hid: String in ["destroyer", "battlecruiser"]:
		for speed: float in [0.0, 60.0]:
			var t := _enemy("flak", _spot + _dir * 4500.0, (-_dir).angle())
			var s := _make(hid, Rules.HALCYON)
			var post := t.global_position - _dir * (t.hit_radius() + _battery_reach(s) + 150.0)
			s.global_position = post
			s.rotation = _dir.angle() + PI * 0.5
			s.velocity = Vector2.ZERO
			var b := _brain(s)
			world.registry.rebuild_hashes()
			var far := 0.0
			for i in 3600:
				for u: Ship in [t, s]:
					_keep_whole(u)
				t.overload_left = 100.0
				t.visible_mask |= 1 << Rules.HALCYON
				if i < 1800:
					t.global_position += _dir * speed / 60.0
				t.velocity = Vector2.ZERO
				b.target = t
				b.goal = post
				b.intent = ""
				b.state = "lane"
				b.combat.steer(s)
				await get_tree().physics_frame
				far = maxf(far, s.global_position.distance_to(post))
			var away := s.global_position.distance_to(post)
			var label := "C17 post: at rest on its goal, a silent enemy 150 outside its battery reach, after 60 s it stands within 200 of its goal / %s, %s" % [hid, "the enemy backing off 30 s" if speed > 0.0 else "the enemy still"]
			_case(label, away <= 200.0, "from the goal at the end %.0f, at most %.0f" % [away, far])
			_retire(_made.duplicate())


## Case C18: the mark of a stop short of reach does not outlive its fight: a launch drops it, so does a target that
## has got far off, and so does a tick without a fight.
func _case_flag_forgotten() -> void:
	for hid: String in ["destroyer", "battlecruiser"]:
		for how: String in ["a relaunch", "the same target 2,500 further away", "a tick with no target"]:
			var probe := _make(hid, Rules.HALCYON)
			var reach := _battery_reach(probe)
			_retire(_made.duplicate())
			var duel := _duel(hid, _dir.angle(), 0.0, "flak", reach + 250.0)
			var s: Ship = duel["s"]
			var t: Ship = duel["t"]
			var b: PilotAI = duel["b"]
			b.combat.fight(s)
			b.combat.set("_short", true)
			if how == "a relaunch":
				b.call("_reset_after_launch")
			elif how == "a tick with no target":
				b.target = null
				b.combat.steer(s)
			else:
				t.global_position += _dir * 2500.0
				b.goal = t.global_position
				world.registry.rebuild_hashes()
				b.combat.fight(s)
			_case("C18 the mark of a stop short is dropped by %s / %s" % [how, hid], not bool(b.combat.get("_short")), "still set: %s" % str(b.combat.get("_short")))
			_retire(_made.duplicate())


## Case C19: with a mothership's hull on the straight line to its target, a captain's stopped-short push never starts
## (the _short mark that the push needs stays off). (A turret there would not do: the avoidance the flying has knows
## rocks and mothership hulls only.) The nearest edge to the hull is printed, not judged: a Battlecruiser flying to
## its station past a hull can graze it, which is older than this branch and is on the lead's list.
func _case_hull_between() -> void:
	var ms := world.mothership(Rules.CINDER)
	var was_at := ms.global_position
	var was_rot := ms.rotation
	for hid: String in ["destroyer", "battlecruiser"]:
		var t := _enemy("flak", _spot + _dir * 4500.0, (-_dir).angle())
		var s := _make(hid, Rules.HALCYON)
		var at := t.global_position - _dir * (t.hit_radius() + _battery_reach(s) + 290.0)
		s.global_position = at
		s.rotation = _dir.angle()
		s.velocity = Vector2.ZERO
		# The hull lies across the line, its near side 450 beyond the ship's edge: room for a slow hull to swing, and
		# the target stays more than 600 from the hull (the flying's avoidance leaves a goal near a hull alone).
		ms.rotation = _dir.angle() + PI * 0.5
		ms.global_position = at + _dir * (s.radius + ms.beam * 0.5 + 450.0)
		var b := _brain(s)
		world.registry.rebuild_hashes()
		var least := INF
		var marked := 0
		for i in 2400:
			for u: Ship in [t, s]:
				_keep_whole(u)
			t.overload_left = 100.0
			t.visible_mask |= 1 << Rules.HALCYON
			b.target = t
			b.goal = t.global_position
			b.intent = ""
			b.state = "lane"
			b.combat.steer(s)
			# The push as the controls show it (the mark itself is cleared by the very branch that goes round a hull).
			if ms.hit_t(s.global_position, t.global_position, 0.0) >= 0.0 and s.controls.face_point.is_equal_approx(t.global_position) and s.controls.forward > 0.0:
				marked += 1
			await get_tree().physics_frame
			least = minf(least, ms.hull_dist(s.global_position) - s.radius)
		print("C19 EDGE %s: nearest edge to hull %.1f (not judged), hull to target %.0f, ticks marked %d of 2400" % [hid, least, ms.hull_dist(t.global_position), marked])
		_case("C19 with a mothership's hull on the line to the target the stopped-short push never starts in 40 s / " + hid, marked == 0, "it pushed at its target through the hull for %d of 2400 ticks" % marked)
		ms.global_position = was_at
		ms.rotation = was_rot
		_retire(_made.duplicate())


## Case C20: as C17, but once the captain is side on its goal jumps 3,000 behind it and the enemy stands 200 or 700
## outside its battery reach: it comes home on its nose instead of lying side on while the enemy is in sight.
func _case_post_moved() -> void:
	for hid: String in ["destroyer", "battlecruiser"]:
		for outside: float in [200.0, 700.0]:
			var t := _enemy("flak", _spot + _dir * 4500.0, (-_dir).angle())
			var s := _make(hid, Rules.HALCYON)
			var reach := _battery_reach(s)
			var post := t.global_position - _dir * (t.hit_radius() + reach + 150.0)
			s.global_position = post
			s.rotation = _dir.angle() + PI * 0.5
			s.velocity = Vector2.ZERO
			var b := _brain(s)
			world.registry.rebuild_hashes()
			var goal := post
			var from := 0.0
			var phase := 0
			for i in 2700:
				if i == 300:
					phase = int(b.combat.get("_phase"))
					goal = post - _dir * 3000.0
					t.global_position = s.global_position + _dir * (t.hit_radius() + reach + outside)
					from = s.global_position.distance_to(goal)
				for u: Ship in [t, s]:
					_keep_whole(u)
				t.overload_left = 100.0
				t.visible_mask |= 1 << Rules.HALCYON
				b.target = t
				b.goal = goal
				b.intent = ""
				b.state = "lane"
				b.combat.steer(s)
				await get_tree().physics_frame
			var nearer := from - s.global_position.distance_to(goal)
			print("captain_check: REACHED C20 %s, enemy %.0f outside: phase at the jump %d, %.0f from the goal then" % [hid, outside, phase, from])
			_case("C20 its goal moved 3,000 behind it, the enemy %.0f outside reach: after 40 s it is 1,000 nearer to the goal / %s" % [outside, hid], phase == 1 and nearer >= 1000.0, "nearer %.0f of %.0f, phase then %d, now %d" % [nearer, from, phase, int(b.combat.get("_phase"))])
			_retire(_made.duplicate())


## Case C21: as C19, but the target stands 200 outside reach behind the hull, or flies off from there to 900: a computer
## captain and the crew of a bought ship under Attack have it in reach within 60 s, then stand side on to it and fire. Behind
## the enemy's hull the line must be free by then; behind our own (the twin) our shots pass through.
func _case_hull_attack() -> void:
	for hid: String in ["destroyer", "battlecruiser"]:
		for bought: bool in [false, true]:
			for how: String in ["the target parked", "the target flying off to 900", "our own hull"]:
				var flies := how == "the target flying off to 900"
				var own := how == "our own hull"
				var ms := world.mothership(Rules.HALCYON if own else Rules.CINDER)
				var was_at := ms.global_position
				var was_rot := ms.rotation
				var who := "%s, %s, %s" % [hid, "bought crew under Attack" if bought else "computer pilot", how]
				var t := _enemy("flak", _spot + _dir * 4500.0, (-_dir).angle())
				var s: Ship = _buy_crew(hid) if bought else _make(hid, Rules.HALCYON)
				var reach := _battery_reach(s)
				var at := t.global_position - _dir * (t.hit_radius() + reach + 200.0)
				s.global_position = at
				s.rotation = _dir.angle()
				s.velocity = Vector2.ZERO
				ms.rotation = _dir.angle() + PI * 0.5
				ms.global_position = at + _dir * (s.radius + ms.beam * 0.5 + 450.0)
				var b: PilotAI = (s.controller as PilotAI) if bought else _brain(s)
				world.registry.rebuild_hashes()
				if bought:
					t.visible_mask |= 1 << Rules.HALCYON
					world.orders.submit(Order.make(OrderKinds.ATTACK, Rules.HALCYON, Rules.ADMIRAL_SEAT, true, {}, [s.profile.squad_id], "unit", t.uid))
				var got := -1
				var blocked := 0
				var gap := 0.0
				var far := at + _dir * 700.0 + (t.global_position - at)
				var fired := -1
				var cds: Array[float] = []
				for i in 4800:
					if (got < 0 and i >= 3600) or (got >= 0 and i > got + 1200):
						break
					for u: Ship in [t, s]:
						_keep_whole(u)
					t.overload_left = 100.0
					t.visible_mask |= 1 << Rules.HALCYON
					if flies:
						t.global_position = t.global_position.move_toward(far, 1.0)
					if not bought:
						b.target = t
						b.goal = t.global_position
						b.intent = ""
						b.state = "lane"
						b.combat.steer(s)
					cds.clear()
					for m: WeaponMount in s.mounts:
						cds.append(m.cd)
					await get_tree().physics_frame
					var free := ms.hit_t(s.global_position, t.global_position, 0.0) < 0.0
					if not free:
						blocked += 1
					gap = s.global_position.distance_to(t.global_position) - t.hit_radius() - reach
					if got < 0 and gap <= 0.0 and (free or own):
						got = i
					var off := absf(Util.ang_diff(s.rotation, (t.global_position - s.global_position).angle()))
					if got >= 0 and (free or own) and absf(off - PI * 0.5) <= deg_to_rad(36.0) and _battery_shot(s, t, cds):
						fired = i
						break
				print("captain_check: REACHED C21 %s: %d ticks behind the hull, in reach at tick %d, side on and firing at tick %d, gap then %.0f" % [who, blocked, got, fired, gap])
				_case("C21 a hull between: within 60 s it has its target in reach, then stands side on and fires / " + who, blocked > 0 and got >= 0 and got < 3600 and fired >= 0, "behind the hull %d ticks, in reach at %d, fired at %d, gap at the end %.0f" % [blocked, got, fired, gap])
				ms.global_position = was_at
				ms.rotation = was_rot
				_sweep(s)


## Which end of `ms`'s hull the captain of `s` is flying round at this tick: +1 or -1 along the keel, 0 when the point it
## flies to is not one past an end.
func _way_sign(s: Ship, b: PilotAI, ms: Mothership) -> float:
	var d := (b.combat.last_goal_pos - ms.global_position).dot(ms.keel_arrow().normalized())
	var out := ms.half_len + ms.beam * 0.5 + s.radius + 400.0
	return signf(d) if absf(absf(d) - out) < 1.0 else 0.0


## One computer captain for `ticks` ticks at a standing target `gap` from its battery reach, a mothership's hull laid
## across at `ms_at` along the test heading from the ship (negative: the hull is put that far beyond the target, seen
## from the ship). The target swings `swing` to each side every 4 s. Returns the battery shots, the ticks spent flying
## round, the changes of the end flown round, and the ship's brain and hull for a caller that goes on.
func _behind(hid: String, team: int, gap: float, ms_at: float, swing: float, ticks: int) -> Dictionary:
	var ms := world.mothership(team)
	var was_at := ms.global_position
	var was_rot := ms.rotation
	var t := _enemy("flak", _spot + _dir * 4500.0, (-_dir).angle())
	var s := _make(hid, Rules.HALCYON)
	var at := t.global_position - _dir * (t.hit_radius() + _battery_reach(s) + gap)
	var base := t.global_position
	s.global_position = at
	s.rotation = _dir.angle()
	s.velocity = Vector2.ZERO
	ms.rotation = _dir.angle() + PI * 0.5
	ms.global_position = at + _dir * ms_at if ms_at >= 0.0 else base - _dir * ms_at
	var b := _brain(s)
	world.registry.rebuild_hashes()
	var r := {"shots": 0, "round": 0, "flips": 0}
	var last := 0.0
	var cds: Array[float] = []
	for i in ticks:
		for u: Ship in [t, s]:
			_keep_whole(u)
		t.overload_left = 100.0
		t.visible_mask |= 1 << Rules.HALCYON
		t.global_position = base + _dir.orthogonal() * swing * sin(TAU * float(i) / 240.0)
		b.target = t
		b.goal = t.global_position
		b.intent = ""
		b.state = "lane"
		b.combat.steer(s)
		var way := _way_sign(s, b, ms)
		if way != 0.0:
			r["round"] += 1
			if last != 0.0 and way != last:
				r["flips"] += 1
			last = way
		cds.clear()
		for m: WeaponMount in s.mounts:
			cds.append(m.cd)
		await get_tree().physics_frame
		if _battery_shot(s, t, cds):
			r["shots"] += 1
	ms.global_position = was_at
	ms.rotation = was_rot
	_retire(_made.duplicate())
	return r


## Case C22: defending with our own mothership between: the target is in reach and our shots pass through, so the captain
## keeps its broadside.
func _case_own_hull() -> void:
	for hid: String in ["destroyer", "battlecruiser"]:
		var r: Dictionary = await _behind(hid, Rules.HALCYON, -150.0, 600.0, 0.0, 1800)
		print("captain_check: REACHED C22 %s: %d battery shots, %d ticks flying round" % [hid, r["shots"], r["round"]])
		_case("C22 our own hull between and the target in reach: it fires and does not fly round / " + hid, r["shots"] > 0 and r["round"] == 0, "shots %d, ticks flying round %d" % [r["shots"], r["round"]])


## Case C23: a target 120 off a hull, on our side of it and in reach, is not "blocked": the captain fights it.
func _case_near_hull() -> void:
	var half := world.mothership(Rules.CINDER).beam * 0.5
	for hid: String in ["destroyer", "battlecruiser"]:
		var r: Dictionary = await _behind(hid, Rules.CINDER, -150.0, -(half + 120.0), 0.0, 1800)
		print("captain_check: REACHED C23 %s: %d battery shots, %d ticks flying round" % [hid, r["shots"], r["round"]])
		_case("C23 the target 120 off a hull, the line free and in reach: it fires and does not fly round / " + hid, r["shots"] > 0 and r["round"] == 0, "shots %d, ticks flying round %d" % [r["shots"], r["round"]])


## Case C24: a target patrolling to and fro behind a hull does not turn the captain back and forth: the end is chosen once.
func _case_end_kept() -> void:
	var half := world.mothership(Rules.CINDER).beam * 0.5
	for hid: String in ["destroyer", "battlecruiser"]:
		var probe := _make(hid, Rules.HALCYON)
		var edge := probe.radius + half + 450.0
		_retire(_made.duplicate())
		var r: Dictionary = await _behind(hid, Rules.CINDER, 200.0, edge, 900.0, 1200)
		print("captain_check: REACHED C24 %s: %d ticks flying round, the end changed %d times" % [hid, r["round"], r["flips"]])
		_case("C24 the target swings behind the hull for 20 s: the end flown round never changes / " + hid, r["round"] > 0 and r["flips"] == 0, "ticks flying round %d, changes %d" % [r["round"], r["flips"]])


## Case C25: the cost of the hull question for one captain in a fight away from both motherships: no hull test is run.
func _case_hull_cost() -> void:
	var duel := _duel("destroyer", _dir.angle(), 0.0, "flak", 1200.0)
	var s: Ship = duel["s"]
	var t: Ship = duel["t"]
	var b: PilotAI = duel["b"]
	var asks := int(b.combat.get("hull_asks"))
	var tests := int(b.combat.get("hull_tests"))
	for i in 600:
		for u: Ship in [t, s]:
			_keep_whole(u)
		t.overload_left = 100.0
		t.visible_mask |= 1 << Rules.HALCYON
		b.target = t
		b.combat.steer(s)
		await get_tree().physics_frame
	asks = int(b.combat.get("hull_asks")) - asks
	tests = int(b.combat.get("hull_tests")) - tests
	var t0 := Time.get_ticks_usec()
	for i in 10000:
		b.combat.call("_hull_between", s, t, s.global_position, t.global_position, false)
	var ask_us := float(Time.get_ticks_usec() - t0) / 10000.0
	var ms := world.mothership(Rules.CINDER)
	t0 = Time.get_ticks_usec()
	for i in 10000:
		ms.hit_t(s.global_position, t.global_position, s.radius)
	var hit_us := float(Time.get_ticks_usec() - t0) / 10000.0
	print("captain_check: REACHED C25 one destroyer in a fight, 600 ticks: asked %d times, hull tests run %d, %.2f us an ask, %.2f us one hull test unfiltered" % [asks, tests, ask_us, hit_us])
	_case("C25 in a fight away from both motherships the question runs no hull test", asks > 0 and tests == 0, "asked %d, hull tests %d" % [asks, tests])
	# Printed, not judged, the cost near a hull: the captain's tick away from hulls, then behind one, then one hull test that
	# samples the whole line (a hull beside it, 20 outside the ship's radius).
	var was_at := ms.global_position
	var was_rot := ms.rotation
	t0 = Time.get_ticks_usec()
	for i in 2000:
		b.combat.steer(s)
	var far_us := float(Time.get_ticks_usec() - t0) / 2000.0
	var line := t.global_position - s.global_position
	var mid := s.global_position + line * 0.5
	ms.rotation = line.angle() + PI * 0.5
	ms.global_position = mid
	t0 = Time.get_ticks_usec()
	for i in 2000:
		b.combat.steer(s)
	var near_us := float(Time.get_ticks_usec() - t0) / 2000.0
	ms.rotation = line.angle()
	ms.global_position = mid + line.orthogonal().normalized() * (ms.beam * 0.5 + s.radius + 20.0)
	var miss := ms.hit_t(s.global_position, t.global_position, s.radius)
	t0 = Time.get_ticks_usec()
	for i in 10000:
		ms.hit_t(s.global_position, t.global_position, s.radius)
	var full_us := float(Time.get_ticks_usec() - t0) / 10000.0
	print("captain_check: C25 NEAR one full hull test beside a hull %.2f us (line %.0f long, result %.0f), a captain's tick behind a hull %.2f us, away from hulls %.2f us" % [full_us, line.length(), miss, near_us, far_us])
	ms.global_position = was_at
	ms.rotation = was_rot
	_retire(_made.duplicate())


## `n` ticks of the captain of `s`, put at rest at `from`, nose along the test heading, at the standing target `t`. Returns
## which end of `ms`'s hull it flew round last (+1 or -1 along the keel, 0 for none).
func _trip(s: Ship, t: Ship, b: PilotAI, ms: Mothership, from: Vector2, n: int = 30) -> float:
	_put(s, from, _dir.angle(), Vector2.ZERO)
	var last := 0.0
	for i in n:
		for u: Ship in [t, s]:
			_keep_whole(u)
		t.overload_left = 100.0
		t.visible_mask |= 1 << Rules.HALCYON
		b.target = t
		b.goal = t.global_position
		b.intent = ""
		b.state = "lane"
		b.combat.steer(s)
		var way := _way_sign(s, b, ms)
		if way != 0.0:
			last = way
		await get_tree().physics_frame
	return last


## Cases C26 and C27: the end of a hull is chosen for one trip. A captain goes round the end it is near; then its line is
## free for 3 s (C26), or its fight ends (C27); blocked again near the other end, it goes round that one.
func _case_new_trip() -> void:
	var ms := world.mothership(Rules.CINDER)
	var was_at := ms.global_position
	var was_rot := ms.rotation
	for hid: String in ["destroyer", "battlecruiser"]:
		for over: String in ["C26 the line free for 3 s", "C27 the fight over"]:
			var t := _enemy("flak", _spot + _dir * 4500.0, (-_dir).angle())
			var s := _make(hid, Rules.HALCYON)
			var at := t.global_position - _dir * (t.hit_radius() + _battery_reach(s) + 200.0)
			var hull_at := at + _dir * (s.radius + ms.beam * 0.5 + 450.0)
			ms.rotation = _dir.angle() + PI * 0.5
			ms.global_position = hull_at
			var along := ms.keel_arrow().normalized()
			var b := _brain(s)
			world.registry.rebuild_hashes()
			var first: float = await _trip(s, t, b, ms, at + along * 400.0)
			if over.begins_with("C26"):
				ms.global_position = was_at
				await _trip(s, t, b, ms, at + along * 400.0, 180)
				ms.global_position = hull_at
			else:
				b.target = null
				b.combat.steer(s)
				await get_tree().physics_frame
			var second: float = await _trip(s, t, b, ms, at - along * 400.0)
			print("captain_check: REACHED %s, %s: round end %.0f first, %.0f near the other end" % [over, hid, first, second])
			_case("%s: near the other end of the hull it goes round that end / %s" % [over, hid], first != 0.0 and second == -first, "end %.0f first, then %.0f" % [first, second])
			ms.global_position = was_at
			ms.rotation = was_rot
			_retire(_made.duplicate())


## Case C28: the target lies close along the far side of a hull, amidships. The captain does not come to rest at a line it
## still counts as blocked: within 60 s it fires a battery shot with the line free. It starts either behind the hull, or at
## rest where the way round would leave it: past the end, 200 short of the point flown to, the target a little farther off.
func _case_far_side() -> void:
	var ms := world.mothership(Rules.CINDER)
	var was_at := ms.global_position
	var was_rot := ms.rotation
	for run: Array in [["destroyer", 150.0, false], ["battlecruiser", 200.0, false], ["destroyer", 170.0, true], ["battlecruiser", 220.0, true]]:
		var hid: String = run[0]
		var off: float = run[1]
		var there: bool = run[2]
		var from := "from where the way round stops" if there else "from behind the hull"
		var t := _enemy("flak", _spot + _dir * 4500.0, (-_dir).angle())
		var s := _make(hid, Rules.HALCYON)
		ms.rotation = _dir.angle() + PI * 0.5
		ms.global_position = t.global_position - _dir * (off + ms.beam * 0.5)
		var at := t.global_position - _dir * (t.hit_radius() + _battery_reach(s) + 200.0)
		if there:
			at = ms.global_position + ms.keel_arrow().normalized() * (ms.half_len + ms.beam * 0.5 + s.radius + 400.0) + _dir * (ms.beam * 0.5 + s.radius - 50.0)
		_put(s, at, (t.global_position - at).angle(), Vector2.ZERO)
		var b := _brain(s)
		world.registry.rebuild_hashes()
		var shot := -1
		var blocked := 0
		var cds: Array[float] = []
		for i in 3600:
			for u: Ship in [t, s]:
				_keep_whole(u)
			t.overload_left = 100.0
			t.visible_mask |= 1 << Rules.HALCYON
			b.target = t
			b.goal = t.global_position
			b.intent = ""
			b.state = "lane"
			b.combat.steer(s)
			cds.clear()
			for m: WeaponMount in s.mounts:
				cds.append(m.cd)
			await get_tree().physics_frame
			var free := ms.hit_t(s.global_position, t.global_position, 0.0) < 0.0
			if not free:
				blocked += 1
			if free and _battery_shot(s, t, cds):
				shot = i
				break
		var rest := "speed %.0f, %.0f off the hull, nose %.0f deg off the target" % [s.velocity.length(), ms.hull_dist(s.global_position), rad_to_deg(absf(Util.ang_diff(s.rotation, (t.global_position - s.global_position).angle())))]
		print("captain_check: REACHED C28 %s, %s, the target %.0f off the far side: shot at tick %d, %d ticks behind the hull; at the end %s" % [hid, from, off, shot, blocked, rest])
		_case("C28 the target close along the far side of a hull: a battery shot on a free line within 60 s / %s, %s" % [hid, from], (there or blocked > 0) and shot >= 0, "shot at %d, behind the hull %d ticks, %s" % [shot, blocked, rest])
		ms.global_position = was_at
		ms.rotation = was_rot
		_retire(_made.duplicate())


## Case C29: our own hull between, the captain holding its broadside, the target hovers one unit in and out of reach for
## 10 s: the broadside stays. Then the target stays 50 outside: the captain does not lie there, it flies round.
func _case_edge_own() -> void:
	var ms := world.mothership(Rules.HALCYON)
	var was_at := ms.global_position
	var was_rot := ms.rotation
	for hid: String in ["destroyer", "battlecruiser"]:
		var t := _enemy("flak", _spot + _dir * 4500.0, (-_dir).angle())
		var s := _make(hid, Rules.HALCYON)
		var reach := _battery_reach(s)
		var start := t.global_position - _dir * (t.hit_radius() + reach * 0.8)
		_put(s, start, _dir.angle(), Vector2.ZERO)
		ms.rotation = _dir.angle() + PI * 0.5
		ms.global_position = start + _dir * 600.0
		var b := _brain(s)
		world.registry.rebuild_hashes()
		var away := t.hit_radius() + reach * 0.8
		var want := -reach * 0.2
		var turned := 0
		var round_in := 0
		var free := 0
		var round_out := 0
		for i in 1800:
			if i >= 1200:
				want = 50.0
			elif i >= 600:
				want = 1.0 if int(i / 30.0) % 2 == 0 else -1.0
			if i > 0:
				away += want - b.combat.last_gap
			t.global_position = s.global_position + _dir * away
			for u: Ship in [t, s]:
				_keep_whole(u)
			t.overload_left = 100.0
			t.visible_mask |= 1 << Rules.HALCYON
			b.target = t
			b.goal = t.global_position
			b.intent = ""
			b.state = "lane"
			b.combat.steer(s)
			var way := _way_sign(s, b, ms)
			if i >= 1200:
				if way != 0.0:
					round_out += 1
			elif i >= 600:
				if way != 0.0:
					round_in += 1
				if ms.hit_t(s.global_position, t.global_position, 0.0) < 0.0:
					free += 1
				if absf(absf(Util.ang_diff(s.rotation, (t.global_position - s.global_position).angle())) - PI * 0.5) > deg_to_rad(36.0):
					turned += 1
			await get_tree().physics_frame
		print("captain_check: REACHED C29 %s: hovering, %d ticks off side on, %d flying round, %d with the line free; steady outside, %d flying round" % [hid, turned, round_in, free, round_out])
		_case("C29 our own hull between, the target hovering one unit in and out of reach: the broadside is kept / " + hid, turned == 0 and round_in == 0 and free == 0, "off side on %d ticks, flying round %d, line free %d of 600" % [turned, round_in, free])
		_case("C29 then the target stays 50 outside: the captain flies round, it does not lie there / " + hid, round_out > 0, "ticks flying round %d" % round_out)
		ms.global_position = was_at
		ms.rotation = was_rot
		_retire(_made.duplicate())





## One captain of hull `hid` (the crew of a bought ship under Attack when `bought`, else a computer captain), a standing
## target and the enemy mothership's hull between them. With `tip` over 0 the hull lies along the line, the captain `tip` off
## the near tip, the target 400 off the far tip and 60 beside the keel line; with 0 the hull lies across the line, the captain
## behind it. `own_at` and `their_at`, when given, place the captain and the target instead: along the keel and beside it,
## from the hull's middle, the hull along the line. Runs until a battery shot on a free line, at most 60 s. Returns that tick
## (-1 for none), the ticks with the line blocked, the least distance from the ship's centre to the hull, the ship's radius,
## the end first flown round (+1 the far one), how often the side of the corner flown to changed, and the ticks touching the
## hull off the near tip. With `then_at` given the target is held still, at `their_at` for 10 ticks, then at `then_at`, and
## the captain is held at its start for the first 300 ticks; then the end flown round at the last of those is returned too.
func _round_run(hid: String, bought: bool, tip: float, past: float = 400.0, own_at: Vector2 = Vector2.INF, their_at: Vector2 = Vector2.INF, then_at: Vector2 = Vector2.INF) -> Dictionary:
	var ms := world.mothership(Rules.CINDER)
	var was_at := ms.global_position
	var was_rot := ms.rotation
	var half := ms.half_len + ms.beam * 0.5
	ms.rotation = _dir.angle()
	var at_t := _spot + _dir * 4500.0
	if tip > 0.0:
		ms.global_position = _spot + _dir * 3300.0
		at_t = ms.global_position + _dir * (half + past) + _dir.orthogonal() * 60.0
	if own_at != Vector2.INF:
		ms.global_position = _spot + _dir * 2600.0
		at_t = ms.global_position + _dir * their_at.x + _dir.orthogonal() * their_at.y
	var t := _enemy("flak", at_t, (-_dir).angle())
	var s: Ship = _buy_crew(hid) if bought else _make(hid, Rules.HALCYON)
	if own_at != Vector2.INF:
		s.global_position = ms.global_position + _dir * own_at.x + _dir.orthogonal() * own_at.y
	elif tip > 0.0:
		s.global_position = ms.global_position - _dir * (half + tip)
	else:
		s.global_position = t.global_position - _dir * (t.hit_radius() + _battery_reach(s) + 200.0)
		ms.rotation = _dir.angle() + PI * 0.5
		ms.global_position = s.global_position + _dir * (s.radius + ms.beam * 0.5 + 450.0)
	s.rotation = _dir.angle()
	s.velocity = Vector2.ZERO
	var b: PilotAI = (s.controller as PilotAI) if bought else _brain(s)
	world.registry.rebuild_hashes()
	if bought:
		t.visible_mask |= 1 << Rules.HALCYON
		world.orders.submit(Order.make(OrderKinds.ATTACK, Rules.HALCYON, Rules.ADMIRAL_SEAT, true, {}, [s.profile.squad_id], "unit", t.uid))
	# (The game holds a ship that runs into a hull at its radius from it, so contact shows as ticks at that distance.)
	var r := {"shot": -1, "blocked": 0, "least": INF, "touch": 0, "radius": s.radius, "first": 0.0, "last": 0.0, "held": 0.0, "flips": 0, "tip": 0, "free": -1, "reach": -1}
	var side := 0.0
	var start := s.global_position
	var cds: Array[float] = []
	for i in 3600:
		for u: Ship in [t, s]:
			_keep_whole(u)
		t.overload_left = 100.0
		t.visible_mask |= 1 << Rules.HALCYON
		if then_at != Vector2.INF:
			var held := their_at if i < 10 else then_at
			t.global_position = ms.global_position + _dir * held.x + _dir.orthogonal() * held.y
			t.velocity = Vector2.ZERO
			if i < 300:
				s.global_position = start
				s.velocity = Vector2.ZERO
		if not bought:
			b.target = t
			b.goal = t.global_position
			b.intent = ""
			b.state = "lane"
			b.combat.steer(s)
		cds.clear()
		for m: WeaponMount in s.mounts:
			cds.append(m.cd)
		await get_tree().physics_frame
		r["least"] = minf(r["least"], ms.hull_dist(s.global_position))
		var keel := ms.keel_arrow().normalized()
		if ms.hull_dist(s.global_position) <= s.radius + 1.0:
			r["touch"] += 1
			if (s.global_position - ms.global_position).dot(keel) < -ms.half_len:
				r["tip"] += 1
		var way := _way_sign(s, b, ms)
		if way != 0.0:
			r["last"] = way
			if r["first"] == 0.0:
				r["first"] = way
		if i == 299:
			r["held"] = r["last"]
		# A goal of the way round lies the hull's half beam, the radius and 150, or more, beside the keel.
		var beside := (b.combat.last_goal_pos - ms.global_position).dot(keel.orthogonal())
		if absf(beside) >= ms.beam * 0.5 + s.radius + 149.0:
			if side != 0.0 and signf(beside) != side:
				r["flips"] += 1
			side = signf(beside)
		var free := ms.hit_t(s.global_position, t.global_position, 0.0) < 0.0
		if free:
			if r["free"] < 0:
				r["free"] = i
			if r["reach"] < 0 and s.global_position.distance_to(t.global_position) - t.hit_radius() <= _battery_reach(s):
				r["reach"] = i
		if not free:
			r["blocked"] += 1
		elif _battery_shot(s, t, cds):
			r["shot"] = i
			break
	ms.global_position = was_at
	ms.rotation = was_rot
	_sweep(s)
	return r


## Cases C30 and C31: the hull lies along the line and the target stands off its far tip. The captain does not wait at the
## near end, from where the hull hides the target: within 60 s it fires a battery shot on a free line (a computer Destroyer,
## C30; a bought Battlecruiser under an Attack order, C31). First the captain 300 off the near tip and the target 400 off the
## far one; then the captain farther from the hull's middle than the target (600 off; the target 250 off for C30, 400 for
## C31), where its own end makes the shorter way: from there it goes round the far end at once (the old code turned to its
## own end; whether it got a shot from there all the same depended on the run).
func _case_off_tip() -> void:
	for run: Array in [["C30", "destroyer", false, 300.0, 400.0], ["C30", "destroyer", false, 600.0, 250.0], ["C31", "battlecruiser", true, 300.0, 400.0], ["C31", "battlecruiser", true, 600.0, 400.0]]:
		var r: Dictionary = await _round_run(run[1], run[2], run[3], run[4])
		var placed := "%s %.0f off the near tip, the target %.0f off the far one" % [run[1], run[3], run[4]]
		print("captain_check: REACHED %s %s: shot at tick %d, %d ticks behind the hull, least %.0f from the hull, round end %.0f first" % [run[0], placed, r["shot"], r["blocked"], r["least"], r["first"]])
		_case("%s the hull along the line: round the far end, and a battery shot on a free line within 60 s / %s" % [run[0], placed], r["blocked"] > 0 and r["shot"] >= 0 and (run[3] < 600.0 or r["first"] == 1.0), "shot at %d, behind the hull %d ticks, round end %.0f first" % [r["shot"], r["blocked"], r["first"]])


## Case C33: off the near tip on the keel line, the side of the hull is chosen once: the point flown to does not change sides
## on the way, and the first shot falls within 25 s for the Destroyer (its runs gave 19 to 20 s: a bound of 20 s would turn
## on the run), 30 s for the Battlecruiser (it has the target in reach well before 20 s and takes the rest to bring a gun to
## bear, as it did before the side was kept).
## Case C34: a Destroyer past one tip and a little beside the keel, the target beside the hull near the other: the end is
## judged by what is seen from where the flight stops, short of the corner, so it does not wait there blind.
func _case_side_kept() -> void:
	for hid: String in ["destroyer", "battlecruiser"]:
		var r: Dictionary = await _round_run(hid, false, 300.0, 250.0)
		print("captain_check: REACHED C33 %s off the near tip: shot at tick %d, the side changed %d times, %d ticks touching off the near tip, the line first free at tick %d, in reach at tick %d" % [hid, r["shot"], r["flips"], r["tip"], r["free"], r["reach"]])
		var secs := 25 if hid == "destroyer" else 30
		_case("C33 off the near tip on the keel line: the side never changes and the first shot falls within %d s / %s" % [secs, hid], r["blocked"] > 0 and r["flips"] == 0 and r["shot"] >= 0 and r["shot"] < secs * 60, "shot at %d, side changed %d times, %d ticks at the tip" % [r["shot"], r["flips"], r["tip"]])
	var far: Dictionary = await _round_run("destroyer", false, 1.0, 0.0, Vector2(1800.0, -200.0), Vector2(-1000.0, 235.0))
	print("captain_check: REACHED C34 destroyer at (1800, -200), the target at (-1000, 235): shot at tick %d, %d ticks behind the hull" % [far["shot"], far["blocked"]])
	_case("C34 the end is judged from where the flight stops: a shot within 40 s", far["blocked"] > 0 and far["shot"] >= 0 and far["shot"] < 2400, "shot at %d, behind the hull %d ticks" % [far["shot"], far["blocked"]])


## Case C35: a Destroyer stands at its far corner (held there 5 s) with the line still blocked and that end seeing the
## target; then the target moves a little and stands, and that end sees it no longer. The end is asked again while the ship
## is there: it has turned to the other one before it is let go, and it fires.
func _case_end_asked_again() -> void:
	var r: Dictionary = await _round_run("destroyer", false, 1.0, 0.0, Vector2(1509.0, 286.0), Vector2(-1000.0, 250.0), Vector2(-1000.0, 200.0))
	print("captain_check: REACHED C35 destroyer at (1509, 286), the target from (-1000, 250) to (-1000, 200): round end %.0f first, %.0f after 5 s there, shot at tick %d" % [r["first"], r["held"], r["shot"]])
	_case("C35 a target that moves a little and stands does not hold the captain at its corner: the other end, and a shot within 60 s", r["first"] == 1.0 and r["held"] == -1.0 and r["shot"] >= 0, "round end %.0f first, %.0f after 5 s there, shot at %d" % [r["first"], r["held"], r["shot"]])


## C32, printed and NOT judged: how long a captain touches the hull on its way round, from a start behind it and from one off
## a tip (the ticks its centre is within its radius, and 1, of the hull). Not yet free of contact: no verdict until it is.
func _case_no_contact() -> void:
	for hid: String in ["destroyer", "battlecruiser"]:
		for tip: float in [0.0, 600.0]:
			var r: Dictionary = await _round_run(hid, false, tip)
			var from := "off a tip" if tip > 0.0 else "behind the hull"
			print("captain_check: C32 NOT JUDGED %s from %s: least %.0f from the hull (radius %.0f), %d ticks touching, shot at tick %d, %d ticks behind the hull" % [hid, from, r["least"], r["radius"], r["touch"], r["shot"], r["blocked"]])


## The words for a time `s` in seconds after the first turn ("never" for one that did not come).
func _after(s: float) -> String:
	return "never" if s < 0.0 else "at %.1f s" % s


## Did a battery gun of `s` start a shot on this tick with `t` inside its swing and reach? `cds` are the guns'
## cooldowns before the tick.
func _battery_shot(s: Ship, t: Unit, cds: Array[float]) -> bool:
	var rel := Util.wrap_angle((t.global_position - s.global_position).angle() - s.rotation)
	var d := s.global_position.distance_to(t.global_position) - t.hit_radius()
	for i in s.mounts.size():
		var m: WeaponMount = s.mounts[i]
		if m.battery and (m.cd > cds[i] + 0.001 or m.beam_firing) and m.in_swing(rel, 0.0) and d <= m.reach * s.range_mult:
			return true
	return false


## Buy a ship of hull `hid` for our team, its crew and squadron with it.
func _buy_crew(hid: String) -> Ship:
	world.teams[Rules.HALCYON].admiral = "ai"
	var prod := world.teams[Rules.HALCYON].production
	prod.items.clear()
	prod.capacity.reserved = 0
	var it := prod.spawn_now(hid, 1)
	var sq := world.squads.get(int(it["squad"])) as Squad
	return world.by_uid.get(sq.member_uids[0]) as Ship


## Take the ship flown and its target out of the match, and a bought ship's squadron with it.
func _sweep(s: Ship) -> void:
	if s.profile != null and s.profile.is_crew:
		world.squads.erase(s.profile.squad_id)
		world.combat.kill_silently(s)
	_retire(_made.duplicate())


## Not a case: what a captain at rest 150 outside its battery reach does while an enemy Battlecruiser off its bow
## bears on it (the look sets its "under a broadside" flag, which keeps it side on).
func _report_exposed(hid: String) -> void:
	var t := _enemy("flak", _spot + _dir * 4500.0, (-_dir).angle())
	var s := _make(hid, Rules.HALCYON)
	var reach := _battery_reach(s)
	s.global_position = t.global_position - _dir * (t.hit_radius() + reach + 150.0)
	s.rotation = _dir.angle() + PI * 0.5
	s.velocity = Vector2.ZERO
	var from := s.global_position + Vector2.from_angle(s.rotation) * 1400.0
	var x := _enemy("battlecruiser", from, _dir.angle())
	var b := _brain(s)
	world.registry.rebuild_hashes()
	var shots_t := 0
	var shots_x := 0
	var held := 0
	var cds: Array[float] = []
	for i in 3600:
		for u: Ship in [t, s, x]:
			_keep_whole(u)
		t.overload_left = 100.0
		x.overload_left = 100.0
		t.visible_mask |= 1 << Rules.HALCYON
		x.visible_mask |= 1 << Rules.HALCYON
		b.target = t
		b.goal = t.global_position
		b.intent = ""
		b.state = "lane"
		b.combat.steer(s)
		cds.clear()
		for m: WeaponMount in s.mounts:
			cds.append(m.cd)
		await get_tree().physics_frame
		shots_t += 1 if _battery_shot(s, t, cds) else 0
		shots_x += 1 if _battery_shot(s, x, cds) else 0
		held += 1 if bool(b.combat.get("_expo_hold")) else 0
	print("captain_check: REPORT exposed at rest, %s: under the flag %d of 3600 ticks, gap to the target %.0f at the end, speed %.0f, battery shot ticks at the target %d, at the enemy bearing on it %d" % [hid, held, s.global_position.distance_to(t.global_position) - t.hit_radius() - reach, s.velocity.length(), shots_t, shots_x])
	_retire(_made.duplicate())


# --- the measuring mode ---------------------------------------------------------------------

## Every half second in the measuring mode look at the ships of the line; at the end print the counters
## and quit.
func _physics_process(dt: float) -> void:
	if not _bars or world == null:
		return
	_look_t -= dt
	if _look_t <= 0.0:
		_look_t = LOOK_EVERY
		_look()
	if world.time >= secs or world.phase != "play":
		_count["time"] = snappedf(world.time, 1.0)
		print("CAPTAIN_JSON ", JSON.stringify(_count))
		set_physics_process(false)
		get_tree().quit()


## Does hull row of `s` carry its main guns on the beams (the side_battery key)?
func _has_broadside(s: Ship) -> bool:
	return bool(s.def.get("side_battery", false))


## Is `s` a ship of the line flown by a computer pilot that is not a yard crew's? The measuring mode counts
## the ships the captain rules apply to, and the same ships on a tree that lacks them.
func _is_line(s: Ship) -> bool:
	if PC != null and _has(PC, "is_line"):
		return bool(PC.callv("is_line", [s, s.profile]))
	return _has_broadside(s) and not (s.profile != null and Squads.is_crew(s.profile))


## Can any battery gun of `s` turn to the world point `p`?
func _arc_to(s: Ship, p: Vector2) -> bool:
	var rel := Util.wrap_angle((p - s.global_position).angle() - s.rotation)
	for m: WeaponMount in s.mounts:
		if m.battery and m.in_swing(rel, 0.0):
			return true
	return false


## One look: for each live ship of the line flown by a computer pilot, count the samples (see the header).
func _look() -> void:
	if PC == null:
		PC = load("res://scripts/ai/pilot_combat.gd")
	var now := world.time
	for s: Ship in world.ships:
		if not s.alive or not (s.controller is PilotAI) or not _is_line(s):
			continue
		var id := s.get_instance_id()
		var b := s.controller as PilotAI
		_count["capital_samples"] += 1
		var ep: Dictionary = _episodes.get(id, {"tid": 0, "sight_t": -1.0, "done": false, "last_t": now})
		var t: Unit = b.target
		var live := t != null and is_instance_valid(t) and t.alive and b.state != "home"
		if live:
			var tid := t.get_instance_id()
			if tid != int(ep["tid"]):
				ep = {"tid": tid, "sight_t": -1.0, "done": false, "last_t": now}
			ep["last_t"] = now
			var d := s.global_position.distance_to(t.global_position)
			if d <= PilotTargeting.engage_range(s) and float(ep["sight_t"]) < 0.0:
				ep["sight_t"] = now
			if d - t.hit_radius() <= PilotTargeting.main_reach(s):
				_count["fight_samples"] += 1
				if _arc_to(s, t.global_position):
					_count["arc_samples"] += 1
					if float(ep["sight_t"]) >= 0.0 and not bool(ep["done"]):
						_count["sight_sum"] += now - float(ep["sight_t"])
						_count["sight_n"] += 1
						ep["done"] = true
		elif now - float(ep["last_t"]) > EPISODE_GAP:
			ep = {"tid": 0, "sight_t": -1.0, "done": false, "last_t": now}
		_episodes[id] = ep
		# The speed at which the ship closes on its target when a hold starts (measuring only).
		var ph: Variant = b.combat.get("_phase")
		if ph != null:
			var hold_phase := int(_const(PC, "PHASE_HOLD", 2.0))
			if int(ph) == hold_phase and int(_phase_prev.get(id, 0)) != hold_phase and live:
				var closing := s.velocity.dot((t.global_position - s.global_position).normalized())
				_count["hold_starts"] += 1
				_count["hold_closing_sum"] += closing
				_count["hold_closing_max"] = maxf(float(_count["hold_closing_max"]), closing)
				if closing > 60.0:
					_count["hold_closing_over_60"] += 1
			_phase_prev[id] = int(ph)
		# Where the siege goal of a ship of the line lies against the rocks and the open lane (measuring only).
		if world.teams[s.team].siege_phase == "assault" and b.intent == "push":
			_count["siege_goal_samples"] += 1
			var gp := b.goal
			if not world.asteroids.segment_hit(gp, gp + Vector2(1.0, 0.0), s.radius).is_empty():
				_count["siege_goal_in_rock"] += 1
			if not world.map.in_open_lane(gp):
				_count["siege_goal_off_lane"] += 1
		for e: Ship in world.ships:
			if e == s or e.team == s.team or not e.alive or not _has_broadside(e):
				continue
			var key := "%d:%d" % [id, e.get_instance_id()]
			var on := false
			if e.global_position.distance_to(s.global_position) <= PilotTargeting.main_reach(e) and _arc_to(e, s.global_position):
				on = absf(Util.wrap_angle((e.global_position - s.global_position).angle() - s.rotation)) <= PI / 4.0
			if on:
				_count["bow_on_samples"] += 1
				if not bool(_bow_prev.get(key, false)):
					_count["bow_on_episodes"] += 1
			_bow_prev[key] = on
