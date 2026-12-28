class_name OrderQueue
extends RefCounted
## WHAT THIS IS: the desk every order passes through. A human Admiral's screen
## hands it an order record (Order); it checks what the game can know at once, and
## carries the order out at the start of the next tick (a sixtieth of a second later).
## The computer Admiral keeps carrying its orders out at once, inside its own
## thinking. Both end in the same place, which logs the order, counts it and files it in
## the event stream.
##
## HOW IT WORKS: submit() stamps the record (tick, number), runs the "at once" checks
## (OrderChecks.at_once): a refusal comes back as text straight away, even while the game
## is paused, and nothing is queued or logged. Otherwise the record waits in `queue`, kept
## in the order (apply_tick, seat, id). While the game is paused no tick runs, so the
## order is carried out on the first tick after the game resumes. A game speed change
## (GAME_SPEED) is the exception: it is applied the moment it is submitted. At the top of
## every tick World calls run_due(): it writes the fingerprint line every 300 ticks, lets
## a replay put its orders in, then carries out every record that is due with apply(). apply()
## checks again, then either calls the AdmiralCommand function for today's kinds
## (AdmiralCommand sets `pending` to the record so the function acts on it and logs it) or
## the handler that a later stage registered for the kind. A kind without either is refused
## "unbuilt". log_and_count() is the one place that writes the log line, counts the order and
## files order_done or order_refused. The match log and the two replays are described in
## OrderLog and ReplayPlayer.
## The numbers: INPUT_DELAY is 1 tick. `AI_THROUGH_QUEUE` is the switch that, once on, makes
## the computer Admiral's orders queue like a human's; it is off, and a test turns it on.
## The queue is also the match recorder's door to the log and the replay. The human pilot's
## flight controls (record_controls) and the commands the human gives on a screen (record_command)
## are written to the log as `c` and `b` lines. A replay of the human (--replay) puts the recorded
## controls into the pilot's ship (replay_controls), runs the recorded commands between two ticks
## (run_commands, through HumanCmd; a key's answer to the surrender vote is played inside the tick, run_commands_inside) and
## stops at --replay-until or at the end of the recording.
## A match played in lockstep with another copy (NetLockstep) files every order of both teams in `remote`
## (RemoteOrders); run_due takes them in right after the replay's, so both copies carry out the same orders.
##
## WHO USES IT: World keeps one (World.orders) and calls run_commands() before and run_due() each tick; WorldSetup makes
## it; the Admiral's screens call submit(); AdmiralCommand calls log_and_count(), take_id()
## and count_submitted(); PlayerController calls record_controls() and replay_controls(); HumanCmd
## calls record_command(); MatchRecorder calls open_log(); later stages fill `handlers` and
## `checkers`; main_report prints counters(); tests/order_check.gd, tests/order_replay.gd and
## tests/record_check.gd check it.

## Ticks between a screen submitting an order and the game carrying it out.
const INPUT_DELAY := Order.INPUT_DELAY
## Ticks between two fingerprint lines in the match log.
const HASH_EVERY := 300
## When true, the computer Admiral's direct orders queue for the next tick like a human's.
## Off: the computer's orders are carried out at once inside its think, as in all play today.
static var AI_THROUGH_QUEUE := false

