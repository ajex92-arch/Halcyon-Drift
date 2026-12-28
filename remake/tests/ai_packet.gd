extends Node
## WHAT THIS IS: a match as text, for reading what the computer players decided. It PRINTS rows into the run's output
## and writes no file; tools/ai_packet.py makes a few pages and tables of them.
##
## HOW IT WORKS: it only reads the match: no random number, no order, no value of a ship, a team or a brain. Every row
## begins with a fixed first word:
##   AIPI  what kind of run this is, its build and its options
##   AIPH  the column names of the rows of kind T, D, M, R, B or S
##   AIPT  one computer or human pilot, every TRACE_S seconds of match time
##   AIPD  one ship lost, with the pilot's state 5 and 10 seconds before and its last decision line
##   AIPM  one team's money, ships, lane fronts and drones, every MONEY_S seconds
##   AIPR  one turret destroyed: where, who took it and what stood near
##   AIPB  one thing a pilot bought, sold or upgraded (and each pilot's ship at the start)
##   AIPS  one bought squadron or bought big ship, every TRACE_S seconds
##   AIPL  one line of the computer's decision log (the Admirals' orders and the pilots' changes of plan)
##   AIPF  whether a playback is still the same match ("NOT THE SAME MATCH FROM m:ss" when it parts)
##   AIPE  the end
## A match's rows stay under 4 MB: past THIN_BYTES the trace and squadron rows come every THIN_S seconds instead (an
## AIPI row says from when).
## A person's callsign is printed as "designer" in the rows. The decision log is switched on in memory for the run, and
## pilots' lines are written for a team with no computer Admiral too (it reads only).
## In a run with no window it quits by itself: when the match ends, at --secs (default 3600) or, in a playback, at the
## recording's last tick (never at --secs there). Beside another --test it never quits: that test does.
##
## WHO USES IT: main.gd with --ai-packet, the start line's own option (off by default): a person's match (still recorded,
## and the saved settings are read), a playback (with --replay or --admiral-replay) or a match between computers. Also
## --test=ai_packet, the form of a test run.

## What a person is called in the rows.
const PERSON := "designer"
## The gap between two trace rows of a pilot (seconds).
const TRACE_S := 5.0
## The gap between two money rows of a team (seconds).
const MONEY_S := 30.0
## Damage is counted back this far (seconds).
const DAMAGE_S := 5.0
## Who dealt damage, in the order of the columns.
const SOURCES := ["minion", "pilot", "bought", "turret", "mothership", "other"]
## The words for a unit's kind, by Unit.K_*.
const KINDS := ["ship", "minion", "mining_drone", "repair_drone", "ward", "turret", "bay", "mothership", "monster", "snub",
	"extractor", "post", "practice_drone"]
## The lanes, in the order of the columns.
const LANES := ["top", "mid", "bot"]
## The words for a squadron's state, by Squad.state.
const SQUAD_STATES := ["idle", "moving", "fighting", "retreating", "docked", "refitting", "launching"]
## Once the rows are this many bytes, trace and squadron rows come every THIN_S seconds.
const THIN_BYTES := 3000000
## The gap between trace and squadron rows once the rows are many (seconds).
const THIN_S := 15.0
## The start options that change how a match plays: each one given is a test switch of this run.
const TEST_OPTIONS := ["preset", "ai-set", "ai-level", "tune", "admiral-set", "admiral-profile", "difficulty",
	"pilot-save-for", "wingmen", "cpu-wings", "skill-jitter", "unlock-all", "no-admiral-ai", "no-siege-fleet",
	"team-view-sees-all", "damage-modifiers-removed"]
## The columns of a turret row.
const R_COLS := "t,team,lane,place,along,taken_by,killer_name,dmg_minion,dmg_pilot,dmg_bought,dmg_mothership,dmg_other,enemy_minions,enemy_pilots,enemy_bought,own_minions,own_pilots,own_bought"
## The columns of a purchase row.
const B_COLS := "t,team,callsign,what,kind,item,price,trade_in,credits_before,credits_after"
## The columns of a squadron row.
const S_COLS := "t,team,squad,hull,ships,docked,state,lane,along,order,order_at,goal,goal_at,target,target_dist,enemy_minions,enemy_minions_seen,enemy_ships,enemy_ships_seen"
## The columns of a trace row.
const T_COLS := "t,team,callsign,role,hull,status,hull_share,shield_share,x,y,state,goal,target_kind,enemy_minion_dist,enemy_minions_900,own_minions_900,enemy_ships_1500,own_ships_1500,own_turret_1500,credits,treasury,dmg5_minion,dmg5_pilot,dmg5_bought,dmg5_turret,dmg5_mothership,dmg5_other,ms_hull_aurelian,ms_hull_vhorr,minions_on_me,lane,own_turrets_lane,own_pilots_1500,hull_lost5,enemy_minions_seen_900,enemy_ships_seen_1500,near_lane,orders,target_hull,target_dist,target_share,repair_dist"
## The columns of a death row.
const D_COLS := "t,team,callsign,role,hull,killer_kind,killer_name,x,y,enemy_minions_900,own_minions_900,enemy_ships_1500,own_ships_1500,own_turret_1500,secs_since_launch,state_at_death,retreating_at_death,retreated_in_last_10s,hull_share_5s,shield_share_5s,state_5s,goal_5s,target_5s,hull_share_10s,shield_share_10s,state_10s,goal_10s,target_10s,dmg5_minion,dmg5_pilot,dmg5_bought,dmg5_turret,dmg5_mothership,dmg5_other,lane,own_turrets_lane,own_pilots_1500,hull_lost5,enemy_minions_seen_900,enemy_ships_seen_1500,near_lane,orders,target_hull_5s,target_dist_5s,target_share_5s,repair_dist,last_decision,killer_class,squad_id,squad_kind"
## The columns of a money row.
const M_COLS := "t,team,treasury,income,spent,drones,drones_lost,drones_bought,squadrons,squadron_ships,ships_docked,ms_hull,front_top,front_mid,front_bot,turrets"

