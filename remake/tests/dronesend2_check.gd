extends Node
## WHAT THIS IS: the check of the mining drones that stay: a free drone of a person's team keeps the first field it picks,
## waits at it when it is dry, the Admiral is told once for each dry spell (a row in the alert feed with a short sound), the
## rule "drone_stay" keeps an older recording as it was played, and a computer's team does as before.
##
## HOW IT WORKS: team 0 is made a person's team by hand; waves and computer pilots are off. It names the new things only as
## words ("kept", "drone_wait", "drone_stay"), so it loads on a build without them. Drones are put where a case needs them
## and the ticks run; a dry field is one whose rocks are held at 19 ore. A sound player of the check's own counts the cues
## that start (a headless run makes none). Each case prints "dronesend2_check: PASS <name> (reached N)" or
## "dronesend2_check: FAIL <name>: <what>"; N counts what has to have happened for the case to mean anything, and 0 fails
## it. The last lines are "dronesend2_check: <n> checks, <k> failures" and, only when k is 0, "dronesend2_check: 0
## failures". With --order-log=<file> it runs only p1's recording; with --replay=<file> only p1's playback, which compares
## its printed lines with the ones the recording wrote beside the log (<file>.lines). On Halcyon Trace (the map a launch
## plays when it names none) it runs only the trace case.
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --role=admiral --bot=input --no-pilots --no-jungle --no-admiral-ai
##   --force-hud --seed=7 --map=standard --test=dronesend2_check
## and the same without --map=standard for Halcyon Trace.
##
## WHO USES IT: main.gd loads it for --test=dronesend2_check.

## The window size the screen cases run at.
const WINDOW := Vector2i(1280, 720)
## A screen point no panel covers.
const FREE := Vector2(640.0, 330.0)
## The real-time guard (milliseconds).
const TIMEOUT_MS := 560000
## The sentence Help and the field's box say.
const SENTENCE := "A drone without your order stays at the first field it picks."
## The ticks of the five minutes of c-stays.
const FIVE_MIN := 18000

## The running match (set by setup()).
var world: World
## The HUD.
var hud: Hud
## The Admiral's command view of that HUD.
var view: CommandView
## The check's own sound player.
var sfx: Sfx
## How many checks were made.
var checks := 0
## How many of them failed.
var fails := 0
## When the check started (real milliseconds).
var _t0 := 0
## Team 0's own ore fields and the fields in the middle, in the map's order.
var ours: Array[ResourceNode] = []
## The shared ore fields.
var shared: Array[ResourceNode] = []
## The other team's ore fields.
var theirs: Array[ResourceNode] = []


## main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w
	process_mode = Node.PROCESS_MODE_ALWAYS
	world.minion_director.next_wave = INF
	_t0 = Time.get_ticks_msec()
	_run()


## A real-time guard.
func _process(_dt: float) -> void:
	if world != null and Time.get_ticks_msec() - _t0 > TIMEOUT_MS:
		print("dronesend2_check: FAIL timeout")
		get_tree().quit()


## Pick the mode of this run, run it, print the total and quit.
func _run() -> void:
	await get_tree().physics_frame
	for n: ResourceNode in world.nodes:
		if n.ore.size() == 0:
			continue
		if n.node_kind != "jungle_team":
			shared.append(n)
		elif n.side == 0:
			ours.append(n)
		else:
			theirs.append(n)
	var rec: Variant = Game.opt("order-log")
	var play: Variant = Game.opt("replay")
	if rec != null:
		await _case_p1(str(rec), false)
	elif play != null:
		await _case_p1(str(play), true)
	elif not await _find_view():
		_case("c0", false, 0, "no command view")
	else:
		var fog_was := Game.fog_off
		Game.fog_off = true
		world.teams[0].admiral = "human"
		world.teams[0].admiral_docked = true
		sfx = Sfx.new()
		add_child(sfx)
		sfx.setup(world)
		await _ticks(30)
		if str(Game.opt("map")) == "trace":
			await _case_trace()
			Game.fog_off = fog_was
		else:
			await _case_stays()
			await _case_lost()
			await _case_release()
			await _case_dry_wait()
			await _case_alert()
			await _case_regrow()
			await _case_two_fields()
			await _case_alert_computer()
			await _case_box_and_help()
			await _case_box_tall()
			await _case_release_at_field()
			await _case_computer_picks()
			await _case_rule_off()
			await _case_rule_off_sent()
			Game.fog_off = fog_was
			_case_header()
	print("dronesend2_check: %d checks, %d failures" % [checks, fails])
	if fails == 0:
		print("dronesend2_check: 0 failures")
	get_tree().quit()


# --- helpers ----------------------------------------------------------------------

## Print one PASS or FAIL line for the case `case_name`; `reached` below 1 fails it.
func _case(case_name: String, ok: bool, reached: int, what: String, detail: String = "") -> void:
	checks += 1
	if ok and reached > 0:
		print("dronesend2_check: PASS %s (reached %d)" % [case_name, reached])
	else:
		fails += 1
		print("dronesend2_check: FAIL %s: %s (reached %d; %s)" % [case_name, what, reached, detail])


