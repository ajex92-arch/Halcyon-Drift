extends Node
## WHAT THIS IS: the check of the pilot strip (PilotStrip): the one line at the top of a pilot's screen that says what the
## Admiral is building and researching and how full the fleet is. It proves the words are "<building> | <researching> |
## <used>/<limit>" with no labels, that a part with nothing running is left out with no stray separator, that a module or a
## drone being built counts as building, and that the strip takes no mouse and no key.
##
## HOW IT WORKS: setup() waits for the HUD (the run has --force-hud), then puts running items into the team's production by
## hand, one case at a time, and reads the strip's line_of() in the same frame (no tick passes between, so the production's
## own tick never changes the list). The items are taken out again at the end.
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --role=pilot --force-hud --seed=7 --test=pilot_strip_check
##
## HOW TO READ THE OUTPUT: one line per check, "PASS <what>" or "FAIL <what> <detail>". The last line is
## "pilot_strip_check: N failures"; 0 means every check passed.
##
## WHO USES IT: main.gd loads it for --test=pilot_strip_check. It only reads the game it runs in.

## The running match (set by setup()).
var world: World
## The HUD (found once it exists).
var hud: Hud
## How many checks failed so far.
var fails := 0


## main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w
	_run()


## Print a PASS or FAIL line for the check `what` (`ok` = it passed), with a `detail`, and count the failures.
func _check(what: String, ok: bool, detail: String = "") -> void:
	print("%s %s %s" % ["PASS" if ok else "FAIL", what, detail if not ok else ""])
	if not ok:
		fails += 1


## A running item of `kind` for `what` with `count` places, put into the team's production list.
func _running(prod: Production, kind: String, what: String, count: int = 1) -> Dictionary:
	var it := prod._new_item(kind, what)
	it["count"] = count
	it["running"] = true
	prod.items.append(it)
	return it


## Wait for the HUD, run the cases, quit.
func _run() -> void:
	for i in 600:
		hud = get_tree().root.find_child("Hud", true, false) as Hud
		if hud != null and hud.pilot_strip != null:
			break
		await get_tree().process_frame
	if hud == null or hud.pilot_strip == null:
		_check("the HUD and its pilot strip exist (run with --force-hud)", false)
		print("pilot_strip_check: %d failures" % fails)
		get_tree().quit()
		return
	for i in 5:
		await get_tree().process_frame
	_cases()
	print("pilot_strip_check: %d failures" % fails)
	get_tree().quit()


## Every case, in the same frame as the items are made.
func _cases() -> void:
	var team := world.human_team
	var prod: Production = world.teams[team].production
	var strip := hud.pilot_strip
	var cap := "%d/%d" % [prod.capacity.used(), prod.capacity.limit()]
	prod.items.clear()
	# Nothing running at all: exactly the fleet part.
	var line := PilotStrip.line_of(world, team)
	_check("nothing building or researching: the line is exactly <used>/<limit>", line == cap and not line.contains("|"), line)
	# A ship and a research: the full shape, with no labels.
	var ship := _running(prod, Production.SHIP, "fighter", 3)
	var tech := _running(prod, Production.RESEARCH, str(Tech.TECHS.keys()[0]))
	line = PilotStrip.line_of(world, team)
	var parts := line.split(" | ")
	_check("a ship and a research: three parts joined by ' | '", parts.size() == 3, line)
	_check("the first part is the ship's label, the second the research's label", parts.size() == 3 and parts[0] == prod.label(ship) and parts[1] == prod.label(tech), line)
	_check("the text after the last ' | ' is exactly <used>/<limit>", parts[parts.size() - 1] == cap, line)
	_check("a running research's label is in the line", line.contains(prod.label(tech)), line)
	_check("the line has none of the words Building, Researching or Fleet", not (line.contains("Building") or line.contains("Researching") or line.contains("Fleet")), line)
	# Only a research running: no empty building part and no stray separator.
	prod.items.clear()
	tech = _running(prod, Production.RESEARCH, str(Tech.TECHS.keys()[0]))
	line = PilotStrip.line_of(world, team)
	_check("nothing building but a research: the researching part, then <used>/<limit>", line == "%s | %s" % [prod.label(tech), cap], line)
	# Only a ship running: no empty research part between.
	prod.items.clear()
	ship = _running(prod, Production.SHIP, "fighter", 2)
	line = PilotStrip.line_of(world, team)
	_check("a ship but nothing researching: the building part, then <used>/<limit>", line == "%s | %s" % [prod.label(ship), cap], line)
	# An item that is not running is not shown.
	prod.items.clear()
	prod.items.append(prod._new_item(Production.SHIP, "fighter"))
	_check("an item that is not running is not shown", PilotStrip.line_of(world, team) == cap, PilotStrip.line_of(world, team))
	# A running module and a running drone, no ship: that item is the building part.
	prod.items.clear()
	var module := _running(prod, Production.MODULE, str(Tech.FACILITIES.keys()[0]))
	line = PilotStrip.line_of(world, team)
	_check("a running module and no ship: the module's label is the building part", line == "%s | %s" % [prod.label(module), cap], line)
	prod.items.clear()
	var drone := _running(prod, Production.DRONE, "")
	line = PilotStrip.line_of(world, team)
	_check("a running drone and no ship: the drone's label is the building part", line == "%s | %s" % [prod.label(drone), cap], line)
	# More than one running item of a kind shows only the first.
	prod.items.clear()
	var first := _running(prod, Production.SHIP, "fighter", 1)
	_running(prod, Production.SHIP, "scout", 1)
	line = PilotStrip.line_of(world, team)
	_check("two running ships: only the first is shown", line == "%s | %s" % [prod.label(first), cap], line)
	prod.items.clear()
	# The strip itself: read-only.
	_check("the strip takes no mouse (mouse_filter ignore) and no focus", strip.mouse_filter == Control.MOUSE_FILTER_IGNORE and strip.focus_mode == Control.FOCUS_NONE)
	var src := FileAccess.get_file_as_string("res://scripts/ui/rts/pilot_strip.gd")
	_check("the strip's source reads no key and no mouse event", not (src.contains("_input") or src.contains("_gui_input") or src.contains("_unhandled") or src.contains("InputEvent")))
	_check("the strip is shown in a pilot seat", strip.visible or world.human_role != "pilot")
