extends Node
## WHAT THIS IS: the check for the key of the Recall feature (scripts/features/recall.gd), the
## feature of the "recall" rule variant. Recall is read from the period key, and T is the
## team wheel's alone. It prints one PASS or FAIL line for each thing it looks at, then
## "recall_key_check: N checks, M failures" and, when M is 0, "recall_key_check: 0 failures",
## and quits. Before the cases it prints a few INFO lines with facts it measured (what the key
## translator makes of the text Period, what the engine calls the key, the variant's state).
##
## HOW IT WORKS: setup() keeps the running match; the first physics frame runs every case in
## one go. Every expected value is worked from the game's own data (the events of the InputMap
## action, the variant key table, the key rows of every preset), except the pick itself: the
## key code KEY_PERIOD and its key text Period. The cases:
##   the action: the feature is installed, and its InputMap action recall has one event, the
##   period key by place on the keyboard; a press of the period key is that action and a press
##   of T is the team wheel's and not Recall's; the action really starts the human's recall;
##   the key tables: the variant key table names the period key for recall and no recall row
##   names T, so the Controls page's clash warning names the team wheel for T and warns about
##   the period key; the key Recall really reads is taken by no row on any of the six key
##   combinations (three home layouts times two wing command presets), and no two actions
##   share a key in any mode on any of them;
##   the words: the Keys page names T for the team wheel and no word recall, the home layout B
##   text still says T is the grid's, and the files of the feature no longer name T;
##   the translator: Period is a named key (parse, canonical, display, make_event, event_text).
## The keys are put back to the defaults at the end.
## HOW TO RUN IT ("godot" is the Godot console program; the variant must be on and the human
## must have a seat):
##   godot --headless --path remake --fixed-fps 60 -- --auto --role=pilot --seed=7 --variant=recall:on --test=recall_key_check
##
## WHO USES IT: main.gd loads it for --test=recall_key_check (it loads tests/<name>.gd, adds it
## after the World and calls setup()). Nothing in the game reads it.

## The key the move is about, by place on the keyboard (Godot's physical key code).
const PERIOD_CODE: int = KEY_PERIOD
## The text the translator writes for that key.
const PERIOD_TEXT := "Period"

## The running match (set by setup()).
var world: World
## How many checks ran.
var _checks := 0
## How many checks failed.
var _failures := 0
## True once the cases have run.
var _done := false


## main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w


## Godot calls this every tick: run the cases once (the start case waits a few frames), print
## the result and quit.
func _physics_process(_dt: float) -> void:
	if world == null or _done:
		return
	_done = true
	_facts()
	var wheel_before: Array = KeyMap.effective_keys("flying", "team_wheel")
	var feature := world.features.get("recall") as RecallFeature
	_installed(feature)
	_action_event()
	_period_and_t()
	_t_is_wheel()
	await _starts_recall(feature)
	_variant_table()
	_no_row_takes_it()
	_no_clash()
	_warning_for_t()
	_controls_text()
	_layout_b_text()
	_source_text()
	_defaults_again(wheel_before)
	_keycodes()
	print("recall_key_check: %d checks, %d failures" % [_checks, _failures])
	if _failures == 0:
		print("recall_key_check: 0 failures")
	get_tree().quit()


## Print one PASS or FAIL line and count the check (and a failure).
func _check(label: String, ok: bool, detail: String = "") -> void:
	_checks += 1
	if ok:
		print("PASS %s" % label)
	else:
		_failures += 1
		print("FAIL %s %s" % [label, detail])


## A key press event for the key `code`, by place on the keyboard (an action is matched by
## place, so an event with only keycode set would match nothing).
static func _press(code: int) -> InputEventKey:
	var ev := InputEventKey.new()
	ev.physical_keycode = code as Key
	ev.pressed = true
	return ev


## Every combination of the key presets: one preset of every group, as {group id: preset id}.
func _combos() -> Array:
	var out := [{}]
	for g: Dictionary in KeyMapData.PRESETS:
		var next := []
		for combo: Dictionary in out:
			for pid: String in g["presets"]:
				var c := combo.duplicate()
				c[g["id"]] = pid
				next.append(c)
		out = next
	return out


## Put the keys back to the defaults, then pick the presets of `combo`.
func _pick(combo: Dictionary) -> void:
	KeyMap.reset_to_defaults()
	for gid: String in combo:
		KeyMap.set_preset(gid, String(combo[gid]))