## The running match (set by setup()).
var world: World
## The match time at which a run with no window stops (not in a playback).
var _secs := 3600.0
## True beside another --test, which ends the run itself.
var _beside := false
## The last tick looked at (a paused match takes none).
var _last_tick := -1
## Match time of the next second's look.
var _next_second := 0.0
## Match time of the next trace rows.
var _next_trace := 0.0
## Match time of the next money rows.
var _next_money := 0.0
## Ship instance id -> what its pilot was doing, one entry a second, the last 14.
var _past := {}
## PilotProfile -> [[match time, source word, damage, hull damage], ...] of the last DAMAGE_S seconds.
var _hurt := {}
## "Team callsign" -> that pilot's last decision line.
var _said := {}
## Turret instance id -> {source word: hull damage} over its whole life.
var _turret_hurt := {}
## PilotProfile -> what it held at the last look (see _held()).
var _kit := {}
## The bytes of the rows printed so far.
var _bytes := 0
## The gap between trace (and squadron) rows now.
var _every := TRACE_S
## Team -> [treasury, spent] at the last money row.
var _purse := [[0.0, 0.0], [0.0, 0.0]]
## The Admirals' decision log lines already printed.
var _log_seen := 0
## The pilots' lines already printed.
var _pilot_seen := 0
## True once a playback has parted from its recording.
var _parted := false
## True once the end rows are printed.
var _done := false


## main.gd calls this once, right after the World is built: print the heading and start listening.
func setup(w: World) -> void:
	world = w
	_secs = float(Game.opt("secs", 3600.0))
	_beside = not (str(Game.opt("test", "")) in ["", "ai_packet"])
	var mode := "computers"
	if Game.opt("replay") != null or Game.opt("admiral-replay") != null:
		mode = "playback"
	elif world.human != null and not Game.opt("all-ai", false):
		mode = "live"
	_out("AIPI mode=%s seed=%d map=%s build=%s" % [mode, Game.match_seed, str(MapLayout._plan.id), BuildId.get_id()])
	_out("AIPI variants=%s team_variants=%s" % [JSON.stringify(Game.variants), JSON.stringify(Game.team_variants)])
	_out("AIPI test=" + JSON.stringify(_test_switches()))
	var heads := {"T": T_COLS, "D": D_COLS, "M": M_COLS, "R": R_COLS, "B": B_COLS, "S": S_COLS}
	for kind: String in heads:
		_out("AIPH %s %s" % [kind, heads[kind]])
	for t in 2:
		_purse[t] = [world.teams[t].treasury, world.teams[t].spent]
	Events.unit_killed.connect(_on_killed)
	if world.combat.get("emit_damage_events") != null:
		world.combat.set("emit_damage_events", true)
		Events.damage_applied.connect(_on_damage)
	var book := AdmiralLog.of(world)
	book.every_pilot = true
	if not book.enabled:
		book.enabled = true
		Events.rts_event.connect(book._on_event)


## Print one line of the packet and count its bytes.
func _out(line: String) -> void:
	_bytes += line.length() + 1
	print(line)


## The switches this run was given for a test: the rule switches that differ from the standard rules, and the start
## options of TEST_OPTIONS.
func _test_switches() -> Dictionary:
	var standard := Rules.VARIANT_DEFAULTS.duplicate()
	for pair: String in CouncilPresets.variant_string(CouncilPresets.STANDARD).split(",", false):
		var kv := pair.split(":")
		standard[kv[0]] = kv[1]
	var switches: Array = []
	for name: String in Game.variants:
		if str(Game.variants[name]) != str(standard.get(name, "")):
			switches.append(name)
	var options: Array = []
	for key: String in TEST_OPTIONS:
		if Game.options.has(key):
			# A switch set to off is no test (a playback gives such ones); the damage modifiers are removed as standard,
			# so there only putting them back is one.
			var off := str(Game.options[key]) in ["0", "false"]
			if off == (key == "damage-modifiers-removed" and Rules.DAMAGE_MODIFIERS_REMOVED):
				options.append("--%s=%s" % [key, Game.options[key]])
	return {"switches": switches, "options": options}


## Print one row of kind `kind`: the values of `cells` in the order of the columns `cols`, empty where none is given.
func _emit(kind: String, cols: String, cells: Dictionary) -> void:
	var names := cols.split(",")
	for key: String in cells:
		if not names.has(key):
			push_error("ai_packet: no column named " + key)
	var out := PackedStringArray()
	for n: String in names:
		var text := str(cells.get(n, ""))
		if text.contains(",") or text.contains("\""):
			text = "\"%s\"" % text.replace("\"", "\"\"")
		out.append(text)
	_out("%s %s" % [kind, ",".join(out)])


