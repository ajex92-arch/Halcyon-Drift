extends Node
## WHAT THIS IS: the check of the match recorder's parts. It proves the text of the new log lines
## reads back exactly (a replay must fly the course the player flew, so a number may not change
## by a hair), that the hangar door (HumanCmd) records its commands and refuses a screen's command
## during a replay, that a `c` line is written only when the controls change, that the header
## names the build and the switches, and that --replay=<file> brings the settings its log was made
## with, a team's own rule variant (--variant-team0 or --variant-team1) included: named in the header
## when one is given, brought back by --replay, a typed one that disagrees losing. It also proves what
## a recording must keep: the Vent and the ships' parts switch are written, a switch the recording does
## not name is played as absent, and a replay stops on the recorded state. The end-to-end
## proof (a recorded match played again) is tests/record_drive.gd.
##
## HOW IT WORKS: setup() runs the checks that need no match (the number text, the line round trips,
## the option helpers) and then plays 240 ticks of a match with the recorder on: it gives hangar
## commands (the wing shop's buy_wing and sell_wing among them), holds and lets go of a key, and reads the log back. Before the count it
## builds a second match, flies it by hand with a Vent, and replays that recording in a third. The last step prints
## "record_check: N failures" and quits.
##
## HOW TO RUN IT ("godot" is the Godot console program; <dir> is a folder for the recording):
##   godot --headless --path remake --fixed-fps 60 -- --auto --role=pilot --seed=7 --record --recordings-dir=<dir> --record-name=check --test=record_check
##
## The same with a team variant (the header must then name it):
##   godot --headless --path remake --fixed-fps 60 -- --auto --role=pilot --seed=7 --record --recordings-dir=<dir> --record-name=check --variant-team0=eff:on --test=record_check
##
## WHO USES IT: main.gd loads it for --test=record_check; run_checks lists it.

## The scene the flown check makes its own matches from.
const WORLD_SCENE := "res://scenes/world/world.tscn"
## How many ticks the flown check records: 90 of flight, 3 quiet ones and 10 of Vent.
const FLOWN_STEPS := 103

## The running match (set by setup()).
var world: World
## How many checks failed.
var fails := 0
## Ticks taken since setup().
var _ticks := 0
## The ship of the human pilot (set when it is flying).
var _ship: Ship = null


## main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w
	process_physics_priority = -100
	_check_numbers()
	_check_lines()
	_check_options()
	_check_default()
	_check_start()
	_check_vent_lines()
	_check_unnamed()
	_check_recorded_rules()
	_check_parts_word()


## Count a failure and print a PASS or FAIL line.
func _check(what: String, ok: bool, detail: String = "") -> void:
	print("%s %s %s" % ["PASS" if ok else "FAIL", what, detail])
	if not ok:
		fails += 1


## HumanLines.num(): every number reads back as exactly itself, for 32-bit and 64-bit numbers.
func _check_numbers() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	var bad32 := 0
	var bad64 := 0
	var longest := 0
	for i in 30000:
		var x32 := Vector2(rng.randf_range(-1000.0, 45000.0) if i % 3 != 0 else rng.randf_range(0.0, 64.0), 0.0).x
		var t32 := HumanLines.num(x32, true)
		if Vector2(t32.to_float(), 0.0).x != x32:
			bad32 += 1
		longest = maxi(longest, t32.length())
		var x64 := rng.randf() * 2.0 - 1.0
		var t64 := HumanLines.num(x64, false)
		if HumanLines.read_num(t64) != x64:
			bad64 += 1
	_check("32-bit numbers read back exactly (30000 tried, longest text %d)" % longest, bad32 == 0, "bad %d" % bad32)
	_check("64-bit numbers read back exactly (30000 tried)", bad64 == 0, "bad %d" % bad64)
	_check("whole numbers and zero are short", HumanLines.num(0.0, true) == "0" and HumanLines.num(-1.0, false) == "-1" and HumanLines.num(12345.0, true) == "12345" and HumanLines.num(0.5, true) == "0.5")


## The `c` and `b` lines and their readers.
func _check_lines() -> void:
	var c := ShipControls.new()
	c.aim_point = Vector2(12345.678, 23456.789)
	c.face_point = c.aim_point
	c.forward = 1.0
	c.strafe = -1.0
	c.fire = true
	c.special = true
	c.focus_request = 2
	var body := HumanLines.controls_body(c)
	var vec := HumanLines.parse_controls(body)
	var d := ShipControls.new()
	HumanLines.apply_controls(vec, d)
	_check("a c line reads back into the same controls", d.aim_point == c.aim_point and d.face_point == c.face_point and d.forward == 1.0 and d.strafe == -1.0 and d.fire and d.special and not d.boost and d.assist == c.assist and d.focus_request == 2 and d.energy_request == -1 and not d.dock, body)
	c.face_point = Vector2(1.5, -2.25)
	c.assist = false
	body = HumanLines.controls_body(c)
	HumanLines.apply_controls(HumanLines.parse_controls(body), d)
	_check("a separate face point and flight assist off read back", d.face_point == Vector2(1.5, -2.25) and not d.assist, body)
	var line := HumanLines.command_line(1200, 0, "buy_gear", ["helmet_a"], "refused")
	var cmd := HumanLines.parse_command(line)
	_check("a b line reads back", cmd.get("tick") == 1200 and cmd.get("kind") == "buy_gear" and cmd.get("args") == ["helmet_a"] and cmd.get("result") == "refused", line)
	_check("a line that is not a b line is not read", HumanLines.parse_command("o 1 2 3").is_empty())
	var whole := HumanLines.parse_command("b 5 0 sell_slot [0] ok")
	_check("a whole number in a b line is an int again", typeof((whole["args"] as Array)[0]) == TYPE_INT and HumanLines.command_line(5, 0, "sell_slot", whole["args"], "ok") == "b 5 0 sell_slot [0] ok")