## Let `n` ticks of the World pass.
func _ticks(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


## Wait `n` drawn frames.
func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


## Wait until the World has taken tick `t`.
func _until(t: int) -> void:
	while world.tick_count < t:
		await get_tree().physics_frame


## Hold the World's ticks (`on`) or let them run.
func _hold(on: bool) -> void:
	world.set_physics_process(not on)


## The living drones of team `t`, lowest id first.
func _drones(t: int = 0) -> Array[MiningDrone]:
	var out: Array[MiningDrone] = []
	for d: MiningDrone in world.mining_drones:
		if d.team == t and d.alive:
			out.append(d)
	out.sort_custom(func(a: MiningDrone, b: MiningDrone) -> bool: return a.uid < b.uid)
	return out


## Put drone `d` at `at` with these settings, standing still, with no rock chosen and no route. A free one (`assign` "")
## keeps `node` as the field it picked.
func _put(d: MiningDrone, at: Vector2, assign: String, node: String, state: String = "out") -> void:
	d.global_position = at
	d.velocity = Vector2.ZERO
	d.assign = assign
	d.node_id = node
	d.set("kept", node if assign == "" else "")
	d.state = state
	d.rock = -1
	d.cargo = 0.0
	d.path = PackedVector2Array()
	d.path_i = 0


## Put drone `d` beside its mothership on its way home with 100 ore and let it deliver, so it picks its next trip.
func _deliver(d: MiningDrone) -> void:
	d.global_position = world.drop_off_point(d.team, d.global_position)
	d.cargo = 100.0
	d._go_home()
	_hold(false)
	await _ticks(3)
	_hold(true)


## Leave field `f` with no rock of 20 ore or more.
func _drain(f: ResourceNode) -> void:
	for i in f.ore.size():
		f.ore[i] = 19.0


## Leave field `f` with 1 ore a rock: the game's own rule does not pick it then.
func _empty(f: ResourceNode) -> void:
	for i in f.ore.size():
		f.ore[i] = 1.0


## Fill every ore field but `f`, so that no other one is dry.
func _feed_others(f: ResourceNode) -> void:
	for n: ResourceNode in world.nodes:
		if n != f:
			for i in n.ore.size():
				n.ore[i] = maxf(n.ore[i], 200.0)


## Let `n` ticks run with field `f` held dry and the others full.
func _run_dry(f: ResourceNode, n: int) -> void:
	_hold(false)
	for i in n:
		_drain(f)
		_feed_others(f)
		await get_tree().physics_frame
	_hold(true)


## Is drone `d` by field `f`, standing still, within 900 ticks, the field held dry?
func _fly_to_wait(f: ResourceNode, d: MiningDrone) -> bool:
	var there := false
	_hold(false)
	for i in 900:
		_drain(f)
		_feed_others(f)
		await get_tree().physics_frame
		if d.global_position.distance_to(f.global_position) <= MapLayout.NODE_RADIUS + 100.0 and d.velocity.length() < 20.0 and d.state == "out":
			there = true
			break
	_hold(true)
	return there


## A live turret of team 1, or null.
func _enemy_turret() -> Turret:
	for u: Variant in world.by_uid.values():
		if u is Turret and (u as Turret).alive and (u as Turret).team == 1:
			return u
	return null


## The live "a drone waits" rows of team `t` that name field `f`.
func _rows(f: ResourceNode, t: int = 0) -> Array:
	var name_of := Rules.display_label(f.node_name)
	return (world.alerts[t] as AlertList).live(world.tick_count).filter(func(a: Dictionary) -> bool:
		return str(a["kind"]) == "drone_wait" and Rules.display_label(str(a["text"])).contains(name_of))


## The dry alert's sounds that started since the last reset.
func _sounds() -> int:
	return int(sfx.cues_heard.get("drone_wait", 0))


## A new alert list and new alert rules for team 0, and no sound counted yet.
func _reset_alerts() -> void:
	world.alerts[0] = AlertList.new(0)
	view.alert_feed.rules = AlertRules.new()
	view.alert_feed.rules.setup(world, 0)
	sfx.cues_heard = {}


## The row's line for field `f`.
func _line(f: ResourceNode) -> String:
	return Rules.display_label("Dry: %s" % f.node_name)


## The whole sentence the row's tip holds for field `f`, for one waiting drone or more.
func _whole(f: ResourceNode, one: bool) -> String:
	return Rules.display_label(("A drone waits - %s is dry" if one else "Drones wait - %s is dry") % f.node_name)


## The feed's row of a dry field that names `f`, drawn now; null when there is none.
func _feed_row(f: ResourceNode) -> AlertFeed.AlertRow:
	view.alert_feed.refresh()
	for r: AlertFeed.AlertRow in view.alert_feed._rows:
		if r.visible and str(r.alert["kind"]) == "drone_wait" and r._text.text.contains(Rules.display_label(f.node_name)):
			return r
	return null


## Does `text` fit the label of the feed's row `r` with no ellipsis?
func _fits(r: AlertFeed.AlertRow, text: String) -> bool:
	var font := r._text.get_theme_font("font")
	return font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, r._text.get_theme_font_size("font_size")).x <= r._text.size.x


## The fields of this map whose "Dry: <field>" line does not fit row `r`.
func _too_wide(r: AlertFeed.AlertRow) -> PackedStringArray:
	var out := PackedStringArray()
	for n: ResourceNode in world.nodes:
		if n.ore.size() > 0 and not _fits(r, _line(n)):
			out.append(_line(n))
	return out


## Open the box of field `f` by a click on it; null when it does not show.
func _open_box(f: ResourceNode) -> Control:
	view.overlay.set("drone_node", "")
	await _look(f.global_position)
	_click(_screen(f.global_position))
	await _frames(3)
	var box := view.get_node_or_null("DroneBox") as Control
	return box if box != null and box.is_visible_in_tree() else null