## Who a hit came from, as a word of SOURCES.
func _from(d: DamageInfo) -> String:
	if d == null:
		return "other"
	var by := d.source_profile as PilotProfile
	var kind: int = d.source.kind if d.source != null and is_instance_valid(d.source) else -1
	if kind == Unit.K_TURRET:
		return "turret"
	if kind == Unit.K_MOTHERSHIP:
		return "mothership"
	if d.source_is_minion or kind == Unit.K_MINION:
		return "minion"
	if by != null:
		return "bought" if by.is_crew else "pilot"
	return "other"


## A hit: note what a pilot's ship took, and from what; and what a turret's hull lost, over its life. `info.source` is
## only safe to read during this call.
func _on_damage(target: Node, info: RefCounted, amount: float, hull_dmg: float) -> void:
	var d := info as DamageInfo
	if target is Turret and d != null:
		var id := target.get_instance_id()
		if not _turret_hurt.has(id):
			_turret_hurt[id] = {}
		var word := _from(d)
		_turret_hurt[id][word] = float(_turret_hurt[id].get(word, 0.0)) + hull_dmg
		return
	var s := target as Ship
	if s == null or d == null or s.profile == null or s.profile.is_crew:
		return
	var from := _from(d)
	if not _hurt.has(s.profile):
		_hurt[s.profile] = []
	_hurt[s.profile].append([world.time, from, amount, hull_dmg])


## Put into `cells` the damage pilot `p` took in the last DAMAGE_S seconds: one number a source (the hits as fired),
## and "hull_lost5", what the hull itself lost. A bought ship's hits are not counted, so it gets no cell.
func _damage_cells(p: PilotProfile, cells: Dictionary) -> void:
	if p.is_crew:
		return
	var sums := {}
	var lost := 0.0
	var kept: Array = []
	for row: Array in _hurt.get(p, []):
		if world.time - float(row[0]) <= DAMAGE_S:
			kept.append(row)
			sums[row[1]] = float(sums.get(row[1], 0.0)) + float(row[2])
			lost += float(row[3])
	_hurt[p] = kept
	for word: String in SOURCES:
		cells["dmg5_" + word] = int(round(float(sums.get(word, 0.0))))
	cells["hull_lost5"] = int(round(lost))


## The callsign to print for `p`.
func _name(p: PilotProfile) -> String:
	return PERSON if p.is_human else p.callsign


## True while `p` has a living ship.
func _flying(p: PilotProfile) -> bool:
	return p.state == "flying" and p.ship != null and is_instance_valid(p.ship) and p.ship.alive


## The computer's brain for `p`, or null (a person, or none).
func _brain(p: PilotProfile) -> PilotAI:
	if _flying(p) and p.ship.controller != null and p.ship.controller is PilotAI:
		return p.ship.controller
	return world.pilot_ai.get(p) as PilotAI


## The brain's state word.
func _state(p: PilotProfile) -> String:
	if p.is_human:
		return "person"
	var b := _brain(p)
	return "none" if b == null else b.state


## What the pilot is after, in a word.
func _goal(p: PilotProfile) -> String:
	if not _flying(p):
		return "-"
	var b := _brain(p)
	if p.is_human or b == null:
		return "person" if p.is_human else "-"
	if b.state == "retreat":
		return "repair"
	if b.state == "home":
		var reason := str(b.home_reason).get_slice(":", 0)
		return "shop_%s" % reason if reason != "" else "home"
	if b.evade_t > 0.0:
		return "turret_evade"
	if b.fallback_t > 0.0:
		return "fallback"
	if not b.opening_done:
		return "opening"
	var help := "help_" if b.goals.helping_lane else ""
	if b.target != null and is_instance_valid(b.target) and b.target.alive:
		if b.intent != "":
			return help + str(b.intent)
		if b.target == b.camp:
			return "camp"
		return help + "fight"
	if b.state == "jungle" and b.camp != null and is_instance_valid(b.camp) and b.camp.alive:
		return "to_camp"
	return help + "station"


## The unit a computer pilot is after, or null.
func _aim(p: PilotProfile) -> Unit:
	if not _flying(p) or p.is_human:
		return null
	var b := _brain(p)
	if b == null or b.target == null or not is_instance_valid(b.target) or not b.target.alive:
		return null
	return b.target


## The kind of thing the pilot is shooting at.
func _target(p: PilotProfile) -> String:
	if not _flying(p):
		return "-"
	var u := _aim(p)
	return "none" if u == null else _kind_word(u.kind)


## Its target as [hull (or kind), distance to its middle, share of its hull left], all empty with none.
func _target_facts(p: PilotProfile) -> Array:
	var u := _aim(p)
	if u == null:
		return ["", "", ""]
	var word: String = (u as Ship).hull_id if u is Ship else _kind_word(u.kind)
	return [word, int(u.global_position.distance_to(p.ship.global_position)), "%.2f" % u.hull_frac()]


## The word for unit kind `k`.
func _kind_word(k: int) -> String:
	return KINDS[k] if k >= 0 and k < KINDS.size() else str(k)


## The orders that stand for pilot `p` and whose they are (what stands, not proof the pilot obeys it).
func _orders(p: PilotProfile) -> String:
	var ts: TeamState = world.teams[p.team]
	var out := PackedStringArray()
	var b := _brain(p)
	if b != null and b.hold_point != Vector2.INF:
		out.append("hold a set point")
	if b != null and b.recalled:
		out.append("recall (computer Admiral)")
	if ts.defending(world.time):
		out.append("defend the mothership (base alarm)")
	if ts.siege_lane != "":
		var whose: String = {"human": "a person", "deputy": "a person's deputy", "ai": "computer Admiral"}.get(ts.siege_by, "not known")
		out.append("siege on the %s lane (%s)" % [ts.siege_lane, whose])
	if ts.has_waypoint():
		out.append("waypoint (%s)" % ("a person" if ts.waypoint_by_human else "computer Admiral"))
	return "; ".join(out) if not out.is_empty() else "none"