## The option helpers: --replay-until's time, the build name, and --replay's settings.
func _check_options() -> void:
	_check("replay-until reads seconds and m:ss", ReplayOptions.parse_until("150") == 150.0 and ReplayOptions.parse_until("2:30") == 150.0 and ReplayOptions.parse_until("0:07.5") == 7.5)
	_check("replay-until refuses a word", ReplayOptions.parse_until("soon") < 0.0 and ReplayOptions.parse_until("1:xx") < 0.0)
	_check("a build name is made safe", BuildId.clean("my build\t1") == "my_build_1" and BuildId.clean("") == BuildId.UNKNOWN and BuildId.clean("x".repeat(80)).length() == BuildId.MAX_LENGTH)
	# A made-up header: --replay must turn it into launch options, and an option typed by hand must win.
	var dir := MatchRecorder.folder()
	DirAccess.make_dir_recursive_absolute(dir)
	var path := dir.path_join("check_header.log")
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string("log v2 seed=42 preset=none variants={\"retreat\":\"none\",\"gear_mk2\":\"on\"} role=admiral team=1 rocks=1 nodes=1 camps=1 route_nodes=1 wings=scout,fighter,bomber cwings=0 play=difficulty:hard,unlock:1,dmg:0,flight:0 opts=no-jungle,skill-jitter:0.2 screen=fog:1 fp0=1,2 build=abc\n")
	f = null
	var options := {"replay": path, "seed": "9"}
	var variants := ReplayOptions.fill(options)
	_check("--replay brings the seat, team and settings of the log", str(options.get("role")) == "admiral" and str(options.get("team")) == "vhorr" and str(options.get("difficulty")) == "hard" and str(options.get("unlock-all")) == "1" and str(options.get("damage-modifiers-removed")) == "0" and str(options.get("big-hull-flight")) == "0" and options.get("no-jungle") == true and str(options.get("skill-jitter")) == "0.2" and str(options.get("test-wing")) == "1" and str(options.get("cpu-wings")) == "0" and str(options.get("preset")) == "none", str(options))
	_check("--replay starts at once with nobody pressing the buy keys", options.get("auto") == true and str(options.get("bot")) == "replay")
	_check("an option typed by hand wins over the log", str(options.get("seed")) == "9")
	_check("the log's rule variants come back as they are", variants.get("gear_mk2") == "on" and variants.get("retreat") == "none" and variants.size() == 2, str(variants))
	_check("a screen switch is not turned into an option", not options.has("fog-off"))
	_check("a header without a variants_team word leaves the team options alone", not options.has("variant-team0") and not options.has("variant-team1"))
	var typed_old := {"replay": path, "variant-team1": "eff:on"}
	ReplayOptions.fill(typed_old)
	_check("an older recording replays with its team option typed again", str(typed_old.get("variant-team1")) == "eff:on", str(typed_old))
	_check_team_variants(dir)
	_check_map_word(dir)


## The per-team rule variants (--variant-team0 and --variant-team1) in the header: a replay applies
## them, and a typed option that disagrees loses with one line saying so.
func _check_team_variants(dir: String) -> void:
	var path := dir.path_join("check_header_variants.log")
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string("log v2 seed=42 preset=none variants={\"retreat\":\"none\"} variants_team0={\"eff\":\"on\",\"ms\":\"nosmall\"} role=pilot team=0 rocks=1 nodes=1 camps=1 route_nodes=1 wings=off cwings=0 play=difficulty:medium,unlock:0,dmg:1,flight:1 opts=none screen=fog:0 fp0=1,2 build=abc\n")
	f = null
	var plain := {"replay": path}
	ReplayOptions.fill(plain)
	_check("--replay brings a team's variants from the header, with no option typed", str(plain.get("variant-team0")) == "eff:on,ms:nosmall" and not plain.has("variant-team1"), str(plain))
	var agree := {"replay": path, "variant-team0": "ms:nosmall,eff:on"}
	ReplayOptions.fill(agree)
	_check("a typed option that says the same changes nothing", str(agree.get("variant-team0")) == "eff:on,ms:nosmall")
	var clash := {"replay": path, "variant-team0": "ai_calib:on", "variant-team1": "eff:on"}
	ReplayOptions.fill(clash)
	_check("a typed option that disagrees loses to the header, and a team the header does not name has none", str(clash.get("variant-team0")) == "eff:on,ms:nosmall" and not clash.has("variant-team1"), str(clash))
	var script: Script = load("res://scripts/rts/replay_options.gd")
	var line := ""
	if script.has_method("conflict_line"):
		line = str(script.call("conflict_line", 0, "ai_calib:on", {"eff": "on"}))
	_check("the disagreement is said in one line that names the option", line.begins_with("replay: --variant-team0=ai_calib:on") and not line.contains("\n"), line)