## The text of the one event of the InputMap action recall as the translator writes it for a
## press, or "" when the action has no such event.
func _recall_key_text() -> String:
	if not InputMap.has_action("recall"):
		return ""
	var evs: Array = InputMap.action_get_events("recall")
	if evs.is_empty() or not (evs[0] is InputEventKey):
		return ""
	var dup := (evs[0] as InputEventKey).duplicate() as InputEventKey
	dup.pressed = true
	return KeyCodes.event_text(dup)


## Print the facts the check measures before any case (the translator's reading of the key
## text, the engine's own name for the key, the state of the variant).
func _facts() -> void:
	var p := KeyCodes.parse(PERIOD_TEXT)
	print("INFO KeyCodes.parse(%s): ok=%s code=%s" % [PERIOD_TEXT, str(p["ok"]), str(p["code"])])
	print("INFO KeyCodes.canonical(%s): '%s'" % [PERIOD_TEXT, KeyCodes.canonical(PERIOD_TEXT)])
	print("INFO KeyCodes.display(%s): '%s'" % [PERIOD_TEXT, KeyCodes.display(PERIOD_TEXT)])
	print("INFO OS.get_keycode_string(KEY_PERIOD): '%s'" % OS.get_keycode_string(PERIOD_CODE as Key))
	print("INFO Game.variant(recall): '%s'" % Game.variant("recall"))


## The feature is installed and its action exists.
func _installed(feature: RecallFeature) -> void:
	var cause := ""
	if feature == null:
		cause = "no recall feature: the run form must carry --variant=recall:on"
	elif not InputMap.has_action("recall"):
		cause = "the action recall does not exist"
	_check("recall key: the feature is installed and the action exists", cause == "", cause)


## The action recall has one event, the period key by place.
func _action_event() -> void:
	var evs: Array = []
	if InputMap.has_action("recall"):
		evs = InputMap.action_get_events("recall")
	var ok := evs.size() == 1 and evs[0] is InputEventKey and int((evs[0] as InputEventKey).physical_keycode) == PERIOD_CODE
	var detail := "%d events" % evs.size()
	if evs.size() >= 1 and evs[0] is InputEventKey:
		detail += ", the first reads key code %d" % int((evs[0] as InputEventKey).physical_keycode)
	_check("recall key: the action recall has one event, the period key by place", ok, detail)


## A press of the period key is the action recall, and a press of T is not.
func _period_and_t() -> void:
	var has := InputMap.has_action("recall")
	var period := has and InputMap.event_is_action(_press(PERIOD_CODE), "recall")
	var t_hit := has and InputMap.event_is_action(_press(KEY_T), "recall")
	_check("recall key: a press of the period key is the action recall and a press of T is not", period and not t_hit, "period matches %s, T matches %s" % [str(period), str(t_hit)])


## A press of T is the team wheel and not Recall.
func _t_is_wheel() -> void:
	var wheel := InputMap.has_action("team_wheel") and InputMap.event_is_action(_press(KEY_T), "team_wheel")
	var recall := InputMap.has_action("recall") and InputMap.event_is_action(_press(KEY_T), "recall")
	_check("recall key: a press of T is the team wheel and not Recall", wheel and not recall, "T is the team wheel %s, T is recall %s" % [str(wheel), str(recall)])


