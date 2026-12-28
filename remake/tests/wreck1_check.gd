extends Node
## WHAT THIS IS: the check of abandon ship (rule variant abandon_ship, with damage_model on): J leaves a big ship in an escape
## Scout, and the empty ship drifts as a wreck, explodes and pays. It prints "PASS name" or "FAIL name: what" for each case, then
## "wreck1_check: N checks, K failures".
## HOW IT WORKS: it waits for the human's ship, stops the match's physics and runs WHOLE ticks (World._physics_process) by hand,
## with the real controllers. New members are asked by get, call and load, so on a build without them it prints FAIL lines and
## still ends. With --record or --replay it runs the recording case instead (w11): the two runs must agree on every tick.
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --role=pilot --force-hud --seed=7 --no-pilots --no-jungle --no-admiral-ai --test=wreck1_check
##   the same plus --record --recordings-dir=<dir> --record-name=wreck1 --variant=damage_model:on,abandon_ship:on (no --force-hud)
##   godot --headless --path remake --fixed-fps 60 -- --seed=7 --replay=<dir>/wreck1.log --test=wreck1_check
## WHO USES IT: main.gd loads it for --test=wreck1_check.

const DT := 1.0 / 60.0
const SWITCH := "abandon_ship"
const BIG := ["flak", "ion", "destroyer", "battlecruiser"]
const SMALL := ["scout", "fighter", "lance", "bomber", "logistics", "support"]
const WRECK_PATH := "res://scripts/entities/ship_wreck.gd"
## The ticks of the recording case: the human gets a Destroyer, presses J, and the run ends.
const REC_LAUNCH := 60
const REC_PRESS := 120
const REC_END := 420

var world: World
var checks := 0
var failures := 0
var _started := false
var _hud: Hud
var _home := Vector2.ZERO
## The pilots this check made, to take out again.
var _made: Array[PilotProfile] = []
var _n := 0
## Every pay message: [profile, amount, reason].
var _paid: Array = []
var _toasts: Array = []
var _rec := false
var _replay := false
var _fp: PackedStringArray = []
var _lay := false
## The recording case's enemy pilot.
var _foe: PilotProfile = null


func setup(w: World) -> void:
	world = w
	_home = Vector2(MapLayout.CX, MapLayout.CY - 1400.0)
	_rec = bool(Game.opt("record", false))
	_replay = str(Game.opt("replay", "")) != ""
	if _rec or _replay:
		process_physics_priority = -100
	else:
		get_tree().root.size = Vector2i(1280, 720)
		process_mode = Node.PROCESS_MODE_ALWAYS


func _process(_dt: float) -> void:
	if world == null or _rec or _replay or _started:
		return
	if get_tree().root.find_child("Hud", true, false) == null or world.camera == null:
		return
	if world.human == null or world.human.ship == null or not is_instance_valid(world.human.ship) or not world.human.ship.alive:
		return
	_started = true
	_run_all()


func _run_all() -> void:
	for _i in 5:
		await get_tree().process_frame
	_hud = get_tree().root.find_child("Hud", true, false) as Hud
	world.set_physics_process(false)
	Events.credits_earned.connect(func(p: RefCounted, a: float, r: String) -> void: _paid.append([p, a, r]))
	Events.toast.connect(func(t: String) -> void: _toasts.append(t))
	_switches(true)
	for c: Array in [["w1_allowed", _w1], ["w2_ticks", _w2], ["w3_craft", _w3], ["w4_lies", _w4], ["w5_pay", _w5], ["w6_streak", _w6],
			["w7_screens", _w7], ["w8_seventh", _w8], ["w9_match_over", _w9], ["w10_computer", _w10], ["w12_wing", _w12], ["w13_run_kept", _w13],
			["w14_one_team", _w14], ["w15_no_model", _w15], ["w16_cost", _w16], ["w17_view", _w17], ["w18_deputy", _w18], ["w19_not_a_death", _w19], ["w20_words", _w20],
			["w21_help_key", _w21], ["w22_no_key_line", _w22], ["w23_wreck_filed", _w23], ["w24_paused_seconds", _w24]]:
		_reset()
		# (A case that waits for frames answers later.)
		_case(c[0], await (c[1] as Callable).call())
	_done(23)


func _done(want: int) -> void:
	if checks != want:
		failures += 1
		print("wreck1_check: FAIL count: %d cases ran, want %d" % [checks, want])
	print("wreck1_check: %d checks, %d failures" % [checks, failures])
	if failures == 0:
		print("wreck1_check: 0 failures")
	get_tree().quit()


func _case(case_name: String, what: Variant) -> void:
	checks += 1
	if what is String and what == "":
		print("wreck1_check: PASS %s" % case_name)
	else:
		failures += 1
		print("wreck1_check: FAIL %s: %s" % [case_name, str(what)])


# --- helpers -----------------------------------------------------------------------

func _switches(on: bool) -> void:
	Game.variants["damage_model"] = "on"
	Game.variants[SWITCH] = "on" if on else "off"


func _eq(label: String, got: Variant, want: Variant) -> String:
	return "" if str(got) == str(want) else " %s is %s, want %s;" % [label, str(got), str(want)]


func _near(label: String, got: float, want: float, tol: float = 0.02) -> String:
	return "" if absf(got - want) <= tol else " %s is %.2f, want %.2f;" % [label, got, want]


func _h() -> int:
	return world.human_team


func _e() -> int:
	return 1 - world.human_team


func _run(n: int) -> void:
	for i in n:
		world._physics_process(DT)


func _wrecks() -> Array:
	var w: Variant = world.get("wrecks")
	return [] if w == null else w


