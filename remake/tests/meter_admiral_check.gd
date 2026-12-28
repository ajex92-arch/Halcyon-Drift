extends RtsUiCheckBase
## WHAT THIS IS: the check of the ship function meter on the Admiral's selection (the damage model on): the header, the tags' tooltips,
## the number after a squadron's parts go out, the mean taken ship by ship, and nothing with no selection or with the switch off.
##
## HOW IT WORKS: the base fills both fleets and finds the HUD; the cases select squadrons through the overlay and read the panel. New
## functions are looked up by name, so it also runs (and says FAIL) on a game without them. Part health is set by hand; only the Game
## fields are put back. With a window and --shots=<folder> it also saves two pictures (m7, m8).
##
## HOW TO RUN IT: see RtsUiCheckBase (--variant=damage_model:on --test=meter_admiral_check).
##
## WHO USES IT: main.gd loads it for --test=meter_admiral_check.

## The rule switch this check turns on and off.
const SWITCH := "damage_model"


## Set the name printed in front of the result line.
func _init() -> void:
	label = "meter_admiral_check"


## Set the switch on, run the cases, put it back and take the pictures when they are asked for.
func run() -> void:
	var had: bool = Game.variants.has(SWITCH)
	var was: Variant = Game.variants.get(SWITCH)
	Game.variants[SWITCH] = "on"
	_cases()
	if had:
		Game.variants[SWITCH] = was
	else:
		Game.variants.erase(SWITCH)
	await _pictures()


## Select the squadrons `ids` and lay the selection out.
func _select(ids: Array[int]) -> void:
	hud.overlay.set_selection(ids, false)
	hud.command_view.refresh()
	hud.layout.apply()
	hud.command_view.refresh()


## The tooltips of the visible tags.
func _tips() -> Array[String]:
	var out: Array[String] = []
	for t: SelectionTag in hud.command_view.sel._tags:
		if t.visible:
			out.append(t.tooltip_text)
	return out


## The tooltip of the tag that stands for squadron `id` alone ("" when there is none).
func _tip_of(id: int) -> String:
	var sel := hud.command_view.sel
	for i in sel.POOL:
		if (sel._tag_ids[i] as Array) == [id]:
			return (sel._tags[i] as SelectionTag).tooltip_text
	return ""


## Knock out every part of every ship of `ships`. (A change by hand: the tick count goes on, as it would with a match's change,
## for the screens read a ship's meter once a tick.)
func _break(ships: Array[Ship]) -> void:
	world.tick_count += 1
	for s in ships:
		if s.parts == null:
			continue
		for i in s.parts.count():
			s.parts.hp[i] = 0
			s.parts.offline[i] = 1
			s.parts.since[i] = int(s.parts.tick_n)


## The check's own mean of the ship function of `ships` (0..1), -1 when none of them has a reading.
func _mean(ships: Array[Ship]) -> float:
	var sum := 0.0
	var n := 0
	for s in ships:
		var m := ShipMeter.read(s)
		if not m.is_empty():
			sum += float(m["function"])
			n += 1
	return -1.0 if n == 0 else sum / float(n)


## Does `script` have a function named `fn`?
func _has(script: Script, fn: String) -> bool:
	for m: Dictionary in script.get_script_method_list():
		if str(m["name"]) == fn:
			return true
	return false


## ShipMeter's whole percent of `v`, -1 when this build has none.
func _pct(v: float) -> int:
	var meter: Script = load("res://scripts/data/ship_meter.gd")
	if v < 0.0 or not _has(meter, "pct"):
		return -1
	return int(meter.callv("pct", [v]))