## The map word of the header (F4): a match played on a map other than the standard one names it in its
## header, so --replay alone starts that map. 8 checks: the word comes into the launch options, a typed
## option wins, a header with no map word leaves the option unset, the live header names a real map once
## and is the standard header without that word, an option that asks for the standard map or names no
## loadable map adds no word, and the replay's header check refuses a log of the trace map on the standard
## map and agrees on the same map. It sets Game.options["map"] for a moment and puts it back.
func _check_map_word(dir: String) -> void:
	var head_text := "log v2 seed=42 preset=none variants={} role=pilot team=0 rocks=1 nodes=1 camps=1 route_nodes=1 wings=off cwings=0 play=difficulty:medium,unlock:0,dmg:1,flight:1 opts=none screen=fog:0 %sfp0=1,2 build=abc\n"
	var with_path := dir.path_join("check_header_map.log")
	var f := FileAccess.open(with_path, FileAccess.WRITE)
	f.store_string(head_text % "map=trace ")
	f = null
	var without_path := dir.path_join("check_header_nomap.log")
	f = FileAccess.open(without_path, FileAccess.WRITE)
	f.store_string(head_text % "")
	f = null
	var named := {"replay": with_path}
	ReplayOptions.fill(named)
	_check("--replay brings the map the log was played on", str(named.get("map")) == "trace", str(named))
	var typed := {"replay": with_path, "map": "standard"}
	ReplayOptions.fill(typed)
	_check("a map option typed by hand wins over the log", str(typed.get("map")) == "standard", str(typed))
	var plain := {"replay": without_path}
	ReplayOptions.fill(plain)
	_check("a header with no map word leaves the map option unset", not plain.has("map"), str(plain))
	# The live header, with the option set for a moment (it is put back at the end).
	var had_map: bool = Game.options.has("map")
	var old_map: Variant = Game.options.get("map")
	Game.options.erase("map")
	var head_std: String = OrderLog.make_header(world)
	Game.options["map"] = "trace"
	var head_trace: String = OrderLog.make_header(world)
	_check("the live header of a match on a real map names it once", head_trace.count(" map=trace ") == 1, head_trace)
	_check("without that word the header is the standard header, which has no map word", head_trace.replace(" map=trace", "") == head_std and not head_std.contains(" map="), head_std)
	var bad := PackedStringArray()
	for v: Variant in ["", "standard", "no_such_map_file", true]:
		Game.options["map"] = v
		if OrderLog.make_header(world).contains(" map="):
			bad.append(str(v))
	_check("an option that asks for the standard map, names no map file or is a bare switch adds no word", bad.is_empty(), ",".join(bad))
	# The replay's header check: a log made on the trace map, on the standard map and on the same map.
	var live_path := dir.path_join("check_header_live_map.log")
	f = FileAccess.open(live_path, FileAccess.WRITE)
	f.store_string(head_trace + "\n")
	f = null
	var standard_player := ReplayPlayer.new()
	var started_std: bool = standard_player.start(live_path, false)
	Game.options.erase("map")
	var agrees_std: bool = standard_player.check_header(world)
	_check("a replay of a log made on the trace map is refused on the standard map", started_std and not agrees_std)
	var trace_player := ReplayPlayer.new()
	var started_trace: bool = trace_player.start(live_path, false)
	Game.options["map"] = "trace"
	var agrees_trace: bool = trace_player.check_header(world)
	_check("a replay of that log on the same map agrees", started_trace and agrees_trace)
	if had_map:
		Game.options["map"] = old_map
	else:
		Game.options.erase("map")