## Distance from ship `s` to its side's nearest mothership or repair bay.
func _repair_dist(s: Ship) -> int:
	var best := s.global_position.distance_to(world.mothership(s.team).global_position)
	for bay: RepairBay in world.bays:
		if bay.alive and bay.team == s.team:
			best = minf(best, s.global_position.distance_to(bay.global_position))
	return int(best)


## What stands round ship `s`: minions within 900, ships and an own turret within 1,500, minions that have it as
## their target, own pilots near. "em_seen" and "es_seen" are the enemies among them that its side can see.
func _around(s: Ship) -> Dictionary:
	var at := s.global_position
	var out := {"md": -1.0, "em": 0, "em_seen": 0, "om": 0, "es": 0, "es_seen": 0, "os": 0, "tur": 0, "on_me": 0, "pilots": 0}
	for m: Minion in world.minions:
		if not m.alive:
			continue
		var d := m.global_position.distance_to(at)
		if m.team != s.team:
			if float(out["md"]) < 0.0 or d < float(out["md"]):
				out["md"] = d
			if d < 900.0:
				out["em"] += 1
				if m.visible_to(s.team):
					out["em_seen"] += 1
			if m.target == s:
				out["on_me"] += 1
		elif d < 900.0:
			out["om"] += 1
	for o: Ship in world.ships:
		if o == s or not o.alive or o.global_position.distance_to(at) >= 1500.0:
			continue
		if o.team != s.team:
			out["es"] += 1
			if o.visible_to(s.team):
				out["es_seen"] += 1
			continue
		out["os"] += 1
		if o.profile != null and not o.profile.is_crew:
			out["pilots"] += 1
	for tu: Turret in world.turrets:
		if tu.alive and tu.team == s.team and tu.global_position.distance_to(at) < 1500.0:
			out["tur"] = 1
	return out


## Put into `cells` what trace rows and death rows both say of ship `s` of pilot `p`.
func _place_cells(p: PilotProfile, s: Ship, cells: Dictionary) -> void:
	var a := _around(s)
	var lane: String = p.role if p.role in LANES else world.map.lane_for(s.global_position)
	cells["x"] = int(s.global_position.x)
	cells["y"] = int(s.global_position.y)
	cells["enemy_minions_900"] = a["em"]
	cells["enemy_minions_seen_900"] = a["em_seen"]
	cells["own_minions_900"] = a["om"]
	cells["enemy_ships_1500"] = a["es"]
	cells["enemy_ships_seen_1500"] = a["es_seen"]
	cells["own_ships_1500"] = a["os"]
	cells["own_pilots_1500"] = a["pilots"]
	cells["own_turret_1500"] = a["tur"]
	cells["lane"] = lane
	cells["near_lane"] = world.map.lane_for(s.global_position)
	cells["own_turrets_lane"] = _turrets(p.team, lane)
	cells["orders"] = _orders(p)
	cells["repair_dist"] = _repair_dist(s)


## The turrets of team `team` standing on lane sites of `lane` ("" for any lane).
func _turrets(team: int, lane: String) -> int:
	var n := 0
	for tu: Turret in world.turrets:
		if tu.alive and tu.team == team and tu.node != null and MapLayout.is_lane_site_kind(tu.node.node_kind) \
				and (lane == "" or tu.node.lane == lane):
			n += 1
	return n


## Print one trace row for pilot `p`.
func _trace_row(p: PilotProfile) -> void:
	var cells := {"t": int(round(world.time)), "team": p.team, "callsign": _name(p), "role": p.role, "hull": p.hull_id,
		"status": p.state, "state": _state(p), "goal": "-", "target_kind": "-", "credits": int(p.credits),
		"treasury": int(world.teams[p.team].treasury), "ms_hull_aurelian": "%.2f" % world.mothership(0).hull_frac(),
		"ms_hull_vhorr": "%.2f" % world.mothership(1).hull_frac()}
	_damage_cells(p, cells)
	if _flying(p):
		var s := p.ship
		var a := _around(s)
		var aim := _target_facts(p)
		_place_cells(p, s, cells)
		cells.merge({"hull": s.hull_id, "status": "flying", "hull_share": "%.2f" % s.hull_frac(),
			"shield_share": "%.2f" % _shield(s), "goal": _goal(p), "target_kind": _target(p),
			"enemy_minion_dist": int(a["md"]), "minions_on_me": a["on_me"], "target_hull": aim[0], "target_dist": aim[1],
			"target_share": aim[2]}, true)
	_emit("AIPT", T_COLS, cells)


## The share of its shields that ship `s` has left.
func _shield(s: Ship) -> float:
	return s.shields.total() / s.shields.max_total if s.shields != null and s.shields.max_total > 0.0 else 0.0


