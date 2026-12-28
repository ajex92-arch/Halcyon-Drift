extends Node
## WHAT THIS IS: the check of the Lance as the heavy fighter. The first stage holds the cases that
## prove the Lance has no ability and no lance_role rule: pressing the ability input on a Lance
## does nothing (no energy, no cooldown, no running time, no sound), its hull row says so, the
## lance_role rule is gone from the rule table and every rule set, and the ability line of the
## readout is empty for it while the nine hulls that have an ability still show theirs. The second
## stage holds the bolt: one committed hit 0.1 s after a fresh press (a held trigger fires once,
## a press during the delay or the recharge does nothing), the energy paid when the bolt leaves,
## no bolt with the systems off or a part switched off, the damage and the shorter recharge of
## boosts, the stand-in numbers, the four new words and the recorder's shot count. The third stage
## holds the computer pilots: a computer-flown Lance facing a still enemy presses and lands the
## bolt, and does not press with a rock on the line. The fourth stage holds the hull: the radius,
## the size class, the handling floors and the chosen numbers (hull, shield, turn).
##
## HOW IT WORKS: setup() freezes the match and starts the run on the next frame. Each case makes
## real ships (launched like a player's) and calls the real code: Ship._requests() for the ability
## input, ShipAbilities.use_special() and ShipStatus.ability_line(); for the bolt, the Lance's own
## WeaponMount.update() tick by tick (and Ship._weapons() where the ship matters), with enemy ships
## in the line and a listener on Events.damage_applied. _expect() counts every check
## and prints a FAIL line for a failure. The run prints "lance_bolt_check: N checks, K failures"
## (and, only when K is 0, "lance_bolt_check: 0 failures"). A count that is not EXPECTED_CHECKS is
## itself a failure, so a check that quietly stops running cannot pass.
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake -- --auto --all-ai --no-pilots --no-jungle --no-admiral-ai --test=lance_bolt_check
##
## WHO USES IT: main.gd loads it for --test=lance_bolt_check; a check list may run it. It changes
## only units of a frozen match that is thrown away.

## How many checks one run must make: 2 (the ability input and use_special do nothing) + 1 (the
## hull row) + 1 (no lance_role rule) + 1 (the ability line) + 22 for the bolt: B1 to B4 and B6 to
## B9 (8), B5 (1), B10 (1), B11 (1), B19 (1), B20 (4), B21 (4), B24 (1), B25 (1) + 2 for the
## computer pilots (B18: a press and a hit in the open, no press with a rock on the line) + 10 for
## the hull (B15 radius range, B16 size class, B17 the two handling floors and the widening, B23
## the five numbers: radius, hull, shield, length and turn).
const EXPECTED_CHECKS := 39
## One tick, in seconds (the game runs 60 a second).
const DT := 1.0 / 60.0
## The running match (set by setup()).
var world: World
## Where the ships stand: open ground in the middle of the mid lane.
var _home := Vector2.ZERO
## The way the Lances face and the enemies stand from home: the first of eight directions with
## no rock on its first 1,000 units (set by _pick_direction()), as a direction and an angle.
var _dir := Vector2.RIGHT
## The angle of _dir.
var _rot := 0.0
## The hits seen while a case listened (_listen()): one entry each, [target, raw damage, strength].
var _hits: Array = []
## How many checks were made.
var checks := 0
## How many went wrong.
var failures := 0
## How many "special" sound cues were sent while a case listened.
var _special_cues := 0


## main.gd calls this once, right after the World is built. Freeze the match and start the run on
## the next frame.
func setup(w: World) -> void:
	world = w
	world.set_physics_process(false)
	_home = Vector2(MapLayout.CX, MapLayout.CY - 1400.0)
	_run.call_deferred()