## The cases, in the order A1, A2, A3, A4, A8, A5, A6, A7.
func _cases() -> void:
	var sel := hud.command_view.sel
	var all := squads()
	check("setup: two squadrons", all.size() >= 2, "%d" % all.size())
	if all.size() < 2:
		return
	_select([all[0].id, all[1].id])
	var head := sel._head.text
	check("head: the selection line starts with the meter", head.begins_with("Ship function ") and head.contains("selected"), "'%s'" % head)
	var tips := _tips()
	var named := not tips.is_empty()
	for tip in tips:
		if not tip.contains("ship function "):
			named = false
	check("tags: every tooltip names the meter", named, str(tips))
	_break(RtsSelect.ships_of(world, all[0]))
	hud.command_view.refresh()
	var both := RtsSelect.ships_of(world, all[0])
	both.append_array(RtsSelect.ships_of(world, all[1]))
	var n_both := _pct(_mean(both))
	var n_first := _pct(_mean(RtsSelect.ships_of(world, all[0])))
	head = sel._head.text
	var tip_first := _tip_of(all[0].id)
	check("update: a broken squadron's number falls", n_both >= 0 and n_first >= 0 and head.begins_with("Ship function %d%%" % n_both) and tip_first.contains("ship function %d%%" % n_first), "want %d and %d; head '%s', tip '%s'" % [n_both, n_first, head, tip_first])
	# A8: two squadrons of different sizes, so a mean by ship and a mean by squadron differ.
	var other: Squad = null
	var first_size := RtsSelect.ships_of(world, all[0]).size()
	for i in range(1, all.size()):
		if RtsSelect.ships_of(world, all[i]).size() != first_size:
			other = all[i]
			break
	if other == null:
		var second := RtsSelect.ships_of(world, all[1])
		if not second.is_empty():
			world.combat.kill_silently(second[second.size() - 1])
		other = all[1]
	_select([all[0].id, other.id])
	var ships_a := RtsSelect.ships_of(world, all[0])
	var ships_b := RtsSelect.ships_of(world, other)
	var size_a := ships_a.size()
	var size_b := ships_b.size()
	var by_squad := _pct((_mean(ships_a) + _mean(ships_b)) * 0.5)
	ships_a.append_array(ships_b)
	var by_ship := _pct(_mean(ships_a))
	head = sel._head.text
	print("meter_admiral_check: INFO sizes %d %d by ship %d by squadron %d" % [size_a, size_b, by_ship, by_squad])
	check("mean: by ship, not by squadron", size_a != size_b and by_ship != by_squad and by_ship >= 0 and head.begins_with("Ship function %d%%" % by_ship), "by ship %d, by squadron %d; head '%s'" % [by_ship, by_squad, head])
	_select([all[0].id, all[1].id])
	_select([])
	check("none selected: no header", not sel._head.visible)
	Game.variants[SWITCH] = "off"
	_select([all[0].id, all[1].id])
	head = sel._head.text
	var silent := not head.begins_with("Ship function")
	for tip in _tips():
		if tip.contains("ship function"):
			silent = false
	Game.variants[SWITCH] = "on"
	check("off: no meter words", silent, "'%s'" % head)
	var got := -2
	var panel: Script = sel.get_script()
	if _has(panel, "meter_percent"):
		var empty: Array[Ship] = []
		got = int(panel.callv("meter_percent", [empty]))
	check("mean: no ship gives -1", got == -1, str(got))


## Save one picture of the screen as `shot_name` in folder `dir`.
func _shot(dir: String, shot_name: String) -> void:
	for _i in 8:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(dir.path_join(shot_name + ".png"))
	print("shot %s" % shot_name)


## The pictures m7 and m8 (the first squadron broken), only with a window and --shots=<folder>.
func _pictures() -> void:
	var dir := str(Game.opt("shots", ""))
	var all := squads()
	if DisplayServer.get_name() == "headless" or dir.is_empty() or all.size() < 2:
		return
	DirAccess.make_dir_recursive_absolute(dir)
	_break(RtsSelect.ships_of(world, all[0]))
	_select([all[0].id, all[1].id])
	await _shot(dir, "m7_admiral_selected")
	get_tree().root.size = Vector2i(1024, 600)
	hud.layout.apply()
	_select([all[0].id, all[1].id])
	await _shot(dir, "m8_admiral_1024")