func _leaving() -> int:
	var w: Variant = world.get("leaving")
	return 0 if w == null else w.size()


func _int(s: Object, key: String) -> int:
	var v: Variant = s.get(key)
	return 0 if v == null else int(v)


## Take every ship, wreck and made pilot away again.
func _reset() -> void:
	_switches(true)
	world.winner = -1
	for g: Ship in _wrecks().duplicate():
		_wrecks().erase(g)
		g.queue_free()
	if world.get("leaving") != null:
		world.set("leaving", PackedInt32Array())
	for s: Ship in world.ships.duplicate():
		if s.profile == world.human:
			world.try_dock(s, true)
		if s.alive:
			world.combat.kill_silently(s)
	for p: PilotProfile in _made:
		world.profiles.erase(p)
		world.pilot_ai.erase(p)
	_made.clear()
	world.squads.clear()
	for p: PilotProfile in world.profiles.duplicate():
		if Squads.is_crew(p):
			world.profiles.erase(p)
			world.pilot_ai.erase(p)
	var h := world.human
	h.state = "docked"
	h.ship = null
	h.streak = 0
	_paid.clear()
	_toasts.clear()
	world.registry.rebuild_hashes()


func _place(s: Ship, at: Vector2) -> void:
	s.global_position = at
	s.rotation = 0.0
	s.velocity = Vector2.ZERO
	world.registry.rebuild_hashes()


## The human in a new ship of hull `hid`.
func _fly(hid: String, at: Vector2 = Vector2.INF) -> Ship:
	var h := world.human
	if h.ship != null and is_instance_valid(h.ship) and h.ship.alive:
		world.try_dock(h.ship, true)
	h.state = "docked"
	h.hull_id = hid
	h.modules.clear()
	var s := world.launch(h)
	_place(s, _home if at == Vector2.INF else at)
	return s


## A computer-side pilot's ship: no controller, or with `brain` a real PilotAI.
func _ship(hid: String, team: int, at: Vector2, brain: bool = false, crew: bool = false, role: String = "") -> Ship:
	_n += 1
	var p := PilotProfile.new("Test%d" % _n, team, 30 + _n, false)
	p.hull_id = hid
	p.is_crew = crew
	if role != "":
		p.role = role
	world.profiles.append(p)
	_made.append(p)
	if brain:
		world.pilot_ai[p] = PilotAI.new(world, p)
	var s := world.launch(p)
	if not brain:
		s.controller = null
	_place(s, at)
	return s


## A pilot who only shoots (no ship).
func _pilot(team: int) -> PilotProfile:
	_n += 1
	var p := PilotProfile.new("Gun%d" % _n, team, 30 + _n, false)
	world.profiles.append(p)
	_made.append(p)
	return p


## One entry in `s`'s damage log: `who` did `amount` now.
func _log(s: Ship, who: PilotProfile, amount: float) -> void:
	var d := DamageInfo.new()
	d.source_uid = 900000 + who.slot
	d.source_profile = who
	d.source_team = who.team
	s.log_damage(d, amount)


## A breach in section `sec` of `s` opened by `who`.
func _hole(s: Ship, sec: int, who: PilotProfile) -> void:
	s.armour.a_hp[sec] = 0
	s.air_crew.open_breach(sec, 900000 + who.slot, who)


func _left(s: Ship) -> bool:
	return s.get("wreck") != null and not s.alive


## Make ship `s` leave at once: the press, then the last tick of the wait. Returns the Scout (null if it did not leave).
func _leave(s: Ship) -> Ship:
	var p := s.profile
	s.controls.set("abandon", true)
	_run(1)
	if _int(s, "abandon_at") == 0:
		return null
	s.set("abandon_at", world.tick_count + 1)
	_run(1)
	return p.ship if _left(s) else null


## The wreck `g`'s time is up on the next tick.
func _end_wreck(g: Ship) -> void:
	_set_end(g)
	_run(1)


func _set_end(g: Ship) -> void:
	var w: Variant = g.get("wreck")
	if w != null:
		w.set("end_tick", world.tick_count + 1)


## What `who` was paid for `reason` since the last _paid.clear().
func _sum(who: PilotProfile, reason: String) -> float:
	var t := 0.0
	for e: Array in _paid:
		if e[0] == who and e[2] == reason:
			t += float(e[1])
	return t


func _kill_pay() -> int:
	return _paid.filter(func(e: Array) -> bool: return e[2] == "kill" or e[2] == "assist").size()


func _feed() -> Array:
	var out: Array = []
	for c in _hud.feed.get_children():
		out.append(str(c.get_meta("text")) if c.has_meta("text") else str(c.get("text")))
	return out


func _blow(who: PilotProfile, at: Vector2) -> DamageInfo:
	var d := DamageInfo.new()
	d.source_uid = 900000 + who.slot
	d.source_profile = who
	d.source_team = who.team
	d.source_is_pilot = true
	d.from_pos = at
	return d


func _key(code: int, down: bool) -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode = code
	ev.keycode = code
	ev.pressed = down
	Input.parse_input_event(ev)
	Input.flush_buffered_events()


# --- cases -------------------------------------------------------------------------

func _w1() -> String:
	var out := ""
	for hid: String in BIG:
		var s := _ship(hid, _e(), _home)
		out += _eq(hid, s.get("can_abandon"), true)
		world.combat.kill_silently(s)
	for hid: String in SMALL:
		var s := _ship(hid, _e(), _home)
		out += _eq(hid, s.get("can_abandon") == true, false)
		world.combat.kill_silently(s)
	var b := _ship("destroyer", _e(), _home, false, true)
	out += _eq("bought", b.get("can_abandon"), false)
	_fly("destroyer")
	out += _eq("J action", InputMap.has_action("abandon"), true)
	if InputMap.has_action("abandon"):
		out += _eq("key", (InputMap.action_get_events("abandon")[0] as InputEventKey).physical_keycode, KEY_J)
	return out