## The game world.
var world: World
## The orders waiting, sorted by (apply_tick, seat, id).
var queue: Array = []
## The number the next order gets (one counter for both teams and all doors).
var next_id := 1
## Kind -> Callable(record) -> String for kinds a later stage carries out: returns ""
## when it worked, or the reason text. Filled by the stage that builds the kind.
var handlers := {}
## Kind -> Callable(record) -> String run in both checking tiers: "" or a refusal text.
var checkers := {}
## A test sets this (0 or more) to pretend the match has that many human seats.
var human_seats_override := -1
## The open match log, or null.
var log: OrderLog = null
## The log being played back (--replay: the human's orders; --admiral-replay: the computer's).
var replay: ReplayPlayer = null
## True while replay 1 plays a human's orders: a screen's submit is refused.
var replaying := false
## True while replay 2 plays the computer's orders in place of its thinking.
var replaying_ai := false
## The orders that come from outside the match (the lockstep pair files every order of the match here), or null in a normal match:
## run_due takes what it holds for the tick, gives each order its number and carries it out like any queued order.
var remote: RemoteOrders = null
## The deputy of the human Admiral (Deputy.install makes it), or null in a match with no human Admiral.
var deputy: Deputy = null
## How many orders have been carried out (counted ok), for the second fingerprint line.
var applied := 0
## The last record submit() was given, whether it was accepted or not (a test reads it
## to see exactly what a screen sent).
var last_submitted: Dictionary = {}
## The seat of the order whose Events.admiral_result is being heard now, else Rules.ADMIRAL_SEAT (the HUD reads it).
var seat_told := Rules.ADMIRAL_SEAT
## Counters: "t0" / "t1" -> kind -> {"submitted", "ok", "refused": {code: n}}.
var _counts := {}
## True once the first tick has started (the header and the replay's header check).
var _started := false
## True once close() has run.
var _closed := false
## True once the end of the match and the leaving of the world are listened for.
var _listening := false
## True once a replay has stopped (at --replay-until or at the end of the recording).
var _replay_stopped := false


## Remember the world. Teams do not exist yet, so nothing else is touched.
func _init(w: World) -> void:
	world = w


## Read the launch options --order-log, --replay, --replay-until and --admiral-replay (WorldSetup
## calls this once the match is built). The header itself waits for the first tick.
func configure() -> void:
	var out: Variant = Game.opt("order-log")
	if out != null:
		var path: String = out if out is String and (out as String) != "" else "user://orders_%s.log" % str(Game.opt("seed", "x"))
		open_log(path)
	var human_file: Variant = Game.opt("replay")
	var ai_file: Variant = Game.opt("admiral-replay")
	if human_file is String or ai_file is String:
		var player := ReplayPlayer.new()
		var as_computer := not (human_file is String)
		if player.start(str(human_file if human_file is String else ai_file), as_computer):
			replay = player
			replaying = not as_computer
			replaying_ai = as_computer
			var until: Variant = Game.opt("replay-until")
			if until is String:
				player.until = ReplayOptions.parse_until(until as String)
				if player.until < 0.0:
					print("replay: --replay-until %s is not a time (seconds or m:ss); it is ignored" % str(until))
	if log != null or replay != null:
		_listen()


## Open the match log at `path` (a path starting "user://" or a full path) and listen for the end
## of the match. Returns false, and keeps no log, in the web build or when the file cannot be made.
## The match recorder calls this; configure() calls it for --order-log.
func open_log(path: String) -> bool:
	var l := OrderLog.new()
	if not l.open(path, world):
		return false
	log = l
	_listen()
	return true


## Listen (once) for the end of the match and for the world leaving the tree.
func _listen() -> void:
	if _listening:
		return
	_listening = true
	Events.match_over.connect(_on_match_over)
	world.tree_exiting.connect(_leave)


## Has a replay of the human stopped (at --replay-until or at the end of the recording)?
func replay_stopped() -> bool:
	return _replay_stopped


## Record the flight controls the human pilot's ship uses on this tick (PlayerController calls this
## at the end of its update). The deputy, when there is one, is told first (its absence timer reads the
## controls). Writes the log only when a log is open.
func record_controls(ship: Ship) -> void:
	if deputy != null:
		deputy.note_controls(ship)
	if log != null:
		log.controls(world.tick_count, ship.profile.slot, ship.controls)


## Record a command the human gave on a screen (HumanCmd calls this with its result: "" for
## success, else the refusal text). Does nothing when no log is open.
func record_command(kind: String, args: Array, result: String) -> void:
	if log != null:
		log.command(world.tick_count, world.human.slot if world.human != null else 0, kind, args, result)


