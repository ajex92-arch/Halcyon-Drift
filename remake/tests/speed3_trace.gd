extends Node
## WHAT THIS IS: the trace of the cheaper pilot-ship turn: it plays a match with full fleets and prints one number for
## everything the ships and their computer pilots hold and ask for, tick by tick. Two builds with the same options, one of
## the old code and one of the new, must print the same lines.
##
## HOW IT WORKS: the fleets are refilled every second and the computer Admirals are made to fly their own ships. Each ship's
## control sheet is swapped for one that writes itself down just before the ship clears its one-tick requests (the drift
## request among them). Every tick each ship's state, sheet and pilot go into the number, as bytes, so that -0.0 and 0.0
## differ. The last line draws one global die: equal means as many dice were drawn.
## --secs sets the length and --late starts at 25:00 fully teched; every unit's place, pose notes and hull go into the
## number too.
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --all-ai --seed=313 --sim-only --secs=120 --test=speed3_trace
##   and again with --late, --variant=damage_model:on, --variant-team0=damage_model:on or --cpu-wings
##
## With --variant=damage_model:on,abandon_ship:on (a build with abandon ship) the countdowns and wrecks go into the number.
##
## HOW TO READ THE OUTPUT:a "speed3_trace: t=<tick> <number>" line every tick (the number carries every tick before
## it), then "speed3_trace: done ..." with what was covered (also the parts that went offline and came back and the wing
## ships that launched and died), then "speed3_trace: die <number>".
##
## WHO USES IT: main.gd loads it for --test=speed3_trace.

## The tick at which the computer Admirals are sent out.
const ADMIRAL_TICK := 400
## From ADMIRAL_TICK on, this often: more squadrons are sent to escort a big ship.
const ESCORT_EVERY := 600


## A control sheet that writes itself into `log_to` before its one-tick requests are cleared.
class Seen:
	extends ShipControls

	var log_to: Array = []
	var owner_uid := 0

	func clear_edges() -> void:
		log_to.append([owner_uid, aim_point, face_point, forward, strafe, boost, drift, auto_ok, fire, special, cancel_run,
			focus_request, energy_request, use_kit, vent, dock, assist, target_id, get("abandon")])
		super()


## The running match (set by setup()).
var world: World
## Ticks until the fleets are filled again.
var _fleet_in := 0
## The number carried through every tick.
var _sum := 0
## The sheets written down since the last read.
var _sheets: Array = []
## What the run covered.
var _seen := {"ship ticks": 0, "sheets": 0, "drift asked": 0, "drifting": 0, "boosting": 0, "special": 0, "routes": 0,
	"squadron": 0, "admiral trips": 0, "unit ticks": 0, "big ship ticks": 0, "ships with parts": 0, "parts broke": 0,
	"parts back": 0, "big ship parts broke": 0, "big ship parts back": 0, "wing launched": 0, "wing launched later": 0,
	"wing died": 0, "wing left alive": 0, "escort orders": 0, "escorts flown": 0, "escort ship ticks": 0,
	"escort charge lost": 0, "captains able": 0, "abandon forced": 0, "abandon asked": 0, "countdown ticks": 0, "wrecks": 0}
## The wrecks seen, by uid, and the ships that could be abandoned, by uid.
var _wrecked := {}
var _able := {}
## ShipWreck's script on a build that has abandon ship, else null.
var _wreck_script: Variant = null
## The squadrons sent to escort: record id to the charge's uid.
var _sent := {}
## The squadrons seen flying an escort, by record id.
var _flown := {}
## The parts each living ship had offline at the last read: uid to [its parts object, a copy of the array].
var _off := {}
## The wing ships alive at the last read, by uid.
var _wings := {}
## How many reads have been made.
var _reads := 0


## main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w
	Game.tunables["respawn_base"] = 0.0
	Game.tunables["respawn_per_minute"] = 0.0
	if Game.opt("late", false):
		LateGame.apply(world)
	if ResourceLoader.exists("res://scripts/entities/ship_wreck.gd"):
		_wreck_script = load("res://scripts/entities/ship_wreck.gd")
	_run.call_deferred()


## Play, read; print and quit.
func _run() -> void:
	var ticks := int(float(Game.opt("secs", 120.0)) * 60.0)
	for tick in ticks:
		for p: PilotProfile in world.pilot_ai:
			(world.pilot_ai[p] as PilotAI).launched_at = world.time
		_fleet_in -= 1
		if _fleet_in <= 0:
			_fleet_in = 60
			FleetFill.apply(world)
		if tick == ADMIRAL_TICK:
			for t in world.admiral_ai.size():
				if world.admiral_ai[t] != null:
					(world.admiral_ai[t] as AdmiralAI).field.force_reason = "forced"
		if tick >= ADMIRAL_TICK and (tick - ADMIRAL_TICK) % ESCORT_EVERY == 0:
			_send_escorts()
		if _wreck_script != null and Game.variant_for(0, "abandon_ship") == "on":
			_abandon(tick)
		_swap_sheets()
		await get_tree().physics_frame
		_read()
		print("speed3_trace: t=%d %d" % [tick + 1, _sum])
	print("speed3_trace: done %d, %s" % [_sum, str(_seen)])
	print("speed3_trace: die %d" % randi())
	get_tree().quit()