## Press J on a new human Destroyer and run to one tick short of the leaving.
func _armed() -> Ship:
	_reset()
	var s := _fly("destroyer")
	world.speed.tap("abandon")
	_run(1)
	_run(179)
	return s


func _w2() -> String:
	var s := _armed()
	var p := world.human
	var out := _eq("aboard at 179", [s.alive, p.ship == s], [true, true])
	out += _eq("the press words", _toasts.has("Abandoning ship in 3 s. J again: stay aboard."), true)
	_run(1)
	out += _eq("gone at 180", [s.alive, p.ship != s, _wrecks().size()], [false, true, 1])
	out += _eq("the done words", _toasts.has("You are in the escape Scout. Fly home and dock."), true)
	# A second press on the 180th tick.
	s = _armed()
	world.speed.tap("abandon")
	_run(1)
	out += _eq("second press", [s.alive, _leaving(), _wrecks().size(), _toasts.has("Staying aboard.")], [true, 0, 0, true])
	_run(5)
	out += _eq("still aboard", s.alive, true)
	# A dock on the 180th tick.
	s = _armed()
	var ms := world.mothership(_h())
	_place(s, ms.global_position + Vector2.from_angle(ms.rotation) * (ms.half_len + 200.0))
	world.speed.tap("dock")
	_run(1)
	out += _eq("dock wins", [world.human.state, _wrecks().size()], ["docked", 0])
	# The last crew drained on the 180th tick.
	s = _armed()
	var deaths := p.deaths
	s.armour.a_hp[0] = 0
	s.air_crew.open_breach(0, -1, null)
	s.air_crew.air = 0
	s.air_crew.set_alive(1)
	_run(1)
	out += _eq("drain wins", [s.alive, p.state, _wrecks().size(), p.deaths - deaths], [false, "dead", 0, 1])
	# A round that kills on the 180th tick.
	s = _armed()
	deaths = p.deaths
	var foe := _ship("fighter", _e(), _home + Vector2(0.0, 3000.0))
	for sec in s.armour.a_hp.size():
		s.armour.a_hp[sec] = 0
		s.air_crew.open_breach(sec, foe.uid, foe.profile)
	s.air_crew.set_alive(2000)
	s.shields.dark = true
	world.projectiles.spawn(s.global_position + Vector2(0.0, -s.radius - 4.0), Vector2(0.0, 3000.0), 2.0, 1000000.0, Rules.W_BOLT, {"pierce": 100}, foe, null)
	_run(1)
	out += _eq("the round wins", [s.alive, p.state, _wrecks().size(), p.deaths - deaths], [false, "dead", 0, 1])
	return out


func _w3() -> String:
	var s := _fly("destroyer")
	var p := world.human
	p.credits = 1000.0
	p.streak = 2
	var deaths := p.deaths
	var strain: float = world.teams[_h()].strain_t
	var foe := _ship("fighter", _e(), _home + Vector2(0.0, 3000.0))
	var turret: Turret = null
	for t: Turret in world.turrets:
		if t.team == _e():
			turret = t
	var drone := world.spawn_repair_drone(foe, _h(), _home + Vector2(300.0, 0.0), 0)
	world.speed.tap("abandon")
	_run(1)
	_run(178)
	_key(KEY_G, true)
	_run(1)
	var torp := world.projectiles.spawn(_home + Vector2(-3000.0, 800.0), Vector2(300.0, 0.0), 20.0, 1.0, Rules.W_TORP, {"homing": 1.0, "torp_hp": 50.0}, foe, s)
	if turret != null:
		turret.target = s
		# (No new pick of its own within this case: only the leaving can make it drop the old ship.)
		turret.think_t = 10.0
	if is_instance_valid(drone):
		drone.target = s
	var at := s.global_position
	var vel := s.velocity
	_run(1)
	var c: Ship = p.ship
	if not _left(s) or c == null or c == s:
		_key(KEY_G, false)
		return "did not leave"
	var out := _eq("flying Scout", [p.state, c.hull_id, c.modules.size(), c.get("escape_craft")], ["flying", "scout", 0, true])
	out += _near("place", c.global_position.distance_to(at), 0.0, 12.0) + _near("speed", c.velocity.distance_to(vel), 0.0, 12.0)
	out += _near("credits", p.credits, 1000.0, 5.0) + _eq("deaths, streak", [p.deaths - deaths, p.streak], [0, 2])
	out += _near("strain", world.teams[_h()].strain_t, strain)
	var angle: float = world.projectiles.vel[torp].angle()
	_run(1)
	var near: Array = world.unit_hash.query(at, 300.0, [])
	out += _eq("old listed", [world.units.has(s), world.ships.has(s), world.by_uid.has(s.uid), near.has(s)], [false, false, false, false])
	out += _eq("Scout listed", [world.units.has(c), world.ships.has(c), world.by_uid.has(c.uid), near.has(c)], [true, true, true, true])
	_run(30)
	out += _eq("turret drops", turret == null or turret.target != s, true)
	out += _eq("drone drops", not is_instance_valid(drone) or drone.target != s, true)
	out += _near("torpedo straight", world.projectiles.vel[torp].angle(), angle, 0.001)
	out += _eq("no ping", [c.special_cd, c.special_t], [0.0, 0.0])
	_key(KEY_G, false)
	return out