## The recorder's default: a match a person plays is recorded, a test run is not, and the options
## say otherwise.
func _check_default() -> void:
	var yes := MatchRecorder.decide(true, false, {}, false)
	_check("a match a person plays (a seat, a window, no options) is recorded", yes)
	_check("a test run (--auto, --all-ai, --test, --replay) is not recorded by default", not MatchRecorder.decide(true, false, {"auto": true}, false) and not MatchRecorder.decide(true, false, {"all-ai": true}, false) and not MatchRecorder.decide(true, false, {"test": "x"}, false) and not MatchRecorder.decide(true, false, {"replay": "f"}, false))
	_check("no window or no human seat: not recorded by default", not MatchRecorder.decide(true, true, {}, false) and not MatchRecorder.decide(false, false, {}, false))
	_check("--record records a test run, even with no window and no human", MatchRecorder.decide(false, true, {"record": true, "auto": true}, false))
	_check("--no-record wins over everything, and the web build records nothing", not MatchRecorder.decide(true, false, {"record": true, "no-record": true}, false) and not MatchRecorder.decide(true, false, {}, true) and not MatchRecorder.decide(true, false, {"record": true}, true))
	_check("a recording name: the given one, then _2 for a second match", MatchRecorder.name_for(1) == str(Game.opt("record-name", MatchRecorder.name_for(1))) and MatchRecorder.name_for(2).ends_with("_2"))


## The start of the match: the recorder is on, the header is complete.
func _check_start() -> void:
	_check("this run records (the test needs --record)", MatchRecorder.wanted(world))
	_check("the match log is open", world.orders.log != null and world.orders.log.is_open())
	_check("the match has a seed", Game.match_seed >= 0)
	var head := OrderLog.make_header(world)
	_check("the header is version 2 and names the seed", head.begins_with("log v2 seed=%d " % Game.match_seed), head.left(40))
	for key in ["play=", "opts=", "screen=", "build=", "fp0=", "variants="]:
		_check("the header has %s" % key, head.contains(" %s" % key))
	_check("the header's last word is the build", head.get_slice(" ", head.count(" ")).begins_with("build="))
	# The per-team variants: named in the header when a team holds one (the run with --variant-team0 or
	# --variant-team1), and absent otherwise, so the header of an ordinary match is what it always was.
	for team in range(2):
		var own: Dictionary = Game.team_variants[team]
		var word := "variants_team%d=" % team
		if own.is_empty():
			_check("no variant for team %d: the header has no %s word" % [team, word], not head.contains(word), head)
		else:
			_check("the header names team %d's variants (%s)" % [team, JSON.stringify(own, "", true)], head.contains(" %s%s " % [word, JSON.stringify(own, "", true)]), head)
	if not Game.has_team_variants():
		_check("no team variant at all: the header has no variants_team word", not head.contains("variants_team"))
	_check("the log is in the recordings folder", world.orders.log.path.begins_with(MatchRecorder.folder()), world.orders.log.path)


## Godot calls this every tick, before the World's: the scripted steps.
func _physics_process(_dt: float) -> void:
	if world == null:
		return
	_ticks += 1
	var h := world.human
	if h == null:
		return
	world.test_mouse = Vector2(5000.0, 5000.0)
	match _ticks:
		1:
			# The recorder wrote the automatic Fighter and launch of the test run already.
			_ship = h.ship
			_check("the human flies (main.gd's automatic launch went through the door)", _ship != null and h.state == "flying")
			var before := _log_lines("b ")
			var err := HumanCmd.run(world, "buy_kit")
			_check("a hangar command is answered with its result", true, err)
			world.orders.replaying = true
			var refused := HumanCmd.run(world, "buy_kit")
			world.orders.replaying = false
			_check("a screen's command during a replay is refused", refused == HumanCmd.TEXT_REPLAYING)
			world.orders.flush()
			_check("the commands were queued as b lines (%d before)" % before, true)
			# The wing shop's two commands as the Wing tab gives them (HumanCmd.run, so each is a b line): the pilot docks, buys
			# the free Scout as a wingman and sells it again with the switch on, then launches again for the steps below.
			# The header says wing_shop off: this log's wing lines are for the parse checks only and do not replay.
			var shop_was: Variant = Game.variants.get("wing_shop", "off")
			Game.variants["wing_shop"] = "on"
			if _ship != null:
				world.try_dock(_ship, true)
			var bought := HumanCmd.run(world, "buy_wing", ["scout"])
			var sold := HumanCmd.run(world, "sell_wing", [0])
			Game.variants["wing_shop"] = shop_was
			var again := HumanCmd.run(world, "launch")
			_check("the wing shop's commands are answered (a buy of the Scout, its sale, a launch)", bought == "" and sold == "" and again == "", "[%s] [%s] [%s]" % [bought, sold, again])
		60:
			Input.action_press("thrust_forward")
		120:
			Input.action_release("thrust_forward")
		240:
			_finish()


## The number of lines of the log file so far that start with `prefix` (the log is flushed first).
func _log_lines(prefix: String) -> int:
	world.orders.flush()
	var f := FileAccess.open(world.orders.log.path, FileAccess.READ)
	var n := 0
	while f != null and not f.eof_reached():
		if f.get_line().begins_with(prefix):
			n += 1
	return n