## The words of the box's labels, one a line.
func _box_words(box: Control) -> String:
	var words := ""
	if box != null:
		for c: Node in box.find_children("*", "Label", true, false):
			words += (c as Label).text + "\n"
	return words


# --- the cases ----------------------------------------------------------------------

## stays: over five minutes no free drone of a person's team changes its field, although four times a drone's field is
## emptied right before it picks its next trip.
func _case_stays() -> void:
	var last := {}
	var held := {}
	var changes := PackedStringArray()
	var deliveries := 0
	var forced := 0
	_reset_alerts()
	_hold(false)
	for i in FIVE_MIN:
		if i % 3600 == 1800:
			var list := _drones()
			var d: MiningDrone = list[(i / 3600) % list.size()]
			var f := world.node_by_id(d.node_id)
			if f != null:
				_empty(f)
				d.global_position = world.drop_off_point(0, d.global_position)
				d.cargo = 100.0
				d._go_home()
				forced += 1
		await get_tree().physics_frame
		for d: MiningDrone in _drones():
			if d.node_id != "":
				if last.has(d.uid) and str(last[d.uid]) != d.node_id:
					var old := world.node_by_id(str(last[d.uid]))
					if old != null and old.owner_team() != 1:
						changes.append("t%d drone %d %s to %s" % [world.tick_count, d.uid, last[d.uid], d.node_id])
				last[d.uid] = d.node_id
			if float(held.get(d.uid, 0.0)) > 0.0 and d.cargo == 0.0:
				deliveries += 1
			held[d.uid] = d.cargo
	_hold(true)
	print("dronesend2_check: stays: %d ticks, %d deliveries, %d forced picks, %d drones, %d alerts' sounds, %d changes" % [FIVE_MIN, deliveries, forced, last.size(), _sounds(), changes.size()])
	_case("stays", changes.is_empty() and forced >= 4 and last.size() >= 4, deliveries, "a free drone changes its field", "%d changes, first %s" % [changes.size(), changes.slice(0, 3)])


## lost: a kept field that the enemy takes, or that is not there, is picked anew; so is one taken while the drone waits
## at it.
func _case_lost() -> void:
	var f := shared[0]
	var turret := _enemy_turret()
	var d := _drones()[0]
	var was: Variant = f.slots[0]
	_hold(true)
	_put(d, world.drop_off_point(0, d.global_position), "", f.node_id)
	f.slots[0] = turret
	await _deliver(d)
	var left := turret != null and d.node_id != f.node_id and world.node_by_id(d.node_id) != null
	f.slots[0] = was
	d.set("kept", "no_such_field")
	await _deliver(d)
	var gone := world.node_by_id(d.node_id) != null
	var saved := f.ore.duplicate()
	_drain(f)
	_put(d, f.global_position + Vector2(300.0, 0.0), "", f.node_id)
	await _run_dry(f, 90)
	var waited := d.node_id == f.node_id and d.state == "out"
	f.slots[0] = turret
	await _run_dry(f, 30)
	var moved := d.node_id != f.node_id
	f.slots[0] = was
	f.ore = saved
	_case("lost", left and gone and moved, int(turret != null) + int(waited), "a lost field is kept",
			"taken %s gone %s waited %s then left %s (field '%s')" % [left, gone, waited, moved, d.node_id])


## release: a release makes the drone pick once more, and it keeps that pick.
func _case_release() -> void:
	var f := ours[0]
	var h := shared[1]
	var d := _drones()[1]
	_hold(true)
	var saved_f := f.ore.duplicate()
	var saved_h := h.ore.duplicate()
	_put(d, world.drop_off_point(0, d.global_position), "", h.node_id)
	for target: String in [f.node_id, ""]:
		world.orders.submit(Order.make(OrderKinds.DRONE_SEND, 0, Rules.ADMIRAL_SEAT, true, {"node": target}, [], "unit", d.uid))
		_hold(false)
		await _ticks(4)
		_hold(true)
	var released := d.assign == ""
	_empty(h)
	await _deliver(d)
	var g := world.node_by_id(d.node_id)
	var anew := g != null and g != h
	var stays := false
	if g != null:
		var saved_g := g.ore.duplicate()
		_empty(g)
		await _deliver(d)
		stays = d.node_id == g.node_id
		g.ore = saved_g
	f.ore = saved_f
	h.ore = saved_h
	_case("release", released and anew and stays, int(released), "a released drone does not pick once and stay",
			"released %s picked anew %s (%s) stays %s (now '%s')" % [released, anew, "" if g == null else g.node_id, stays, d.node_id])


## dry_wait: a free drone whose field is dry flies to its edge and waits there with no new route; the first rock with
## 20 ore is mined.
func _case_dry_wait() -> void:
	var f := ours[0]
	var d := _drones()[2]
	_hold(true)
	var saved := f.ore.duplicate()
	_drain(f)
	_put(d, f.global_position + Vector2(2400.0, 0.0), "", f.node_id)
	var arrived := await _fly_to_wait(f, d)
	var path := d.path.duplicate()
	var same := true
	_hold(false)
	for i in 120:
		_drain(f)
		await get_tree().physics_frame
		same = same and d.path == path and d.node_id == f.node_id
	var far := d.global_position.distance_to(f.global_position)
	f.ore[0] = 200.0
	for i in 600:
		await get_tree().physics_frame
		if d.state == "mine":
			break
	var mines := d.state == "mine" and d.node_id == f.node_id
	_hold(true)
	f.ore = saved
	_case("dry_wait", arrived and same and far > MapLayout.NODE_RADIUS * 0.5 and mines, int(arrived) + int(mines), "a free drone does not wait at its dry field",
			"arrived %s same route %s at %d mines %s" % [arrived, same, int(far), mines])