## The action recall starts the human's recall: take the human's ship (a run with --auto has
## launched it already), press the action's own key as a real key event between two physics
## steps, run the feature's tick once in the next step and look for the started recall. It
## waits for frames, so the cases after it run a little later. The run ends right after, so
## nothing is put back.
func _starts_recall(feature: RecallFeature) -> void:
	var label := "recall key: the action recall starts the human's recall"
	var me := world.human
	if me == null:
		_check(label, false, "the run form must carry --role=pilot")
		return
	if feature == null:
		_check(label, false, "no recall feature: the run form must carry --variant=recall:on")
		return
	var ship: Ship = null
	if me.state == "flying" and me.ship != null and is_instance_valid(me.ship):
		ship = me.ship
	else:
		if me.hull_id == "":
			world.teams[me.team].facilities["frigate"] = true
			me.credits = 6000.0
			var err := me.buy_hull("flak", world.teams[me.team])
			if err != "":
				_check(label, false, "the human could not buy a hull: " + err)
				return
		ship = world.launch(me)
	if ship == null:
		_check(label, false, "the human could not launch")
		return
	var blocked := feature.blocker(ship)
	# The press is a real key event made from the action's own event, sent through Input like
	# a keyboard press and flushed (Input buffers events, and Input.action_press alone is not
	# seen as a fresh press by the same physics frame's tick), so the key itself is part of
	# what runs.
	var evs: Array = InputMap.action_get_events("recall")
	if evs.is_empty() or not (evs[0] is InputEventKey):
		_check(label, false, "the action recall has no key event to press")
		return
	var press := (evs[0] as InputEventKey).duplicate() as InputEventKey
	press.pressed = true
	# Send it between two physics steps, the way a keyboard press arrives, and read it in the
	# next step: a press is "just pressed" only in the physics step that follows it.
	await get_tree().process_frame
	Input.parse_input_event(press)
	Input.flush_buffered_events()
	await get_tree().physics_frame
	var seen := Input.is_action_just_pressed("recall") and world.speed.just_pressed("recall")
	feature.tick(0.0)
	var started := feature.channels.has(ship)
	var release := press.duplicate() as InputEventKey
	release.pressed = false
	Input.parse_input_event(release)
	Input.flush_buffered_events()
	var detail := "no recall started after the action was pressed: human state %s, blocker '%s', press seen by the tick %s, flying %s" % [me.state, blocked, str(seen), str(me.state == "flying")]
	detail += ", forward %.2f fire %s boost %s" % [ship.controls.forward, str(ship.controls.fire), str(ship.controls.boost)]
	_check(label, started, detail)


## The variant key table names the period key for recall and no recall row names T.
func _variant_table() -> void:
	var rows := 0
	var row_ok := false
	var t_rows := 0
	for v: Dictionary in KeyMapClash.VARIANT_KEYS:
		if String(v["key"]) == "T":
			t_rows += 1
		if String(v["variant"]) == "recall":
			rows += 1
			var modes: Array = v["modes"]
			row_ok = String(v["key"]) == PERIOD_TEXT and modes.size() == 2 and modes.has("flying") and modes.has("flying_board")
	var found := false
	for h: Dictionary in KeyMap.variant_hits("flying", [PERIOD_TEXT]):
		if String(h["variant"]) == "recall" and String(h["key"]) == PERIOD_TEXT:
			found = true
	_check("recall key: the variant key table names the period key for recall and no recall row names T", rows == 1 and row_ok and t_rows == 0 and found, "recall rows %d, row ok %s, rows naming T %d, hit found for the period key %s" % [rows, str(row_ok), t_rows, str(found)])


## The key Recall really reads is taken by no row, on any of the six key combinations.
func _no_row_takes_it() -> void:
	var key_text := _recall_key_text()
	var examined := 0
	var bad := PackedStringArray()
	if key_text != "":
		var want := KeyCodes.canonical(key_text)
		for combo: Dictionary in _combos():
			_pick(combo)
			for m: String in KeyMapData.MODES:
				for r: Dictionary in KeyMap.rows_in_force(m):
					examined += 1
					for k: String in KeyMap.effective_keys(String(r["mode"]), String(r["id"])):
						if k == key_text or KeyCodes.canonical(k) == want:
							bad.append("%s/%s (%s)" % [r["mode"], r["id"], str(combo)])
	KeyMap.reset_to_defaults()
	print("INFO the key Recall reads is '%s'; rows examined: %d" % [key_text, examined])
	var detail := ",".join(bad)
	if key_text == "":
		detail = "the action recall has no key event to read"
	elif examined == 0:
		detail = "no row examined"
	_check("recall key: the key Recall really reads is taken by no row on any of the six combinations", key_text != "" and examined > 0 and bad.is_empty(), detail)


## No two actions share a key in any mode, on any of the six combinations.
func _no_clash() -> void:
	var pairs := 0
	var bad := PackedStringArray()
	for combo: Dictionary in _combos():
		_pick(combo)
		for m: String in KeyMapData.MODES:
			pairs += 1
			for c: Dictionary in KeyMap.mode_clashes(m):
				bad.append("%s/%s (%s)" % [c["mode"], c["action"], str(combo)])
	KeyMap.reset_to_defaults()
	print("INFO mode and combination pairs examined: %d" % pairs)
	_check("recall key: no two actions share a key in any mode on any of the six combinations", pairs > 0 and bad.is_empty(), ",".join(bad))


