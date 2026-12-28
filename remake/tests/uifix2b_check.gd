extends Node
## WHAT THIS IS: the check of the screens' numbers and small signs: the target card's strip and hull bar (c), the death card's
## seconds (d), the PAUSED word in the top bar (p), the Vent button (q), the Admiral's income (i), the fleet card's hull (h), the
## colour of a refused order (o) and the repair bay's circle (r).
## HOW IT WORKS: it waits for the HUD (and, for the Admiral, the command view) and runs the cases of the seat once: the pilot's
## are c, d, p, q; the Admiral's are i, h, o, r, p. Each case builds its own state and puts back what it changes. Functions the
## repairs add are looked up by name, so it also runs (and says FAIL) on a game without them. Each group prints one REACHED line
## with numbers read from the match. Times in the cases are match time (--fixed-fps 60); only the guard is real time.
## HOW TO RUN IT, once for each seat: godot --headless --path remake --fixed-fps 60 -- --auto --force-hud --seed=7
##   --test=uifix2b_check, with --role=pilot, or with --role=admiral --bot=input --no-pilots --no-admiral-ai.
## OUTPUT: "FAIL <id> <what>" and "REACHED <group>" lines, last "uifix2b_check: N checks, K failures".
## WHO USES IT: main.gd loads it (--test=uifix2b_check).

## How many cases the pilot's seat makes.
const EXPECTED_PILOT := 10
## How many cases the Admiral's seat makes.
const EXPECTED_ADMIRAL := 11
## The real-time guard (milliseconds).
const TIMEOUT_MS := 300000
## The script whose ring strength the r cases read.
const OVERLAY_DRAW := "res://scripts/ui/command_overlay_draw.gd"

## The running match (set by setup()).
var world: World
## The HUD, once found.
var hud: Hud
## How many cases were made.
var checks := 0
## How many cases failed.
var fails := 0
## Frames seen since the HUD was ready.
var _ready_frames := 0
## True once the cases have started.
var _started := false
## The real time setup() ran at (milliseconds).
var _start_ms := 0


## main.gd calls this once, right after the World is built. Stop the minion waves and set the window size.
func setup(w: World) -> void:
	world = w
	process_mode = Node.PROCESS_MODE_ALWAYS
	world.minion_director.next_wave = INF
	get_tree().root.size = Vector2i(1280, 720)
	_start_ms = Time.get_ticks_msec()


## Guard the real time; wait for the HUD and 10 more frames, run the cases of the seat once, print the count and quit.
func _process(_dt: float) -> void:
	if world == null:
		return
	if Time.get_ticks_msec() - _start_ms > TIMEOUT_MS:
		print("uifix2b_check: FAIL timeout")
		get_tree().quit()
		return
	if _started:
		return
	if hud == null:
		hud = get_tree().root.find_child("Hud", true, false) as Hud
	if hud == null or world.phase != "play" or not _seat_ready():
		return
	_ready_frames += 1
	if _ready_frames < 10:
		return
	_started = true
	print("uifix2b_check: seat %s" % world.human_role)
	var want := EXPECTED_PILOT
	if world.human_role == "admiral":
		want = EXPECTED_ADMIRAL
		_income_cases()
		_army_cases()
		_order_cases()
		_bay_cases()
		_strip_pause_case()
	else:
		_card_cases()
		_recap_cases()
		_pause_word_cases()
		_vent_cases()
	if checks != want:
		fails += 1
		print("uifix2b_check: FAIL count: %d cases ran, %d wanted" % [checks, want])
	print("uifix2b_check: %d checks, %d failures" % [checks, fails])
	get_tree().quit()


## Is the seat ready: the Admiral's command view, or the pilot's flying ship?
func _seat_ready() -> bool:
	if world.human_role == "admiral":
		return hud.command_view != null
	return world.human != null and world.human.state == "flying" and world.human.ship != null