func _w4() -> String:
	var out := ""
	for row: Array in [["flak", 1800], ["destroyer", 2700]]:
		var s := _ship(row[0], _e(), _home)
		s.velocity = Vector2(200.0, 0.0)
		var from := s.global_position
		if _leave(s) == null and not _left(s):
			return "did not leave"
		world.combat.kill_silently(s.profile.ship)
		_run(int(row[1]) - 1)
		out += _eq("%s lies at %d" % [row[0], int(row[1]) - 1], _wrecks().has(s), true)
		out += _near("%s drift" % row[0], s.global_position.distance_to(from), 340.0, 10.0)
		_run(1)
		out += _eq("%s gone at %d" % [row[0], row[1]], _wrecks().has(s), false)
	# A rock stops it.
	var i := -1
	for k in world.asteroids.pos.size():
		if world.asteroids.rad[k] > 120.0 and world.asteroids.pos[k].x > 2000.0:
			i = k
			break
	var r := _ship("flak", _e(), _home)
	_place(r, world.asteroids.pos[i] - Vector2(world.asteroids.rad[i] + r.radius + 100.0, 0.0))
	r.controls.set("abandon", true)
	_run(1)
	_place(r, world.asteroids.pos[i] - Vector2(world.asteroids.rad[i] + r.radius + 100.0, 0.0))
	r.velocity = Vector2(200.0, 0.0)
	r.set("abandon_at", world.tick_count + 1)
	_run(1)
	if not _left(r):
		return out + " rock: did not leave"
	var start := r.global_position
	_run(600)
	out += _eq("rock stops", [(r.get("wreck") as Object).get("drift"), r.global_position.distance_to(start) < 150.0], [Vector2.ZERO, true])
	# Our last eye gone: hidden. Left with the icons on: drawn.
	_reset()
	var spot := _home
	var eye := _ship("scout", _h(), spot + Vector2(0.0, 500.0))
	var v := _ship("flak", _e(), spot)
	(v.get_node("Visual") as CanvasItem).visible = false
	_leave(v)
	if not _left(v):
		return out + " eye: did not leave"
	world.combat.kill_silently(v.profile.ship)
	_run(30)
	out += _eq("seen", v.visible, true) + _eq("drawn", (v.get_node("Visual") as CanvasItem).visible, true)
	world.combat.kill_silently(eye)
	_run(30)
	out += _eq("eye gone", [world.vision.is_visible(_h(), v.global_position), v.visible], [false, false])
	return out


## A Destroyer of the enemy, and pilots A, B and C of the human's team.
func _scene() -> Array:
	_reset()
	var v := _ship("destroyer", _e(), _home)
	return [v, _pilot(_h()), _pilot(_h()), _pilot(_h())]


## Leave, end the wreck and say what A, B and C and the last of `more` got, against `want`.
func _paid_out(label: String, v: Ship, who: Array, want: Array) -> String:
	_paid.clear()
	if _leave(v) == null:
		return " %s: did not leave;" % label
	var early := _kill_pay()
	var vp := v.profile
	if label == "left":
		world.profiles.erase(who[0])
	_end_wreck(v)
	var out := _eq(label + " nothing before the end", early, 0)
	for i in want.size():
		var p: PilotProfile = who[i]
		out += _near("%s pilot %d" % [label, i], _sum(p, "kill") + _sum(p, "assist"), float(want[i]))
	out += _eq(label + " victim", [vp.deaths, _wrecks().size()], [0, 0])
	return out


func _w5() -> String:
	var t := _scene()
	var v: Ship = t[0]
	_log(v, t[1], 60.0)
	_log(v, t[2], 40.0)
	_paid.clear()
	if _leave(v) == null:
		return "did not leave"
	_log(v, t[3], 500.0)
	var out := _eq("nothing before the end", _kill_pay(), 0)
	_end_wreck(v)
	out += _near("A", _sum(t[1], "kill"), 242.67) + _near("B", _sum(t[2], "assist"), 121.33) + _near("C", _sum(t[3], "kill") + _sum(t[3], "assist"), 0.0)
	out += _eq("A's kill", (t[1] as PilotProfile).kills, 1)
	t = _scene()
	v = t[0]
	_hole(v, 0, t[2])
	_log(v, t[1], 60.0)
	_log(v, t[2], 40.0)
	out += _paid_out("breach by B", v, [t[1], t[2]], [242.67, 121.33])
	t = _scene()
	v = t[0]
	_hole(v, 0, t[2])
	world.time += 60.0
	_log(v, t[1], 60.0)
	out += _paid_out("old breach", v, [t[1], t[2]], [242.67, 121.33])
	t = _scene()
	v = t[0]
	_hole(v, 0, t[1])
	world.time += 60.0
	out += _paid_out("no hit", v, [t[1]], [364.0])
	t = _scene()
	v = t[0]
	var kills: int = world.teams[_h()].kills
	out += _paid_out("untouched", v, [t[1]], [0.0])
	out += _eq("no kill", world.teams[_h()].kills, kills)
	t = _scene()
	v = t[0]
	_log(v, t[1], 60.0)
	_log(v, t[2], 40.0)
	out += _paid_out("left", v, [t[1], t[2]], [0.0, 364.0])
	return out