## one_alert: the first drone to wait at a field raises one row and one sound, and a second drone raises no more but turns
## the sentence in the tip plural. once_a_spell: drones that leave and come back, or a rock that fills with less than a load,
## raise nothing; after the field held a full load again, a new dry spell gives its row, with no sound within three minutes
## of the last one and with it after them. jump: the row is in the feed, its line fits (as every field's of this map
## does), the tip holds the sentence and J takes the camera to the field.
func _case_alert() -> void:
	var f := ours[0]
	var list := _drones()
	var away := ours[1]
	_hold(true)
	var saved := f.ore.duplicate()
	for d: MiningDrone in list:
		_put(d, world.drop_off_point(0, d.global_position), "", away.node_id)
	_drain(f)
	_reset_alerts()
	var a := list[0]
	var b := list[1]
	_put(a, f.global_position + Vector2(300.0, 0.0), f.node_id, f.node_id)
	await _run_dry(f, 90)
	await _frames(30)
	var rows := _rows(f)
	var first_line := "" if rows.is_empty() else str(rows[0]["text"])
	var first_tip := "" if rows.is_empty() else str(rows[0].get("tip", ""))
	var first_count := -1 if rows.is_empty() else int(rows[0]["count"])
	var first_sounds := _sounds()
	_put(b, f.global_position + Vector2(0.0, 300.0), "", f.node_id)
	await _run_dry(f, 90)
	await _frames(30)
	rows = _rows(f)
	var second_line := "" if rows.is_empty() else str(rows[0]["text"])
	var second_tip := "" if rows.is_empty() else str(rows[0].get("tip", ""))
	var one := rows.size() == 1 and int(rows[0]["count"]) == 1
	_case("one_alert", first_line == _line(f) and first_tip == _whole(f, true) and first_count == 1 and first_sounds == 1 and one and second_line == _line(f) and second_tip == _whole(f, false) and _sounds() == 1, rows.size(),
			"not one row and one sound for the drones that wait", "first '%s' '%s' x%d sounds %d, then '%s' '%s' rows %d sounds %d" % [first_line, first_tip, first_count, first_sounds, second_line, second_tip, rows.size(), _sounds()])
	# The same dry spell: one drone leaves and comes back, a third comes, for more than the sound's gap.
	var raised := -1 if rows.is_empty() else int(rows[0]["raised"])
	_put(b, world.drop_off_point(0, b.global_position), "", away.node_id)
	await _run_dry(f, 60)
	_put(b, f.global_position + Vector2(0.0, 300.0), "", f.node_id)
	_put(list[2], f.global_position + Vector2(-300.0, 0.0), "", f.node_id)
	await _run_dry(f, 960)
	await _frames(30)
	rows = _rows(f)
	var still := rows.size() == 1 and int(rows[0]["raised"]) == raised and int(rows[0]["count"]) == 1 and _sounds() == 1
	# One rock fills with less than a load in all, is mined, and the field is dry again: the same spell.
	_hold(false)
	f.ore[0] = 40.0
	for i in 200:
		for j in range(1, f.ore.size()):
			f.ore[j] = 19.0
		_feed_others(f)
		await get_tree().physics_frame
	var mined := f.ore[0] < 39.0
	_hold(true)
	await _run_dry(f, 120)
	await _frames(30)
	var same := _rows(f).size() == 1 and _sounds() == 1
	# The field holds a full load again while drones mine it, then it is dry again: a new spell, its row, no sound yet.
	await _spell_over_then_dry(f, a)
	rows = _rows(f)
	var again := rows.size() == 1 and (int(rows[0]["count"]) >= 2 or int(rows[0]["raised"]) > raised) and _sounds() == 1
	# Three minutes after the first sound, with no drone there, the next spell is heard again.
	for d: MiningDrone in [a, b, list[2]]:
		_put(d, world.drop_off_point(0, d.global_position), "", away.node_id)
	_hold(false)
	while world.tick_count < raised + 10800:
		_feed_others(f)
		await get_tree().physics_frame
	_hold(true)
	_put(a, f.global_position + Vector2(300.0, 0.0), f.node_id, f.node_id)
	await _spell_over_then_dry(f, a)
	rows = _rows(f)
	var later := rows.size() == 1 and _sounds() == 2
	_case("once_a_spell", still and same and again and later, int(raised >= 0) + int(mined),
			"a second row or sound within one dry spell, no row after it was over, or a sound within three minutes or none after them",
			"still %s same %s (mined %s) again %s later %s rows %d sounds %d" % [still, same, mined, again, later, rows.size(), _sounds()])
	# The feed shows it, and J jumps to the field.
	var r := _feed_row(f)
	var shown := "" if r == null else r._text.text
	var glyph := "" if r == null else str(r.glyph)
	var tip := "" if r == null else r.tooltip_text
	var wide := PackedStringArray() if r == null else _too_wide(r)
	var fits := r != null and _fits(r, shown)
	await _look(away.global_position + Vector2(0.0, 3000.0))
	await _key(KEY_J)
	await _frames(90)
	var there := world.camera.global_position.distance_to(f.global_position) < 400.0
	_case("jump", shown == _line(f) and fits and wide.is_empty() and (tip.contains(_whole(f, true)) or tip.contains(_whole(f, false))) and glyph == "idle" and there, int(r != null),
			"no row in the feed, it does not fit, or J does not jump to the field",
			"row '%s' fits %s too wide %s tip '%s' sign '%s' camera %d from the field" % [shown, fits, wide, tip.replace("\n", " | "), glyph, int(world.camera.global_position.distance_to(f.global_position))])
	f.ore = saved