## With abandon ship on: at the start each team gets two pilots' Destroyers (a squadron's ship cannot be abandoned), and
## from tick 900 on, every 600 ticks, one of each team's ships that can be left has its J pressed (the computer captains
## leave doomed ships by themselves as well).
func _abandon(tick: int) -> void:
	if tick == 2:
		for t in 2:
			for i in 2:
				var p := PilotProfile.new("trace captain", t, 40 + world.profiles.size(), false)
				p.hull_id = "destroyer"
				world.profiles.append(p)
				world.launch(p)
	if tick < 900 or (tick - 900) % 600 != 0:
		return
	for t in 2:
		for s: Ship in world.ships:
			if s.alive and s.team == t and s.get("can_abandon") == true and int(s.get("abandon_at")) == 0:
				# The J is put on the sheet: the ship reads it in its own turn, as a captain's press.
				s.controls.abandon = true
				_seen["abandon forced"] += 1
				break


## Send up to two small-craft squadrons of each team to escort a big ship of their own: the goal is written into the
## squadron's record, as an accepted escort order leaves it, so that both builds get it the same.
func _send_escorts() -> void:
	for t in 2:
		var charge: Ship = null
		for s: Ship in world.ships:
			if s.alive and s.team == t and s.radius >= 40.0:
				charge = s
				break
		if charge == null:
			continue
		var sent := 0
		for id: int in world.squads:
			var sq: Squad = world.squads[id]
			if sent >= 2:
				break
			if sq.team != t or sq.member_uids.is_empty() or str(sq.goal.get("kind", "")) == OrderKinds.ESCORT:
				continue
			var first: Variant = world.by_uid.get(sq.member_uids[0])
			if first == null or not is_instance_valid(first) or not (first as Unit).alive or (first as Unit).radius >= 40.0:
				continue
			sq.goal = {"kind": OrderKinds.ESCORT, "target_kind": "unit", "target": charge.uid, "tick": world.tick_count,
				"settings": {}, "phase": ""}
			sq.order = {}
			_sent[id] = charge.uid
			_seen["escort orders"] += 1
			sent += 1


## Give every ship that has no writing sheet yet one that holds the same values.
func _swap_sheets() -> void:
	for s: Ship in world.ships:
		if s.controls is Seen:
			continue
		var was: ShipControls = s.controls
		var n := Seen.new()
		n.log_to = _sheets
		n.owner_uid = s.uid
		n.aim_point = was.aim_point
		n.face_point = was.face_point
		n.forward = was.forward
		n.strafe = was.strafe
		n.boost = was.boost
		n.drift = was.drift
		n.auto_ok = was.auto_ok
		n.fire = was.fire
		n.special = was.special
		n.cancel_run = was.cancel_run
		n.focus_request = was.focus_request
		n.energy_request = was.energy_request
		n.use_kit = was.use_kit
		n.vent = was.vent
		n.dock = was.dock
		n.assist = was.assist
		n.target_id = was.target_id
		if was.get("abandon") != null:
			n.set("abandon", was.get("abandon"))
		s.controls = n


## The uid of the unit a pilot's drift runs against: 0 for none yet, -1 when it is not the target any more.
func _drift_uid(brain: PilotAI) -> int:
	if brain.combat._drift_for == 0:
		return 0
	if brain.target != null and is_instance_valid(brain.target) and brain.target.get_instance_id() == brain.combat._drift_for:
		return brain.target.uid
	return -1


## Count the parts of `s` that went offline or came back since the last read. It only reads.
func _count_parts(s: Ship) -> void:
	var off: PackedByteArray = s.parts.offline
	if not _off.has(s.uid):
		_seen["ships with parts"] += 1
	elif is_same((_off[s.uid] as Array)[0], s.parts):
		var was: PackedByteArray = (_off[s.uid] as Array)[1]
		for i in mini(off.size(), was.size()):
			if off[i] != was[i]:
				var key := "parts broke" if off[i] != 0 else "parts back"
				_seen[key] += 1
				if s.radius >= 40.0:
					_seen["big ship " + key] += 1
	_off[s.uid] = [s.parts, off.duplicate()]


## Count the wing ships that launched, died or left alive (docked) since the last read. It only reads.
func _count_wings() -> void:
	var now := {}
	for s: Ship in world.ships:
		# A pilot's wingman, not a squadron's ship (SquadronBrain is built on WingmanAI).
		if s.alive and s.controller is WingmanAI and not s.controller is SquadronBrain:
			now[s.uid] = s
			if not _wings.has(s.uid):
				_seen["wing launched"] += 1
				if _reads > 1:
					_seen["wing launched later"] += 1
	for uid: int in _wings:
		if not now.has(uid):
			var gone: Variant = _wings[uid]
			if not is_instance_valid(gone) or (gone as Ship).hull <= 0.0:
				_seen["wing died"] += 1
			else:
				_seen["wing left alive"] += 1
	_wings = now