func _w6() -> String:
	var t := _scene()
	var v: Ship = t[0]
	var a: PilotProfile = t[1]
	var vp := v.profile
	vp.streak = 4
	vp.kill_times.assign([0.0, 0.0, 0.0, 0.0])
	vp.inventory[0] = {"id": "chair_eject", "count": 1}
	vp.set("_gear_dirty", true)
	var worth := v.bounty_value()
	_log(v, a, 50.0)
	# The bounties rule (on by default) keeps the streak's price as a score; 400 points pay 300, half of it to a team behind.
	var bounties: Object = world.features.get("bounties")
	if bounties != null:
		bounties.get("score")[vp] = 400.0
	var streak_pay := 150.0
	if bounties != null:
		streak_pay = 150.0 if bounties.get("director").is_behind(vp.team) else 300.0
	_paid.clear()
	var c := _leave(v)
	if c == null:
		return "did not leave"
	vp.inventory[1] = {"id": "chair_eject", "count": 1}
	vp.set("_gear_dirty", true)
	_set_end(v)
	var before := vp.credits
	_run(1)
	var out := _near("wreck pay", _sum(a, "kill"), 100.0 + worth * 0.12)
	out += _near("insurance once", vp.credits - before, worth * 0.3, 2.0)
	out += _eq("streak and deaths", [vp.streak, vp.deaths], [4, 0])
	_paid.clear()
	world.combat.kill(c, _blow(a, c.global_position))
	out += _near("Scout pay", _sum(a, "kill"), 100.0 + streak_pay)
	out += _eq("Scout is the death", [vp.deaths, vp.streak], [1, 0])
	return out


func _w7() -> String:
	var s := _fly("destroyer")
	var p := world.human
	var recap: DeathRecap = _hud.death_card.recap
	recap.reset()
	_hud.death_card.cause = ""
	for c in _hud.feed.get_children():
		_hud.feed.remove_child(c)
		c.queue_free()
	var a := _ship("fighter", _e(), _home + Vector2(0.0, 3000.0))
	var b := _pilot(_e())
	world.combat.apply_damage(s, DamageInfo.from_unit(a, 40.0, Rules.W_BOLT, a.global_position))
	var out := _eq("the hit is logged", recap.entries.size() > 0, true)
	var c := _leave(s)
	if c == null:
		return "did not leave"
	out += _eq("after the eject", [recap.frozen, recap.entries.size(), _hud.death_card.cause, _hud.death_card.wanted()], [false, 0, "", false])
	var line := _feed().filter(func(t: String) -> bool: return t.contains("abandoned a Destroyer"))
	out += _eq("eject line", line.size(), 1)
	var scout_at := c.global_position
	_end_wreck(s)
	var lines := _feed().filter(func(t: String) -> bool: return t.contains(p.callsign))
	out += _eq("wreck line", lines.filter(func(t: String) -> bool: return t.contains("(Destroyer) · wreck")).size(), 1)
	out += _eq("two lines", lines.size(), 2)
	out += _eq("after the end", [recap.frozen, _hud.death_card.cause, c.alive], [false, "", true])
	world.combat.kill(c, _blow(b, scout_at))
	out += _eq("the Scout's card", [recap.frozen, recap.entries.filter(func(e: Dictionary) -> bool: return int(e["uid"]) == a.uid).size()], [true, 0])
	# A hull whose name begins with a vowel takes "an".
	var ion := _ship("ion", _e(), _home + Vector2(0.0, 6000.0))
	if _leave(ion) == null:
		return out + " the frigate did not leave"
	out += _eq("an Ion Frigate", _feed().filter(func(t: String) -> bool: return t.contains("abandoned an Ion Frigate")).size(), 1)
	return out


func _w8() -> String:
	var all: Array = []
	var a := _pilot(_h())
	for i in 6:
		var v := _ship("flak", _e(), _home + Vector2(0.0, 400.0 * i))
		if i == 0:
			_log(v, a, 50.0)
		if _leave(v) == null:
			return "ship %d did not leave" % i
		world.combat.kill_silently(v.profile.ship)
		all.append(v)
	var out := _eq("six lie", _wrecks().size(), 6)
	_paid.clear()
	var last := _ship("flak", _e(), _home + Vector2(0.0, 2800.0))
	_leave(last)
	out += _eq("still six, oldest gone", [_wrecks().size(), _wrecks().has(all[0]), _wrecks().has(last)], [6, false, true])
	out += _eq("oldest paid", _sum(a, "kill") > 0.0, true)
	return out


func _w9() -> String:
	var a := _pilot(_h())
	var two: Array = []
	for i in 2:
		var v := _ship("flak", _e(), _home + Vector2(0.0, 500.0 * i))
		_log(v, a, 50.0)
		if _leave(v) == null:
			return "did not leave"
		two.append(v)
	_paid.clear()
	for g: Ship in two:
		_set_end(g)
	world.winner = _h()
	_run(3)
	var out := _eq("no pay", _kill_pay(), 0) + _eq("still lying", _wrecks().size(), 2)
	world.winner = -1
	return out


## A computer captain's Flak Frigate at `at` with `crew` percent of its crew, hit `ago` seconds ago; does it press within 30 ticks?
## `offline`: a mothership that goes offline once the ship has launched.
func _asks(crew: float, ago: float, at: Vector2, holed: bool = false, air_gone: bool = false, role: String = "", human: bool = false, offline: Mothership = null) -> bool:
	var s := _ship("flak", _e(), at, true, false, role)
	var was := 0.0 if offline == null else offline.failure_t
	if offline != null:
		offline.failure_t = 1000.0
	if human:
		s.profile.is_human = true
	s.air_crew.set_alive(int(s.air_crew.full * crew / 100.0))
	if air_gone:
		s.air_crew.air = 0
	if holed:
		s.armour.a_hp[0] = 0
		s.air_crew.open_breach(0, -1, null)
		s.air_crew.set_alive(int(s.air_crew.full * crew / 100.0))
	s.follow_meter()
	s.last_damage_time = world.time - ago
	var went := false
	for i in 30:
		_run(1)
		went = went or _int(s, "abandon_at") > 0
	s.profile.is_human = false
	if offline != null:
		offline.failure_t = was
	_reset()
	return went