## Fill field `f` while drone `a` mines it, so that its dry spell is over, then hold it dry with `a` waiting.
func _spell_over_then_dry(f: ResourceNode, a: MiningDrone) -> void:
	for i in f.ore.size():
		f.ore[i] = 200.0
	_hold(false)
	for i in 90:
		_feed_others(f)
		await get_tree().physics_frame
	_hold(true)
	await _frames(30)
	_put(a, f.global_position + Vector2(300.0, 0.0), f.node_id, f.node_id)
	await _run_dry(f, 120)
	await _frames(30)


## regrow: a field emptied once, with nine drones around it, regrows by the game's own rule for a minute: at most one row
## and one sound, and the row lives its normal time.
func _case_regrow() -> void:
	var f := ours[0]
	_hold(true)
	var saved := f.ore.duplicate()
	var list := _drones()
	for i in list.size():
		_put(list[i], f.global_position + Vector2(300.0 + 500.0 * i, 0.0), "", f.node_id)
	for i in f.ore.size():
		f.ore[i] = 0.0
	_reset_alerts()
	var raised := {}
	var shown := 0
	var waited := {}
	_hold(false)
	for i in 3600:
		await get_tree().physics_frame
		var rows := _rows(f)
		for a: Dictionary in rows:
			raised[int(a["raised"])] = true
		shown += int(not rows.is_empty())
		for d: MiningDrone in list:
			if d.waits():
				waited[d.uid] = true
	_hold(true)
	var sounds := _sounds()
	print("dronesend2_check: regrow: %d drones, %d waited, %d rows, %.1f s shown, %d sounds" % [list.size(), waited.size(), raised.size(), shown / 60.0, sounds])
	_case("regrow", raised.size() == 1 and sounds == 1 and shown >= 1740 and list.size() >= 9, waited.size(), "a field emptied once is told of more than once, or not for its time",
			"%d rows %d sounds %.1f s" % [raised.size(), sounds, shown / 60.0])
	f.ore = saved


## two_fields: two fields that run dry at once give a row each, and both are heard: the sound the list held back comes at
## a later poll.
func _case_two_fields() -> void:
	var f := ours[0]
	var g := ours[1]
	_hold(true)
	var saved_f := f.ore.duplicate()
	var saved_g := g.ore.duplicate()
	var list := _drones()
	for d: MiningDrone in list:
		_put(d, world.drop_off_point(0, d.global_position), "", shared[0].node_id)
	_drain(f)
	_drain(g)
	_reset_alerts()
	_put(list[0], f.global_position + Vector2(300.0, 0.0), f.node_id, f.node_id)
	_put(list[1], g.global_position + Vector2(300.0, 0.0), g.node_id, g.node_id)
	_hold(false)
	var at_first := -1
	for i in 240:
		for n: ResourceNode in world.nodes:
			if n != f and n != g:
				for j in n.ore.size():
					n.ore[j] = maxf(n.ore[j], 200.0)
		_drain(f)
		_drain(g)
		await get_tree().physics_frame
		if at_first < 0 and _sounds() > 0:
			at_first = _sounds()
	_hold(true)
	var rows := _rows(f).size() + _rows(g).size()
	_case("two_fields", rows == 2 and at_first == 1 and _sounds() == 2, rows, "two dry fields are not told and heard each",
			"rows %d sounds %d at first, %d in the end" % [rows, at_first, _sounds()])
	f.ore = saved_f
	g.ore = saved_g


## trace (Halcyon Trace): over three minutes no free drone of a person's team changes its field; the field of one that
## runs dry gives one row whose line fits (as every field's of this map does) with the sentence in its tip, and one sound.
func _case_trace() -> void:
	await _ticks(120)
	var list := _drones()
	var first := {}
	var changes := PackedStringArray()
	_hold(false)
	for i in 10800:
		await get_tree().physics_frame
		for d: MiningDrone in _drones():
			if d.node_id == "":
				continue
			if not first.has(d.uid):
				first[d.uid] = d.node_id
			elif str(first[d.uid]) != d.node_id:
				changes.append("drone %d %s to %s" % [d.uid, first[d.uid], d.node_id])
				first[d.uid] = d.node_id
	_hold(true)
	var d := list[0]
	var f := world.node_by_id(d.node_id)
	if f == null:
		_case("trace", false, 0, "the first drone has no field")
		return
	var saved := f.ore.duplicate()
	_drain(f)
	_reset_alerts()
	_put(d, f.global_position + Vector2(300.0, 0.0), "", f.node_id)
	await _run_dry(f, 120)
	await _frames(30)
	var rows := _rows(f)
	var r := _feed_row(f)
	var shown := "" if r == null else r._text.text
	var wide := PackedStringArray() if r == null else _too_wide(r)
	var tip := "" if r == null else r.tooltip_text
	f.ore = saved
	print("dronesend2_check: trace: %d drones, %d changes, row '%s', %d sounds" % [first.size(), changes.size(), shown, _sounds()])
	_case("trace", changes.is_empty() and rows.size() == 1 and shown == _line(f) and r != null and _fits(r, shown) and wide.is_empty() and tip.contains(_whole(f, true)) and _sounds() == 1, first.size(),
			"on Halcyon Trace a drone moves, or the dry field is not told once and in full", "changes %s rows %d '%s' too wide %s tip '%s' sounds %d" % [changes.slice(0, 3), rows.size(), shown, wide, tip.replace("\n", " | "), _sounds()])