## Note what each flying pilot is doing, for the rows of a later death.
func _remember(s: Ship) -> void:
	var p: PilotProfile = s.profile
	if p == null or p.is_crew or not s.alive:
		return
	var id := s.get_instance_id()
	if not _past.has(id):
		_past[id] = []
	var list: Array = _past[id]
	list.append({"t": world.time, "hp": "%.2f" % s.hull_frac(), "sh": "%.2f" % _shield(s), "state": _state(p),
		"goal": _goal(p), "target": _target(p), "aim": _target_facts(p)})
	if list.size() > 14:
		list.pop_front()


## The entry of `list` from `ago` seconds before now, or {}.
func _before(list: Array, ago: float) -> Dictionary:
	var want := world.time - ago
	var best := {}
	for e: Dictionary in list:
		if float(e["t"]) <= want + 0.5:
			best = e
	return best


## A unit died: print the row of a ship of a pilot, the person's or a bought one. The end of an abandoned ship's wreck
## is no death (its captain left alive).
func _on_killed(u: Node, info: RefCounted) -> void:
	var s := u as Ship
	var d := info as DamageInfo
	if u is Turret:
		_turret_row(u as Turret, d)
		return
	if s == null or s.profile == null or (d != null and d.wreck):
		return
	var p: PilotProfile = s.profile
	_print_log()
	var killer := "none"
	var killer_name := ""
	if d != null:
		if d.source != null and is_instance_valid(d.source):
			killer = _kind_word(d.source.kind)
		elif d.source_is_minion:
			killer = "minion"
		elif d.kind == Rules.W_COLLISION:
			killer = "crash"
		var by := d.source_profile as PilotProfile
		if by != null:
			killer_name = _name(by)
			if killer == "none":
				killer = "ship"
	var list: Array = _past.get(s.get_instance_id(), [])
	var recent := 0
	for e: Dictionary in list:
		if world.time - float(e["t"]) <= 10.5 and (e["state"] == "retreat" or e["state"] == "home"):
			recent = 1
	var state := _state(p)
	var cells := {"t": "%.1f" % world.time, "team": p.team, "callsign": _name(p), "role": ("crew" if p.is_crew else p.role),
		"hull": s.hull_id, "killer_kind": killer, "killer_name": killer_name,
		"secs_since_launch": "%.1f" % (world.time - s.launched_at), "state_at_death": state,
		"retreating_at_death": 1 if state == "retreat" else 0, "retreated_in_last_10s": recent,
		"last_decision": "" if p.is_crew else str(_said.get("%s %s" % [Rules.TEAM_DISPLAY[p.team], p.callsign], "")),
		"killer_class": _from(d)}
	if p.is_crew and world.squads.has(p.squad_id):
		cells["squad_id"] = p.squad_id
		cells["squad_kind"] = (world.squads[p.squad_id] as Squad).kind
	_place_cells(p, s, cells)
	_damage_cells(p, cells)
	for ago: int in [5, 10]:
		var e := _before(list, float(ago))
		if e.is_empty():
			continue
		var tail := "_%ds" % ago
		cells["hull_share" + tail] = e["hp"]
		cells["shield_share" + tail] = e["sh"]
		cells["state" + tail] = e["state"]
		cells["goal" + tail] = e["goal"]
		cells["target" + tail] = e["target"]
		if ago == 5:
			var aim: Array = e["aim"]
			cells["target_hull_5s"] = aim[0]
			cells["target_dist_5s"] = aim[1]
			cells["target_share_5s"] = aim[2]
	_emit("AIPD", D_COLS, cells)


## Where `at` is by team `team`'s count: [the nearest lane, percent of it from that team's own end].
func _along(at: Vector2, team: int) -> Array:
	var lane: String = world.map.lane_for(at)
	var pts := MapLayout.lane_points(lane, team)
	var on: Dictionary = Util.project_on_polyline(at, pts)
	return [lane, int(float(on["s"]) / maxf(1.0, Util.polyline_length(pts)) * 100.0)]


## Print the row of a destroyed turret: its side, lane and place, who took it and what stood within 1,500 of it.
func _turret_row(tu: Turret, d: DamageInfo) -> void:
	var at := tu.global_position
	var cells := {"t": "%.1f" % world.time, "team": tu.team, "taken_by": _from(d)}
	var on_lane := tu.node != null and MapLayout.is_lane_site_kind(tu.node.node_kind)
	cells["place"] = "" if tu.node == null else str(tu.node.node_kind)
	if on_lane:
		var pts := MapLayout.lane_points(tu.node.lane, tu.team)
		cells["lane"] = tu.node.lane
		cells["along"] = int(float(Util.project_on_polyline(at, pts)["s"]) / maxf(1.0, Util.polyline_length(pts)) * 100.0)
	if d != null and d.source_profile is PilotProfile:
		cells["killer_name"] = _name(d.source_profile as PilotProfile)
	var sums: Dictionary = _turret_hurt.get(tu.get_instance_id(), {})
	for word: String in ["minion", "pilot", "bought", "mothership", "other"]:
		cells["dmg_" + word] = int(round(float(sums.get(word, 0.0))))
	var near := {"enemy_minions": 0, "enemy_pilots": 0, "enemy_bought": 0, "own_minions": 0, "own_pilots": 0, "own_bought": 0}
	for m: Minion in world.minions:
		if m.alive and m.global_position.distance_to(at) < 1500.0:
			near["own_minions" if m.team == tu.team else "enemy_minions"] += 1
	for o: Ship in world.ships:
		if o.alive and o.profile != null and o.global_position.distance_to(at) < 1500.0:
			var side := "own" if o.team == tu.team else "enemy"
			near[side + ("_bought" if o.profile.is_crew else "_pilots")] += 1
	cells.merge(near)
	_emit("AIPR", R_COLS, cells)