func _w10() -> String:
	var ms := world.mothership(_e())
	var away := (Vector2(MapLayout.CX, MapLayout.CY) - ms.global_position).normalized()
	var far := _home
	var close := ms.global_position + away * (ms.half_len + 500.0)
	var out := _eq("20% under fire", _asks(20.0, 0.0, far), true)
	out += _eq("the Admiral's ship", _asks(20.0, 0.0, far, false, false, "admiral"), true)
	out += _eq("a deputy never", _asks(20.0, 0.0, far, false, false, "", true), false)
	out += _eq("at 60%", _asks(60.0, 0.0, far), false)
	out += _eq("near a working dock", _asks(20.0, 0.0, close), false)
	out += _eq("not hit for 10 s", _asks(20.0, 10.0, far), false)
	out += _eq("airless, sealed", _asks(5.0, 10.0, far, false, true), false)
	out += _eq("airless, holed", _asks(8.0, 10.0, far, true, true), true)
	out += _eq("near an offline dock", _asks(20.0, 0.0, close, false, false, "", false, ms), true)
	# It leaves, flies home, docks and buys.
	var s := _ship("flak", _e(), ms.global_position + away * (ms.half_len + 3500.0), true)
	var p := s.profile
	var brain := s.controller as PilotAI
	p.credits = 20000.0
	s.air_crew.set_alive(s.air_crew.full / 5)
	s.follow_meter()
	s.last_damage_time = world.time
	_run(30)
	_run(180)
	if not _left(s):
		return out + " did not leave"
	out += _eq("flies home", [brain.state, brain.home_reason, brain.recalled], ["home", "escape", true])
	var docked := false
	var bought := false
	for i in 3600:
		_run(1)
		docked = docked or p.state == "docked"
		if docked and p.state == "flying" and p.hull_id != "scout":
			bought = true
			break
	out += _eq("docks, buys", [docked, bought], [true, true])
	# The computer Admiral's field does not send the escape Scout back out.
	var f := AdmiralField.new(world, _e())
	var boss := _pilot(_e())
	var b := PilotAI.new(world, boss)
	b.recalled = true
	b.home_reason = "escape"
	b.state = "home"
	f.profile = boss
	f.brain = b
	f.on_trip = true
	f.trip = {"start": world.time, "reasons": []}
	f._while_flying("defend", world.time, false)
	out += _eq("the Admiral's Scout still goes home", [b.recalled, b.state], [true, "home"])
	# Nor does it take its own left ship for a lost pilot.
	var chief := _ship("destroyer", _e(), far, false, false, "admiral")
	var react := AdmiralReactions.new(world, _e(), null, null)
	var from := world.events_rts.next_index(_e())
	if _leave(chief) == null:
		return out + " the Admiral's ship did not leave"
	for rec: Dictionary in world.events_rts.read_from(_e(), from):
		react._see(rec)
	var seen := react.stats()
	out += _eq("the Admiral's own", [seen.get("seen_admiral_lost", 0), seen.get("seen_pilot_lost", 0)], [1, 0])
	# The wreck's end files no second record.
	var uid := chief.uid
	_end_wreck(chief)
	var lost := world.events_rts.read_from(_e(), from).filter(func(r: Dictionary) -> bool: return str(r.get("kind")) == "ship_lost" and int(r.get("uid", -1)) == uid)
	out += _eq("one ship_lost record", lost.size(), 1)
	return out


func _w12() -> String:
	var h := world.human
	Squads.make_wing(world, h, PackedStringArray(["scout", "fighter"]))
	var ms := world.mothership(_h())
	var s := _fly("destroyer", ms.global_position + Vector2(9000.0, 0.0))
	var wing: Array = world.ships.filter(func(u: Ship) -> bool: return Squads.is_crew(u.profile))
	if wing.size() != 2:
		return "the wing has %d ships" % wing.size()
	var home: PilotProfile = (wing[0] as Ship).profile
	world.try_dock(wing[0], true)
	var follower: Ship = wing[1]
	var c := _leave(s)
	if c == null:
		return "did not leave"
	var out := _eq("docked stays", home.state, "docked")
	var rec := Squads.record_of(world, follower.profile)
	out += _eq("the wing follows the Scout", rec != null and rec.leader_uid == c.uid, true)
	_place(c, ms.global_position + Vector2(1500.0, 0.0))
	for i in 200:
		_run(1)
		c.global_position = ms.global_position + Vector2(1500.0, 0.0)
	out += _eq("inside 3,000 it stays docked", home.state, "docked")
	return out


func _w13() -> String:
	var v := _ship("destroyer", _e(), _home, true)
	var p := v.profile
	var brain := v.controller as PilotAI
	v.controller = null
	var c := _leave(v)
	if c == null:
		return "did not leave"
	world.combat.kill_silently(c)
	p.state = "docked"
	p.ship = null
	p.hull_id = "bomber"
	var n := world.launch(p)
	n.controller = null
	_place(n, _home + Vector2(0.0, 600.0))
	brain.run.phase = PilotRun.COMMIT
	brain.run._start_run = n.run_mount.run
	brain.run._start_serial = n.run_mount.run.serial
	brain.run._settled = false
	_end_wreck(v)
	var out := _eq("the wreck is gone", _wrecks().size(), 0)
	out += _eq("run kept", [brain.run.phase, brain.run._start_run != null], [PilotRun.COMMIT, true])
	return out