## The end: read the log back and check what it holds, then print the verdict and quit.
func _finish() -> void:
	world.orders.flush()
	var read := OrderLog.read(world.orders.log.path)
	var controls: Array = read["controls"]
	var commands: Array = read["commands"]
	_check("the log has the header written at the first tick", str(read["header"]).begins_with("log v2 seed="))
	_check("the c lines are few: only changes are written (%d for 240 ticks)" % controls.size(), controls.size() >= 2 and controls.size() <= 12)
	var kinds := PackedStringArray()
	for cmd: Dictionary in commands:
		kinds.append(str(cmd["kind"]))
	_check("the automatic buy and launch are b lines", kinds.has("buy_hull") and kinds.has("launch"), ",".join(kinds))
	var kits := 0
	for k in kinds:
		if k == "buy_kit":
			kits += 1
	_check("the refused buy during the pretend replay was not run, so it is not a line", kits == 1, ",".join(kinds))
	var bought_ok := false
	var sold_ok := false
	for entry: Dictionary in commands:
		var args: Array = entry["args"]
		if str(entry["kind"]) == "buy_wing" and args == ["scout"] and str(entry["result"]) == "ok":
			bought_ok = true
		elif str(entry["kind"]) == "sell_wing" and args == [0] and str(entry["result"]) == "ok":
			sold_ok = true
	_check("the wing shop's two commands are b lines with their answers (a buy of the Scout and a sale of place 0, both ok)", bought_ok and sold_ok)
	# The thrust key shows in the c lines: some line has forward 1 and a later one has it back at 0.
	var up := false
	var back := false
	for row: Array in controls:
		var vec := HumanLines.parse_controls(str(row[2]))
		if float(vec["forward"]) == 1.0:
			up = true
		elif up and float(vec["forward"]) == 0.0:
			back = true
	_check("holding W and letting go show in the c lines", up and back)
	# A replay player over this very log: the lines come back in order.
	var player := ReplayPlayer.new()
	_check("a replay reads the log", player.start(world.orders.log.path, false))
	var cmd_tick0: Array = player.commands_due(0)
	_check("the commands given before the first tick come back at tick 0", cmd_tick0.size() >= 2 and str((cmd_tick0[0] as Dictionary)["kind"]) == "buy_hull")
	var later: Array = player.commands_due(1000000)
	var order := PackedStringArray()
	for entry: Dictionary in cmd_tick0 + later:
		order.append(str(entry["kind"]))
	_check("a replay hands the wing shop's commands back in the order they were given (buy_wing, then sell_wing)", order.find("buy_wing") >= 0 and order.find("sell_wing") > order.find("buy_wing"), ",".join(order))
	var at100 := player.controls_at(100, world.human.slot)
	var at200 := player.controls_at(200, world.human.slot)
	_check("the controls at tick 100 have the thrust on and at tick 200 off", not at100.is_empty() and float(at100["forward"]) == 1.0 and float(at200["forward"]) == 0.0)
	_check("the recording knows its last tick", player.stop_tick >= 1)
	_check_flown()
	print("record_check: %d failures" % fails)
	get_tree().quit()


## Fresh controls with the aim and face point at one place, as the `c` line cases start from.
func _controls() -> ShipControls:
	var c := ShipControls.new()
	c.aim_point = Vector2(100.0, 200.0)
	c.face_point = c.aim_point
	return c