## Carry every ship's state and sheet, every pilot's timers and every unit's place into the number.
func _read() -> void:
	_reads += 1
	_count_wings()
	for sheet: Array in _sheets:
		_seen["sheets"] += 1
		if sheet[6]:
			_seen["drift asked"] += 1
		if sheet[9]:
			_seen["special"] += 1
		if sheet[18] == true:
			_seen["abandon asked"] += 1
		_sum = hash([_sum, var_to_bytes(sheet)])
	_sheets.clear()
	# Abandon ship (a build without it has none of this): the countdowns, and every wreck with its place and hull.
	var wrecks: Variant = world.get("wrecks")
	if wrecks != null:
		_sum = hash([_sum, var_to_bytes(_wreck_script.call("marks", world))])
		_seen["countdown ticks"] += (world.get("leaving") as Array).size() if world.get("leaving") is Array else 0
		for g: Ship in wrecks:
			_wrecked[g.uid] = true
			_sum = hash([_sum, var_to_bytes([g.uid, g.global_position, g.rotation, g.velocity, g.hull])])
		_seen["wrecks"] = _wrecked.size()
	for u: Unit in world.units:
		if not is_instance_valid(u):
			continue
		_seen["unit ticks"] += 1
		_sum = hash([_sum, var_to_bytes([u.uid, u.global_position, u.rotation, u.prev_pos, u.prev_rot, u.hull])])
	for s: Ship in world.ships:
		if not s.alive:
			continue
		_seen["ship ticks"] += 1
		if s.radius >= 40.0:
			_seen["big ship ticks"] += 1
		var c := s.controls
		var row: Array = [s.uid, s.transform, s.velocity, s.swivel, s.ang_vel, s.energy.value, s.energy.spent, s.energy.hard,
			s.straight_t, s.boost_rot, s.drift_wait_t, s.drifting, s.boosting, s.throttle, s.turned, s.thrust_main,
			s.thrust_port, s.thrust_star, s.shields.values, s.shields.gate_ready, s.shields.gate_left, s.shields.flash,
			c.forward, c.strafe, c.boost, c.face_point, c.aim_point, c.fire, c.auto_ok, s.get("abandon_at")]
		if s.get("can_abandon") == true:
			_able[s.uid] = true
			_seen["captains able"] = _able.size()
		if s.drifting:
			_seen["drifting"] += 1
		if s.boosting:
			_seen["boosting"] += 1
		if s.parts != null:
			row.append_array([s.parts.hp, s.parts.offline, s.parts.tick_n])
			_count_parts(s)
		if s.controller is PilotAI:
			var brain := s.controller as PilotAI
			row.append_array([brain.orbit, brain.orbit_t, brain.path_i, brain.path.size(), brain.path_goal,
				brain.combat._drift_from, brain.combat._drift_ask, brain.combat._drift_free, _drift_uid(brain)])
			if not brain.path.is_empty():
				_seen["routes"] += 1
			if brain is SquadronBrain:
				_seen["squadron"] += 1
				var sq := (brain as SquadronBrain).sq
				if str(sq.engine.get("mode", "")) == "escort":
					_seen["escort ship ticks"] += 1
					_flown[sq.id] = true
		_sum = hash([_sum, var_to_bytes(row)])
	# Every gun of every unit, every minion's place in its walk and every squadron's frame heading.
	for u: Unit in world.units:
		if not is_instance_valid(u):
			continue
		var guns: Variant = u.get("mounts")
		if guns is Array:
			for m: WeaponMount in guns:
				_sum = hash([_sum, var_to_bytes([u.uid, m.cd, m.angle, m.engaged, m.range_now, m.spray_n, m.spray_up, m.idle_t,
					m.retarget_t, m.mend_work])])
		if u is Minion:
			var mn := u as Minion
			_sum = hash([_sum, var_to_bytes([mn.uid, mn.path_i, mn._pin_t, mn._unpin_t])])
	for id: int in world.squads:
		var plan: Dictionary = (world.squads[id] as Squad).engine
		_sum = hash([_sum, var_to_bytes([id, plan.get("hs"), plan.get("hs_tick")])])
	for id: int in _sent.keys():
		var charge: Variant = world.by_uid.get(_sent[id])
		if charge == null or not is_instance_valid(charge) or not (charge as Unit).alive:
			_seen["escort charge lost"] += 1
			_sent.erase(id)
	_seen["escorts flown"] = _flown.size()
	for t in world.admiral_ai.size():
		if world.admiral_ai[t] != null and (world.admiral_ai[t] as AdmiralAI).field.on_trip:
			_seen["admiral trips"] += 1
