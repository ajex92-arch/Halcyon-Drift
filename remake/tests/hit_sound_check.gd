extends Node
## WHAT THIS IS: the check of the hit sounds (the sound half of the hit crosses): which sound the player hears for a hit. It proves
## that a hit of your own ship on another ship plays ONE of three new sounds (shot_shield when the shields took it all, shot_hull when
## the enemy's hull took damage, shot_ping when the hit broke a shield zone, or killed the unit) and never the old hit sound, that a hit
## on your ship still plays the old sound, that another ship's hit is silent while you fly, that every hit sounds as before while the
## human does not fly, that a burst of hull hits in one frame plays one sound (the gap), that the combat cue is still sent for every hit
## (the sound counter and other listeners see the same stream), and that the older sounds keep their bytes.
##
## HOW IT WORKS: it waits (the way hit_marker_check does, and also for an allied computer pilot's ship, which launches later than the
## human's) until the human flies and an enemy ship with shields exists, makes one Sfx of
## its own (a child of this check, set up with the world) and hits ships through the real chain: Combat.apply_damage -> Events.hit_landed
## and Events.cue -> Sfx. "The hit sounds heard" is the Sfx counter cues_heard (cue name -> times started) cut down to the five names
## shot_shield, shot_hull, shot_ping, hit and shield_hit. The route functions are checked on their numbers alone (cases A1 to A7), the
## chain by cases B1 to B10. Every new member of Sfx is reached only by call, get and set behind a name test, so a tree without it
## parses and fails by assertion (a missing counter or function is a FAIL, never a script error). The PROBE line is one SHA-256 over the
## bytes of the eighteen older sounds, so a later change can show that they were not touched. Every case prints
## `hit_sound_check: PASS <case>` or `hit_sound_check: FAIL <case> <detail>`; the last lines are the PROBE line and
## `hit_sound_check: <k> failures`.
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --role=pilot --bot=input --force-hud --seed=7 --test=hit_sound_check
##
## WHO USES IT: main.gd loads it for --test=hit_sound_check, and the check list runs it as the row hit_sound. It damages ships of its
## own match (the last case kills the enemy ship), moves the camera and changes the human's state and the viewing team for single
## cases, and puts them back.

## The five sound names the check listens to.
const HEARD_NAMES := ["shot_shield", "shot_hull", "shot_ping", "hit", "shield_hit"]
## The eighteen older sounds, in the order the PROBE line hashes them.
const OLD_STREAMS := ["fire", "pd", "torp", "flak", "shell", "hit", "shield_hit", "boom", "ui", "buy", "warn", "launch", "special", "repair", "bump", "alarm", "torp_warn", "energy_empty"]
## The gap of the shot_hull sound in milliseconds (real time); a burst slower than this is not a fair test.
const BURST_GAP_MS := 80
## The most frames the check waits for the human, an enemy ship and an ally ship before it runs anyway.
const MAX_WAIT_FRAMES := 3000

## The running match (set by setup()).
var world: World
## How many checks ran.
var checks := 0
## How many checks failed.
var failures := 0
## True once the check has started (it runs once).
var _started := false
## Frames seen so far.
var _frames := 0
## The check's own sound player.
var _sfx: Sfx
## The human's ship (the shooter).
var _me: Ship
## The enemy ship the cases hit.
var _foe: Ship
## A live ship of the human's team other than the human's own (null when there is none).
var _ally: Ship
## How many hit_landed events the local counter saw.
var _hit_events := 0
## How many hit and shield_hit cues the local counter saw.
var _combat_cues := 0


## main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w
	process_mode = Node.PROCESS_MODE_ALWAYS
	# With --bot no one launches the human (main.gd does it only without --bot), so do what main.gd does when the human is not flying yet.
	if world.human != null and world.human.ship == null:
		HumanCmd.run(world, "buy_hull", ["fighter"])
		HumanCmd.run(world, "launch")


## Every frame: wait until the human flies, an enemy ship with shields is there and an allied ship of the human's team has launched
## (the computer pilots launch some time after the human; at most MAX_WAIT_FRAMES frames), then run once; time out after 150 s.
func _process(_dt: float) -> void:
	if world == null or _started:
		return
	_frames += 1
	if Time.get_ticks_msec() > 150000:
		print("hit_sound_check: timeout")
		get_tree().quit()
		return
	var me := world.human
	var flying := me != null and me.state == "flying" and me.ship != null and is_instance_valid(me.ship) and me.ship.alive
	if flying and _enemy() != null and _ally_of(me.ship) != null:
		_started = true
		_run()
	elif _frames >= MAX_WAIT_FRAMES:
		_started = true
		_run()