## A thing's name as a player reads it, from the game's own tables.
func _label(table: Dictionary, id: String) -> String:
	return str((table.get(id, {}) as Dictionary).get("label", id))


## What pilot `p` holds: its ship, modules, gear (id -> [count, mark]) and wingmen (place -> [hull, price paid]).
func _held(p: PilotProfile, wings: Dictionary) -> Dictionary:
	var gear := {}
	for slot: Dictionary in p.inventory:
		if slot.is_empty():
			continue
		var id := str(slot["id"])
		var had: Array = gear.get(id, [0, ""])
		gear[id] = [int(had[0]) + int(slot.get("count", 1)), str(slot.get("mk", had[1]))]
	return {"hull": p.hull_id, "modules": p.modules.duplicate(), "gear": gear, "wing": wings.get("%d %d" % [p.team, p.slot], {})}


## Look at every pilot's holdings and print a row for each thing bought, sold, upgraded or given since the last look.
func _watch_shops() -> void:
	var wings := {}
	for q: Squad in world.squads.values():
		# A lost wingman's record keeps what was paid: only a place whose crew exists holds one.
		if q.kind == "wing" and q.paid >= 0 and Squads.crew_of(world, q) != null:
			var key := "%d %d" % [q.team, q.owner_seat]
			if not wings.has(key):
				wings[key] = {}
			wings[key][q.slot_index] = [q.hull_id, q.paid]
	for p: PilotProfile in world.profiles:
		if not p.is_crew:
			_watch_shop(p, _held(p, wings))


## Print pilot `p`'s shop rows: `now` against what it held at the last look.
func _watch_shop(p: PilotProfile, now: Dictionary) -> void:
	now["credits"] = p.credits
	if not _kit.has(p):
		_kit[p] = now
		if p.hull_id != "":
			_shop_row(p, "start", "ship", _label(Ships.HULLS, p.hull_id), 0.0, 0.0, p.credits)
		return
	var was: Dictionary = _kit[p]
	_kit[p] = now
	var before := float(was["credits"])
	var rows := 0
	var old_hull := str(was["hull"])
	var new_hull := str(now["hull"])
	if new_hull == "" and old_hull != "":
		# The ship was lost, and its parts with it: the death rows tell that.
		pass
	elif new_hull != old_hull:
		var price: float = p.shop.pay_price(float(Ships.HULLS[new_hull]["price"]))
		var back := 0.0
		if old_hull != "":
			back = float(Ships.HULLS[old_hull]["price"]) * Rules.HULL_TRADE_IN
			for m: String in was["modules"]:
				back += Modules.price_for(m, old_hull) * Rules.MODULE_TRADE_IN
		# A ship that changed with no money moving was given, not bought.
		var bought := absf(p.credits - before) >= 2.0
		var word := "bought" if bought else "given"
		_shop_row(p, word, "ship", _label(Ships.HULLS, new_hull), price if bought else 0.0, back if bought else 0.0, before)
		rows += 1
		# A new hull starts with no parts, so each one on it now came in this same moment.
		for m: String in now["modules"]:
			_shop_row(p, word, "part", _label(Modules.MODULES, m),
				p.shop.pay_price(Modules.price_for(m, new_hull)) if bought else 0.0, 0.0, before)
			rows += 1
	else:
		for m: String in now["modules"]:
			if not (was["modules"] as Array).has(m):
				_shop_row(p, "bought", "part", _label(Modules.MODULES, m), p.shop.pay_price(Modules.price_for(m, new_hull)), 0.0, before)
				rows += 1
		for m: String in was["modules"]:
			if not (now["modules"] as Array).has(m):
				_shop_row(p, "sold", "part", _label(Modules.MODULES, m), floorf(Modules.price_for(m, new_hull) * Rules.MODULE_TRADE_IN), 0.0, before)
				rows += 1
	rows += _gear_rows(p, was["gear"], now["gear"], before)
	var wing_was: Dictionary = was["wing"]
	var wing_now: Dictionary = now["wing"]
	for place: int in wing_now:
		if not wing_was.has(place):
			_shop_row(p, "bought", "wingman", _label(Ships.HULLS, str(wing_now[place][0])), float(wing_now[place][1]), 0.0, before)
			rows += 1
	for place: int in wing_was:
		# A wingman's place empties when it is sold at the dock; money comes back.
		if not wing_now.has(place) and p.credits > before + 1.0:
			_shop_row(p, "sold", "wingman", _label(Ships.HULLS, str(wing_was[place][0])), p.credits - before, 0.0, before)
			rows += 1
	if rows == 0 and before - p.credits > 1.0:
		_shop_row(p, "spent", "other", "not an item", before - p.credits, 0.0, before)