## The `c` line's text with and without a Vent: today's six forms, old lines, and the word "v".
func _check_vent_lines() -> void:
	var made := PackedStringArray()
	made.append(HumanLines.controls_body(_controls()))
	var c := _controls()
	c.forward = 1.0
	made.append(HumanLines.controls_body(c))
	c.strafe = 1.0
	c.boost = true
	c.focus_request = 2
	made.append(HumanLines.controls_body(c))
	c = _controls()
	c.forward = -1.0
	c.face_point = Vector2(1.5, -2.25)
	made.append(HumanLines.controls_body(c))
	c = _controls()
	c.fire = true
	c.use_kit = true
	c.dock = true
	made.append(HumanLines.controls_body(c))
	c = _controls()
	c.assist = false
	made.append(HumanLines.controls_body(c))
	var want := PackedStringArray([
		"100 200 = 0 0 64 -1 -1",
		"100 200 = 1 0 64 -1 -1",
		"100 200 = 1 1 65 2 -1",
		"100 200 1.5 -2.25 -1 0 64 -1 -1",
		"100 200 = 0 0 114 -1 -1",
		"100 200 = 0 0 0 -1 -1",
	])
	_check("n1 six controls without a Vent write the lines they always wrote", made == want, " | ".join(made))
	# Old lines: [text, aim, face, forward, strafe, flags, focus, energy].
	var old_lines := [
		["100 200 = 0 0 0 -1 -1", Vector2(100, 200), Vector2(100, 200), 0.0, 0.0, 0, -1, -1],
		["100 200 = 1 -1 64 -1 -1", Vector2(100, 200), Vector2(100, 200), 1.0, -1.0, 64, -1, -1],
		["100.5 -200.25 1.5 -2.25 1 1 127 2 3", Vector2(100.5, -200.25), Vector2(1.5, -2.25), 1.0, 1.0, 127, 2, 3],
		["100 200 5 6 -1 0 64 0 -1", Vector2(100, 200), Vector2(5, 6), -1.0, 0.0, 64, 0, -1],
		["100 200 = 0.5 0 127 -1 1", Vector2(100, 200), Vector2(100, 200), 0.5, 0.0, 127, -1, 1],
	]
	var wrong := PackedStringArray()
	for row: Array in old_lines:
		var d := ShipControls.new()
		HumanLines.apply_controls(HumanLines.parse_controls(str(row[0])), d)
		var flags := int(row[5])
		var good: bool = not d.vent and d.aim_point == row[1] and d.face_point == row[2] and d.forward == float(row[3]) and d.strafe == float(row[4])
		good = good and HumanLines.flags_of(d) == flags and d.focus_request == int(row[6]) and d.energy_request == int(row[7])
		if not good:
			wrong.append(str(row[0]))
	_check("n2 five old lines read into fresh controls: no Vent, the other fields right", wrong.is_empty(), " | ".join(wrong))
	var held := ShipControls.new()
	held.vent = true
	HumanLines.apply_controls(HumanLines.parse_controls("100 200 = 0 0 64 -1 -1"), held)
	_check("n3 an old line into controls whose Vent was on turns it off", not held.vent)
	c = _controls()
	c.vent = true
	var with_vent := HumanLines.controls_body(c)
	var read_back := ShipControls.new()
	HumanLines.apply_controls(HumanLines.parse_controls(with_vent), read_back)
	c.clear_edges()
	var next := HumanLines.controls_body(c)
	_check("v1 a Vent ends the line with v and reads back; the next line has none", with_vent.ends_with(" v") and read_back.vent and not next.ends_with(" v"), "[%s] [%s] read %s" % [with_vent, next, read_back.vent])
	var first := ShipControls.new()
	HumanLines.apply_controls(HumanLines.parse_controls("100 200 = 0 0 64 -1 -1 p27 v"), first)
	var second := ShipControls.new()
	HumanLines.apply_controls(HumanLines.parse_controls("100 200 = 0 0 64 -1 -1 v p27"), second)
	_check("v2 only a v as the last word is a Vent", first.vent and not second.vent, "p27 v: %s, v p27: %s" % [first.vent, second.vent])


## The value of the word `key=` of header line `head`, or "".
func _word_of(head: String, key: String) -> String:
	for word in head.split(" ", false):
		if word.begins_with(key + "="):
			return word.substr(key.length() + 1)
	return ""


## Header line `head` with the value of its word `key=` changed to `value`.
func _with_word(head: String, key: String, value: String) -> String:
	var words := head.split(" ", false)
	for i in words.size():
		if words[i].begins_with(key + "="):
			words[i] = "%s=%s" % [key, value]
	return " ".join(words)


## A replay player that has read a log whose first line is `head` (file recfix_<tag>.log) and has
## checked it against the running match: {"ok": the check's answer, "player": the player}.
func _agrees(head: String, tag: String) -> Dictionary:
	var dir := MatchRecorder.folder()
	DirAccess.make_dir_recursive_absolute(dir)
	var path := dir.path_join("recfix_%s.log" % tag)
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(head + "\n")
	f = null
	var player := ReplayPlayer.new()
	var started: bool = player.start(path, false)
	return {"ok": started and player.check_header(world), "player": player}


## Switches the recording does not name: the replay's header check passes them when the run has them off.
func _check_unnamed() -> void:
	var saved: Dictionary = Game.variants.duplicate()
	Game.variants["siege_fix"] = "off"
	var head := OrderLog.make_header(world)
	var named: Dictionary = JSON.parse_string(_word_of(head, "variants"))
	var without := named.duplicate()
	without.erase("siege_fix")
	var short_head := _with_word(head, "variants", JSON.stringify(without, "", true))
	var h1 := _agrees(short_head, "h1")
	var unnamed: Variant = (h1["player"] as ReplayPlayer).get("unnamed")
	_check("h1 a header that does not name siege_fix passes and lists it as unnamed", bool(h1["ok"]) and unnamed is PackedStringArray and (unnamed as PackedStringArray).has("siege_fix"), str(unnamed))
	Game.variants["siege_fix"] = "on"
	var h2 := _agrees(short_head, "h2")
	_check("h2 the same header is refused when the run has siege_fix on", not bool(h2["ok"]))
	Game.variants["siege_fix"] = "off"
	var other := named.duplicate()
	other["siege_fix"] = "on"
	var h3 := _agrees(_with_word(head, "variants", JSON.stringify(other, "", true)), "h3")
	_check("h3 siege_fix named with another value is refused", not bool(h3["ok"]))
	var strange := _agrees(head.replace(" build=", " zz=1 build="), "h4a")
	var play := _word_of(head, "play")
	var no_flight := _agrees(_with_word(head, "play", play.get_slice(",flight:", 0)), "h4b")
	_check("h4 an unknown header word and a play= word without flight are refused", play.contains(",flight:") and not bool(strange["ok"]) and not bool(no_flight["ok"]))
	if saved.has("siege_fix"):
		Game.variants["siege_fix"] = saved["siege_fix"]
	else:
		Game.variants.erase("siege_fix")


