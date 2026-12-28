extends Node
## WHAT THIS IS: the check that the catch-up pay stands on no gold plate any more (NOTE8). A team is made far behind, and
## the comeback director then works out its words the two ways it has (after a structure payment, and in its once-a-second
## update). The plate must hold the other features' lines only; the pay's own words are still worked out.
##
## HOW IT WORKS: the plate is made only where there is a window, so without one the check FAILS. It puts a line of its own
## under the morale meter's name, so that a plate stands in every run. A case named with a "g" guards what has to stay.
## With --shots=<folder> it saves a picture of the screen at the end.
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/; park the window off
## the screen):
##   godot --path remake --resolution 1280x720 --position 30000,30000 --audio-driver Dummy --fixed-fps 60 -- --auto
##   --role=pilot --force-hud --no-pilots --no-jungle --no-admiral-ai --seed=7 --test=note8_check --shots=<folder>
## It prints "note8_check: <n> checks, <k> failures".
##
## WHO USES IT: main.gd loads it for --test=note8_check (it calls setup()).

## The line this check puts on the plate itself, under the morale meter's name.
const OTHER := "MORALE check line"
## Frames before the cases start, so that the HUD is laid out.
const SETTLE := 30
## Frames at most; a run that is still going then has failed.
const TOO_LONG := 3000

## The match.
var world: World
## How many checks ran.
var checks := 0
## How many of them failed.
var fails := 0
## Frames seen so far.
var _seen := 0
## True once the cases have started.
var _started := false


## main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w
	process_mode = Node.PROCESS_MODE_ALWAYS
	world.minion_director.next_wave = INF


## Wait for the HUD, run the cases once, print the closing line and quit.
func _process(_dt: float) -> void:
	_seen += 1
	if _seen > TOO_LONG:
		print("note8_check: FAIL timeout: the cases did not finish")
		get_tree().quit()
	if _started or world == null or _seen < SETTLE or world.phase != "play":
		return
	var hud := get_tree().root.find_child("Hud", true, false) as Hud
	if hud == null:
		return
	_started = true
	await _run(hud)
	print("note8_check: %d checks, %d failures" % [checks, fails])
	get_tree().quit()


## Count one check and print its line.
func _check(label: String, ok: bool, seen: String) -> void:
	checks += 1
	if not ok:
		fails += 1
	print("note8_check: %s %s (%s)" % ["PASS" if ok else "FAIL", label, seen])


## Make team 0 far behind and look at the plate after each of the director's two ways of putting its words.
func _run(hud: Hud) -> void:
	_check("0g there is a window", DisplayServer.get_name() != "headless", DisplayServer.get_name())
	var director := ComebackDirector.ensure(world)
	director.enable_banner()
	director.behind_until = [world.time + 1000.0, -1.0]
	_check("0g team 0 is far behind", director.is_behind(0), "behind until %.0f at %.0f" % [float(director.behind_until[0]), world.time])
	EconBanner.set_line(world, "morale", OTHER)
	director.refresh()
	_plate_case("1 after a payment", director)
	# Off again, so that the second way is read on its own.
	EconBanner.set_line(world, "comeback", "")
	director.update()
	_plate_case("2 in the update", director)
	await _picture(hud)


## The three checks of one way: no catch-up line, the other line still there, the words still worked out.
func _plate_case(tag: String, director: ComebackDirector) -> void:
	var plate := world.get_node_or_null("EconBanner") as EconBanner
	var lines: Dictionary = {}
	if plate != null:
		lines = plate.lines
	_check(tag + ": the plate holds no catch-up line", plate != null and not lines.has("comeback"), "lines %s" % [lines.keys()])
	_check(tag + " g: the other line stands on the plate", str(lines.get("morale", "")) == OTHER, str(lines.get("morale", "")))
	_check(tag + " g: the catch-up words are still worked out", director.banner_line.begins_with("CATCH-UP PAY: "), director.banner_line)


## Save the screen as it stands, when a folder was given.
func _picture(hud: Hud) -> void:
	var dir := str(Game.opt("shots", ""))
	if dir == "" or DisplayServer.get_name() == "headless":
		return
	for i in 10:
		hud._close_others(null)
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var path := dir.path_join("note8_plate.png")
	var err := get_viewport().get_texture().get_image().save_png(path)
	_check("3g the picture is saved", err == OK, "error %d" % err)