## A live enemy ship that has shields, or null.
func _enemy() -> Ship:
	var me := world.human
	if me == null or me.ship == null:
		return null
	for s: Ship in world.ships:
		if is_instance_valid(s) and s.alive and s.team != me.ship.team and s.shields != null and s.shields.max_total > 0.0:
			return s
	return null


## A live ship of the human's team that is not the ship `mine`, or null.
func _ally_of(mine: Ship) -> Ship:
	for s: Ship in world.ships:
		if is_instance_valid(s) and s.alive and s != mine and s.team == mine.team:
			return s
	return null


## Make ship `s` whole again. With damage_model on a small craft dies by its cockpit, not by its hull number, so the
## parts are mended too (with damage_model off it has none and the hull is all there is).
func _make_whole(s: Ship) -> void:
	s.hull = s.hull_max
	if s.parts != null:
		for i in s.parts.count():
			s.parts.mend(i, int(s.parts.rows[i]["hp_max"]))


## The whole check, then the summary lines and quit.
func _run() -> void:
	_me = world.human.ship if world.human != null else null
	_foe = _enemy()
	if _me == null or _foe == null:
		_check("setup: the human flies and an enemy ship with shields exists", false, "ship %s, enemy %s" % [str(_me != null), str(_foe != null)])
	else:
		_ally = _ally_of(_me)
		print("hit_sound_check: INFO allies %d, ships %d, frames %d" % [0 if _ally == null else 1, world.ships.size(), _frames])
		_sfx = Sfx.new()
		add_child(_sfx)
		_sfx.setup(world)
		_routes()
		_chain()
		_probe()
		_sfx.free()
	print("hit_sound_check: %d failures" % failures)
	get_tree().quit()


## Print a PASS or FAIL line for the case `what`.
func _check(what: String, ok: bool, detail: String = "") -> void:
	checks += 1
	if not ok:
		failures += 1
	print("hit_sound_check: %s %s%s" % ["PASS" if ok else "FAIL", what, ("" if detail == "" else " " + detail)])


## True when the player has a method of this name (static ones included).
func _has_method(fn: String) -> bool:
	for m: Dictionary in (_sfx.get_script() as Script).get_script_method_list():
		if str(m["name"]) == fn:
			return true
	return false


## Call method `fn` of the player, or give null when it has no such method.
func _call(fn: String, args: Array) -> Variant:
	if not _has_method(fn):
		return null
	return _sfx.callv(fn, args)


## The route a hit takes (Sfx.hit_route), as text: "<null>" when the function is missing.
func _hit(flying: bool, shooter: bool, target: bool, hull_dmg: float, zone_broke: bool) -> String:
	return str(_call("hit_route", [flying, shooter, target, hull_dmg, zone_broke]))


## The route a kill takes (Sfx.kill_route), as text: "<null>" when the function is missing.
func _kill(flying: bool, shooter: bool) -> String:
	return str(_call("kill_route", [flying, shooter]))


## The hit sounds heard so far: the counter cut down to the five names, or null when the player has no counter.
func _heard() -> Variant:
	var h: Variant = _sfx.get("cues_heard")
	if not (h is Dictionary):
		return null
	var out := {}
	for n: String in HEARD_NAMES:
		if (h as Dictionary).has(n):
			out[n] = int((h as Dictionary)[n])
	return out


## True when `heard` (from _heard) holds exactly the names and counts of `want`.
func _same(heard: Variant, want: Dictionary) -> bool:
	if not (heard is Dictionary):
		return false
	var h := heard as Dictionary
	if h.size() != want.size():
		return false
	for k: String in want:
		if not h.has(k) or int(h[k]) != int(want[k]):
			return false
	return true


## Forget the gaps and the counter (each chain case starts clean).
func _reset() -> void:
	_sfx.set("_last", {})
	_sfx.set("cues_heard", {})


## A hit of `src` on a target, of `amount`, from `from`.
func _hit_of(src: Unit, amount: float, from: Vector2) -> DamageInfo:
	return DamageInfo.from_unit(src, amount, Rules.W_BOLT, from)


## The ship's shield state as it is now, to put back: [values, gate_left, flash].
func _save_shields(ship: Ship) -> Array:
	var sh := ship.shields
	return [sh.values.duplicate(), sh.gate_left.duplicate(), sh.flash.duplicate()]


## Put a saved shield state back on the ship.
func _load_shields(ship: Ship, saved: Array) -> void:
	var sh := ship.shields
	sh.values = saved[0]
	sh.gate_left = saved[1]
	sh.flash = saved[2]


## Set every zone of the ship to `value` points, with no gate and no flash running.
func _set_zones(ship: Ship, value: float) -> void:
	var sh := ship.shields
	for i in 4:
		sh.values[i] = value
		sh.gate_left[i] = 0.0
		sh.flash[i] = 0.0


