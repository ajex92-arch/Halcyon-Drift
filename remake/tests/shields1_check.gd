extends Node
## WHAT THIS IS: the check of six rules of the hit path (turret damage, held energy on a break,
## the one gate charge, the capitals' focus swing, blast speed, every computer pilot switching)
## and one small fault (the computer pilot's Vent safety); and that only a human's switch of the
## shields or the energy route makes the interface click.
## It prints one line for each case that is wrong, then "shields1_check: N checks, K failures"
## (and, only when K is 0, "shields1_check: 0 failures").
##
## HOW IT WORKS: it freezes the match, launches real ships, a turret and a repair bay, and calls
## the game's own functions by hand, stepping time where a rule needs it.
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake -- --auto --all-ai --no-pilots --no-jungle --no-admiral-ai --test=shields1_check
##
## WHO USES IT: main.gd loads it for --test=shields1_check. It changes only units of a frozen
## match that is thrown away.

## One physics tick, in seconds.
const DT := 1.0 / 60.0
## The running match (set by setup()).
var world: World
## Where the ships stand: a spot with no team 0 unit near it.
var _home := Vector2.ZERO
## How many cases have been judged, and how many went wrong.
var checks := 0
var failures := 0
## How many "ui" cues (the interface click) were sent while a case listened.
var _clicks := 0


## main.gd calls this once, right after the World is built. Freeze the match and start the run.
func setup(w: World) -> void:
	world = w
	world.set_physics_process(false)
	_home = Vector2(MapLayout.CX, MapLayout.CY - 1400.0)
	_run.call_deferred()


## Run every case, print the verdict and quit.
func _run() -> void:
	for _i in 5:
		await get_tree().process_frame
	_home = _quiet_spot()
	_case_ramp()
	_case_whole_hit()
	_case_gate()
	_case_flow(false)
	_case_flow(true)
	_case_blast()
	_case_every_pilot()
	_case_vent()
	_case_clicks()
	print("shields1_check: %d checks, %d failures" % [checks, failures])
	if failures == 0:
		print("shields1_check: 0 failures")
	get_tree().quit()