## Is a replay of the human still playing: asked for, and not yet stopped (at --replay-until or at the
## end of the recording)? Once it has stopped the person who plays on flies the ship and answers the
## surrender vote as in a live match.
func playing_back() -> bool:
	return replaying and not _replay_stopped


## Replay 1: put the recorded flight controls of this tick into `ship` (the human pilot's) in place
## of the keys and the mouse. Returns false, and changes nothing, when no replay plays the human or
## the recording has no controls for that seat yet.
func replay_controls(ship: Ship) -> bool:
	if not playing_back():
		return false
	var vec := replay.controls_at(world.tick_count, ship.profile.slot)
	if vec.is_empty():
		return false
	HumanLines.apply_controls(vec, ship.controls)
	ship.assist = ship.controls.assist
	replay.controls_played += 1
	return true


## Replay 1: run the hangar commands the recording has for this moment (World calls this at the
## top of a tick, before the clock moves, which is where a screen's command fell when it was given).
func run_commands() -> void:
	if not replaying or _replay_stopped:
		return
	for cmd: Dictionary in replay.commands_due(world.tick_count):
		replay.note_command(cmd, HumanCmd.run(world, str(cmd["kind"]), cmd["args"], true))


## Replay 1: run the vote answers the recording gave inside this tick by a key (SurrenderFeature calls this
## where it reads the keys in play, so the answer is in before the vote is counted or opened).
func run_commands_inside() -> void:
	if not replaying or _replay_stopped:
		return
	for cmd: Dictionary in replay.commands_inside(world.tick_count):
		replay.note_command(cmd, HumanCmd.run(world, str(cmd["kind"]), cmd["args"], true))


## Submit a screen's order. Returns "" when it was accepted (queued, or for the game speed
## applied), else the reason text. The record is stamped here: `tick` is the last tick
## taken, `apply_tick` the next, `id` a new number (0 for a refused order).
func submit(o: Dictionary) -> String:
	o["tick"] = world.tick_count
	o["apply_tick"] = world.tick_count + INPUT_DELAY
	o["id"] = 0
	last_submitted = o
	count_submitted(o)
	var msg := OrderChecks.at_once(world, self, o)
	if msg != "":
		_refuse_at_submit(o, msg)
		return msg
	o["id"] = take_id()
	if OrderKinds.AT_ONCE.has(str(o["kind"])):
		o["apply_tick"] = world.tick_count
		return _apply_speed(o)
	_insert(o)
	return ""


## Carry out an order on this very tick (the computer pilots' door). Runs the "at once"
## checks, then apply(). Returns "" or the reason.
func apply_now(o: Dictionary) -> String:
	o["tick"] = world.tick_count
	o["apply_tick"] = world.tick_count
	o["id"] = 0
	count_submitted(o)
	var msg := OrderChecks.at_once(world, self, o)
	if msg != "":
		_refuse_at_submit(o, msg)
		return msg
	o["id"] = take_id()
	return apply(o)


## Carry out an order `ticks` ticks from now (the computer Admiral's delayed door, AdmiralOutbox): the record is stamped
## and checked like submit()'s and waits in the queue for apply_tick = the tick count now + `ticks`; run_due() carries it
## out and apply() checks it again. A refusal at submit is filed and returned; else the order gets its number (in
## o["id"]) and "" is returned. `ticks` below 1 acts as apply_now().
func apply_later(o: Dictionary, ticks: int) -> String:
	if ticks < 1:
		return apply_now(o)
	o["tick"] = world.tick_count
	o["apply_tick"] = world.tick_count + ticks
	o["id"] = 0
	count_submitted(o)
	var msg := OrderChecks.at_once(world, self, o)
	if msg != "":
		_refuse_at_submit(o, msg)
		return msg
	o["id"] = take_id()
	_insert(o)
	return ""