## computer_alert: a computer's drones beside a dry field raise no row, for either team.
func _case_alert_computer() -> void:
	var reached := 0
	var rows := 0
	_hold(true)
	_reset_alerts()
	for t: int in [1, 0]:
		var f: ResourceNode = theirs[0] if t == 1 else ours[0]
		var saved := f.ore.duplicate()
		world.teams[t].admiral = "ai"
		var d := _drones(t)[0]
		_put(d, f.global_position + Vector2(200.0, 0.0), f.node_id, f.node_id)
		var rules := AlertRules.new()
		rules.setup(world, t)
		_hold(false)
		for i in 90:
			_drain(f)
			await get_tree().physics_frame
			if i % 15 == 0:
				rules.poll()
				reached += int(d.state == "out" and d.global_position.distance_to(f.global_position) < MapLayout.NODE_RADIUS + 200.0 and f.best_rock(d.global_position) < 0)
		_hold(true)
		rows += _rows(f, t).size()
		f.ore = saved
	world.teams[0].admiral = "human"
	_case("computer_alert", rows == 0 and _sounds() == 0, reached, "a computer's drones raise a row", "rows %d sounds %d" % [rows, _sounds()])


## box_waits: the field's box says that a free drone waits there. sentence: the box and Help say once that a free drone
## stays.
func _case_box_and_help() -> void:
	var f := ours[0]
	_hold(true)
	var saved := f.ore.duplicate()
	for e: MiningDrone in _drones():
		_put(e, world.drop_off_point(0, e.global_position), "", ours[1].node_id)
	_drain(f)
	var d := _drones()[0]
	_put(d, f.global_position + Vector2(300.0, 0.0), "", f.node_id)
	await _run_dry(f, 90)
	_drain(f)
	view.overlay.set("drone_node", "")
	await _look(f.global_position)
	_click(_screen(f.global_position))
	await _frames(3)
	var words := ""
	var height := 0.0
	var box := view.get_node_or_null("DroneBox") as Control
	if box != null and box.is_visible_in_tree():
		height = box.size.y
		for c: Node in box.find_children("*", "Label", true, false):
			words += (c as Label).text + "\n"
	view.overlay.set("drone_node", "")
	f.ore = saved
	_case("box_waits", words.contains("A drone waits here"), int(words != ""), "the box does not say the free drone waits", words.replace("\n", " | "))
	var helped := 0
	for page: String in HelpPanel.PAGES:
		for entry: Array in HelpPanel.PAGES[page]:
			helped += str(entry[1]).count(SENTENCE)
	_case("sentence", words.count(SENTENCE) == 1 and helped == 1 and height <= DroneBox.TALL, int(words != ""), "the box or Help does not say the sentence once",
			"box %d Help %d box height %d" % [words.count(SENTENCE), helped, int(height)])


## box_tall: the box with every line it can have keeps its width and stays within the height it is placed with.
func _case_box_tall() -> void:
	var f := theirs[0]
	_hold(true)
	var saved := f.ore.duplicate()
	var was: Variant = f.slots[0]
	var list := _drones()
	for i in list.size():
		_put(list[i], f.global_position + Vector2(300.0, 40.0 * i), f.node_id, f.node_id)
	f.slots[0] = _enemy_turret()
	world.teams[0].note_drone_loss(f.node_id, world.time)
	world.teams[0].note_drone_loss(f.node_id, world.time)
	_drain(f)
	await _run_dry(f, 60)
	_drain(f)
	var box := await _open_box(f)
	await _frames(5)
	var words := _box_words(box)
	var size := Vector2.ZERO if box == null else box.size
	# The counts line with two figures in every place still fits the box's inside.
	var counts := _counts_label(box)
	var wide := INF
	if counts != null:
		var figures := RegEx.create_from_string("[0-9]+")
		wide = counts.get_theme_font("font").get_string_size(figures.sub(counts.text, "30", true), HORIZONTAL_ALIGNMENT_LEFT, -1, counts.get_theme_font_size("font_size")).x
	view.overlay.set("drone_node", "")
	f.ore = saved
	f.slots[0] = was
	var missing := PackedStringArray()
	for line: String in ["Every drone is already sent here", "Enemy turrets here", "The enemy's own field", "Running dry", "Drones wait here", "Drones lost here", SENTENCE]:
		if not words.contains(line):
			missing.append(line)
	print("dronesend2_check: box_tall: %d by %d, limit %d, counts line %d with two figures" % [int(size.x), int(size.y), int(DroneBox.TALL), int(minf(wide, 9999.0))])
	_case("box_tall", missing.is_empty() and size.x == DroneBox.WIDTH and size.y <= DroneBox.TALL and wide <= DroneBox.WIDTH - 16.0, int(box != null), "the full box is too wide or too tall, or a line is missing",
			"%d by %d, counts line %d, missing %s" % [int(size.x), int(size.y), int(minf(wide, 9999.0)), missing])