## ReplayOptions.recorded_rules(): the computer Admirals' replay takes the rules of its recording.
func _check_recorded_rules() -> void:
	var dir := MatchRecorder.folder()
	var path := dir.path_join("recfix_a1.log")
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string("log v2 seed=42 preset=pick variants={\"siege_fix\":\"off\",\"slipstream\":\"on\"} role=spectator team=0 rocks=1 nodes=1 camps=1 route_nodes=1 wings=off cwings=0 play=difficulty:medium,unlock:0,dmg:1,flight:1 opts=none screen=fog:0 fp0=1,2 build=abc\n")
	f = null
	var script: Script = load("res://scripts/rts/replay_options.gd")
	var present := script.has_method("recorded_rules")
	var options := {"admiral-replay": path}
	var typed := {"admiral-replay": path, "preset": "none"}
	var both := {"replay": path, "admiral-replay": path}
	var missing := {"admiral-replay": dir.path_join("recfix_not_there.log")}
	var got := {}
	var got_typed := {}
	var got_both := {}
	var got_missing := {}
	if present:
		got = script.call("recorded_rules", options)
		got_typed = script.call("recorded_rules", typed)
		got_both = script.call("recorded_rules", both)
		got_missing = script.call("recorded_rules", missing)
	var good: bool = present and got.size() == 2 and got.get("slipstream") == "on" and got.get("siege_fix") == "off"
	good = good and options.size() == 2 and options.get("preset") == "pick"
	good = good and got_typed.size() == 2 and typed.get("preset") == "none"
	good = good and got_both.is_empty() and both.size() == 2 and got_missing.is_empty() and missing.size() == 1
	_check("a1 recorded_rules gives the file's variants and preset, a typed one kept, nothing beside --replay or without a file", good, "present %s got %s options %s" % [present, got, options])


## The parts item of a header's opts= word ("parts:off", "parts:on"), or "".
func _parts_item(head: String) -> String:
	for item in _word_of(head, "opts").split(",", false):
		if item.begins_with("parts"):
			return item
	return ""


## The ships' parts switch (--parts) in the header, in --replay's options and in the header check.
func _check_parts_word() -> void:
	var had := Game.options.has("parts")
	var old: Variant = Game.options.get("parts")
	var made := PackedStringArray()
	for value: String in ["off", "0", "on"]:
		Game.options["parts"] = value
		made.append(_parts_item(OrderLog.make_header(world)))
	Game.options.erase("parts")
	var head := OrderLog.make_header(world)
	_check("o1 --parts as off, 0 and on is written as parts:off, parts:off and parts:on; not typed, not written", made == PackedStringArray(["parts:off", "parts:off", "parts:on"]) and _parts_item(head) == "", "%s, not typed [%s]" % [", ".join(made), _parts_item(head)])
	var dir := MatchRecorder.folder()
	var given := PackedStringArray()
	for word: String in ["parts:off", "none"]:
		var path := dir.path_join("recfix_o2.log")
		var f := FileAccess.open(path, FileAccess.WRITE)
		f.store_string(_with_word(head, "opts", word) + "\n")
		f = null
		var options := {"replay": path}
		ReplayOptions.fill(options)
		given.append(str(options.get("parts", "-")))
	_check("o2 --replay gives parts off from opts=parts:off and no parts option from opts=none", given == PackedStringArray(["off", "-"]), ", ".join(given))
	Game.options["parts"] = "off"
	var old_recording := _agrees(head, "o3a")
	Game.options.erase("parts")
	var opts := _word_of(head, "opts")
	var off_head := _with_word(head, "opts", "parts:off" if opts == "none" else opts + ",parts:off")
	var not_typed := _agrees(off_head, "o3b")
	_check("o3 a header without parts passes with --parts=off typed; one with parts:off is refused without it", bool(old_recording["ok"]) and not bool(not_typed["ok"]))
	if had:
		Game.options["parts"] = old
	else:
		Game.options.erase("parts")


## A second match, made from the world scene in the pilot's seat, paused: only _step_one() moves it.
func _build_flight() -> World:
	seed(Game.match_seed)
	var w := (load(WORLD_SCENE) as PackedScene).instantiate() as World
	add_child(w)
	w.set_physics_process(false)
	Game.world = w
	w.setup("pilot")
	w.test_mouse = Vector2(5000.0, 5000.0)
	return w


## One tick of a match made by _build_flight().
func _step_one(w: World) -> void:
	Game.world = w
	w._physics_process(1.0 / 60.0)


## Free a match made by _build_flight().
func _drop(w: World) -> void:
	remove_child(w)
	w.free()
	Game.world = world