func _w14() -> String:
	var had_given := Game.team_variants_given
	var had: Dictionary = (Game.team_variants[_e()] as Dictionary).duplicate()
	_switches(false)
	Game.team_variants[_e()] = {SWITCH: "on"}
	Game.team_variants_given = true
	var mine := _fly("destroyer")
	var theirs := _ship("destroyer", _e(), _home + Vector2(0.0, 800.0))
	var out := _eq("team on", theirs.get("can_abandon"), true) + _eq("team off", mine.get("can_abandon"), false)
	_toasts.clear()
	mine.controls.set("abandon", true)
	_run(1)
	out += _eq("J does nothing", [_leaving(), _toasts.size()], [0, 0])
	Game.team_variants[_e()] = had
	Game.team_variants_given = had_given
	return out


## Control: without the damage model nothing can leave.
func _w15() -> String:
	Game.variants["damage_model"] = "off"
	var s := _fly("destroyer")
	s.controls.set("abandon", true)
	_run(200)
	var out := _eq("no escape craft", [s.get("can_abandon") == true, s.alive, _wrecks().size()], [false, true, 0])
	_switches(true)
	return out


func _w16() -> String:
	for i in 6:
		var v := _ship("flak", _e(), _home + Vector2(0.0, 400.0 * i))
		v.velocity = Vector2(60.0, 0.0)
		if _leave(v) == null:
			return "did not leave"
		world.combat.kill_silently(v.profile.ship)
	var sw: GDScript = load(WRECK_PATH)
	var was := world.tick_count
	var total := 0
	for i in 600:
		world.tick_count += 1
		var t0 := Time.get_ticks_usec()
		sw.call("tick", world)
		total += Time.get_ticks_usec() - t0
	world.tick_count = was
	var mean := float(total) / 600.0
	print("wreck1_check: INFO w16 mean of tick() with %d wrecks: %.2f us" % [_wrecks().size(), mean])
	return _eq("six lie", _wrecks().size(), 6) + ("" if mean < 20.0 else " mean %.2f us" % mean)


## Opening the command view stays aboard, and J there does nothing.
func _w17() -> String:
	var s := _fly("destroyer")
	world.speed.tap("abandon")
	_run(1)
	var out := _eq("counting", _int(s, "abandon_at") > 0, true)
	world.view_open = true
	_run(1)
	out += _eq("the view stays aboard", [_int(s, "abandon_at"), _leaving()], [0, 0])
	world.speed.tap("abandon")
	_run(2)
	out += _eq("J in the view", [_int(s, "abandon_at"), _leaving()], [0, 0])
	world.view_open = false
	return out


## A deputy that takes over an escape Scout flies it home.
func _w18() -> String:
	var s := _ship("destroyer", _e(), _home)
	var p := s.profile
	if _leave(s) == null:
		return "did not leave"
	var had := world.orders.deputy
	var dep := Deputy.new(world, _e())
	dep.away = true
	world.orders.deputy = dep
	var f := AdmiralField.new(world, _e())
	f.profile = p
	f.brain = null
	f.enabled = true
	f.deputy_seat = true
	var b := f.take_over(world.teams[_e()] as TeamState)
	var out := _eq("taken over", b != null, true)
	if b != null:
		out += _eq("flies home", [b.recalled, b.home_reason, b.state], [true, "escape", "home"])
	world.orders.deputy = had
	return out


## An ace's wreck loses the ace's frame, and what notes a pilot's death passes over a wreck.
func _w19() -> String:
	var s := _ship("destroyer", _e(), _home)
	var p := s.profile
	s.ace_t = 10.0
	if _leave(s) == null:
		return "did not leave"
	var out := _eq("no ace frame", s.ace_t, 0.0)
	var mutiny := MutinyFeature.new()
	mutiny.world = world
	mutiny._on_killed(s, null)
	out += _eq("mutiny counts no loss", (mutiny.deaths[s.team] as Array).size(), 0)
	mutiny.free()
	var back := BuybackFeature.new()
	back._on_unit_killed(s, null)
	out += _eq("buyback keeps no price", back.lost_value.has(p), false)
	p.taken_at = world.time
	var was := p.taken_at
	_end_wreck(s)
	out += _eq("the Scout's wait is kept", p.taken_at, was)
	return out


## The low-crew warnings of a ship with an escape Scout name the key.
func _w20() -> String:
	var s := _fly("destroyer")
	var now := LifeWatch.sample(s)
	var out := ""
	for key: String in ["low", "low_drain"]:
		out += _eq(key, LifeWatch.words(key, now).ends_with(" J: abandon ship."), true)
	out += _eq("not the breach line", LifeWatch.words("sealed", now).contains("abandon"), false)
	_switches(false)
	s = _fly("destroyer")
	out += _eq("switch off", LifeWatch.words("low", LifeWatch.sample(s)).contains("abandon"), false)
	_switches(true)
	return out


## The help panel's "Abandon ship" entry names the live key of the action "abandon", here moved to K.
func _w21() -> String:
	var was: Array = InputMap.action_get_events("abandon")
	var k := InputEventKey.new()
	k.physical_keycode = KEY_K
	InputMap.action_erase_events("abandon")
	InputMap.action_add_event("abandon", k)
	_hud._toggle_help()
	_hud.help._show("Flying")
	var said := ""
	for l: Node in _hud.help.find_children("*", "Label", true, false):
		if (l as Label).text.contains("escape Scout"):
			said = (l as Label).text
	_hud._toggle_help()
	InputMap.action_erase_events("abandon")
	for ev: InputEvent in was:
		InputMap.action_add_event("abandon", ev)
	return _eq("names K", said.contains("Press K:"), true)