## The shop rows of gear and repair kits between two looks. Returns how many.
func _gear_rows(p: PilotProfile, was: Dictionary, now: Dictionary, before: float) -> int:
	var ids := {}
	ids.merge(was)
	ids.merge(now)
	var rows := 0
	var kit := str(Items.KIT["id"])
	for id: String in ids:
		var old: Array = was.get(id, [0, ""])
		var cur: Array = now.get(id, [0, ""])
		var diff := int(cur[0]) - int(old[0])
		var item := str(Items.KIT["label"]) if id == kit else _label(Items.ITEMS, id)
		var price := float(Items.KIT["price"]) if id == kit else float((Items.ITEMS.get(id, {}) as Dictionary).get("price", 0.0))
		for n in maxi(diff, 0):
			_shop_row(p, "bought", "kit" if id == kit else "gear", item, p.shop.pay_price(price), 0.0, before)
			rows += 1
		if diff < 0 and not (id == kit and p.state == "flying"):
			# (A kit count that falls in flight is a kit used, not sold.) A Mk II item sells for half of all it cost.
			var paid := GearMk2Feature.total_paid(id) if id != kit and str(old[1]) != "" else price
			_shop_row(p, "sold", "kit" if id == kit else "gear", item, paid * Rules.SELL_BACK * -diff, 0.0, before)
			rows += 1
		if diff == 0 and str(cur[1]) != str(old[1]) and str(cur[1]) != "":
			_shop_row(p, "upgraded", "gear", item, GearMk2Feature.upgrade_price(id), 0.0, before)
			rows += 1
	return rows


## Print one shop row.
func _shop_row(p: PilotProfile, what: String, kind: String, item: String, price: float, trade_in: float, before: float) -> void:
	_emit("AIPB", B_COLS, {"t": "%.1f" % world.time, "team": p.team, "callsign": _name(p), "what": what, "kind": kind,
		"item": item, "price": int(price), "trade_in": int(trade_in), "credits_before": int(before),
		"credits_after": int(p.credits)})


## Where an order or a goal points, in words: a lane, a place on a lane, or what kind of unit.
func _pointed(order: Dictionary, team: int) -> String:
	var target: Variant = order.get("target")
	match str(order.get("target_kind", "none")):
		"lane":
			return "%s lane" % target
		"point":
			var at := _along(Vector2(target), team)
			return "%s %d%%" % [at[0], at[1]]
		"unit":
			var got: Variant = world.by_uid.get(int(target))
			return _kind_word((got as Unit).kind) if got != null and is_instance_valid(got) else "-"
		"none":
			return ""
	return str(target)


## One row for each bought squadron and bought big ship that has a ship, in space or docked.
func _squad_rows() -> void:
	var here := {}
	for o: Ship in world.ships:
		if o.alive and o.profile != null and o.profile.is_crew:
			if not here.has(o.profile.squad_id):
				here[o.profile.squad_id] = []
			here[o.profile.squad_id].append(o)
	for id: int in world.squads:
		var q := world.squads[id] as Squad
		if q == null or q.kind == "wing":
			continue
		var ships: Array = here.get(q.id, [])
		if ships.is_empty() and q.aboard <= 0:
			continue
		var cells := {"t": int(round(world.time)), "team": q.team, "squad": q.id, "hull": _label(Ships.HULLS, q.hull_id),
			"ships": ships.size(), "docked": q.aboard,
			"state": SQUAD_STATES[q.state] if q.state >= 0 and q.state < SQUAD_STATES.size() else str(q.state)}
		if not q.order.is_empty():
			cells["order"] = q.order.get("kind", "")
			cells["order_at"] = _pointed(q.order, q.team)
		if not q.goal.is_empty():
			cells["goal"] = q.goal.get("kind", "")
			cells["goal_at"] = _pointed(q.goal, q.team)
		if not ships.is_empty():
			_squad_place(q, ships, cells)
		_emit("AIPS", S_COLS, cells)


## Put into `cells` where squadron `q`'s ships in space are, what its first ship that has a target is after, and the
## enemies within 1,500 of their middle (seen by its side, and there).
func _squad_place(q: Squad, ships: Array, cells: Dictionary) -> void:
	var mid := Vector2.ZERO
	for o: Ship in ships:
		mid += o.global_position / float(ships.size())
	var at := _along(mid, q.team)
	cells["lane"] = at[0]
	cells["along"] = at[1]
	for o: Ship in ships:
		if o.controller == null or not ("target" in o.controller):
			continue
		var u: Variant = o.controller.get("target")
		if u != null and is_instance_valid(u) and (u as Unit).alive:
			cells["target"] = (u as Ship).hull_id if u is Ship else _kind_word((u as Unit).kind)
			cells["target_dist"] = int((u as Unit).global_position.distance_to(mid))
			break
	var n := {"enemy_minions": 0, "enemy_minions_seen": 0, "enemy_ships": 0, "enemy_ships_seen": 0}
	for m: Minion in world.minions:
		if m.alive and m.team != q.team and m.global_position.distance_to(mid) < 1500.0:
			n["enemy_minions"] += 1
			if m.visible_to(q.team):
				n["enemy_minions_seen"] += 1
	for o: Ship in world.ships:
		if o.alive and o.team != q.team and o.global_position.distance_to(mid) < 1500.0:
			n["enemy_ships"] += 1
			if o.visible_to(q.team):
				n["enemy_ships_seen"] += 1
	cells.merge(n)


## How far along each lane (percent of it, from the team's own end) team `team`'s foremost minion is, -1 for none.
func _fronts(team: int) -> Array:
	var out: Array = []
	for lane: String in LANES:
		var pts := MapLayout.lane_points(lane, team)
		var full := maxf(1.0, Util.polyline_length(pts))
		var best := -1.0
		for m: Minion in world.minions:
			if m.alive and m.team == team and m.lane == lane:
				var on: Dictionary = Util.project_on_polyline(m.global_position, pts)
				if float(on["dist"]) <= 2500.0:
					best = maxf(best, float(on["s"]) / full * 100.0)
		out.append(int(best))
	return out


