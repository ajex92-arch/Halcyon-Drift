extends Node
## WHAT THIS IS: the check that a recording holds the human's answer to the surrender vote
## (scripts/features/surrender.gd): a match is played with --record while a scripted human
## answers two votes, then the recording is played back with --replay and must play the same.
##
## HOW IT WORKS: the node runs before the World (process_physics_priority -100). BOTH runs stage
## the same: at tick 60 nine turrets of the human's team (Vhorr) are destroyed and sixteen pilot
## kills put on the other side's book, and that team's next_vote is set to now; the module opens,
## counts and closes the vote by itself (30 s). After the first vote closed it is set to now again.
## Only the recorded run answers, with real key events and a real click: vote 1 a No on the
## opening tick (casts nothing), later a Yes by key and on the closing tick F10 and Delete
## together (the No wins: the vote fails); vote 2 a No by key, a command pause with F10 pressed in
## it (casts nothing), then a Yes by a click (the vote passes: the enemy wins). The opening and the
## closing tick are known beforehand from the module's _t, vote_end and next_vote. The replay run
## answers nothing that counts: it presses F10 and Delete and clicks the button's place in vote 1
## and nothing may change; the replay is recorded again (--record), and the pure cases of a late
## vote answer and of an end line with another tick (later, stopped early, decided early) run at its end. Each run writes a state file (one line a tick, one at the end: tick,
## vote_end, next_vote, human_vote, phase, winner), and the replay's must be equal to the recording's
## line by line. A passed vote or the end of a recording quits the program at once, so the verdict is
## given in _exit_tree(): "vote_record_check: N failures".
##
## WITH --vote-resume (a third run, a playback with --replay-until): at tick 30 the playback is stopped
## and the match plays on. A run with no window ends at a real stop, so the stopped state is staged by
## hand. Then the vote opens, and the person's No by key must count, with the box up and the banner
## naming the keys, and the match goes on.
##
## HOW TO RUN IT ("godot" is the Godot console program), <dir> the folder for the files:
##   godot --headless --path remake --fixed-fps 60 -- --auto --role=pilot --team=vhorr --force-hud --seed=7 --record --recordings-dir=<dir> --record-name=vote --vote-state=<dir>/a.txt --test=vote_record_check
##   godot --headless --path remake --fixed-fps 60 -- --auto --role=pilot --team=vhorr --force-hud --seed=7 --replay=<dir>/vote.log --record --recordings-dir=<dir> --record-name=vote2 --vote-state=<dir>/b.txt --vote-state-of=<dir>/a.txt --test=vote_record_check
##   godot --headless --path remake --fixed-fps 60 -- --auto --role=pilot --team=vhorr --force-hud --seed=7 --replay=<dir>/vote.log --replay-until=59:00 --vote-resume --test=vote_record_check
##
## WHO USES IT: main.gd loads it for --test=vote_record_check.

## The human's team (Vhorr): surrender_check takes the turrets from it too, so no computer vote is staged against the pilot.
const TEAM := Rules.CINDER
## The tick (ticks done) on which both runs stage the far-behind team.
const STAGE_TICK := 60
## A run that has not ended by this tick is stopped (it fails).
const STOP_TICK := 6000
## With --vote-resume: the tick on which the playback is stopped by hand.
const RESUME_TICK := 30
## The vote lines a recording of this script holds, in order: [answer (1 yes, 0 no), given inside a tick].
const LINES := [[1, 1], [1, 1], [0, 1], [0, 1], [1, 0]]

## The running match (set by setup()).
var world: World
## How many checks failed.
var fails := 0
## The surrender feature of the match.
var _sf: SurrenderFeature
## True in the run that plays a recording (--replay).
var _replaying := false
## True in the run that stops a playback and plays on (--vote-resume).
var _resume := false
## The state lines written so far.
var _lines := PackedStringArray()
## The tick count the last state line was written for.
var _last_tick := -1
## True once the far-behind team has been staged.
var _staged := false
## Which vote of the team is open or was open last (1 or 2; 0 before the first).
var _vote := 0
## Was the team's vote open on the last frame?
var _was_open := false
## The tick count at which the open vote was first seen.
var _open_tick := 0
## The steps of the script already done (their names).
var _done := {}
## The keys that are down, to be let go on the next frame.
var _keys_down: Array[Key] = []
## Where the mouse button is down ((-1, -1) = it is not).
var _mouse_at := Vector2(-1.0, -1.0)
## Frames since the command pause went on (-1 = not paused).
var _pause_frames := -1
## The F10 of the command pause stays down up to this tick count, so that the match reads it after the pause.
var _f10_until := 0
## The team's human_vote when the replay's own keys and click were sent.
var _before_keys := 0