## Count a case and say what went wrong when `ok` is false.
func _expect(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		print("shields1_check: FAIL %s" % what)


## A point with no unit of team 0 that a computer pilot of team 1 fears within 3,600, and at least
## that far from team 0's mothership.
func _quiet_spot() -> Vector2:
	var pred := func(u: Unit) -> bool: return u.kind == Unit.K_SHIP or u.kind == Unit.K_TURRET or u.kind == Unit.K_MINION
	for gy in range(-8, 9):
		for gx in range(-8, 9):
			var p := Vector2(MapLayout.CX + float(gx) * 1500.0, MapLayout.CY + float(gy) * 1500.0)
			if world.nearest_enemy(p, 3600.0, 1, pred) == null and world.mothership(0).hull_dist(p) >= 3600.0:
				return p
	return _home


## Launch a ship of hull `hid` for `team`, standing still at `at`, facing east, everything full.
func _ship(hid: String, team: int, at: Vector2) -> Ship:
	var p := PilotProfile.new(str(Ships.HULLS[hid]["label"]), team, 80 + world.profiles.size(), false)
	p.hull_id = hid
	world.profiles.append(p)
	var s := world.launch(p)
	s.controller = null
	s.global_position = at
	s.rotation = 0.0
	s.velocity = Vector2.ZERO
	s.shields.fill()
	s.shields.since_hit = 999.0
	s.fill_energy()
	s.visible_mask = 0xFF
	world.registry.rebuild_hashes()
	return s


## Put unit `u` away in a far corner and make it dead.
func _put(u: Unit) -> void:
	u.global_position = Vector2(-5000.0, -5000.0)
	u.alive = false
	world.registry.rebuild_hashes()


## A hit note from `local` (the ship faces east) of kind `kind`, with no pierce.
func _note(s: Ship, local: Vector2, kind: int = Rules.W_BOLT) -> DamageInfo:
	var d := DamageInfo.new()
	d.kind = kind
	d.from_pos = s.global_position + local
	d.pierce = 0.0
	return d


## A finished PD turret of team 1 on the first free node slot.
func _turret() -> Turret:
	for n: ResourceNode in world.nodes:
		for i in n.slots.size():
			if n.slots[i] == null:
				return world.spawn_turret(1, n, i, "pd", true)
	return null


## R1: every round one turret fires at one ship does the same 9 damage and counts 18 against armour.
func _case_ramp() -> void:
	var tur := _turret()
	var s := _ship("fighter", 0, tur.global_position + Vector2(400.0, 0.0))
	tur.target = s
	tur.think_t = 1.0e9
	for _i in 180:
		tur.sim_update(DT)
	var low := INF
	var high := 0.0
	var n := 0
	var wrong := 0
	var used := -1
	for i in world.projectiles.active:
		if world.projectiles.src_uid[i] == tur.uid:
			n += 1
			low = minf(low, world.projectiles.dmg[i])
			high = maxf(high, world.projectiles.dmg[i])
			# Every round is judged, not only the last one.
			if absf(ProjectilesImpact.info(world.projectiles, i, world.projectiles.pos[i]).strength - 18.0) > 0.001:
				wrong += 1
			used = i
	_expect(n >= 6, "R1 setup: the turret fired %d rounds in 3 s, at least 6 were wanted" % n)
	_expect(n >= 6 and high - low < 0.001 and absf(low - 9.0) < 0.001, "R1 ramp: one turret's rounds at one ship do %.1f to %.1f damage, wanted 9.0 each" % [low, high])
	# A slot a turret round used, taken again by an ordinary point defence round, carries no strength (-2: the slot was not reused).
	var plain := -1.0
	if used >= 0:
		world.projectiles._kill(used)
		var again := world.projectiles.spawn(_home, Vector2.ZERO, 1.0, 9.0, Rules.W_PD, Weapons.get_def("pd_gun"), null, null)
		plain = ProjectilesImpact.info(world.projectiles, again, _home).strength if again == used else -2.0
	_expect(n >= 6 and wrong == 0 and plain == 0.0, "R1 bite: %d of %d lane turret rounds do not count 18 against armour, and an ordinary point defence round in a used slot counts %.1f, wanted 0" % [wrong, n, plain])
	tur.target = null
	_put(s)
	_put(tur)


## R2: a break loads the whole hit the shield stopped; a lockout beats a running gate.
func _case_whole_hit() -> void:
	var s := _ship("fighter", 1, _home)
	var zone := s.shields.values[Rules.ZONE_FRONT]
	s.energy.hard = 0.0
	s.shields.last_blocked = 0.0
	s.take_hit(_note(s, Vector2(300.0, 0.0)), 63.0)
	_expect(absf(s.shields.last_blocked - 63.0) < 0.001, "R2 whole hit: a 63 hit on a %.0f zone loads %.3f points, wanted 63" % [zone, s.shields.last_blocked])
	s._overload_step(DT)
	_expect(absf(s.energy.hard - 18.9) < 0.01, "R2 energy: the Fighter holds %.3f held energy after a Lance bolt, wanted 18.9" % s.energy.hard)
	var t := _ship("fighter", 1, _home)
	t.shields.values[Rules.ZONE_FRONT] = 1.0
	t.shields.last_blocked = 0.0
	t.take_hit(_note(t, Vector2(300.0, 0.0)), 63.0)
	_expect(absf(t.shields.last_blocked - 63.0) < 0.001, "R2 one point: a 63 hit on a 1 point zone loads %.3f, wanted 63" % t.shields.last_blocked)
	# The lockout comes from the game's own rule: a battery with 10 points left cannot hold the load of the break.
	var g := _ship("fighter", 1, _home)
	g.energy.value = 10.0
	g.take_hit(_note(g, Vector2(300.0, 0.0)), 80.0)
	g._overload_step(DT)
	var took := g.take_hit(_note(g, Vector2(300.0, 0.0)), 20.0)
	_expect(g.overload_left > 0.0 and took > 1.0, "R2 overload beats the gate: a ship whose battery overflowed (lockout %.2f s) took %.3f to the hull on a gated zone" % [g.overload_left, took])
	_put(s)
	_put(t)
	_put(g)


## R3: one gate charge for the whole ship, 0.33 to 0.75 s, re-armed by a tenth of the shield.
func _case_gate() -> void:
	var s := _ship("fighter", 1, _home)
	s.shields.regen = 10.0
	s.take_hit(_note(s, Vector2(300.0, 0.0)), 80.0)
	_expect(absf(s.shields.gate_left[Rules.ZONE_FRONT] - 0.34167) < 0.001, "R3 length: a Fighter's gate is %.4f s, wanted 0.3417" % s.shields.gate_left[Rules.ZONE_FRONT])
	var rear := s.shields.values[Rules.ZONE_REAR]
	s.shields.last_blocked = 0.0
	var took := s.take_hit(_note(s, Vector2(-300.0, 0.0)), 80.0)
	_expect(took > 1.0 and s.shields.gate_left[Rules.ZONE_REAR] == 0.0, "R3 one gate: a second break with the gate spent took %.3f, rear gate %.4f" % [took, s.shields.gate_left[Rules.ZONE_REAR]])
	_expect(absf(s.shields.last_blocked - rear) < 0.001, "R3 spent energy: that break loads %.3f, wanted the zone's %.1f" % [s.shields.last_blocked, rear])
	# The line is 19.98 points (a tenth of 200, less the thousandth of room). The refill is 10 points a second here, so 1.997 s adds
	# 19.97, just under it, and 0.002 s more makes 19.99, just over it.
	s.shields.since_hit = 999.0
	s.shields.tick(1.997, 1.0)
	took = s.take_hit(_note(s, Vector2(0.0, -300.0)), 80.0)
	_expect(took > 1.0 and s.shields.gate_left[Rules.ZONE_LEFT] == 0.0, "R3 still spent: after 19.97 points of refill a break took %.3f, left gate %.4f" % [took, s.shields.gate_left[Rules.ZONE_LEFT]])
	s.shields.since_hit = 999.0
	s.shields.tick(0.002, 1.0)
	took = s.take_hit(_note(s, Vector2(0.0, 300.0)), 80.0)
	_expect(took == 0.0 and s.shields.gate_left[Rules.ZONE_RIGHT] > 0.0, "R3 re-armed: after 19.99 points of refill a break took %.3f, right gate %.4f" % [took, s.shields.gate_left[Rules.ZONE_RIGHT]])
	var i := _ship("fighter", 1, _home)
	var ion_zone := i.shields.values[Rules.ZONE_FRONT]
	i.shields.last_blocked = 0.0
	i.take_hit(_note(i, Vector2(300.0, 0.0), Rules.W_ION), 300.0)
	_expect(absf(i.shields.last_blocked - 300.0) < 0.001, "R3 ion load: an ion break loads %.3f points, wanted the whole hit, 300 (the zone held %.1f)" % [i.shields.last_blocked, ion_zone])
	var took2 := i.take_hit(_note(i, Vector2(-300.0, 0.0)), 80.0)
	_expect(took2 == 0.0 and i.shields.gate_left[Rules.ZONE_REAR] > 0.0, "R3 ion: after an ion break the next break took %.3f, rear gate %.4f" % [took2, i.shields.gate_left[Rules.ZONE_REAR]])
	# A full shield has its charge by fullness alone. No refill runs here (regen 0), so the count of refilled points stays at 0: the
	# broken rear is put back by hand to one point under full (a thousandth of 3,000 is 3), and one tick must ready the charge.
	var fb := _ship("battlecruiser", 1, _home)
	fb.shields.focus = Rules.FOCUS_FRONT
	fb.shields.fill()
	fb.shields.regen = 0.0
	fb.take_hit(_note(fb, Vector2(-2000.0, 0.0)), fb.shields.values[Rules.ZONE_REAR] * 2.0)
	fb.shields.values[Rules.ZONE_REAR] = fb.shields.cap(Rules.ZONE_REAR) - 1.0
	fb.shields.since_hit = 999.0
	fb.shields.tick(DT, 1.0)
	var took3 := fb.take_hit(_note(fb, Vector2(0.0, -2000.0)), fb.shields.values[Rules.ZONE_LEFT] * 2.0)
	_expect(took3 == 0.0 and fb.shields.gate_left[Rules.ZONE_LEFT] > 0.0, "R3 full again: a ship put back to one point under full with no refill (%.1f of %.1f) took %.3f on its next break, left gate %.4f" % [fb.shields.total(), fb.shields.max_total, took3, fb.shields.gate_left[Rules.ZONE_LEFT]])
	# A shield that grows keeps the count's share: 10 of 20 points becomes 20 of 40, and 20.1 more re-arm it.
	var rz := _ship("fighter", 1, _home)
	rz.shields.regen = 10.0
	rz.take_hit(_note(rz, Vector2(300.0, 0.0)), 80.0)
	rz.shields.since_hit = 999.0
	rz.shields.tick(1.0, 1.0)
	rz.shields.set_max(400.0)
	rz.shields.since_hit = 999.0
	rz.shields.tick(2.01, 1.0)
	var took4 := rz.take_hit(_note(rz, Vector2(-300.0, 0.0)), 400.0)
	_expect(took4 == 0.0 and rz.shields.gate_left[Rules.ZONE_REAR] > 0.0, "R3 resize: after the shield doubled, 10 and then 20.1 points of refill left a break taking %.3f, rear gate %.4f" % [took4, rz.shields.gate_left[Rules.ZONE_REAR]])
	var bc := _ship("battlecruiser", 1, _home)
	bc.take_hit(_note(bc, Vector2(2000.0, 0.0)), bc.shields.values[Rules.ZONE_FRONT] * 2.0)
	_expect(absf(bc.shields.gate_left[Rules.ZONE_FRONT] - 0.75) < 0.001, "R3 capital length: a Battlecruiser's gate is %.4f s, wanted 0.75" % bc.shields.gate_left[Rules.ZONE_FRONT])
	_put(s)
	_put(i)
	_put(bc)
	_put(fb)
	_put(rz)


## True when the four zones hold `want` (front, rear, left, right) within `tol`.
func _near(sh: ShieldZones, want: Array, tol: float) -> bool:
	for z in 4:
		if absf(sh.values[z] - float(want[z])) > tol:
			return false
	return true


## R4: over the swing the shield a half full Battlecruiser has flows to the front shares, lit or dark.
func _case_flow(dark: bool) -> void:
	var s := _ship("battlecruiser", 1, _home)
	var sh := s.shields
	sh.regen = 0.0
	for z in 4:
		sh.values[z] = sh.cap(z) * 0.5
	sh.dark = dark
	sh.set_focus(Rules.FOCUS_FRONT)
	var tag := " dark" if dark else ""
	for _i in 90:
		sh.tick(DT, 1.0)
	if not dark:
		_expect(_near(sh, [337.5, 187.5, 487.5, 487.5], 0.5), "R4 half way: the zones hold %s after 90 ticks, wanted 337.5 187.5 487.5 487.5" % [sh.values])
	for _i in 110:
		sh.tick(DT, 1.0)
	_expect(_near(sh, [450.0, 150.0, 450.0, 450.0], 0.05), "R4 end%s: the zones hold %s after the swing, wanted 450 150 450 450" % [tag, sh.values])
	_expect(absf(sh.total() - 1500.0) < 0.01, "R4 total%s: the shield holds %.4f, wanted 1500" % [tag, sh.total()])
	_put(s)


## The damage a 100 point torpedo blast standing 100 ahead of `f` does to it while it moves at `velocity`.
func _blast(f: Ship, velocity: Vector2) -> float:
	var torp := Weapons.get_def("torpedo")
	var note := DamageInfo.new()
	note.amount = 100.0
	note.blast_size = int(torp["blast_size"])
	note.blast_speed = int(torp["blast_speed"])
	note.blast_curve = int(torp["blast_curve"])
	note.from_pos = f.global_position + Vector2(100.0, 0.0)
	f.velocity = velocity
	BlastScale.apply(note, f)
	f.velocity = Vector2.ZERO
	return note.amount


## R5: only speed across the blast or away from it lowers the damage.
func _case_blast() -> void:
	var f := _ship("fighter", 1, _home)
	var still := _blast(f, Vector2.ZERO)
	var toward := _blast(f, Vector2(600.0, 0.0))
	var away := _blast(f, Vector2(-600.0, 0.0))
	var across := _blast(f, Vector2(0.0, 600.0))
	var mixed := _blast(f, Vector2(424.0, 424.0))
	var side := _blast(f, Vector2(0.0, 424.0))
	_expect(toward == still, "R5 toward: flying into the blast takes %.1f, at rest %.1f" % [toward, still])
	_expect(away < still, "R5 away: flying away takes %.1f, at rest %.1f" % [away, still])
	_expect(across == away, "R5 across: flying across takes %.1f, flying away %.1f" % [across, away])
	_expect(mixed == side, "R5 mixed: toward and across takes %.1f, across alone %.1f" % [mixed, side])
	# A torpedo that touches the ship at the same point does the same, whatever side it came from: the speed is measured from the touch.
	# A third ship at rest takes more than the two that cross the blast at 600: the round's own scaling is at work in this path.
	var o1 := _ship("fighter", 1, _home)
	var o2 := _ship("fighter", 1, _home)
	var o3 := _ship("fighter", 1, _home)
	var touch := _home + Vector2(20.0, 0.0)
	var straight := _torpedo_loss(o1, touch, touch + Vector2(60.0, 0.0), Vector2(0.0, -600.0))
	var oblique := _torpedo_loss(o2, touch, touch + Vector2(10.0, -75.0), Vector2(0.0, -600.0))
	var rest := _torpedo_loss(o3, touch, touch + Vector2(60.0, 0.0), Vector2.ZERO)
	print("shields1_check: INFO torpedo hull loss: crossing %.4f, from the side %.4f, at rest %.4f" % [straight, oblique, rest])
	_expect(straight > 1.0 and absf(straight - oblique) < 0.001 and rest > straight + 0.5, "R5 oblique: a torpedo from straight ahead takes %.3f hull, one from the side touching the same point %.3f, and a ship at rest %.3f (wanted the first two equal and the third larger)" % [straight, oblique, rest])
	_put(f)
	_put(o1)
	_put(o2)
	_put(o3)


## The hull damage that gets through to ship `f`, moving at `velocity`, from a 100 point torpedo that touches it at `at`
## and stood at `before` one tick earlier (the game's own hit path, ProjectilesImpact.hit()). It is read from the game's
## note of the hit: with damage_model on the hull is the meter's picture of the parts, not the sum of what got through.
func _torpedo_loss(f: Ship, at: Vector2, before: Vector2, velocity: Vector2) -> float:
	var slot := world.projectiles.spawn(before, Vector2.ZERO, 5.0, 100.0, Rules.W_TORP, Weapons.get_def("torpedo"), null, null)
	# The round has moved to the point it touches; `prev` keeps where it stood one tick earlier, as in a real flight.
	world.projectiles.pos[slot] = at
	var got: Array[float] = []
	var note := func(target: Node, _info: RefCounted, _amount: float, hull_dmg: float) -> void:
		if target == f:
			got.append(hull_dmg)
	var emitted := world.combat.emit_damage_events
	world.combat.emit_damage_events = true
	Events.damage_applied.connect(note)
	f.velocity = velocity
	ProjectilesImpact.hit(world.projectiles, slot, at, f, {}, Rules.W_TORP, 1 - f.team)
	f.velocity = Vector2.ZERO
	Events.damage_applied.disconnect(note)
	world.combat.emit_damage_events = emitted
	return got[0] if got.size() == 1 else -1.0


## R6: a computer pilot of the lowest seat's skill switches energy and turns its shields.
func _case_every_pilot() -> void:
	var p := PilotProfile.new("shields1-frigate", 0, 1, false)
	p.hull_id = "flak"
	p.role = "mid"
	world.profiles.append(p)
	var brain := PilotAI.new(world, p)
	world.pilot_ai[p] = brain
	var s := world.launch(p)
	var e := _ship("fighter", 1, _home + Vector2(500.0, 0.0))
	s.global_position = _home
	s.rotation = 0.0
	s.hull = s.hull_max
	s.last_damage_time = -999.0
	s.shields.focus = Rules.FOCUS_BALANCED
	brain.skill = 0.5
	brain.state = "lane"
	brain.target = null
	brain.goal = _home
	world.registry.rebuild_hashes()
	s.controls.energy_request = -1
	s.controls.focus_request = -1
	brain.systems.set_energy_and_shields(s)
	_expect(s.controls.energy_request != -1, "R6 energy: a pilot of skill 0.5 asks for no routing")
	_expect(s.controls.focus_request != -1, "R6 focus: a pilot of skill 0.5 asks for no shield turn with an enemy at 500")
	_put(s)
	_put(e)


## B-F28: no Vent with the enemy mothership or an armed enemy repair bay inside the safe range.
func _case_vent() -> void:
	var s := _ship("fighter", 1, _home)
	s.energy.hard = 30.0
	s.energy.value = 30.0
	var row: Dictionary = PilotVentRules.DEFAULT
	var ms := world.mothership(0)
	var was := ms.global_position
	_expect(PilotVent.wants_vent(s, world, 0.9, row), "F28 setup: a loaded pilot with nobody near does not vent")
	# The pilot measures to where their team knows the mothership (TeamState.note_enemy_ms). A sight refresh sets the
	# masks and writes that note in one call, so the case does both.
	var foe: TeamState = world.teams[s.team]
	var known := [foe.ems_at, foe.ems_rot, foe.ems_hp, foe.ems_t, foe.ems_lost]
	var masks := [ms.visible_mask, ms.seen_mask]
	ms.global_position = _home + Vector2(2000.0, 0.0)
	ms.visible_mask |= 1 << s.team
	ms.seen_mask |= 1 << s.team
	foe.note_enemy_ms()
	_expect(not PilotVent.wants_vent(s, world, 0.9, row), "F28 mothership: a pilot vents with the enemy mothership 2,000 away")
	# Gone from there unseen: the pilot still goes by the place their team knows.
	ms.visible_mask &= ~(1 << s.team)
	ms.global_position = was
	foe.note_enemy_ms()
	_expect(not PilotVent.wants_vent(s, world, 0.9, row), "F28 unseen: a pilot vents 2,000 from where their team last saw the enemy mothership")
	ms.visible_mask = masks[0]
	ms.seen_mask = masks[1]
	foe.ems_at = known[0]
	foe.ems_rot = known[1]
	foe.ems_hp = known[2]
	foe.ems_t = known[3]
	foe.ems_lost = known[4]
	var ts: TeamState = world.teams[0]
	var had := ts.bay_defenses
	ts.bay_defenses = false
	var bay := world.spawn_bay(0, _home)
	bay.global_position = _home + Vector2(800.0, 0.0)
	bay.visible_mask = 0xFF
	world.registry.rebuild_hashes()
	_expect(PilotVent.wants_vent(s, world, 0.9, row), "F28 unarmed bay: a repair bay with no gun stops a Vent")
	ts.bay_defenses = true
	bay._refresh_defenses()
	_expect(not PilotVent.wants_vent(s, world, 0.9, row), "F28 armed bay: a pilot vents 800 from an armed enemy repair bay")
	ts.bay_defenses = had
	_put(bay)
	_put(s)


## A computer pilot's served switches are silent; the same two on a human's ship click once each.
func _case_clicks() -> void:
	var bot := _ship("fighter", 1, _home)
	bot.profile.role = "mid"
	bot.controller = PilotAI.new(world, bot.profile)
	var got := _switch_clicks(bot)
	_expect(bot.shields.focus == Rules.FOCUS_FRONT and got[0] == 0, "F2a focus click: a computer pilot's shield turn makes %d interface cues, wanted 0 (focus now %d)" % [got[0], bot.shields.focus])
	_expect(bot.energy.mode == Rules.ENERGY_WEAPONS and got[1] == 0, "F2b energy click: a computer pilot's energy switch makes %d interface cues, wanted 0 (route now %d)" % [got[1], bot.energy.mode])
	var man := _ship("fighter", 1, _home)
	man.controller = PlayerController.new(world)
	var mine := _switch_clicks(man)
	_expect(man.shields.focus == Rules.FOCUS_FRONT and man.energy.mode == Rules.ENERGY_WEAPONS and mine[0] == 1 and mine[1] == 1, "F2c human clicks: a human's two switches make %d and %d interface cues, wanted 1 and 1" % [mine[0], mine[1]])
	man.controller = null
	_put(bot)
	_put(man)


## Ask ship `s` for the Front focus and then for Weapons routing, each served by the ship's own
## request step. Returns how many "ui" cues each of the two sent.
func _switch_clicks(s: Ship) -> Array[int]:
	var out: Array[int] = []
	s.shields.focus = Rules.FOCUS_BALANCED
	s.energy.mode = Rules.ENERGY_BALANCED
	s.focus_cd = 0.0
	s.energy_cd = 0.0
	Events.cue.connect(_on_cue)
	for turn in 2:
		s.controls.focus_request = Rules.FOCUS_FRONT if turn == 0 else -1
		s.controls.energy_request = Rules.ENERGY_WEAPONS if turn == 1 else -1
		_clicks = 0
		s._requests()
		out.append(_clicks)
	Events.cue.disconnect(_on_cue)
	s.controls.energy_request = -1
	return out


## Count the interface clicks while a case listens.
func _on_cue(cue: String, _pos: Vector2) -> void:
	if cue == "ui":
		_clicks += 1
