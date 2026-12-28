class_name ShipWreck
extends RefCounted
## WHAT THIS IS: abandon ship (rule variant abandon_ship, with damage_model on). The captain of a big ship presses J and three
## seconds later leaves in a free escape Scout; the empty ship drifts as a wreck, explodes and pays.
## HOW IT WORKS: press() counts down (World.leaving holds the uids); tick() runs after the shots, so a hit, a dock or a second
## press on the last tick wins. Leaving takes the Ship out of the units as docking does (alive false, no death) and keeps its
## node in World.wrecks. At end_tick finish() hands it to Combat.kill(), the one place where pay, message and removal meet.
## WHO USES IT: Ship (the press), World (the tick), PilotAI (cpu_wants), Economy (the pay) and the two match fingerprints.

## Who is paid when the wreck ends, fixed at the leaving: the killer and the helpers (PilotProfile -> share).
var killer: PilotProfile = null
var helpers := {}
## The credits the victim's insurance gear paid at the leaving.
var insurance := 0.0
var end_tick := 0
var drift := Vector2.ZERO
var lying := false


## The abandon key as a screen writes it: the key of the "abandon" input action.
static func key_name() -> String:
	var keys: Array = InputMap.action_get_events("abandon") if InputMap.has_action("abandon") else []
	return "J" if keys.is_empty() else OS.get_keycode_string((keys[0] as InputEventKey).physical_keycode)


## The J press of a ship that still flies: start the countdown, or stop one that runs.
static func press(s: Ship) -> void:
	var w := s.world
	var said := ""
	if not s.can_abandon:
		if Game.variant_for(s.team, "abandon_ship") == "on":
			said = "This ship has no escape craft."
	elif s.abandon_at == 0:
		s.abandon_at = w.tick_count + WreckData.EJECT_TICKS
		w.leaving.append(s.uid)
		said = "Abandoning ship in 3 s. J again: stay aboard."
	else:
		s.abandon_at = 0
		w.leaving.remove_at(w.leaving.find(s.uid))
		said = "Staying aboard."
	if said != "" and s.controller is PlayerController and s.profile == w.human:
		Events.toast.emit(said)


## One tick: the ships whose countdown ran out leave, then every wreck drifts and counts.
static func tick(w: World) -> void:
	if w.winner >= 0:
		return
	for uid in w.leaving.duplicate():
		var s := w.by_uid.get(uid) as Ship
		if s == null or not s.alive or w.tick_count >= s.abandon_at:
			w.leaving.remove_at(w.leaving.find(uid))
			if s != null and s.alive:
				abandon(s)
	for g: Ship in w.wrecks.duplicate():
		var wk := g.wreck
		# Where it stood before this tick, for the pictures between two ticks (World notes it for the live units).
		g.prev_pos = g.global_position
		g.prev_rot = g.rotation
		if wk.drift != Vector2.ZERO:
			wk.drift *= WreckData.DRIFT_KEEP
			var next := g.global_position + wk.drift / 60.0
			# (clear_at() is the quick answer in open space; the rocks are searched only where it cannot say.)
			if wk.drift.length_squared() < 1.0 or (not w.asteroids.clear_at(next, g.radius) and w.asteroids.blocked(next, g.radius)):
				wk.drift = Vector2.ZERO
			else:
				g.global_position = next
		if w.tick_count % 6 == 0:
			_look(g)
		if w.tick_count >= wk.end_tick:
			finish(g)