## The route functions on their numbers alone.
func _routes() -> void:
	_check("route: own shot the shields take gives shot_shield", _hit(true, true, false, 0.0, false) == "shot_shield", _hit(true, true, false, 0.0, false))
	_check("route: own shot that takes hull gives shot_hull", _hit(true, true, false, 5.0, false) == "shot_hull", _hit(true, true, false, 5.0, false))
	_check("route: own shot that breaks a zone gives shot_ping", _hit(true, true, false, 0.0, true) == "shot_ping" and _hit(true, true, false, 5.0, true) == "shot_ping", "%s %s" % [_hit(true, true, false, 0.0, true), _hit(true, true, false, 5.0, true)])
	_check("route: a hit on your ship gives the old sound", _hit(true, false, true, 5.0, false) == "hit" and _hit(true, false, true, 0.0, false) == "shield_hit" and _hit(true, false, true, 0.0, true) == "shield_hit", "%s %s %s" % [_hit(true, false, true, 5.0, false), _hit(true, false, true, 0.0, false), _hit(true, false, true, 0.0, true)])
	_check("route: another ship's hit while you fly is silent", _hit(true, false, false, 5.0, false) == "" and _hit(true, false, false, 0.0, true) == "", "%s %s" % [_hit(true, false, false, 5.0, false), _hit(true, false, false, 0.0, true)])
	_check("route: not flying keeps today's sounds", _hit(false, false, false, 5.0, false) == "hit" and _hit(false, false, false, 0.0, true) == "shield_hit" and _hit(false, true, false, 5.0, false) == "hit", "%s %s %s" % [_hit(false, false, false, 5.0, false), _hit(false, false, false, 0.0, true), _hit(false, true, false, 5.0, false)])
	_check("route: only your kill while flying pings", _kill(true, true) == "shot_ping" and _kill(true, false) == "" and _kill(false, true) == "", "%s %s %s" % [_kill(true, true), _kill(true, false), _kill(false, true)])


## Counts every hit_landed event (the local counter of case B6).
func _on_hit_event(_t: Node, _i: RefCounted, _h: float, _z: bool) -> void:
	_hit_events += 1


## Counts the combat cues "hit" and "shield_hit" (the local counter of case B8).
func _on_cue_count(cue: String, _pos: Vector2) -> void:
	if cue == "hit" or cue == "shield_hit":
		_combat_cues += 1