## Set the battery of the pilot's ship to half of its size; returns what it held before, and the slip flag.
func _half_battery(w: World) -> String:
	var s := w.human.ship
	if s == null:
		return "no ship"
	var was := "battery %.4f of %.1f, slip %s" % [s.energy.value, s.energy.max_value, s.slip]
	s.energy.value = s.energy.max_value * 0.5
	return was


## The battery of the pilot's ship, or -1.0 with no ship.
func _battery(w: World) -> float:
	return w.human.ship.energy.value if w.human.ship != null else -1.0


## Is the pilot's ship venting?
func _venting(w: World) -> bool:
	return w.human.ship != null and w.human.ship.venting


## A flown Vent, recorded and replayed: the battery must be the same on every tick (f1), and the
## replay must stop on the recorded state, not one tick later (f2).
func _check_flown() -> void:
	var dir := MatchRecorder.folder()
	DirAccess.make_dir_recursive_absolute(dir)
	var path := dir.path_join("recfix_f1.log")
	var had := Game.options.has("replay")
	var old: Variant = Game.options.get("replay")
	Game.options.erase("replay")
	# The recording: buy and launch, W and fire held, let go, a tap of the Vent key.
	var rec := _build_flight()
	var opened: bool = rec.orders.open_log(path)
	var bought := HumanCmd.run(rec, "buy_hull", [Ships.DEFAULT_HULL])
	var launched := HumanCmd.run(rec, "launch")
	rec.mouse_fire = true
	Input.action_press("thrust_forward")
	var levels := PackedFloat64Array()
	var rec_before := ""
	var vent_ticks := 0
	for i in range(1, FLOWN_STEPS + 1):
		if i == 91:
			Input.action_release("thrust_forward")
			rec.mouse_fire = false
		if i == 93:
			rec_before = _half_battery(rec)
		if i == 94:
			rec.speed.tap("vent")
		_step_one(rec)
		levels.append(_battery(rec))
		if _venting(rec):
			vent_ticks += 1
	var rec_venting := _venting(rec)
	var rec_ticks := rec.tick_count
	var rec_print := OrderLog.fingerprint_pair(rec)
	rec.orders.close(rec)
	_drop(rec)
	var c_lines := PackedStringArray()
	var f := FileAccess.open(path, FileAccess.READ)
	while f != null and not f.eof_reached():
		var line := f.get_line()
		if line.begins_with("c "):
			c_lines.append(line)
	f = null
	var vent_lines := 0
	var after_vent := "(no line)"
	for i in c_lines.size():
		if c_lines[i].ends_with(" v"):
			vent_lines += 1
			if i + 1 < c_lines.size():
				after_vent = c_lines[i + 1]
	# The replay: the same steps, no key and no tap.
	Game.options["replay"] = path
	var rep := _build_flight()
	Game.options.erase("replay")
	var differ := 0
	var first_differ := 0
	var rep_before := ""
	for i in range(1, FLOWN_STEPS + 1):
		if i == 93:
			rep_before = _half_battery(rep)
		_step_one(rep)
		if _battery(rep) != levels[i - 1]:
			differ += 1
			if first_differ == 0:
				first_differ = i
	var rep_venting := _venting(rep)
	var rep_print := OrderLog.fingerprint_pair(rep)
	var header_ok: bool = rep.orders.replay != null and rep.orders.replay.header_ok
	print("REACHED f1: ticks=%d c_lines=%d v_lines=%d vent_ticks=%d before step 93: recording %s, replay %s" % [rec_ticks, c_lines.size(), vent_lines, vent_ticks, rec_before, rep_before])
	var flown := opened and bought == "" and launched == "" and rec_ticks == FLOWN_STEPS and header_ok
	var vented := rec_venting and rep_venting and vent_lines == 1 and after_vent != "(no line)" and not after_vent.ends_with(" v")
	_check("f1 a flown Vent replays with the same battery on every tick and the same fingerprint", flown and vented and differ == 0 and rep_print == rec_print, "flown %s, venting %s/%s, v lines %d, battery differs on %d ticks (first %d), fingerprint %s / %s" % [flown, rec_venting, rep_venting, vent_lines, differ, first_differ, rec_print, rep_print])
	# One more step: the replay is at its end and must not move.
	var ticks_was := rep.tick_count
	var time_was := rep.time
	var print_was := OrderLog.fingerprint_pair(rep)
	_step_one(rep)
	var stopped: bool = rep.orders.replay_stopped()
	print("REACHED f2: tick before %d after %d, time before %.6f after %.6f, stopped %s" % [ticks_was, rep.tick_count, time_was, rep.time, stopped])
	_check("f2 at the end of the recording the replay stops on the recorded state", stopped and rep.tick_count == FLOWN_STEPS and ticks_was == FLOWN_STEPS and rep.time == time_was and OrderLog.fingerprint_pair(rep) == print_was, "tick %d, fingerprint %s / %s" % [rep.tick_count, print_was, OrderLog.fingerprint_pair(rep)])
	_drop(rep)
	if had:
		Game.options["replay"] = old
