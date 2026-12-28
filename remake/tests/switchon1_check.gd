extends Node
## WHAT THIS IS: the check of which damage model a match plays: the new one is the standard rule, --variant can still ask
## for the old one, and a recording plays the one it was made with.
## HOW IT WORKS: each case gives Game the launch options of one start (a match log written here stands for a recording),
## lets Game read them by its own parser and reads the rules that came out. A recording made before the switch names the
## damage model "off" in its header, or does not name it at all. Nothing of the match is played: the run quits at once.
## WHO USES IT: main.gd with --test=switchon1_check.

## The cases that must run.
const EXPECTED_CHECKS := 9
## A header's rules that name the old damage model, the new one, and none at all.
const NAMES_OFF := "{\"damage_model\":\"off\",\"retreat\":\"systems_failure\"}"
const NAMES_ON := "{\"damage_model\":\"on\",\"retreat\":\"systems_failure\"}"
const NAMES_NONE := "{\"retreat\":\"systems_failure\"}"

## Cases counted and failed so far.
var checks := 0
var failures := 0


## main.gd calls this once, right after the World is built.
func setup(_w: World) -> void:
	_run.call_deferred()


## Run the cases, print the verdict and quit.
func _run() -> void:
	var rules := _start({})
	_case("a1_the_standard_rule", _eq("damage model", rules.get("damage_model", ""), "on") + _eq("abandon ship", rules.get("abandon_ship", ""), "off"))
	rules = _start({"variant": "damage_model:off"})
	_case("a2_the_old_way_stays", _eq("damage model", rules.get("damage_model", ""), "off"))
	rules = _start({"replay": _log("off", NAMES_OFF)})
	_case("a3_a_recording_that_names_it_off", _eq("damage model", rules.get("damage_model", ""), "off"))
	rules = _start({"replay": _log("none", NAMES_NONE)})
	_case("a4_a_recording_without_the_name", _eq("damage model is not on", rules.get("damage_model", "") != "on", true))
	rules = _start({"replay": _log("bare", "")})
	_case("a5_a_recording_without_any_rules", _eq("damage model", rules.get("damage_model", ""), "off"))
	rules = _start({"replay": _log("off", NAMES_OFF), "variant": "retreat:none"})
	_case("a6_a_recording_with_other_rules_typed", _eq("damage model", rules.get("damage_model", ""), "off") + _eq("the typed rule", rules.get("retreat", ""), "none"))
	rules = _start({"replay": _log("on", NAMES_ON)})
	_case("a7_a_recording_made_with_it_on", _eq("damage model", rules.get("damage_model", ""), "on"))
	rules = _start({"replay": _log("off", NAMES_OFF), "variant": "damage_model:on"})
	_case("a8_a_typed_model_wins", _eq("damage model", rules.get("damage_model", ""), "on"))
	rules = _start({"admiral-replay": _log("none", NAMES_NONE), "variant": "retreat:none"})
	_case("a9_the_computer_admirals_replay", _eq("damage model", rules.get("damage_model", ""), "off"))
	if checks != EXPECTED_CHECKS:
		failures += 1
		print("switchon1_check: FAIL count: %d cases ran, want %d" % [checks, EXPECTED_CHECKS])
	print("switchon1_check: %d checks, %d failures" % [checks, failures])
	if failures == 0:
		print("switchon1_check: 0 failures")
	get_tree().quit()


## Count one case: print "PASS name" when `what` is "", else "FAIL name: what".
func _case(case_name: String, what: String) -> void:
	checks += 1
	if what == "":
		print("switchon1_check: PASS %s" % case_name)
	else:
		failures += 1
		print("switchon1_check: FAIL %s: %s" % [case_name, what])


## The reading "want x, got y" when `got` is not `want`, else "".
func _eq(label: String, got: Variant, want: Variant) -> String:
	return "" if got == want else " %s: %s, want %s;" % [label, got, want]


## The rules of a start with the launch options `given` (and this run's own command line, which names no rules), read by
## Game's parser.
func _start(given: Dictionary) -> Dictionary:
	Game.options = given.duplicate()
	Game.call("_parse_options")
	return Game.variants.duplicate()


## Write a match log named `tag` whose header names the rules `rules` ("" for a header with no variants word) and return
## its path.
func _log(tag: String, rules: String) -> String:
	var path := "user://switchon1_%s.log" % tag
	var f := FileAccess.open(path, FileAccess.WRITE)
	var word := "" if rules == "" else " variants=%s" % rules
	f.store_line("log v2 seed=7 preset=%s role=spectator team=0 wings=off cwings=0" % word)
	f.close()
	return path