## main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w
	_sf = w.features.get("surrender") as SurrenderFeature
	_replaying = Game.options.has("replay")
	_resume = Game.options.has("vote-resume")
	process_physics_priority = -100
	# The command pause of the recorded run must not stop this node.
	process_mode = Node.PROCESS_MODE_ALWAYS


## Godot calls this every physics frame, before the World's tick.
func _physics_process(dt: float) -> void:
	if world == null or _sf == null:
		return
	var tick := world.tick_count
	_write_state(tick)
	_let_go()
	if get_tree().paused:
		_paused_frame()
		return
	if tick >= STOP_TICK:
		get_tree().quit()
		return
	if tick == STAGE_TICK and not _staged:
		_stage()
	if _resume and tick == RESUME_TICK and not _done.has("stopped"):
		_done["stopped"] = true
		_stop_playback()
	var open := float(_sf.vote_end[TEAM]) > 0.0
	if open and not _was_open:
		_vote += 1
		_open_tick = tick
		_check("vote %d: five computer seats voted yes (%d)" % [_vote, int(_sf.ai_yes[TEAM])], int(_sf.ai_yes[TEAM]) == 5)
	if not open and _was_open and _vote == 1:
		_sf.next_vote[TEAM] = world.time
	_was_open = open
	var due := float(_sf._t) - dt <= 0.0
	var opening := _staged and not open and due and world.time + dt >= float(_sf.next_vote[TEAM]) and _vote == 0
	var closing := open and due and world.time + dt >= float(_sf.vote_end[TEAM])
	if _resume:
		_play_on(tick, open)
	elif _replaying:
		_watch(tick, open)
	else:
		_answer(tick, open, opening, closing)


## The state line of this tick: once for each tick done, before anything is pressed.
func _write_state(tick: int) -> void:
	if tick == _last_tick:
		return
	_last_tick = tick
	_lines.append("tick=%d vote_end=%s next_vote=%s human_vote=%s phase=%s winner=%d" % [tick, str(_sf.vote_end), str(_sf.next_vote), str(_sf.human_vote), world.phase, world.winner])


## Make the human's team far behind (nine turrets down, sixteen pilot kills for the other side) and
## open its vote at the next once-a-second step; first the case that the team and its seats are right.
func _stage() -> void:
	_staged = true
	_check("the human's team is Vhorr with 6 seats and 5 yes votes needed (team %d, %d seats, %d needed)" % [world.human.team, _sf.seats_of(TEAM), _sf.needed(TEAM)], world.human.team == TEAM and _sf.seats_of(TEAM) == 6 and _sf.needed(TEAM) == 5)
	var n := 0
	for t: Turret in world.turrets.duplicate():
		if t.team == TEAM and n < 9:
			n += 1
			world.combat.kill(t, DamageInfo.from_unit(null, 1.0, Rules.W_BOLT, t.global_position))
	for i in 16:
		_sf._kills.append([world.time, 1 - TEAM])
	_sf.next_vote[TEAM] = world.time