## Print one team's money row.
func _money_row(team: int) -> void:
	var ts: TeamState = world.teams[team]
	var spent: float = ts.spent - float(_purse[team][1])
	var income: float = ts.treasury - float(_purse[team][0]) + spent
	_purse[team] = [ts.treasury, ts.spent]
	var here := {}
	for o: Ship in world.ships:
		if o.alive and o.profile != null and o.profile.is_crew:
			here[o.profile.squad_id] = int(here.get(o.profile.squad_id, 0)) + 1
	var words := PackedStringArray()
	var ships := 0
	var docked := 0
	for id: int in world.squads:
		var q := world.squads[id] as Squad
		if q == null or q.team != team or q.kind == "wing":
			continue
		var n := int(here.get(q.id, 0))
		ships += n
		docked += q.aboard
		if n + q.aboard > 0:
			words.append("%s:%d" % [q.hull_id, n + q.aboard])
	var fronts := _fronts(team)
	_emit("AIPM", M_COLS, {"t": int(round(world.time)), "team": team, "treasury": int(ts.treasury), "income": int(income),
		"spent": int(spent), "drones": world.mining_drone_count(team), "drones_lost": ts.drones_lost,
		"drones_bought": ts.drones_paid, "squadrons": "|".join(words) if not words.is_empty() else "-",
		"squadron_ships": ships, "ships_docked": docked, "ms_hull": "%.2f" % world.mothership(team).hull_frac(),
		"front_top": fronts[0], "front_mid": fronts[1], "front_bot": fronts[2], "turrets": _turrets(team, "")})


## Keep a pilot's decision line as that pilot's last one (the team, the callsign and the words, without the tail).
func _note_said(line: String) -> void:
	var parts := line.split(" ", false)
	if parts.size() < 6:
		return
	var admiral_ship := parts[2] != "pilot"
	var text := line.get_slice("  [", 0)
	var at := text.find(parts[4] if admiral_ship else ") ")
	if at >= 0:
		text = text.substr(at + (parts[4].length() + 1 if admiral_ship else 2))
	_said["%s %s" % [parts[1], parts[4 if admiral_ship else 3]]] = "%s %s" % [parts[0], text]


## Print the decision log's lines that are new since the last call.
func _print_log() -> void:
	var book := AdmiralLog.of(world)
	var fresh: Array = []
	var n := mini(book.lines - _log_seen, book.recent.size())
	if n > 0:
		fresh.append_array(book.recent.slice(book.recent.size() - n))
	var k := mini(book.pilot_lines - _pilot_seen, book.pilot_recent.size())
	if k > 0:
		for line: String in book.pilot_recent.slice(book.pilot_recent.size() - k):
			_note_said(line)
			fresh.append(line)
	_log_seen = book.lines
	_pilot_seen = book.pilot_lines
	for line: String in fresh:
		_out("AIPL " + line)


## The playback that runs, or null.
func _playback() -> ReplayPlayer:
	return world.orders.replay if world.orders != null else null


## Say once when a playback parts from its recording.
func _check_playback() -> void:
	var rp := _playback()
	if rp != null and rp.mismatches > 0 and not _parted:
		_parted = true
		_out("AIPF NOT THE SAME MATCH FROM %s" % Util.clock(world.time))


## The end rows, once. A playback is closed first, so that its own verdict (fingerprints, command results, end tick)
## is the one printed.
func _finish() -> void:
	if _done or world == null or not is_instance_valid(world):
		return
	_done = true
	_print_log()
	var rp := _playback()
	if rp != null:
		world.orders.close(world)
		_check_playback()
		var word := "a command result, the end of the recording or its first line differs"
		if rp.verdict_ok:
			word = "the fingerprints agree"
		elif rp.mismatches > 0:
			word = "they differ"
		elif rp.compared == 0:
			word = "no fingerprint was compared"
		_out("AIPF compared=%d differ=%d: %s" % [rp.compared, rp.mismatches, word])
	for t in 2:
		_money_row(t)
	_out("AIPE t=%d phase=%s winner=%d" % [int(round(world.time)), world.phase, world.winner if world.phase != "play" else -1])


## After the World's tick: the once-a-second look, the rows that are due, and the end of a run with no window.
func _physics_process(_dt: float) -> void:
	if world == null or _done or world.tick_count == _last_tick:
		return
	_last_tick = world.tick_count
	_check_playback()
	if world.time >= _next_second:
		_next_second += 1.0
		for s: Ship in world.ships:
			_remember(s)
		_print_log()
	_watch_shops()
	if world.time >= _next_trace:
		_next_trace += _every
		for p: PilotProfile in world.profiles:
			if not p.is_crew:
				_trace_row(p)
		_squad_rows()
		if _every == TRACE_S and _bytes > THIN_BYTES:
			_every = THIN_S
			_out("AIPI thin=%d every=%d" % [int(round(world.time)), int(THIN_S)])
	if world.time >= _next_money:
		_next_money += MONEY_S
		for t in 2:
			_money_row(t)
	if _beside or DisplayServer.get_name() != "headless":
		return
	var rp := _playback()
	var over := world.time >= _secs if rp == null else (rp.stop_tick > 0 and world.tick_count >= rp.stop_tick)
	if world.phase != "play" or over:
		# Close the match log before the end rows.
		world.orders.close(world)
		_finish()
		get_tree().quit()


## A person's match ends when they close it: print the end rows then.
func _exit_tree() -> void:
	_finish()