## Count one check and say what went wrong when `ok` is false.
func _expect(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		print("lance_bolt_check: FAIL %s" % what)


## Run every case, print the verdict and quit.
func _run() -> void:
	for _i in 5:
		await get_tree().process_frame
	_case_no_ability_input()
	_case_hull_row()
	_case_no_lance_role()
	_case_ability_line()
	_pick_direction()
	_listen(true)
	_case_held()
	_case_delay()
	_case_committed()
	_case_energy()
	_case_early_press()
	_case_systems_off()
	_case_damage()
	_case_first_hit()
	_case_dice()
	_case_recorder()
	_case_boost()
	_case_range()
	_case_words()
	_case_numbers()
	_case_hull()
	_case_part_off()
	_case_no_cooldown_rise()
	_case_pilot_open()
	_case_pilot_rock()
	_listen(false)
	if checks != EXPECTED_CHECKS:
		failures += 1
		print("lance_bolt_check: FAIL check count %d, expected %d" % [checks, EXPECTED_CHECKS])
	print("lance_bolt_check: %d checks, %d failures" % [checks, failures])
	if failures == 0:
		print("lance_bolt_check: 0 failures")
	get_tree().quit()


## Launch a pilot ship of hull `hid` (team 1) and stand it still at home, facing east, with its
## shields and battery full.
func _ship(hid: String) -> Ship:
	var p := PilotProfile.new(str(Ships.HULLS[hid]["label"]), 1, 40 + world.profiles.size(), false)
	p.hull_id = hid
	world.profiles.append(p)
	var s := world.launch(p)
	s.controller = null
	s.global_position = _home
	s.rotation = 0.0
	s.velocity = Vector2.ZERO
	s.shields.fill()
	s.shields.since_hit = 999.0
	s.fill_energy()
	return s


## Take a ship out of the match so it cannot touch a later case.
func _put(u: Unit) -> void:
	u.global_position = Vector2(-5000.0, -5000.0)
	u.alive = false
	world.registry.rebuild_hashes()


## Counts the "special" sound cues (the sound of an ability being used).
func _on_cue(cue_name: String, _pos: Vector2) -> void:
	if cue_name == "special":
		_special_cues += 1


## B12 (2 checks): on a real Ship built from the Lance row the ability input changes no energy,
## cooldown or running time and sends no "special" cue, both through the input path of a tick
## (Ship._requests) and through ShipAbilities.use_special called directly. The ship is not ticked,
## so the battery cannot refill and move the energy number.
func _case_no_ability_input() -> void:
	var s := _ship("lance")
	var energy0 := s.energy.value
	_special_cues = 0
	Events.cue.connect(_on_cue)
	s.controls.special = true
	s._requests()
	s.controls.special = false
	var via_input := s.energy.value == energy0 and s.special_cd == 0.0 and s.special_t == 0.0 and _special_cues == 0 and not s.special_ready()
	_expect(via_input, "the ability input changed the Lance (energy %s of %s, cooldown %s, running %s, %d cues, ready %s)" % [s.energy.value, energy0, s.special_cd, s.special_t, _special_cues, s.special_ready()])
	ShipAbilities.use_special(s)
	var direct := s.energy.value == energy0 and s.special_cd == 0.0 and s.special_t == 0.0 and _special_cues == 0
	_expect(direct, "use_special changed the Lance (energy %s of %s, cooldown %s, running %s, %d cues)" % [s.energy.value, energy0, s.special_cd, s.special_t, _special_cues])
	Events.cue.disconnect(_on_cue)
	_put(s)


## B13 (1 check): the Lance row has no ability: its special is "", and it has no label or info.
func _case_hull_row() -> void:
	var def: Dictionary = Ships.HULLS["lance"]
	_expect(String(def.get("special", "x")) == "" and not def.has("special_label") and not def.has("special_info"), "the Lance row still names an ability (special %s)" % str(def.get("special", "(none)")))


## B14 (1 check): the lance_role variant is gone: it has no key in the rule table and no rule set
## (the presets and the damage-modifier string) holds it.
func _case_no_lance_role() -> void:
	var held := Rules.VARIANT_DEFAULTS.has("lance_role") or CouncilPresets.DAMAGE_MODIFIER_VARIANTS.contains("lance_role")
	for preset: String in CouncilPresets.ORDER:
		held = held or CouncilPresets.variant_string(preset).contains("lance_role") or str(CouncilPresets.VARIANTS.get(preset, "")).contains("lance_role")
	_expect(not held, "the lance_role variant is still in the rule table or a rule set")


## B22 (1 check): the readout's ability line is hidden for the Lance (its text is "", and it still
## has a "col" key, never an empty dictionary) and has words for a ship of each of the nine hulls
## that have an ability.
func _case_ability_line() -> void:
	var lance := _ship("lance")
	var line := ShipStatus.ability_line(lance)
	var hidden: bool = line.has("col") and line.has("text") and String(line["text"]) == ""
	_put(lance)
	var missing := ""
	var with_ability := 0
	for hid: String in Ships.ORDER:
		if hid == "lance":
			continue
		var s := _ship(hid)
		var words := String(ShipStatus.ability_line(s).get("text", ""))
		if words != "":
			with_ability += 1
		else:
			missing += hid + " "
		_put(s)
	_expect(hidden and missing == "" and with_ability == 9, "ability line: Lance hidden %s, nine hulls with words %d, without words: %s" % [hidden, with_ability, missing])


## Choose the way the bolt cases aim: the first of eight directions from home with no rock on the
## first 1,000 units, so a rock can never block a bolt a case wants to land.
func _pick_direction() -> void:
	for k in 8:
		var a := float(k) * TAU / 8.0
		var d := Vector2.from_angle(a)
		if world.asteroids.segment_hit(_home, _home + d * 1000.0, 0.0).is_empty():
			_dir = d
			_rot = a
			return


## Start or stop listening to the hits the match applies (every hit lands in _hits).
func _listen(on: bool) -> void:
	world.combat.emit_damage_events = on
	var connected := Events.damage_applied.is_connected(_on_damage)
	if on and not connected:
		Events.damage_applied.connect(_on_damage)
	elif not on and connected:
		Events.damage_applied.disconnect(_on_damage)


## Note one applied hit: who took it, its raw damage and its strength against armour.
func _on_damage(target: Node, info: RefCounted, _amount: float, _hull_dmg: float) -> void:
	var di := info as DamageInfo
	_hits.append([target, di.amount, di.strength])


## A Lance (team 1), standing at home and facing _dir, with its battery full.
func _lance() -> Ship:
	var s := _ship("lance")
	s.rotation = _rot
	return s


## An enemy Fighter (team 0) standing `dist` from home along _dir.
func _foe(dist: float) -> Ship:
	var p := PilotProfile.new("Foe", 0, 80 + world.profiles.size(), false)
	p.hull_id = "fighter"
	world.profiles.append(p)
	var f := world.launch(p)
	f.controller = null
	f.global_position = _home + _dir * dist
	f.rotation = 0.0
	f.velocity = Vector2.ZERO
	f.shields.fill()
	f.shields.since_hit = 999.0
	world.registry.rebuild_hashes()
	return f


## One tick of the Lance's mount `m` with the trigger `trigger`, paying from `energy` (null pays
## nothing). True when its bolt left on this tick.
func _tick(m: WeaponMount, trigger: bool, energy: EnergyPool, fire_mult: float = 1.0, dmg_mult: float = 1.0) -> bool:
	m.update(DT, m.world_pos() + _dir * 1000.0, trigger, fire_mult, dmg_mult, 1.0, energy)
	return m.beam_firing


## B1 (1 check): a held trigger fires one bolt, not a stream: four seconds with the trigger down
## from the first tick give exactly one bolt.
func _case_held() -> void:
	var s := _lance()
	var m: WeaponMount = s.mounts[0]
	var bolts := 0
	for _t in 240:
		if _tick(m, true, s.energy):
			bolts += 1
	_expect(bolts == 1, "a held trigger fired %d bolts in four seconds, one was wanted" % bolts)
	_put(s)


## B2 (1 check): a press starts a delay of 6 ticks (0.1 s at 60 a second): the bolt leaves on
## exactly the 6th update after the press, and the gun is not ready on any tick before that.
func _case_delay() -> void:
	var s := _lance()
	var m: WeaponMount = s.mounts[0]
	var left := -1
	var ready_early := false
	for t in 12:
		var out := _tick(m, t == 0, s.energy)
		if t < 6 and m.ready():
			ready_early = true
		if out and left < 0:
			left = t
	_expect(left == 6 and not ready_early, "the bolt left on update %d after the press (6 was wanted), ready during the delay: %s" % [left, ready_early])
	_put(s)


## B3 (1 check): the bolt is committed: the trigger is let go on the second tick and the target
## dies on the fourth, and the bolt still leaves on the 6th update (and hurts nobody).
func _case_committed() -> void:
	_hits.clear()
	var s := _lance()
	var f := _foe(300.0)
	var m: WeaponMount = s.mounts[0]
	var left := -1
	for t in 12:
		if t == 4:
			_put(f)
		if _tick(m, t < 2, s.energy) and left < 0:
			left = t
	_expect(left == 6 and _hits.is_empty(), "the committed bolt left on update %d (6 was wanted) and landed %d hits (0 wanted)" % [left, _hits.size()])
	_put(s)


## B4 (1 check): the energy is paid once, when the bolt leaves: nothing at the press, 22 at the
## fire tick; with 21.9 in the battery no bolt leaves, nothing is paid and no recharge starts; a
## gun with no battery (null) still fires.
func _case_energy() -> void:
	var low := _lance()
	var ml: WeaponMount = low.mounts[0]
	low.energy.value = 21.9
	var low_fired := false
	for t in 12:
		if _tick(ml, t == 0, low.energy):
			low_fired = true
	var low_ok := not low_fired and ml.ready() and ml.recharge_frac() == 0.0 and is_equal_approx(low.energy.value, 21.9)
	_put(low)
	var full := _lance()
	var mf: WeaponMount = full.mounts[0]
	var e0 := full.energy.value
	var early_paid := false
	var full_idx := -1
	for t in 12:
		var out := _tick(mf, t == 0, full.energy)
		if t < 6 and not is_equal_approx(full.energy.value, e0):
			early_paid = true
		if out and full_idx < 0:
			full_idx = t
	var full_ok := full_idx == 6 and not early_paid and is_equal_approx(e0 - full.energy.value, 22.0)
	_put(full)
	var bare := _lance()
	var mn: WeaponMount = bare.mounts[0]
	var free_idx := -1
	for t in 12:
		if _tick(mn, t == 0, null) and free_idx < 0:
			free_idx = t
	_put(bare)
	_expect(low_ok and full_ok and free_idx == 6, "energy: low battery held the bolt back %s, full battery paid 22 once at the fire tick %s, no battery fired on update %d" % [low_ok, full_ok, free_idx])


## B5 (1 check): a press during the delay or during the recharge does nothing and is not kept
## (the chosen rule): presses on ticks 0, 2 (in the delay), 20 (in the recharge) and 130 (after
## it) give bolts on ticks 6 and 136 only, none when the recharge ends.
func _case_early_press() -> void:
	var s := _lance()
	var m: WeaponMount = s.mounts[0]
	var presses := [0, 2, 20, 130]
	var at: Array = []
	for t in 150:
		s.energy.value = s.energy.max_value
		if _tick(m, presses.has(t), s.energy):
			at.append(t)
	_expect(at == [6, 136], "bolts left on ticks %s, [6, 136] were wanted" % str(at))
	_put(s)


## B6 (1 check): with the systems off at the fire tick (an overload lockout) no bolt leaves, no
## energy is paid and no recharge starts; with the systems back on, the next fresh press works
## and the bolt leaves on the 6th update. This needs a real Ship: the mount asks its owner.
func _case_systems_off() -> void:
	var s := _lance()
	var m: WeaponMount = s.mounts[0]
	var e0 := s.energy.value
	var fired := false
	for t in 14:
		s.controls.fire = t == 0
		if t == 3:
			s.overload_left = 10.0
		s._weapons(DT)
		fired = fired or m.beam_firing
	var held_back := not fired and m.ready() and m.recharge_frac() == 0.0 and is_equal_approx(s.energy.value, e0)
	s.overload_left = 0.0
	var idx := -1
	for t in 12:
		s.controls.fire = t == 0
		s._weapons(DT)
		if m.beam_firing and idx < 0:
			idx = t
	s.controls.fire = false
	_expect(held_back and idx == 6, "systems off: bolt held back, nothing paid, no recharge %s; fresh press afterwards left on update %d (6 wanted)" % [held_back, idx])
	_put(s)


## B7 (1 check): a bolt does its damage once, scaled by the damage multiplier only: 63 at 1.0 and
## 126 at 2.0, each as one hit with a strength against armour of 17.
func _case_damage() -> void:
	var seen: Array = []
	for mult: float in [1.0, 2.0]:
		_hits.clear()
		var s := _lance()
		var f := _foe(300.0)
		var m: WeaponMount = s.mounts[0]
		for t in 10:
			_tick(m, t == 0, s.energy, 1.0, mult)
		seen.append(_hits.duplicate())
		_put(s)
		_put(f)
	var one: Array = seen[0]
	var two: Array = seen[1]
	var ok := one.size() == 1 and two.size() == 1
	if ok:
		ok = is_equal_approx(float(one[0][1]), 63.0) and is_equal_approx(float(two[0][1]), 126.0) and is_equal_approx(float(one[0][2]), 17.0) and is_equal_approx(float(two[0][2]), 17.0)
	_expect(ok, "bolt damage: %s at multiplier 1.0, %s at 2.0 (63 and 126 wanted, one hit each, strength 17)" % [str(one), str(two)])


## B8 (1 check): the bolt is one hit on the first thing on its line: of two enemies in line,
## the nearer takes one hit and the farther none.
func _case_first_hit() -> void:
	_hits.clear()
	var s := _lance()
	var near := _foe(300.0)
	var far := _foe(600.0)
	var m: WeaponMount = s.mounts[0]
	for t in 10:
		_tick(m, t == 0, s.energy)
	var ok: bool = _hits.size() == 1 and _hits[0][0] == near
	_expect(ok, "the bolt landed %d hits (one on the nearer enemy was wanted)" % _hits.size())
	_put(s)
	_put(near)
	_put(far)


## B9 (1 check): the bolt takes no number from the shared random sequence: after 100 bolts the
## sequence gives the number it gives with none.
func _case_dice() -> void:
	var s := _lance()
	var m: WeaponMount = s.mounts[0]
	seed(2468)
	var want := randi()
	seed(2468)
	var bolts := 0
	for t in 9800:
		s.energy.value = s.energy.max_value
		if _tick(m, t % 98 == 0, s.energy):
			bolts += 1
	var got := randi()
	_expect(got == want and bolts == 100, "after %d bolts the shared random sequence gave %d, %d was wanted" % [bolts, got, want])
	_put(s)


## B10 (1 check): the recorder's page counts one shot a bolt: after 5 bolts the Lance page shows 5.
func _case_recorder() -> void:
	var s := _lance()
	var prof: PilotProfile = s.profile
	prof.state = "flying"
	prof.ship = s
	var rec := StatsPilotRecord.new(prof, null)
	rec.tick(DT)
	for _r in 5:
		for t in 100:
			s.energy.value = s.energy.max_value
			s.controls.fire = t == 0
			s._weapons(DT)
			rec.tick(DT)
	s.controls.fire = false
	var page: Dictionary = rec.weapons.get("lance", {})
	var shots := int(page.get("shots", -1))
	_expect(shots == 5, "the recorder counted %d Lance shots after 5 bolts" % shots)
	_put(s)


## B11 (1 check): fire-rate gear shortens the recharge and leaves the damage alone: with a fire
## multiplier of 1.25 the gun is ready again after 72 ticks (1.5 s / 1.25 = 1.2 s) instead of 90,
## and each bolt still does 63.
func _case_boost() -> void:
	var recharge := {}
	var damage := {}
	for fm: float in [1.0, 1.25]:
		_hits.clear()
		var s := _lance()
		var f := _foe(300.0)
		var m: WeaponMount = s.mounts[0]
		var n := -1
		for t in 130:
			s.energy.value = s.energy.max_value
			_tick(m, t == 0, s.energy, fm, 1.0)
			if t > 6 and n < 0 and m.ready():
				n = t - 6
		recharge[fm] = n
		damage[fm] = float(_hits[0][1]) if _hits.size() == 1 else -1.0
		_put(s)
		_put(f)
	var n1 := int(recharge[1.0])
	var n2 := int(recharge[1.25])
	var ok := absi(n1 - 90) <= 1 and absi(n2 - 72) <= 1 and is_equal_approx(float(damage[1.0]), 63.0) and is_equal_approx(float(damage[1.25]), 63.0)
	_expect(ok, "recharge ticks %d at 1.0 and %d at 1.25 (90 and 72 wanted), damage %s and %s (63 both wanted)" % [n1, n2, str(damage[1.0]), str(damage[1.25])])


## B19 (1 check): the bolt's range is 800 (the chosen value), in the weapon row and as the reach.
func _case_range() -> void:
	var d: Dictionary = Weapons.WEAPONS["lance_beam"]
	_expect(is_equal_approx(float(d.get("range", 0.0)), 800.0) and is_equal_approx(Weapons.reach(d), 800.0), "the Lance bolt's range is %s, reach %s (800 wanted)" % [str(d.get("range", "none")), str(Weapons.reach(d))])


## B20 (4 checks): the four chosen words: the research name, the weapon's name, the kill
## legend's text and the shot-down line's weapon name.
func _case_words() -> void:
	var research := String((Tech.TECHS["lanceBeams"] as Dictionary).get("label", ""))
	_expect(research == "Lance Bolts", "the research name is '%s' ('Lance Bolts' wanted)" % research)
	var weapon := String((Weapons.WEAPONS["lance_beam"] as Dictionary).get("label", ""))
	_expect(weapon == "Lance bolt", "the weapon's name is '%s' ('Lance bolt' wanted)" % weapon)
	var legend := String(KillIcons.WORDS[KillIcons.LANCE])
	_expect(legend == "a Lance bolt", "the kill legend says '%s' ('a Lance bolt' wanted)" % legend)
	var line := DeathRecap.weapon_words(Rules.W_LANCE)
	_expect(line == "lance bolt", "the shot-down line says '%s' ('lance bolt' wanted)" % line)


## B21 (4 checks): the bolt's numbers, one check for each key of the lance_beam row: damage 63
## and recharge 1.5 s (stand-ins until the measurement), energy 22 a bolt and strength 17.
func _case_numbers() -> void:
	var d: Dictionary = Weapons.WEAPONS["lance_beam"]
	_expect(is_equal_approx(float(d.get("dmg", -1.0)), 63.0), "dmg is %s (63 wanted)" % str(d.get("dmg", "none")))
	_expect(is_equal_approx(float(d.get("recharge", -1.0)), 1.5), "recharge is %s (1.5 wanted)" % str(d.get("recharge", "none")))
	_expect(is_equal_approx(float(d.get("energy", -1.0)), 22.0), "energy is %s (22 wanted)" % str(d.get("energy", "none")))
	_expect(is_equal_approx(float(d.get("strength", -1.0)), 17.0), "strength is %s (17 wanted)" % str(d.get("strength", "none")))


## B15, B16, B17 and B23 (10 checks): the Lance's hull. B15: the radius is above 13 and at most 17
## (bigger than before, still small). B16: the size class is still small (0). B17: the handling
## floor and the widening, with the table's own numbers: against the Fighter the Lance's top speed
## and turn rate are at most 600 / 640 and 2.9 / 3.2 (so the Lance is never as agile as the
## Fighter), and its turn share is below its speed share (the turn falls further than the speed).
## B23: the chosen numbers, one check a key: radius 15 (a stand-in until the measurement),
## hull 130, shield 240, drawn length 30 (as today) and turn 2.6.
func _case_hull() -> void:
	var row: Dictionary = Ships.HULLS["lance"]
	var radius := float(row.get("radius", -1.0))
	_expect(radius > 13.0 and radius <= 17.0, "the Lance's radius is %s (above 13 and at most 17 wanted)" % str(row.get("radius", "none")))
	_expect(int(row.get("size", -1)) == 0, "the Lance's size class is %s (0, small, wanted)" % str(row.get("size", "none")))
	var lance: Dictionary = Handling.TABLE["lance"]
	var fighter: Dictionary = Handling.TABLE["fighter"]
	var speed_share := float(lance["max"]) / float(fighter["max"])
	var turn_share := float(lance["turn"]) / float(fighter["turn"])
	_expect(speed_share <= 600.0 / 640.0 + 0.0001, "the Lance's top speed is %.4f of the Fighter's (at most %.4f)" % [speed_share, 600.0 / 640.0])
	_expect(turn_share <= 2.9 / 3.2 + 0.0001, "the Lance's turn rate is %.4f of the Fighter's (at most %.4f)" % [turn_share, 2.9 / 3.2])
	_expect(turn_share < speed_share, "the Lance's turn share %.4f is not below its speed share %.4f" % [turn_share, speed_share])
	_expect(is_equal_approx(radius, 15.0), "radius is %s (15 wanted)" % str(row.get("radius", "none")))
	_expect(is_equal_approx(float(row.get("hull", -1.0)), 130.0), "hull is %s (130 wanted)" % str(row.get("hull", "none")))
	_expect(is_equal_approx(float(row.get("shield", -1.0)), 240.0), "shield is %s (240 wanted)" % str(row.get("shield", "none")))
	_expect(is_equal_approx(float(row.get("length", -1.0)), 30.0), "length is %s (30 wanted)" % str(row.get("length", "none")))
	_expect(is_equal_approx(float(lance.get("turn", -1.0)), 2.6), "turn is %s (2.6 wanted)" % str(lance.get("turn", "none")))


## Set part `i` of ship `s`'s parts `sys` to working (st 0) or offline (any other) and work the
## ship's numbers out again.
func _set_part(sys, s: Ship, i: int, st: int) -> void:
	var full := int((sys.rows[i] as Dictionary)["hp_max"])
	if st == 0:
		sys.hp[i] = full
		sys.offline[i] = 0
	else:
		sys.hp[i] = 0
		sys.offline[i] = 1
		sys.since[i] = int(sys.tick_n)
	s.recompute_stats()


## B24 (1 check): a part switched off during the delay: no bolt, no energy and no recharge; and
## after it is switched on again nothing leaves by itself, and a fresh press starts a fresh delay
## (the bolt on the 6th update). A Lance has no parts, so the check puts a bolt gun in the place
## of a Battlecruiser gun that has a part.
func _case_part_off() -> void:
	var was = Game.options.get("parts", null)
	Game.options["parts"] = "on"
	var p := PilotProfile.new("Bc", 1, 40 + world.profiles.size(), false)
	p.hull_id = "battlecruiser"
	world.profiles.append(p)
	var s := world.launch(p)
	if was == null:
		Game.options.erase("parts")
	else:
		Game.options["parts"] = was
	s.controller = null
	s.global_position = _home
	s.rotation = _rot
	s.velocity = Vector2.ZERO
	s.fill_energy()
	world.registry.rebuild_hashes()
	var sys = s.get("parts")
	var mi := 0
	for k in s.base_mounts:
		if int(sys.mount_part[k]) >= 0:
			mi = k
			break
	var part := int(sys.mount_part[mi])
	var old: WeaponMount = s.mounts[mi]
	var m := WeaponMount.new(s, "lance_beam", "fixed", old.offset, 0.0)
	s.mounts[mi] = m
	var fired := false
	var e1 := 0.0
	for t in 3:
		s.controls.fire = t == 0
		s._weapons(DT)
		fired = fired or m.beam_firing
		if t == 0:
			e1 = s.energy.value
	_set_part(sys, s, part, 2)
	for _t in 8:
		s.controls.fire = false
		s._weapons(DT)
		fired = fired or m.beam_firing
	var cancelled := not fired and m.ready() and m.recharge_frac() == 0.0 and is_equal_approx(s.energy.value, e1)
	_set_part(sys, s, part, 0)
	for _t in 4:
		s.controls.fire = false
		s._weapons(DT)
		fired = fired or m.beam_firing
	var idx := -1
	for t in 12:
		s.controls.fire = t == 0
		s._weapons(DT)
		if m.beam_firing and idx < 0:
			idx = t
	s.controls.fire = false
	_expect(cancelled and not fired and idx == 6, "part off in the delay: cancelled with nothing paid %s, a bolt left by itself afterwards %s, fresh press left on update %d (6 wanted)" % [cancelled, fired, idx])
	_put(s)


## B25 (1 check): over a whole bolt (the press, the delay, the discharge and the recharge) the
## mount's cooldown and burst time never rise: the gun-kick reader would take a rise for a shot of
## the drawn gun.
func _case_no_cooldown_rise() -> void:
	var s := _lance()
	var m: WeaponMount = s.mounts[0]
	var cd0 := m.cd
	var on0 := m.beam_on
	var rose := false
	var fired := false
	for t in 130:
		if _tick(m, t == 0, s.energy):
			fired = true
		if m.cd > cd0 + 0.0001 or m.beam_on > on0 + 0.0001:
			rose = true
	_expect(fired and not rose, "over one bolt: it left %s, cooldown or burst time rose %s" % [fired, rose])
	_put(s)


## A pilot brain for the Lance `s` that has `foe` as its target. Its skill is 1.0, so the aim has no
## error (the error swings with the match clock, which stands still in this frozen match).
func _brain(s: Ship, foe: Unit) -> PilotAI:
	var brain := PilotAI.new(world, s.profile)
	brain.skill = 1.0
	brain.target = foe
	return brain


## One tick of a computer-flown Lance: the brain works the controls, then the ship's weapons run.
## The ship itself does not fly (the case holds it still). True when the pilot's trigger was down.
func _pilot_tick(brain: PilotAI, s: Ship) -> bool:
	brain.combat.steer(s)
	var down := s.controls.fire
	s._weapons(DT)
	return down


## B18, first half (1 check): a computer-flown Lance that faces a still enemy in reach, in the open,
## presses within 2 s and the bolt hits it. Every press is a fresh press that sends one bolt (the
## trigger is let go while the delay and the recharge run), every bolt lands on the enemy, and the
## pilot's own press test agrees before the first press.
func _case_pilot_open() -> void:
	_hits.clear()
	var s := _lance()
	var foe := _foe(400.0)
	var brain := _brain(s, foe)
	var m: WeaponMount = s.mounts[0]
	var agrees := brain.combat.bolt_press_ok(s, m, foe, foe.global_position)
	var first := -1
	var presses := 0
	var bolts := 0
	var was_down := false
	for t in 120:
		var down := _pilot_tick(brain, s)
		if down and not was_down:
			presses += 1
			if first < 0:
				first = t
		was_down = down
		if m.beam_firing:
			bolts += 1
	var on_foe := 0
	for h: Array in _hits:
		if h[0] == foe:
			on_foe += 1
	_expect(agrees and first >= 0 and presses == bolts and bolts >= 1 and on_foe == bolts and _hits.size() == bolts, "open ground: press test agreed %s, first press on tick %d, %d presses, %d bolts, %d hits on the enemy of %d hits" % [agrees, first, presses, bolts, on_foe, _hits.size()])
	_put(s)
	_put(foe)


## B18, second half (1 check): with a rock on the line between the Lance and the enemy the computer
## pilot never presses in 5 s, and the pilot's own press test says no while the gun is ready. The
## pilot's give-up timer for a hidden enemy is cleared every tick, so the press rule itself is what
## is tested for the whole 5 s. The rock is the first live rock of a middle size, and the two ships
## are stood either side of it.
func _case_pilot_rock() -> void:
	var rock := -1
	for i in world.asteroids.pos.size():
		var r := float(world.asteroids.rad[i])
		if world.asteroids.alive[i] == 1 and r >= 40.0 and r <= 200.0:
			rock = i
			break
	if rock < 0:
		_expect(false, "no live rock of a middle size was found for the rock case")
		return
	var at: Vector2 = world.asteroids.pos[rock]
	var reach_x := float(world.asteroids.rad[rock]) + 120.0
	var s := _lance()
	s.global_position = at + Vector2.LEFT * reach_x
	s.rotation = 0.0
	var foe := _foe(400.0)
	foe.global_position = at + Vector2.RIGHT * reach_x
	world.registry.rebuild_hashes()
	var blocked := world.asteroids.segment_blocked(s.global_position, foe.global_position)
	var brain := _brain(s, foe)
	var m: WeaponMount = s.mounts[0]
	var says_press := brain.combat.bolt_press_ok(s, m, foe, foe.global_position)
	var presses := 0
	for _t in 300:
		brain.target = foe
		brain.flight.hidden_t = 0.0
		if _pilot_tick(brain, s):
			presses += 1
	_expect(blocked and not says_press and presses == 0, "rock on the line: rock in the way %s, press test said press %s, trigger down on %d ticks of 300 (0 wanted)" % [blocked, says_press, presses])
	_put(s)
	_put(foe)