## The recorded run's script.
func _answer(tick: int, open: bool, opening: bool, closing: bool) -> void:
	var since := tick - _open_tick
	if opening and not _done.has("open_no"):
		_done["open_no"] = tick
		_press(KEY_DELETE)
	elif _vote == 1 and open:
		if since >= 300 and not _done.has("yes1"):
			_done["yes1"] = true
			_check("vote 1: the No was pressed on the tick before the vote opened (pressed at %d, open seen at %d)" % [int(_done.get("open_no", -1)), _open_tick], int(_done.get("open_no", -1)) == _open_tick - 1)
			_check("vote 1: the No on the opening tick cast nothing (%d)" % int(_sf.human_vote[TEAM]), int(_sf.human_vote[TEAM]) == 0)
			_press(KEY_F10)
		elif closing and not _done.has("both"):
			_done["both"] = true
			_check("vote 1: the Yes by key was taken", int(_sf.human_vote[TEAM]) == 1)
			_press(KEY_F10)
			_press(KEY_DELETE)
	elif _vote == 2 and open:
		if since >= 100 and not _done.has("no2"):
			_done["no2"] = true
			_press(KEY_DELETE)
		elif since >= 200 and not _done.has("pause"):
			_done["pause"] = true
			_check("vote 2: the No by key was taken", int(_sf.human_vote[TEAM]) == -1)
			_pause_frames = 0
			_hud().panels.toggle_command_pause()
		elif since >= 400 and not _done.has("click"):
			_done["click"] = true
			_check("vote 2: the command pause held and F10 was pressed in it", _done.has("pause_f10") and _done.has("pause_held"))
			_check("vote 2: F10 pressed in the command pause cast nothing (%d)" % int(_sf.human_vote[TEAM]), int(_sf.human_vote[TEAM]) == -1)
			_click()
		elif since >= 500 and not _done.has("after_click"):
			_done["after_click"] = true
			_check("vote 2: the click on Yes was taken", int(_sf.human_vote[TEAM]) == 1)


## A frame in the command pause: press F10, then resume with it still down (it is let go on the next frames).
func _paused_frame() -> void:
	_pause_frames += 1
	if _pause_frames == 3:
		_done["pause_f10"] = true
		_press(KEY_F10)
	elif _pause_frames == 8:
		_done["pause_held"] = true
		_hud().panels.toggle_command_pause()
		_pause_frames = -1
		_f10_until = world.tick_count + 3


## The replay run's own presses: in the first vote F10, Delete and a click where the recorded run clicked,
## and nothing may change.
func _watch(tick: int, open: bool) -> void:
	if _vote != 1 or not open:
		return
	var since := tick - _open_tick
	if since >= 100 and not _done.has("keys"):
		_done["keys"] = true
		_before_keys = int(_sf.human_vote[TEAM])
		var box := _prompt()
		_check("the replay shows no vote box", box != null and not box.visible)
		var words := _sf.banner(world, TEAM)
		_check("the replay's banner names no click and no key (%s)" % str(words), words.size() == 3 and not str(words[1]).contains("Click") and not str(words[1]).contains("F10"))
		_press(KEY_F10)
		_press(KEY_DELETE)
		_click()
	elif since >= 110 and not _done.has("after"):
		_done["after"] = true
		_check("the keys and the click changed nothing in the replay (%d, was %d)" % [int(_sf.human_vote[TEAM]), _before_keys], int(_sf.human_vote[TEAM]) == _before_keys)


## Stop the playback as OrderQueue.stop_replay_if_due() does, without its end of the program (a run with
## no window) or its pause (a window, which the person then leaves).
func _stop_playback() -> void:
	var q := world.orders
	_check("the playback was on and not yet stopped", q.replay != null and q.replaying and not q.replay_stopped())
	q.set("_replay_stopped", true)
	q.close(world)


## The run that plays on after the stop: in the first vote the box is up, the banner names the click and
## the keys, a No by key counts, and the vote fails on it.
func _play_on(tick: int, open: bool) -> void:
	if _vote != 1:
		return
	var since := tick - _open_tick
	if open and since >= 100 and not _done.has("on_no"):
		_done["on_no"] = true
		var box := _prompt()
		_check("after the stop the vote box is up", box != null and box.visible)
		var words := _sf.banner(world, TEAM)
		_check("after the stop the banner names the click and the keys (%s)" % str(words), words.size() == 3 and str(words[1]).contains("Click") and str(words[1]).contains("F10"))
		_press(KEY_DELETE)
	elif open and since >= 110 and not _done.has("on_after"):
		_done["on_after"] = true
		_check("after the stop the No by key counts (%d)" % int(_sf.human_vote[TEAM]), int(_sf.human_vote[TEAM]) == -1)
	elif not open:
		get_tree().quit()


## Press `code` down (a real key event); it is let go on the next frame.
func _press(code: Key) -> void:
	_send_key(code, true)
	_keys_down.append(code)