## Top of the World's tick (step 1a): the fingerprint line, the replay's orders, then every
## order that is due, in stored order.
func run_due() -> void:
	if deputy != null:
		deputy.tick()
	var tc := world.tick_count
	if not _started:
		_started = true
		if log != null:
			log.header()
		if replay != null and not replay.check_header(world):
			_refuse_replay(DisplayServer.get_name() != "headless")
			return
	if tc % HASH_EVERY == 0 and (log != null or replay != null):
		if log != null:
			log.hash_line(tc)
		if replay != null:
			replay.compare(tc, OrderLog.fingerprint_pair(world))
	if replaying and _replay_stopped:
		return
	if replaying:
		for o: Dictionary in replay.due(tc):
			count_submitted(o)
			if o.has("refused"):
				_file_refusal(o, str(o["refused"]))
			elif str(o["kind"]) == OrderKinds.GAME_SPEED:
				# The person's speed change: the same happening on the same tick (the Deputy's clock reads it), the pace stays.
				report(o, "")
			else:
				_insert(o)
	if remote != null:
		for o: Dictionary in remote.due(tc):
			o["id"] = take_id()
			o["tick"] = int(o["apply_tick"]) - INPUT_DELAY
			count_submitted(o)
			_insert(o)
	while not queue.is_empty() and int((queue[0] as Dictionary)["apply_tick"]) <= tc:
		apply(queue.pop_front())


## Replay 1: has the replay reached the match time given by --replay-until, or the end of the
## recording? World asks at the top of a tick, before the clock moves, so the match stays on the
## last recorded tick. If so it stops: it says where, prints its closing lines (close()) and, in a
## run with no window, ends the program; in a window the game is paused so that the last picture
## stays. Returns true that one time (World takes no tick then), false otherwise; no order is played
## after it (run_due).
func stop_replay_if_due() -> bool:
	if not replaying or _replay_stopped:
		return false
	var tc := world.tick_count
	var why := ""
	if replay.until >= 0.0 and world.time >= replay.until:
		why = "at t=%.2f tick=%d (--replay-until %s)" % [world.time, tc, Util.clock(replay.until)]
	elif replay.stop_tick > 0 and tc >= replay.stop_tick:
		why = "at the end of the recording (tick %d)" % replay.stop_tick
	if why == "":
		return false
	_replay_stopped = true
	print("replay: stopped %s" % why)
	close(world)
	if DisplayServer.get_name() == "headless":
		world.get_tree().quit()
	else:
		world.get_tree().paused = true
		Events.toast.emit("Replay stopped %s" % why)
	return true


## A recording whose header does not fit this run is not played. With no window the program ends (the lines printed say
## why); with a window (`screen`) the game is paused with the reason on the screen, and the recording is let go: no line
## of it is carried out, the match that is resumed is a live one, and the run's next match does not read it.
func _refuse_replay(screen: bool) -> void:
	if not screen:
		world.get_tree().quit()
		return
	_replay_stopped = true
	world.get_tree().paused = true
	Events.toast.emit(replay.refusal)
	replaying = false
	replaying_ai = false
	replay = null
	Game.forget_replay()


## Replay 2: the computer Admirals' logged orders for this tick, in the logged order,
## carried out in place of the Admirals' thinking. Called once a tick (for team 0) where
## the Admirals would think; it plays both teams' lines. An `f` line goes to the Admiral's own ship
## (AdmiralField) or, for the op "goal", to the fleet layer (AdmiralFleet.replay_goal). A line with the d word
## (a delayed fleet order) is queued at its decision tick instead and carried out by run_due.
func replay_ai(_team: int) -> void:
	if replay == null:
		return
	for o: Dictionary in replay.due(world.tick_count):
		if o.has("field"):
			# An `f` line: a decision of the Admiral about its own ship (AdmiralField), or its fleet goal (op "goal").
			var ai: AdmiralAI = world.admiral_ai[int(o["team"])]
			if ai != null:
				if str(o["op"]) == "goal":
					# The fleet layer's goal lane (AdmiralFleet.replay_goal): the "lane" rally reads it.
					if ai.fleet != null:
						ai.fleet.replay_goal(str(o["a"]))
				else:
					ai.field.replay(str(o["op"]), str(o["a"]), str(o["b"]))
			continue
		count_submitted(o)
		if o.has("decided") and int(o["tick"]) < int(o["apply_tick"]):
			# A delayed fleet order (the log's d word): queued at its decision tick, carried out by run_due at its apply tick.
			_insert(o)
		else:
			apply(o)