## Count one case; print a FAIL line with `what` (it starts with the case's id) when `ok` is false.
func _expect(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		fails += 1
		print("uifix2b_check: FAIL " + what)


## The other team's mothership.
func _enemy_mothership() -> Mothership:
	var other := Rules.CINDER if world.human_team == Rules.HALCYON else Rules.HALCYON
	return world.mothership(other)


## The words of the top bar's tag line.
func _tags() -> String:
	return (hud.top_bar.get_node("Row/Middle/Tags") as Label).text


## Set the card's preset to Full and make `target` the pilot's target, seen by the human's team.
func _aim(target: Unit) -> void:
	Game.card_preset = 0
	target.visible_mask |= 1 << world.human_team
	world.human.ship.controls.target_id = target.uid


## c: the strip of the target card goes below the frame's lowest point, and a hull above nothing is never drawn empty.
func _card_cases() -> void:
	var card: TargetCard = null
	for c in hud.get_children():
		if c is TargetCard:
			card = c
	if card == null:
		for id: String in ["c1", "c2", "c3"]:
			_expect(false, id + " the HUD has no target card")
		return
	var ship: Ship = world.human.ship
	var foe := _enemy_mothership()
	var was_preset: int = Game.card_preset
	var was_target: int = ship.controls.target_id
	var was_mask: int = foe.visible_mask
	var was_hull: float = foe.hull
	# c1: the pure sum.
	var want := [[80.0, 0.0, 12.0], [80.0, PI / 4.0, 28.57], [80.0, PI / 2.0, 17.0], [34.0, 0.0, 0.0]]
	var has_drop := card.has_method("strip_drop")
	var ok := has_drop
	var got := ""
	if has_drop:
		for row: Array in want:
			var v := float(card.call("strip_drop", row[0], row[1]))
			ok = ok and absf(v - float(row[2])) <= 0.1
			got += " %.2f" % v
	_expect(ok, "c1 strip_drop:%s" % (got if has_drop else " no method"))
	# c2: the drawn card.
	_aim(foe)
	card._process(0.0)
	var offset: float = card._strip.position.y - card._frame.position.y
	var side: float = card._side
	var rot: float = card._frame.rotation
	var drop := float(card.call("strip_drop", side, rot)) if has_drop else -1.0
	_expect(drop > 0.0 and absf(offset - drop) <= 0.01, "c2 the strip sits strip_drop below the frame (drop %.2f, offset %.2f)" % [drop, offset])
	# c3: a sliver of hull.
	_aim(foe)
	foe.hull = foe.hull_max * 0.5 / 64.0
	card._process(0.0)
	var drawn_hull: float = card._hull
	var bar := float(card.call("hull_bar_w", drawn_hull)) if card.has_method("hull_bar_w") else -1.0
	_expect(drawn_hull > 0.0 and bar >= 1.0, "c3 a sliver of hull is drawn (hull %.4f, bar %.2f px)" % [drawn_hull, bar])
	print("uifix2b_check REACHED c: target uid %d, frame side %.0f, rot %.3f, strip offset %.2f, sliver hull_frac %.5f drawn as %.4f" % [foe.uid, side, rot, offset, foe.hull_frac(), drawn_hull])
	foe.hull = was_hull
	foe.visible_mask = was_mask
	ship.controls.target_id = was_target
	Game.card_preset = was_preset
	card._process(0.0)


## Log hits of 10 damage at each match time of `times` in a new hit log and give its summary, plus "entries"; the match time is
## put back.
func _log_hits(info: DamageInfo, times: Array) -> Dictionary:
	var was_time: float = world.time
	var recap := DeathRecap.new()
	recap.world = world
	for at: float in times:
		world.time = at
		recap._on_damage(world.human.ship, info, 10.0, 0.0)
	var out := recap.summary()
	out["entries"] = recap.entries.size()
	world.time = was_time
	return out


## d: the seconds of the death card run from a hit's first entry, and old damage leaves the window.
func _recap_cases() -> void:
	get_tree().paused = true
	var t: float = world.time
	var ship: Ship = world.human.ship
	var info := DamageInfo.from_unit(_enemy_mothership(), 10.0, Rules.W_BOLT, ship.global_position + Vector2(500.0, 0.0))
	var steady: Array = []
	for i in 6:
		steady.append(t + 0.2 * i)
	var s1 := _log_hits(info, steady)
	_expect(absf(float(s1["span"]) - 1.0) <= 0.05, "d1 six hits in a second span 1.0 s (span %.2f)" % float(s1["span"]))
	var s2 := _log_hits(info, [t, t + 1.0])
	_expect(absf(float(s2["span"]) - 1.0) <= 0.05, "d2 two hits a second apart span 1.0 s (span %.2f)" % float(s2["span"]))
	var long: Array = []
	for i in 100:
		long.append(t + 0.2 * i)
	var s3 := _log_hits(info, long)
	var window := float(Rules.tune("assist_window", Rules.ASSIST_WINDOW))
	var span := float(s3["span"])
	var total := float(s3["total"])
	_expect(span >= 11.5 and span <= window + 0.01 and total < 999.0, "d3 a long fight leaves the window (span %.2f, total %.0f, window %.1f)" % [span, total, window])
	print("uifix2b_check REACHED d: match time %.2f, d1 entries %d span %.2f, d2 entries %d span %.2f, d3 entries %d span %.2f total %.0f" % [t, int(s1["entries"]), float(s1["span"]), int(s2["entries"]), float(s2["span"]), int(s3["entries"]), span, total])
	get_tree().paused = false


## p, the pilot: PAUSED is in the tag line only while a big panel hides the middle message.
func _pause_word_cases() -> void:
	get_tree().paused = true
	hud._close_others(null)
	hud.top_bar.refresh(world)
	var open_tags := _tags()
	var shown: bool = hud.banner.visible
	hud.panels.toggle_help()
	var hidden: bool = not hud.banner.visible
	hud.top_bar.refresh(world)
	var help_tags := _tags()
	hud.panels.toggle_help()
	_expect(not open_tags.contains("PAUSED") and hidden and help_tags.contains("PAUSED"), "p1 PAUSED only under a panel (message hidden %s, tags '%s' then '%s')" % [hidden, open_tags, help_tags])
	get_tree().paused = false
	hud.top_bar.refresh(world)
	var running_tags := _tags()
	_expect(not running_tags.contains("PAUSED"), "p2 no PAUSED while the match runs (tags '%s')" % running_tags)
	print("uifix2b_check REACHED p: message shown %d, hidden under help %d, tag letters %d, %d, %d" % [int(shown), int(hidden), open_tags.length(), help_tags.length(), running_tags.length()])


## q: the Vent button is bright only when a Vent can start: not with no battery recharge.
func _vent_cases() -> void:
	var ship: Ship = world.human.ship
	var status: ShipStatus = hud.status
	var was_value: float = ship.energy.value
	var was_regen: float = ship.energy.regen
	var was_lock: float = ship.overload_left
	var was_venting: bool = ship.venting
	var has := status.has_method("can_vent")
	ship.overload_left = 0.0
	ship.venting = false
	ship.energy.value = ship.energy.max_value * 0.5
	ship.energy.regen = 0.0
	var dry: bool = bool(status.call("can_vent", ship)) if has else false
	_expect(has and not dry, "q1 no Vent without recharge (%s)" % ("can_vent %s" % dry if has else "no method"))
	ship.energy.regen = was_regen
	var fed: bool = bool(status.call("can_vent", ship)) if has else false
	_expect(has and fed and was_regen > 0.0, "q2 a Vent with recharge (%s)" % ("can_vent %s" % fed if has else "no method"))
	print("uifix2b_check REACHED q: energy %.1f of %.1f, load %.2f, saved regen %.1f, can_vent dry %d fed %d" % [ship.energy.value, ship.energy.max_value, ship.energy.load_frac(), was_regen, int(dry), int(fed)])
	ship.energy.value = was_value
	ship.overload_left = was_lock
	ship.venting = was_venting


## Start the strip's income history again from the treasury as it is now.
func _fresh_history(strip: TopStrip, ts: TeamState) -> void:
	strip._earn.clear()
	strip._last_money = -1.0
	strip._sample(ts)


## i: a cancelled build's ore is not income, and ore earned just before a pause is not lost.
func _income_cases() -> void:
	var strip: TopStrip = hud.command_view.strip
	var ts: TeamState = world.teams[world.human_team]
	var money: float = ts.treasury
	_fresh_history(strip, ts)
	var item: Dictionary = ts.production.add_ship("fighter", 1)
	item["started"] = true
	item["paid"] = 500
	ts.production.capacity.reserve(1)
	ts.production.cancel(str(item["id"]))
	var refunded: float = ts.treasury - money
	strip._sample(ts)
	var cancel_gain := float((strip._earn.back() as Array)[1])
	_expect(absf(cancel_gain) <= 0.01, "i1 a refund is not income (sample %.1f)" % cancel_gain)
	ts.treasury = money
	_fresh_history(strip, ts)
	ts.treasury += 300.0
	strip._sample(ts)
	var earned := float((strip._earn.back() as Array)[1])
	_expect(absf(earned - 300.0) <= 0.01, "i2 earned ore is income (sample %.1f)" % earned)
	ts.treasury = money
	_fresh_history(strip, ts)
	ts.treasury += 300.0
	hud.panels.toggle_command_pause()
	hud.panels.end_command_pause()
	var sum := 0.0
	for e: Array in strip._earn:
		sum += float(e[1])
	_expect(absf(sum - 300.0) <= 0.01, "i3 ore earned before a pause is kept (sum %.1f)" % sum)
	print("uifix2b_check REACHED i: match time %.2f, treasury %.0f, refunded %.0f, i1 %.1f, i2 %.1f, i3 sum %.1f in %d samples" % [world.time, money, refunded, cancel_gain, earned, sum, strip._earn.size()])
	ts.treasury = money


## h: a fleet card's hull is the mean of the ships alive, not of the ships bought.
func _army_cases() -> void:
	var ids: Array[int] = [901]
	var picked: Array[int] = []
	var rec := Squad.new()
	rec.id = 901
	rec.hull_id = "fighter"
	var e: Dictionary = hud.command_view.army._entry("group", ids, {901: {"rec": rec, "alive": 1, "max": 3, "hull": 1.0, "sign": "moving"}}, picked, 1)
	var bar := float(e["hull"])
	var line := str(e["lines"][0])
	_expect(absf(bar - 1.0) <= 0.001, "h1 one ship of three at full hull gives a full bar (%.3f)" % bar)
	_expect(line.ends_with("100%"), "h2 the list line says 100%% ('%s')" % line)
	print("uifix2b_check REACHED h: card hull %.3f, list lines %d, count '%s'" % [bar, (e["lines"] as Array).size(), str(e["count"])])


## o: a refused order is said in the danger colour, a carried out one is not.
func _order_cases() -> void:
	var box: HudToast = hud.toast_box
	box.show_text("x", false)
	hud._on_admiral_result(world.human_team, "x", false, "No room")
	var refused: bool = box._danger
	_expect(refused, "o1 a refused order is a danger toast (danger %s)" % refused)
	box.show_text("x", true)
	hud._on_admiral_result(world.human_team, "facility", true, "")
	var done: bool = box._danger
	_expect(not done, "o2 a carried out order is not (danger %s)" % done)
	print("uifix2b_check REACHED o: team %d, danger after refusal %d, after success %d" % [world.human_team, int(refused), int(done)])
	box.show_text("x", false)
	box.visible = false


## The circle strength of a new repair bay in `state`, last hit on the hull `hit_ago` seconds ago; -1 with no such function.
func _bay_alpha(script: Script, has: bool, state: String, hit_ago: float) -> float:
	var bay := RepairBay.new()
	bay.world = world
	bay.state = state
	bay.last_hull_damage_time = world.time - hit_ago
	var out := float(script.call("bay_ring_alpha", bay)) if has else -1.0
	bay.free()
	return out


## r: the map's circle shows only for an anchored bay, fainter while its repairs pause.
func _bay_cases() -> void:
	var script: Script = load(OVERLAY_DRAW)
	var has: bool = script.get_script_method_list().any(func(m: Dictionary) -> bool: return str(m["name"]) == "bay_ring_alpha")
	var flying := _bay_alpha(script, has, "flying", 100.0)
	var anchored := _bay_alpha(script, has, "anchored", 100.0)
	var hurt := _bay_alpha(script, has, "anchored", 0.0)
	_expect(has and absf(flying) <= 0.001, "r1 no circle while the bay flies (%s)" % ("%.2f" % flying if has else "no method"))
	_expect(has and absf(anchored - 0.25) <= 0.001, "r2 the circle of an anchored bay (%s)" % ("%.2f" % anchored if has else "no method"))
	_expect(has and absf(hurt - 0.08) <= 0.001, "r3 fainter while repairs pause (%s)" % ("%.2f" % hurt if has else "no method"))
	print("uifix2b_check REACHED r: match time %.2f, live bays %d, strengths %.2f, %.2f, %.2f" % [world.time, world.bays.size(), flying, anchored, hurt])


## p, the Admiral: in the command pause the strip's clock says it, so the top bar does not.
func _strip_pause_case() -> void:
	var showing: bool = hud.command_view.is_showing()
	hud.panels.toggle_command_pause()
	hud.top_bar.refresh(world)
	var strip_paused: bool = hud.command_view.strip.paused
	var tags := _tags()
	_expect(showing and strip_paused and not tags.contains("PAUSED"), "p3 no PAUSED beside the strip's clock (is_showing %s, strip paused %s, tags '%s')" % [showing, strip_paused, tags])
	print("uifix2b_check REACHED p: is_showing %d, strip paused %d, message shown %d, tag letters %d" % [int(showing), int(strip_paused), int(hud.banner.visible), tags.length()])
	hud.panels.end_command_pause()