## Press the left button on Yes (the place the recorded run found it); it is let go on the next frame.
func _click() -> void:
	var at := Vector2(-1.0, -1.0)
	var file := "%s.click" % str(Game.opt("vote-state-of" if _replaying else "vote-state", ""))
	if _replaying:
		var saved := FileAccess.get_file_as_string(file).split(" ", false)
		if saved.size() == 2:
			at = Vector2(float(saved[0]), float(saved[1]))
	else:
		var box := _prompt()
		if box != null and box.visible:
			at = box.yes_button.get_global_rect().get_center()
			var f := FileAccess.open(file, FileAccess.WRITE)
			if f != null:
				f.store_string("%f %f" % [at.x, at.y])
	_check("the place of the Yes button is known", at.x >= 0.0)
	_mouse_at = at
	var move := InputEventMouseMotion.new()
	move.position = at
	move.global_position = at
	get_viewport().push_input(move, true)
	_send_button(at, true)


## Let go of the keys and the button pressed on the frame before.
func _let_go() -> void:
	var kept: Array[Key] = []
	for code: Key in _keys_down:
		# The F10 of the command pause stays down until the match has resumed and read it.
		if code == KEY_F10 and (_pause_frames >= 0 or world.tick_count < _f10_until):
			kept.append(code)
		else:
			_send_key(code, false)
	_keys_down = kept
	if _mouse_at.x >= 0.0:
		_send_button(_mouse_at, false)
		_mouse_at = Vector2(-1.0, -1.0)


## Send key `code` down or up through Input and flush it.
func _send_key(code: Key, down: bool) -> void:
	var e := InputEventKey.new()
	e.keycode = code
	e.physical_keycode = code
	e.pressed = down
	Input.parse_input_event(e)
	Input.flush_buffered_events()