## Record a decision of the computer Admiral of `team` as an `f` line: about its own ship (AdmiralField calls
## this: launch, recall, resume, end, reason) or a change of its fleet goal lane (AdmiralFleet: goal).
## Does nothing when no log is open.
func record_field(team: int, op: String, a: String, b: String) -> void:
	if log != null:
		log.field(world.tick_count, team, op, a, b)


## Carry out record `o` now: check it again, then run its applier. Returns "" or the reason.
func apply(o: Dictionary) -> String:
	var msg := ""
	if int(o["apply_tick"]) < world.tick_count:
		msg = OrderKinds.TEXT_LATE
	else:
		msg = OrderChecks.recheck(world, self, o)
	if msg != "":
		report(o, msg)
		return msg
	var kind := str(o["kind"])
	var cmd := world.command
	if OrderKinds.BUILT_IN.has(kind):
		cmd.pending = o
		msg = OrderApply.call_built_in(world, o)
		cmd.pending = {}
	elif handlers.has(kind):
		cmd.pending = o
		msg = str((handlers[kind] as Callable).call(o))
		cmd.pending = {}
		report(o, msg)
	else:
		msg = OrderKinds.TEXT_UNBUILT
		report(o, msg)
	return msg


## The end of every order: log it, count it, file order_done / order_refused, and
## tell the screens (Events.admiral_result) unless the kind sends no toast word.
func report(o: Dictionary, msg: String) -> void:
	log_and_count(o, msg)
	var word := OrderKinds.action_word(str(o["kind"]), int(o["seat"]))
	if word != "none":
		tell(o, word, msg)


## Send Events.admiral_result for record `o`, with its seat in `seat_told` while the signal is heard.
func tell(o: Dictionary, word: String, msg: String) -> void:
	seat_told = int(o.get("seat", 0))
	Events.admiral_result.emit(int(o["team"]), word, msg == "", msg)
	seat_told = Rules.ADMIRAL_SEAT


## Log the order `o` with its result text `msg` (one line), count it, and file the
## event. The one place that does this for an order that was carried out or refused
## at apply.
func log_and_count(o: Dictionary, msg: String) -> void:
	var code := OrderKinds.reason_code(msg)
	_bump(o, code)
	if code == "ok":
		applied += 1
	if log != null:
		log.record(o, code)
	OrderApply.file_event(world, o, code, "apply")


## The next order number.
func take_id() -> int:
	var n := next_id
	next_id += 1
	return n


## Count order `o` as submitted (once per order).
func count_submitted(o: Dictionary) -> void:
	var row := _row(o)
	row["submitted"] = int(row["submitted"]) + 1


## How many human seats the match has: 1 when a human plays, else 0 (a test may set it).
func human_seats() -> int:
	if human_seats_override >= 0:
		return human_seats_override
	return 1 if world.human != null else 0


## Does anything carry out orders of `kind`? The Admiral's kinds, the game speed, or a
## registered handler.
func has_applier(kind: String) -> bool:
	return OrderKinds.BUILT_IN.has(kind) or kind == OrderKinds.GAME_SPEED or handlers.has(kind)


## The unit with id `uid`, or null if it is gone (never made, dead, or freed).
func unit_by_uid(uid: int) -> Unit:
	var u: Variant = world.by_uid.get(uid)
	if u == null or not is_instance_valid(u) or not (u as Unit).alive:
		return null
	return u as Unit


## The counters as a Dictionary: "t0" / "t1" -> kind -> {"submitted": n, "ok": n,
## "refused": {code: n}}.
func counters() -> Dictionary:
	return _counts.duplicate(true)