## The box's label that counts our drones; null when there is none.
func _counts_label(box: Control) -> Label:
	if box != null:
		for c: Node in box.find_children("*", "Label", true, false):
			if (c as Label).text.begins_with("Sent here"):
				return c as Label
	return null


## release_at_field: the counts line names the drones sent there and those without an order that stay there, which add up
## to Release's number; Release frees them all: each picks anew.
func _case_release_at_field() -> void:
	var f := ours[0]
	_hold(true)
	var saved := f.ore.duplicate()
	var list := _drones()
	for d: MiningDrone in list:
		_put(d, world.drop_off_point(0, d.global_position), "", ours[1].node_id)
	var a := list[0]
	var b := list[1]
	var c := list[2]
	_drain(f)
	_put(a, f.global_position + Vector2(300.0, 0.0), "", f.node_id)
	_put(b, f.global_position + Vector2(0.0, 300.0), "", f.node_id)
	_put(c, f.global_position + Vector2(-300.0, 0.0), f.node_id, f.node_id)
	await _run_dry(f, 60)
	_empty(f)
	var box := await _open_box(f)
	var counted := _counts_label(box)
	var line := "" if counted == null else counted.text
	var want := "Sent here 1 · Staying 2 · Free %d · Other fields 0" % (list.size() - 3)
	var button := null if box == null else box.find_child("Release", true, false) as Button
	var label := "" if button == null else button.text
	var pressed := button != null and not button.disabled
	if pressed:
		_click(button.get_global_transform_with_canvas() * (button.size * 0.5))
		await _frames(3)
		_hold(false)
		for i in 10:
			_empty(f)
			await get_tree().physics_frame
		_hold(true)
	view.overlay.set("drone_node", "")
	var left := a.assign == "" and b.assign == "" and c.assign == "" and a.node_id != f.node_id and b.node_id != f.node_id and c.node_id != f.node_id
	f.ore = saved
	_case("release_at_field", line == want and pressed and label == "Release 3" and left, int(pressed), "the drones that stay at a field are not counted or not released there",
			"counts '%s' button '%s' pressed %s fields '%s' '%s' '%s'" % [line, label, pressed, a.node_id, b.node_id, c.node_id])


## computer_picks: a computer's drone picks anew each trip, as before.
func _case_computer_picks() -> void:
	var h := shared[1]
	var d := _drones()[0]
	_hold(true)
	var saved := h.ore.duplicate()
	world.teams[0].admiral = "ai"
	_put(d, world.drop_off_point(0, d.global_position), "", h.node_id)
	_empty(h)
	await _deliver(d)
	var anew := d.node_id != h.node_id and d.node_id != ""
	world.teams[0].admiral = "human"
	h.ore = saved
	_case("computer_picks", anew, 1, "a computer's drone stays", "field '%s'" % d.node_id)


## rule_off: under "drone_stay" off (an older recording) a person's free drone picks anew and does not wait.
func _case_rule_off() -> void:
	var h := shared[1]
	var d := _drones()[0]
	_hold(true)
	var saved := h.ore.duplicate()
	var was: Variant = Game.variants.get("drone_stay")
	Game.variants["drone_stay"] = "off"
	_put(d, world.drop_off_point(0, d.global_position), "", h.node_id)
	_empty(h)
	await _deliver(d)
	var anew := d.node_id != h.node_id and d.node_id != ""
	_drain(h)
	_put(d, h.global_position + Vector2(2400.0, 0.0), "", h.node_id)
	var arrived := await _fly_to_wait(h, d)
	var waits := arrived and d.node_id == h.node_id
	if was == null:
		Game.variants.erase("drone_stay")
	else:
		Game.variants["drone_stay"] = was
	h.ore = saved
	_case("rule_off", anew and not waits, 1, "the rule off does not play as before", "picked anew %s waits %s field '%s'" % [anew, waits, d.node_id])


## rule_off_sent: under "drone_stay" off a drone that was SENT does not fly on to its dry field either. A recording made
## before the sent drones waited had it choose the field again on every tick, so it stood where it was. (One made while
## they waited but before the rule was named plays "off" too and may part.)
func _case_rule_off_sent() -> void:
	var h := shared[1]
	var d := _drones()[0]
	_hold(true)
	var saved := h.ore.duplicate()
	var was: Variant = Game.variants.get("drone_stay")
	Game.variants["drone_stay"] = "off"
	_drain(h)
	_put(d, h.global_position + Vector2(2400.0, 0.0), h.node_id, h.node_id)
	var from := d.global_position
	await _run_dry(h, 60)
	var moved := d.global_position.distance_to(from)
	var kept_order := d.assign == h.node_id
	if was == null:
		Game.variants.erase("drone_stay")
	else:
		Game.variants["drone_stay"] = was
	h.ore = saved
	_case("rule_off_sent", moved < 1.0 and kept_order, 1, "a sent drone under the rule off does not play as before", "moved %d, assign '%s'" % [roundi(moved), d.assign])


## header: a recording that does not name the rule plays it off; one that names it on plays it on.
func _case_header() -> void:
	var options: Dictionary = Game.options.duplicate()
	var variants: Dictionary = Game.variants.duplicate()
	var got: Array = []
	for rules: String in ["{\"retreat\":\"systems_failure\"}", "{\"drone_stay\":\"on\",\"retreat\":\"systems_failure\"}"]:
		var path := "user://dronesend2_%d.log" % got.size()
		var f := FileAccess.open(path, FileAccess.WRITE)
		f.store_line("log v2 seed=7 preset= variants=%s role=spectator team=0 wings=off cwings=0" % rules)
		f.close()
		Game.options = {"replay": path}
		Game.call("_parse_options")
		got.append(str(Game.variants.get("drone_stay", "")))
	Game.options = options
	Game.variants = variants
	_case("header", got == ["off", "on"], got.size(), "a recording does not give the rule", "got %s" % [got])