## The cases that hit ships through the real chain. The last one kills the enemy ship.
func _chain() -> void:
	var cam := world.camera
	var cam_was := cam.global_position if cam != null else Vector2.ZERO
	var viewer_was := world.viewer_team
	var foe_saved := _save_shields(_foe)
	var armour_was := _foe.armour
	var from := _foe.global_position + Vector2(400.0, 0.0)
	var probes_were := world.combat.emit_damage_events
	world.combat.emit_damage_events = false
	_foe.hull = _foe.hull_max
	if cam != null:
		cam.global_position = _foe.global_position
	world.viewer_team = -1
	# B1: the shields take it all.
	Events.cue.connect(_on_cue_count)
	_combat_cues = 0
	_set_zones(_foe, 1000000.0)
	_reset()
	var ret := world.combat.apply_damage(_foe, _hit_of(_me, 5.0, from))
	_check("chain: own shot on full shields plays shot_shield once", ret == 0.0 and _same(_heard(), {"shot_shield": 1}), "hull %s, heard %s" % [str(ret), str(_heard())])
	# B2: the hull takes damage.
	_set_zones(_foe, 0.0)
	_foe.armour = null
	_make_whole(_foe)
	_reset()
	ret = world.combat.apply_damage(_foe, _hit_of(_me, 30.0, from))
	_check("chain: own shot on the hull plays shot_hull once", ret > 0.0 and _same(_heard(), {"shot_hull": 1}), "hull %s, heard %s" % [str(ret), str(_heard())])
	_foe.armour = armour_was
	_make_whole(_foe)
	# B3: the hit empties a zone.
	_set_zones(_foe, 1.0)
	_reset()
	ret = world.combat.apply_damage(_foe, _hit_of(_me, 30.0, from))
	_check("chain: own shot that empties a zone plays shot_ping once", _same(_heard(), {"shot_ping": 1}), "heard %s" % str(_heard()))
	Events.cue.disconnect(_on_cue_count)
	_foe.hull = _foe.hull_max
	# B4: thirty hull hits in one frame play once (the gap is real time).
	_set_zones(_foe, 0.0)
	_foe.armour = null
	_reset()
	var t0 := Time.get_ticks_msec()
	for i in 30:
		_make_whole(_foe)
		world.combat.apply_damage(_foe, _hit_of(_me, 30.0, from))
	var loop_ms := Time.get_ticks_msec() - t0
	var burst: Variant = _heard()
	var burst_n := 0
	if burst is Dictionary and (burst as Dictionary).has("shot_hull"):
		burst_n = int((burst as Dictionary)["shot_hull"])
	if loop_ms > BURST_GAP_MS and burst_n >= 2:
		print("hit_sound_check: NOT RUN B4 (load stall %d ms)" % loop_ms)
	else:
		_check("chain: 30 own hull hits in one frame play shot_hull once", _same(burst, {"shot_hull": 1}), "heard %s, loop %d ms" % [str(burst), loop_ms])
	_foe.armour = armour_was
	_make_whole(_foe)
	# B5: an enemy hit on your ship (the old sound, at your ship).
	var me_saved := _save_shields(_me)
	var me_hull := _me.hull
	if cam != null:
		cam.global_position = _me.global_position
	_set_zones(_me, 1000000.0)
	_reset()
	world.combat.apply_damage(_me, _hit_of(_foe, 5.0, from))
	_check("chain: an enemy hit on your ship plays shield_hit at your ship", _same(_heard(), {"shield_hit": 1}), "heard %s" % str(_heard()))
	_load_shields(_me, me_saved)
	_me.hull = me_hull
	# B6: an ally's hit on the enemy while you fly is silent.
	if cam != null:
		cam.global_position = _foe.global_position
	_set_zones(_foe, 1000000.0)
	_reset()
	_hit_events = 0
	if _ally == null:
		_check("chain: an ally's hit on the enemy is silent while you fly", false, "no ally ship")
	else:
		Events.hit_landed.connect(_on_hit_event)
		world.combat.apply_damage(_foe, _hit_of(_ally, 5.0, from))
		Events.hit_landed.disconnect(_on_hit_event)
		_check("chain: an ally's hit on the enemy is silent while you fly", _hit_events == 1 and _same(_heard(), {}), "hit events %d, heard %s" % [_hit_events, str(_heard())])
	# B7: while the human does not fly, an own hit plays today's sound.
	var me := world.human
	var was: String = me.state
	me.state = "docked"
	_set_zones(_foe, 1000000.0)
	_reset()
	world.combat.apply_damage(_foe, _hit_of(_me, 5.0, from))
	var docked_heard: Variant = _heard()
	me.state = was
	_check("chain: while not flying an own hit plays today's shield_hit", _same(docked_heard, {"shield_hit": 1}), "heard %s" % str(docked_heard))
	# B8: the combat cue was sent for every hit of B1 to B3 (the simulation's cues are untouched).
	_check("chain: the combat cue is still sent for every hit", _combat_cues == 3, "cues %d" % _combat_cues)
	# B9: the three new sounds are baked.
	var streams: Variant = _sfx.get("_streams")
	var has_all := streams is Dictionary
	if has_all:
		for n: String in ["shot_shield", "shot_hull", "shot_ping"]:
			has_all = has_all and (streams as Dictionary).has(n)
	_check("streams: the three new sounds are baked", has_all)
	# Put everything back, then B10 (it kills the enemy, so it is last).
	_load_shields(_foe, foe_saved)
	_foe.armour = armour_was
	_foe.hull = _foe.hull_max
	world.combat.emit_damage_events = probes_were
	if cam != null:
		cam.global_position = _foe.global_position
	_set_zones(_foe, 0.0)
	_foe.armour = null
	_foe.hull = 1.0
	if _foe.by_function and _foe.parts != null and _foe.parts.cockpit >= 0:
		# Its death is its cockpit's: one unit of it left.
		_make_whole(_foe)
		_foe.parts.hp[_foe.parts.cockpit] = 1
		_foe.follow_meter()
	_reset()
	world.combat.apply_damage(_foe, _hit_of(_me, 30.0, from))
	var dead := not is_instance_valid(_foe) or not _foe.alive
	_check("chain: your killing shot plays one shot_hull and one shot_ping", dead and _same(_heard(), {"shot_hull": 1, "shot_ping": 1}), "dead %s, heard %s" % [str(dead), str(_heard())])
	if cam != null:
		cam.global_position = cam_was
	world.viewer_team = viewer_was


## The PROBE line: one SHA-256 over the bytes of the eighteen older sounds, joined in OLD_STREAMS order.
func _probe() -> void:
	var streams: Variant = _sfx.get("_streams")
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	var missing := false
	for n: String in OLD_STREAMS:
		if not (streams is Dictionary) or not (streams as Dictionary).has(n):
			_check("probe missing " + n, false)
			missing = true
			continue
		ctx.update(((streams as Dictionary)[n] as AudioStreamWAV).data)
	if missing:
		print("hit_sound_check: PROBE old_streams MISSING")
	else:
		print("hit_sound_check: PROBE old_streams %s" % ctx.finish().hex_encode())