## Write the waiting log lines to the file.
func flush() -> void:
	if log != null:
		log.flush()


## The match is over (or the test is): write the end line once (the first call wins) and
## close the log; a replay prints its closing lines.
func close(w: World) -> void:
	if _closed:
		return
	_closed = true
	if log != null:
		log.close(w)
	if replay != null:
		replay.finish(w.tick_count, OrderLog.fingerprint_pair(w), w.phase != "play")


## Put record `o` into the queue, keeping (apply_tick, seat, id) order.
func _insert(o: Dictionary) -> void:
	var i := queue.size()
	while i > 0 and _before(o, queue[i - 1]):
		i -= 1
	queue.insert(i, o)


## Does record `a` go before record `b` in the queue?
func _before(a: Dictionary, b: Dictionary) -> bool:
	if int(a["apply_tick"]) != int(b["apply_tick"]):
		return int(a["apply_tick"]) < int(b["apply_tick"])
	if int(a["seat"]) != int(b["seat"]):
		return int(a["seat"]) < int(b["seat"])
	return int(a["id"]) < int(b["id"])


## Is record `o` given by the person watching a replay? Such an order changes nothing of the match and files
## nothing: the replay plays the recorded person's happenings from the log. Once the replay has stopped, the person
## who plays on is a player again (playing_back()).
func _of_viewer(o: Dictionary) -> bool:
	return playing_back() and bool(o.get("human", false))


## A game speed order: set the speed now, log it, file the events. Returns "" or the reason.
func _apply_speed(o: Dictionary) -> String:
	var h := int(o["settings"]["hundredths"])
	var msg := "" if world.speed.set_hundredths(h) else OrderKinds.TEXT_SPEED
	if _of_viewer(o):
		return msg
	report(o, msg)
	if msg == "" and world.events_rts != null:
		world.events_rts.push({"kind": "game_speed", "team": int(o["team"]), "data": {"hundredths": h, "seat": int(o["seat"])}})
	return msg


## Count and file a refusal at submit, and write a person's one into the log (an `i` line): it counted as input
## to the Deputy's clock, so a replay has to file it too.
func _file_refusal(o: Dictionary, code: String) -> void:
	_bump(o, code)
	if log != null and bool(o.get("human", false)):
		log.refusal(world.tick_count, o, code)
	OrderApply.file_event(world, o, code, "submit")


## A refusal at submit: count it, file the event, tell the screens.
func _refuse_at_submit(o: Dictionary, msg: String) -> void:
	if not _of_viewer(o):
		_file_refusal(o, OrderKinds.reason_code(msg))
	var word := OrderKinds.action_word(str(o.get("kind", "")), int(o.get("seat", 0)))
	if word != "none":
		tell(o, word, msg)


## The counters row of record `o`'s team and kind (made when first needed).
func _row(o: Dictionary) -> Dictionary:
	var team_key := "t%d" % int(o.get("team", 0))
	if not _counts.has(team_key):
		_counts[team_key] = {}
	var kinds: Dictionary = _counts[team_key]
	var kind := str(o.get("kind", ""))
	if not kinds.has(kind):
		kinds[kind] = {"submitted": 0, "ok": 0, "refused": {}}
	return kinds[kind]


## Count a result of record `o`: "ok", or the reason code.
func _bump(o: Dictionary, code: String) -> void:
	var row := _row(o)
	if code == "ok":
		row["ok"] = int(row["ok"]) + 1
		return
	var refused: Dictionary = row["refused"]
	refused[code] = int(refused.get(code, 0)) + 1


## The match ended: write the end line (OrderLog) and close.
func _on_match_over(_winner: int, _reason: String) -> void:
	close(world)


## The world is leaving the tree: stop listening and write what is waiting.
func _leave() -> void:
	if Events.match_over.is_connected(_on_match_over):
		Events.match_over.disconnect(_on_match_over)
	flush()