## The key is not named while J would do something else: during the count (stay aboard) and in the Admiral's command view.
func _w22() -> String:
	var s := _fly("destroyer")
	var line := func() -> bool: return LifeWatch.words("low", LifeWatch.sample(s)).contains("abandon ship")
	var out := _eq("aboard", line.call(), true)
	world.speed.tap("abandon")
	_run(1)
	out += _eq("counting", _int(s, "abandon_at") > 0, true)
	out += _eq("during the count", line.call(), false)
	world.speed.tap("abandon")
	_run(1)
	out += _eq("stayed aboard", [_int(s, "abandon_at"), line.call()], [0, true])
	world.view_open = true
	out += _eq("in the command view", line.call(), false)
	world.view_open = false
	return out


## The match record files the end of a wreck as "wreck", with the ship's worth, not as its captain's death.
func _w23() -> String:
	var ser := MatchSeries.new()
	ser.setup(world)
	ser.set("_started", true)
	var s := _ship("destroyer", _e(), _home)
	var p := s.profile
	# (A pilot's seat: from slot Squads.CREW_SLOT_YARD on a ship reads as bought, and the record leaves it out.)
	p.slot = 9
	# A share of the ship, so that the end has a killer.
	_log(s, _pilot(_h()), 50.0)
	var out := "did not leave"
	if _leave(s) != null:
		var worth := roundi(s.bounty_value())
		_end_wreck(s)
		var rows := ser.events.filter(func(e: Dictionary) -> bool: return e["k"] == "ship" and e["victim"] == p.callsign)
		out = _eq("one line", rows.size(), 1)
		if rows.size() == 1:
			out += _eq("filed as", rows[0]["cause"], "wreck") + _eq("worth", rows[0]["lost"], worth)
	ser.free()
	return out


## In a paused match the camera asks a wreck for a new picture when the zoom changes, so its seconds keep their size.
func _w24() -> String:
	# (The case's own eye: a wreck the player's side does not see draws nothing.)
	_ship("scout", _h(), _home + Vector2(0.0, 500.0))
	var s := _ship("destroyer", _e(), _home)
	if _leave(s) == null:
		return "did not leave"
	_run(30)
	var vis := s.get_node_or_null("Visual") as CanvasItem
	if vis == null or not vis.is_visible_in_tree():
		return "no picture in sight"
	var drawn := [0]
	var count := func() -> void: drawn[0] += 1
	get_tree().paused = true
	for _i in 3:
		await get_tree().process_frame
	vis.draw.connect(count)
	var was := world.camera.zoom
	world.camera.zoom = was * 0.5
	for _i in 3:
		await get_tree().process_frame
	vis.draw.disconnect(count)
	world.camera.zoom = was
	get_tree().paused = false
	return _eq("asked for a new picture", drawn[0] > 0, true)


# --- w11: a recorded run and its replay (two starts) --------------------------------

func _physics_process(_dt: float) -> void:
	if not (_rec or _replay) or world == null or world.phase != "play" or checks > 0:
		return
	var t := world.tick_count
	var h := world.human
	if t == REC_LAUNCH:
		if h.ship != null and is_instance_valid(h.ship) and h.ship.alive:
			world.try_dock(h.ship, true)
		h.state = "docked"
		h.hull_id = "destroyer"
		h.modules.clear()
		_place(world.launch(h), _home)
	# An enemy has a share of the Destroyer, and the wreck's time is cut short, so the end and the pay are replayed too.
	if t == REC_PRESS - 10 and h.ship != null:
		_foe = _pilot(_e())
		_log(h.ship, _foe, 50.0)
	if t == REC_END - 60:
		for g: Ship in _wrecks():
			_set_end(g)
	if _rec and t == REC_PRESS:
		world.speed.tap("abandon")
	_fp.append("%d %s" % [t, OrderLog.fingerprint(world)])
	_lay = _lay or not _wrecks().is_empty()
	if t >= REC_END:
		_w11_end()


## The recording's wreck has exploded and its killer was paid.
func _ended() -> String:
	return _eq("the wreck ended and paid", [_wrecks().size(), _foe != null and _foe.kills == 1], [0, true])


func _w11_end() -> void:
	var path := str(Game.opt("recordings-dir", "")) if _rec else str(Game.opt("replay", "")).get_base_dir()
	var file := path.path_join("wreck1_fp.txt")
	if _rec:
		var f := FileAccess.open(file, FileAccess.WRITE)
		f.store_string("\n".join(_fp))
		f.close()
		_case("w11_recorded", _eq("a wreck lay", _lay, true) + _ended())
	else:
		var was := FileAccess.get_file_as_string(file).split("\n")
		var first := ""
		# (From tick 1: the recorded run's ship is launched before the first tick, a replay's inside it.)
		for i in range(1, mini(was.size(), _fp.size())):
			if was[i] != _fp[i]:
				first = "%s / %s" % [was[i], _fp[i]]
				break
		var recorded := OrderLog.read(str(Game.opt("replay", "")))
		var pressed := 0
		for c: Array in recorded["controls"]:
			if int(HumanLines.parse_controls(c[2]).get("flags", 0)) & 128 != 0:
				pressed += 1
		var old := ShipControls.new()
		HumanLines.apply_controls(HumanLines.parse_controls("10 20 = 1 0 66 -1 -1"), old)
		var out := _eq("a wreck lay", _lay, true) + _eq("flag 128 lines", pressed, 1) + _ended()
		out += _eq("same fingerprints", [first, _fp.size() > 300 and was.size() == _fp.size()], ["", true])
		out += _eq("an old line", [old.fire, old.assist, old.dock, old.get("abandon") == true], [true, true, false, false])
		_case("w11_replayed", out)
	_done(1)