## The captain leaves ship `s` now.
static func abandon(s: Ship) -> void:
	var w := s.world
	var p := s.profile
	var wk := ShipWreck.new()
	# Step 1: who is paid, fixed now: the enemy pilot with the largest share of the recent damage, else the one whose
	# breaches cost the most crew; the insurance as the pilot's gear pays it now.
	var got := Economy.contributors(w, s, float(Rules.tune("assist_window", Rules.ASSIST_WINDOW)), float(Rules.tune("assist_min_fraction", Rules.ASSIST_MIN_FRACTION)))
	var most := 0.0
	for q: PilotProfile in got:
		if q.team != s.team and float(got[q]) > most:
			most = float(got[q])
			wk.killer = q
	if wk.killer == null:
		wk.killer = ShipLife.credit(s)["first"] as PilotProfile
	wk.helpers = Economy._helpers(w, s, wk.killer)
	wk.insurance = s.bounty_value() * maxf(0.0, p.gear_stats().g("insurance") + float(Rules.tune("insurance_base", 0.0)))
	# Step 2: the ship falls quiet.
	for d in s.escort_drones + s.kit_drones:
		if is_instance_valid(d) and d.alive:
			w.combat.kill_silently(d)
	s._quiet_guns()
	for m: WeaponMount in s.mounts:
		m.beam_firing = false
	s.thrust_main = 0.0
	s.thrust_port = 0.0
	s.thrust_star = 0.0
	s.boosting = false
	s.collision_layer = 0
	var old: Object = s.controller
	s.controller = null
	var look := s.get_node_or_null("Visual") as CanvasItem
	# (The icon layer may have hidden the picture; nothing is drawn in a sim-only match.)
	if look != null and not Game.sim_only:
		look.visible = true
	s.flash = 0.0
	s.ace_t = 0.0
	# Step 3: out of the units as a docking ship goes (no death), and into the wrecks.
	s.wreck = wk
	p.ship = null
	s.alive = false
	w.remove_unit(s)
	wk.lying = true
	wk.drift = s.velocity.limit_length(WreckData.DRIFT_MAX)
	wk.end_tick = w.tick_count + int(WreckData.LIE_TICKS[s.size_class])
	w.wrecks.append(s)
	_look(s)
	# Step 4: the pilot launches on the spot in the free Scout.
	p.hull_id = Ships.FREE_HULL
	p.modules.clear()
	p.state = "docked"
	var craft := w.hangar.launch(p, null, s.global_position, s)
	var hands := craft.controller as PlayerController
	if hands != null and old is PlayerController:
		var was := old as PlayerController
		hands._special_was = was._special_was
		hands._right_was = was._right_was
		hands._right_cancel = was._right_cancel
		if p == w.human:
			Events.toast.emit("You are in the escape Scout. Fly home and dock.")
	# (Deputy.pilot_of: the craft of a ship the deputy launched has the brain behind a driver.)
	var brain := Deputy.pilot_of(craft)
	if brain != null:
		brain._reset_after_launch()
		brain.recalled = true
		brain.state = "home"
		brain.home_reason = "escape"
	# Step 5: the news.
	if w.events_rts != null:
		# (`admiral`: the ship has left by_uid, so AdmiralReactions cannot look its seat up.)
		w.events_rts.push({"kind": "ship_lost", "team": s.team, "pos": RtsEvents.point_of(s.global_position), "uid": s.uid, "data": {"squad": 0, "wing": 0, "admiral": p.role == "admiral"}})
	Events.ship_abandoned.emit(s)
	Game.count_usage("ships_abandoned")
	if w.wrecks.size() > WreckData.MAX_LYING:
		finish(w.wrecks[0])


## The wreck's time is up: it is destroyed, and pays.
static func finish(s: Ship) -> void:
	var note := DamageInfo.new()
	note.wreck = true
	note.kind = Rules.W_PURE
	note.from_pos = s.global_position
	var k := s.wreck.killer
	if k != null and s.world.profiles.has(k):
		note.source_profile = k
		note.source_team = k.team
		note.source_is_pilot = true
	s.alive = true
	s.world.combat.kill(s, note)


## The helpers still in the match, without `last` (the killer).
func paid_helpers(w: World, last: PilotProfile) -> Dictionary:
	var out := {}
	for p: PilotProfile in helpers:
		if p != last and w.profiles.has(p):
			out[p] = helpers[p]
	return out


## Draw wreck `g` for this screen only while the player's side sees the place (a wreck stands still for the fog's masks).
static func _look(g: Ship) -> void:
	if not Game.sim_only:
		var w := g.world
		g.visible = w.viewer_team < 0 or FogOff.is_on() or g.team == w.viewer_team or w.vision.is_visible(w.viewer_team, g.global_position)


## Does the computer captain of `s` leave now? A doomed big ship only, never a human's.
static func cpu_wants(s: Ship) -> bool:
	if not s.can_abandon or s.abandon_at != 0 or s.profile.is_human:
		return false
	var w := s.world
	var ms := w.mothership(s.team)
	if ms != null and ms.available() and ms.hull_dist(s.global_position) - ms.dock_radius() <= s.f_max * WreckData.CPU_DOCK_S:
		return false
	if s.hull_frac() * 100.0 <= WreckData.CPU_PCT and w.time - s.last_damage_time <= WreckData.CPU_HIT_S:
		return true
	var crew := s.air_crew
	return crew != null and not crew.open.is_empty() and crew.air <= 0 and crew.alive * 100 <= crew.full * CrewData.DRAIN_PCT_PER_S * WreckData.CPU_CREW_S


## The match fingerprints' parts: one per ship counting down and per wreck, none while there is none.
static func marks(w: World) -> PackedStringArray:
	var out := PackedStringArray()
	for uid in w.leaving:
		var s := w.by_uid.get(uid) as Ship
		if s != null:
			out.append("leave:%d:%d" % [uid, s.abandon_at])
	for g: Ship in w.wrecks:
		var names := PackedStringArray([g.wreck.killer.callsign if g.wreck.killer != null else ""])
		for p: PilotProfile in g.wreck.helpers:
			names.append(p.callsign)
		out.append("wreck:%d:%d,%d:%d:%s" % [g.uid, roundi(g.global_position.x), roundi(g.global_position.y), g.wreck.end_tick, ",".join(names)])
	return out