## With the variant on, T is no longer a recall key for the Controls page's clash warning.
func _warning_for_t() -> void:
	KeyMap.reset_to_defaults()
	var on := KeyMap.variant_on("recall")
	var wheel := false
	var recall := false
	for c: Dictionary in KeyMap.conflicts("flying", "vent", ["T"], ""):
		if String(c["mode"]) == "flying" and String(c["action"]) == "team_wheel":
			wheel = true
		if String(c["variant"]) == "recall":
			recall = true
	var hits := false
	for m: String in ["flying", "flying_board"]:
		for h: Dictionary in KeyMap.variant_hits(m, ["T"]):
			if String(h["variant"]) == "recall":
				hits = true
	_check("recall key: T is no longer a recall key for the Controls page's clash warning", on and wheel and not recall and not hits, "variant on %s, names the team wheel %s, recall entry in the conflicts %s, recall entry in the variant hits %s" % [str(on), str(wheel), str(recall), str(hits)])


## The Keys page names T for the team wheel and the word recall nowhere.
func _controls_text() -> void:
	KeyMap.reset_to_defaults()
	var key := KeyMapText.key_of("team_wheel")
	var help := KeyMapText.help_text().to_lower()
	_check("controls text: the Keys page names T for the team wheel and no word recall", key == "T" and not help.contains("recall"), "the team wheel key reads '%s', the word recall is on the page %s" % [key, str(help.contains("recall"))])


## The home layout B text still says T is the grid's.
func _layout_b_text() -> void:
	var text := ""
	for g: Dictionary in KeyMapData.PRESETS:
		if String(g["id"]) == "home_layout":
			text = String((g["presets"] as Dictionary)["B"]["text"])
	_check("controls text: the home layout B text still says T is the grid's", text.contains("T is the grid's, so the team wheel is on the mouse button"), text)


## The files of the feature read the period key and no longer name T.
func _source_text() -> void:
	var rc := FileAccess.get_file_as_string("res://scripts/features/recall.gd")
	var rb := FileAccess.get_file_as_string("res://scripts/features/recall_bar.gd")
	var ok := rc.contains("physical_keycode = KEY_PERIOD") and not rc.contains("physical_keycode = KEY_T") \
			and not rc.contains("Press T and") and not rc.contains("presses T (") \
			and not rc.contains("add the T key") and not rc.contains("human's T key") and not rb.contains("key T")
	_check("recall key: the feature's file reads the period key and no longer names T", ok, "read the period key %s, names T in recall.gd %s, names key T in recall_bar.gd %s" % [str(rc.contains("physical_keycode = KEY_PERIOD")), str(rc.contains("Press T and") or rc.contains("presses T (") or rc.contains("add the T key") or rc.contains("human's T key") or rc.contains("physical_keycode = KEY_T")), str(rb.contains("key T"))])


## The keys are the defaults again after the check.
func _defaults_again(before: Array) -> void:
	KeyMap.reset_to_defaults()
	var after: Array = KeyMap.effective_keys("flying", "team_wheel")
	_check("recall key: the keys are the defaults again after the check", after == before, "before %s, after %s" % [str(before), str(after)])


## Period is a named key: the translator reads it, writes it back, shows it as a dot, makes
## an event of it and reads one back.
func _keycodes() -> void:
	var problems := PackedStringArray()
	var p := KeyCodes.parse(PERIOD_TEXT)
	if not bool(p["ok"]) or int(p["code"]) != PERIOD_CODE:
		problems.append("parse reads ok=%s code=%s" % [str(p["ok"]), str(p["code"])])
	if KeyCodes.canonical(PERIOD_TEXT) != PERIOD_TEXT:
		problems.append("canonical writes '%s'" % KeyCodes.canonical(PERIOD_TEXT))
	if KeyCodes.display(PERIOD_TEXT) != ".":
		problems.append("display shows '%s'" % KeyCodes.display(PERIOD_TEXT))
	var made := KeyCodes.make_event(PERIOD_TEXT)
	if not (made is InputEventKey):
		problems.append("make_event makes no key event")
	elif int((made as InputEventKey).physical_keycode) != PERIOD_CODE:
		problems.append("make_event reads key code %d" % int((made as InputEventKey).physical_keycode))
	var back := KeyCodes.event_text(_press(PERIOD_CODE))
	if back != PERIOD_TEXT:
		problems.append("event_text writes '%s'" % back)
	_check("keycodes: Period is a named key, the page can take it and it shows as a dot", problems.is_empty(), "; ".join(problems))