# --- the screen and the keys ------------------------------------------------------------

## Wait for the HUD and its command view, at the window size the cases use. False when there is none.
func _find_view() -> bool:
	for i in 600:
		hud = get_tree().root.find_child("Hud", true, false) as Hud
		if hud != null and hud.command_view != null and hud.command_view.is_showing():
			break
		await get_tree().process_frame
	if hud == null or hud.command_view == null:
		return false
	view = hud.command_view
	get_tree().root.size = WINDOW
	return true


## The viewport point of world point `p`.
func _screen(p: Vector2) -> Vector2:
	return get_viewport().get_canvas_transform() * p


## One motion of the pointer to the viewport point `p`.
func _motion(p: Vector2) -> void:
	var ev := InputEventMouseMotion.new()
	ev.position = get_viewport().get_final_transform() * p
	ev.global_position = ev.position
	Input.parse_input_event(ev)
	Input.flush_buffered_events()


## Put the camera on world point `p` and let it settle. The pointer is put in the middle first: at the window's corner it
## would scroll the camera.
func _look(p: Vector2) -> void:
	_motion(FREE)
	Groups.centre_on(world, p)
	await _frames(40)


## A left click at viewport point `p`; no frame passes.
func _click(p: Vector2) -> void:
	_motion(p)
	for down: bool in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = down
		ev.position = get_viewport().get_final_transform() * p
		ev.global_position = ev.position
		Input.parse_input_event(ev)
		Input.flush_buffered_events()


## Press the key `code`, let it go and let two frames pass.
func _key(code: Key) -> void:
	for down: bool in [true, false]:
		var ev := InputEventKey.new()
		ev.physical_keycode = code
		ev.keycode = code
		ev.pressed = down
		get_viewport().push_input(ev)
	await _frames(2)


# --- p1: the playback ------------------------------------------------------------------

## The line of drone `d` at tick `t`: its order, field, mood and ore, the rule, and the match's fingerprint.
func _drone_line(t: int, d: MiningDrone) -> String:
	return "t%d assign %s node %s state %s ore %d rule %s %s" % [t, d.assign, d.node_id, d.state, int(d.cargo), Game.variant("drone_stay"), OrderLog.fingerprint_pair(world)]


## Set drone `d` to deliver on the next tick (the ticks run by themselves).
func _send_home(d: MiningDrone) -> void:
	d.global_position = world.drop_off_point(d.team, d.global_position)
	d.cargo = 100.0
	d._go_home()


## The recording (`play` false) sends a drone to a field and releases it; the playback of its log (`play` true) gives
## nothing itself. Both set the same things by hand at the same ticks and print the same lines. The drone keeps its first
## field although that is emptied before it picks again, picks once more after the release and keeps that one too.
func _case_p1(path: String, play: bool) -> void:
	var lines: Array = []
	await _until(5)
	world.teams[0].admiral = "human"
	var d := _drones()[0]
	await _until(20)
	var f := world.node_by_id(d.node_id)
	lines.append(_drone_line(20, d))
	_empty(f)
	_send_home(d)
	await _until(30)
	var stayed := d.node_id == f.node_id
	lines.append(_drone_line(30, d))
	await _until(40)
	if not play:
		world.orders.submit(Order.make(OrderKinds.DRONE_SEND, 0, Rules.ADMIRAL_SEAT, true, {"node": ours[1].node_id}, [], "unit", d.uid))
	await _until(50)
	lines.append(_drone_line(50, d))
	var sent := d.assign == ours[1].node_id
	if not play:
		world.orders.submit(Order.make(OrderKinds.DRONE_SEND, 0, Rules.ADMIRAL_SEAT, true, {"node": ""}, [], "unit", d.uid))
	await _until(60)
	var released := sent and d.assign == ""
	_send_home(d)
	await _until(70)
	var g := world.node_by_id(d.node_id)
	lines.append(_drone_line(70, d))
	_empty(g)
	_send_home(d)
	await _until(80)
	var stayed_again := d.node_id == g.node_id
	lines.append(_drone_line(80, d))
	await _until(400)
	lines.append(_drone_line(400, d))
	for l: String in lines:
		print("dronesend2_check: p1 %s" % l)
	var text := "\n".join(PackedStringArray(lines))
	var ok := stayed and released and stayed_again and Game.variant("drone_stay") == "on"
	var what := "stayed %s released %s stayed again %s rule '%s'" % [stayed, released, stayed_again, Game.variant("drone_stay")]
	if play:
		var was := FileAccess.get_file_as_string(path + ".lines")
		_case("p1", ok and was == text, int(sent), "the drone does not stay, or the playback differs", "%s same %s" % [what, was == text])
	else:
		var out := FileAccess.open(path + ".lines", FileAccess.WRITE)
		if out != null:
			out.store_string(text)
			out.close()
		_case("p1", ok and out != null, int(sent), "the drone does not stay in the recording", what)
		# Past the last printed tick, then the log's end line: the playback runs as far as it.
		await _until(440)
		world.orders.close(world)