## Send the left mouse button down or up at `at` (a point of the viewport) through the viewport, as readfix2_check does.
func _send_button(at: Vector2, down: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = down
	e.position = at
	e.global_position = at
	get_viewport().push_input(e, true)


## The match's HUD.
func _hud() -> Hud:
	return get_tree().root.find_child("Hud", true, false) as Hud


## The vote box of the match.
func _prompt() -> SurrenderPrompt:
	return get_tree().get_first_node_in_group("surrender_prompt") as SurrenderPrompt


## The vote lines of a log's commands, as [answer, inside].
func _vote_lines(read: Dictionary) -> Array:
	var out := []
	for c: Dictionary in read["commands"]:
		if str(c["kind"]) == "vote":
			out.append([int(c["args"][0]), int(c["args"][1])])
	return out


## The run ends (the passed vote quits, or the end of the recording): write the state file and give the verdict.
func _exit_tree() -> void:
	if world == null or not is_instance_valid(world) or _sf == null:
		print("vote_record_check: 1 failures (no surrender feature)")
		return
	if _resume:
		_check("after the stop the vote failed on the No and the match goes on (phase %s, %d votes)" % [world.phase, _vote], _done.has("on_after") and world.phase == "play")
		print("vote_record_check: %d failures" % fails)
		return
	_lines.append("end tick=%d vote_end=%s next_vote=%s human_vote=%s phase=%s winner=%d" % [world.tick_count, str(_sf.vote_end), str(_sf.next_vote), str(_sf.human_vote), world.phase, world.winner])
	var path := str(Game.opt("vote-state", ""))
	var f := FileAccess.open(path, FileAccess.WRITE)
	_check("the state file is written", f != null)
	if f != null:
		f.store_string("\n".join(_lines) + "\n")
		f.close()
	_check("the match ended with the enemy's win after two votes (phase %s, winner %d, %d votes)" % [world.phase, world.winner, _vote], world.phase == "end" and world.winner == 1 - TEAM and _vote == 2)
	var q := world.orders
	if _replaying:
		_check_replay(q)
		_check_recorded_again(q)
		_check_pure()
	else:
		_check("the recording is on", q.log != null)
		if q.log != null:
			var found := _vote_lines(OrderLog.read(q.log.path))
			_check("the recording holds the five vote lines %s (found %s)" % [str(LINES), str(found)], found == LINES)
	print("vote_record_check: %d failures" % fails)


## The replay's cases: the same state on every tick, the fingerprints, the commands and the end tick.
func _check_replay(q: OrderQueue) -> void:
	_check("the replay started (the log could be read)", q.replay != null)
	var was := FileAccess.get_file_as_string(str(Game.opt("vote-state-of", ""))).strip_edges().split("\n")
	var differ := ""
	for i in mini(was.size(), _lines.size()):
		if was[i] != _lines[i]:
			differ = "line %d: recorded \"%s\", replay \"%s\"" % [i, was[i], _lines[i]]
			break
	_check("the replay's state file equals the recording's (%d lines, %d lines; %s)" % [was.size(), _lines.size(), differ], differ == "" and was.size() == _lines.size())
	if q.replay == null:
		return
	var r := q.replay
	_check("fingerprints compared and none differ (%d, %d differ)" % [r.compared, r.mismatches], r.compared > 0 and r.mismatches == 0)
	_check("no command differs and none is left (%d, %d left)" % [r.command_diffs, r.commands_left()], r.command_diffs == 0 and r.commands_left() == 0)
	var end := str(r.data.get("end", ""))
	_check("the replay ended on the recording's end tick (%s, run %d)" % [end, world.tick_count], end != "" and int(end.get_slice(" ", 0)) == world.tick_count)


## A replay that is recorded again (--record): two different files, each with the five vote lines.
func _check_recorded_again(q: OrderQueue) -> void:
	_check("the replay is recorded again (--record)", q.log != null and q.replay != null)
	if q.log == null or q.replay == null:
		return
	var first := str(Game.opt("replay", ""))
	var found := _vote_lines(OrderLog.read(q.log.path))
	var was := _vote_lines(q.replay.data)
	var apart := ProjectSettings.globalize_path(q.log.path).simplify_path() != ProjectSettings.globalize_path(first).simplify_path()
	_check("two different files, each with the five vote lines (%s; played %s, recorded again %s)" % [str(apart), str(was), str(found)], apart and was == LINES and found == LINES)


## Pure cases on a player of its own, with made-up logs: a vote answer given inside a tick that has
## passed is not run and counts as one difference; an end line with another tick gives MISMATCH.
func _check_pure() -> void:
	var late := ReplayPlayer.new()
	late.data = {"commands": [{"tick": 5, "seat": 0, "kind": "vote", "args": [1, 1], "result": "ok"}]}
	var run := late.commands_due(6)
	_check("a vote answer whose tick has passed is not run and counts as one difference (run %d, differences %d)" % [run.size(), late.command_diffs], run.is_empty() and late.command_diffs == 1)
	# [the run's last tick, is its match decided, is the verdict ok]: on the recording's tick, later, stopped
	# earlier with the match in play, decided earlier.
	for c: Array in [[100, false, true], [101, false, false], [99, false, true], [99, true, false]]:
		var p := ReplayPlayer.new()
		p.data = {"commands": [], "end": "100 5 abcd1234"}
		p.compared = 1
		p.finish(int(c[0]), "5,abcd1234", bool(c[1]))
		_check("an end line of tick 100 and a run that ends at tick %d (match %s) gives %s" % [c[0], "decided" if c[1] else "in play", "ok" if c[2] else "MISMATCH"], p.get("verdict_ok") == c[2])
	# The same with --replay-until typed (60 s here): a match decided on another tick is a MISMATCH too, one
	# only stopped early is not.
	for c: Array in [[99, true, false], [99, false, true]]:
		var p := ReplayPlayer.new()
		p.data = {"commands": [], "end": "100 5 abcd1234"}
		p.compared = 1
		p.until = 60.0
		p.finish(int(c[0]), "5,abcd1234", bool(c[1]))
		_check("with --replay-until, a run that ends at tick %d of 100 (match %s) gives %s" % [c[0], "decided" if c[1] else "in play", "ok" if c[2] else "MISMATCH"], p.get("verdict_ok") == c[2])


## Count a failure and print a PASS or FAIL line.
func _check(what: String, ok: bool) -> void:
	print("%s %s" % ["PASS" if ok else "FAIL", what])
	if not ok:
		fails += 1
