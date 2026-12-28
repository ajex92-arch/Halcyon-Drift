extends Node
## WHAT THIS IS: a whole match with a person's orders in it. The person is the Admiral of the Aurelian on the chosen map,
## with all pilots, the jungle, minions and an enemy computer Admiral. A script plays the person (buys, orders on the map
## and the minimap, goals, Hold, Stop, Retreat, first orders, the build list, three absences, the game speed, a refusal)
## and a watcher looks at the Admiral's squadrons every tick and prints what breaks a rule.
##
## HOW IT WORKS: two halves. The DRIVER is a coroutine that only runs in the recording: it clicks and presses what a person
## would, and takes its random choices from a generator of its own (--tp-seed). The WATCHER runs in the recording and in the
## playback; it only reads, except for the staged base alarm (two enemy frigates put by our mothership), which both runs do
## at the same ticks. It hears every order of the match by wrapping the order queue's handlers.
## The rules (each failure prints "traceplay1_check: FAIL W<n> ..."):
##   W1  a squadron under a person's Move, Attack or Hold gets another order the person did not give, except the ends the
##       rules name (Attack: target dead, unseen or too far; Move: arrived with something behind it)
##   W2  a squadron stands far from its Move's point long after it could have been there with no enemy near it, or a goal
##       the person had cancelled comes back, or a squadron with nothing to do flies off (two points of the Trace map are
##       known not to be reached, KNOWN_STUCK: printed, not counted)
##   W3  an order waiting in a list disappears and was neither started, ended by its rule nor cleared by the person
##   W4  a first order is not taken at the launch, or is taken twice
##   W5  the Deputy acts while the person is there, is not there 10 s after 90 s without input, or a hold of its own stays
##   W6  a "Target lost" or "Order dropped" alert says something that is not so
##   W7  the drawn mark of a first order points at a unit the team cannot see
##   W8  a tick over 60 ms after minute 1 (printed only)
##   W9  a ship item with the person's mark or a first order leaves the build list and the person did not cancel it and no
##       ship came of it, or the Deputy holds an item that has a first order (unless its team earns nothing)
##   W10 the pop-up shows the refusal of an order of the Deputy's
## A dropped first Attack on an enemy ship, minion or drone (or on a target not found any more) has to say "out of sight"
## whatever became of the target: the team is not told (W6).
##   W11 the person comes back by flight while the Deputy has their ship, and 10 ticks after the engine key goes down the
##       Deputy still has it, or the key does nothing
##   W12 a bought ship of ours is in no squadron at two looks a second apart
## The last lines are "traceplay1_check: <summary>", "traceplay1_check: saturday <n> later <m>" (saturday: a script error or
## stop, W9, W11, W12 and an unequal playback; later: everything else) and "traceplay1_check: <k> failures" (both together;
## "0 failures" when clean).
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   record:   godot --headless --path remake --fixed-fps 60 -- --auto --role=admiral --bot=input --force-hud --seed=7
##             --tp-seed=1 --order-log=<file> --test=traceplay1_check
##   playback: the same line with --replay=<file> in place of --order-log=<file>
##   --map=standard for the standard map; --tp-secs=<n> ends the match earlier (default 1200).
## Three options more; without them the run plays as it did before they came. A playback needs the same first two.
##   --tp-deputy=<preset>  the person switches the Deputy on (balanced, attack, defend or economy) before they do anything,
##                         and again 10 s after every return by the button. It also stages the big ship: at second 130 the
##                         team gets the Destroyer, the Deputy saves for one and queues it, the treasury is then held under
##                         its price for 200 s, and the person holds the item (even --tp-seed) or gives it a first order to
##                         a point on a lane (odd: the treasury is held near 500 and another ship waits behind it, so the
##                         yard stands still; such a run is no picture of normal play).
##   --tp-ways=turn        the way back from absence i is the way of absence (i + tp-seed) % 3; "too little was played",
##                         "never done" and a run without a log are printed as notes and not counted.
##   --tp-log=<folder>     opens the match log as tp.txt in that folder, when no log is open.
##
## WHO USES IT: main.gd loads it for --test=traceplay1_check.

## The window size the clicks are made at.
const WINDOW := Vector2i(1280, 720)
## A screen point no panel covers.
const FREE := Vector2(640.0, 330.0)
## The three absences: [the match second it starts, the match second the person comes back, how, what they do last before
## they go: the game speed change, a refused order, a flight with the Admiral board open].
const ABSENCES := [[240, 350, "order", "speed"], [480, 610, "button", "refusal"], [1000, 1115, "flight", "board"]]
## The scene of the big ship (--tp-deputy): the match second the team gets the Destroyer, the seconds the treasury is then held
## short from the tick the Deputy's Destroyer stands in the list, what it is held at (under the price), and the second the
## Destroyer has to be queued before (later, the Deputy's saving time ends after the person's first return). Each with the value
## of a trial run.
const BIG_AT := 130
## The same, in a trial run.
const BIG_AT_TRIAL := 5
## The seconds the treasury is held short.
const BIG_SECS := 200
## The same, in a trial run.
const BIG_SECS_TRIAL := 20
## What the treasury is held at, at most, for an even --tp-seed.
const BIG_CAP := 2100.0
## The cap of an odd --tp-seed, where the big ship is not held: so low that no income makes it payable soon.
const BIG_CAP_ODD := 500.0
## The match second the Destroyer has to be queued before.
const BIG_BY := 165
## The same, in a trial run.
const BIG_BY_TRIAL := 40
## The physics frames without a tick of the World after which the driver says that the match stands still.
const STILL_FRAMES := 600
## The match second the two frigates of the staged base alarm arrive, inside the second absence.
const ALARM_FROM := 580
## The match second they are taken away again.
const ALARM_TO := 600
## A run of up to this many match seconds is a trial run: it goes through the speed change, the refusal, the staged alarm
## and the flight with the board open in its first minute, so that every name in this script is tried early.
const TRIAL := 90
## The hull of the staged alarm's frigates (the Flak Frigate).
const FRIGATE := "flak"
## The hulls this script names; each must be a key of Ships.HULLS.
const HULLS_NAMED := ["fighter", "bomber", "destroyer", FRIGATE]
## How many FAIL lines one rule prints (all are counted).
const PRINTS := 6
## Ticks a squadron may take beyond its way before W2 calls it stuck.
const STUCK_AFTER := 3600
## Work a ship item must still have, in ticks (5 s), for the driver to click it.
const WORK_LEFT := 300
## The match second a run has to reach, unless it was asked to end sooner: a match that is over before is red. It lies
## after the second return (610) and the staged alarm (600); a driven fleet of many Fighters can win by minute 12.
const MUST_REACH := 660.0
## The point of the Trace map a squadron is known not to reach, where its leader has been seen to stand then, and why. W2
## prints a squadron stuck on its way to the point with its leader within KNOWN_NEAR of that place and does not count it;
## every other stuck squadron fails. (Another such point, (12250, 1250), is not listed: rockmove2_who_check flies it once
## from one start under enemy fire, prints it and judges nothing, and no run of this script has seen a squadron stuck there.)
const KNOWN_STUCK := [
	[Vector2(16448.0, 19916.0), Vector2(12710.0, 20336.0), "behind a wall of jungle rocks: the road by the only route dot that sees the point is more than Rules.MOVE_DOT_MAX_EXTRA longer, so the short road into the rock is kept"],
]
## How near the place of a KNOWN_STUCK row the leader has to stand for the row to hold.
const KNOWN_NEAR := 600.0

## The running match (set by setup()).
var world: World
## The HUD of the match (--force-hud).
var hud: Hud
## The Admiral's command view of that HUD.
var view: CommandView
## The script's own random numbers (--tp-seed); the match's are never drawn from.
var rng := RandomNumberGenerator.new()
## The match second the run ends at (--tp-secs).
var end_s := 1200.0
## The person's team.
var team := 0
## Is this run a playback of the recording? Then no driver runs.
var replaying := false
## Rule -> number of failures.
var bad := {}
## What was really done: tag -> count.
var done := {}
## The last tick the watcher looked at.
var _tick := -1
## Orders of this tick from the person and from the deputy that were carried out ({"o", "why"}).
var _mine: Array = []
## The deputy's orders of this tick, the same way.
var _theirs: Array = []
## Squad id -> what the watcher knew of it at the last tick.
var _seen := {}
## Item id -> {"first", "squad", "tick"} of a ship item with a first order.
var _firsts := {}
## Squad id -> the first order it took at its launch.
var _taken := {}
## Item id -> the tick the deputy held it.
var _held := {}
## Item id -> was it held at the last tick.
var _was_held := {}
## Where the watcher stands in the team's event stream.
var _cursor := 0
## The tick of the person's last input, as the watcher reads it.
var _last_input := 0
## The unit ids of the staged frigates.
var _staged: Array = []
## Was the team's defend call on at the last tick.
var _was_alarm := false
## The clock reading of the last tick (microseconds), for W8.
var _usec := 0
## How many ticks after minute 1 took over 60 ms.
var _slow := 0
## The longest of them (ms).
var _worst := 0.0
## An overlay of the watcher's own, to ask where a first order's mark is drawn.
var _probe: CommandOverlay
## Is the person of the driver away now.
var _away := false
## Order id -> the screen the click came from ("map", "minimap", "card", "list").
var _tags := {}
## Squadron id -> the tick until which the driver leaves it alone.
var _parked := {}
## Has the summary been printed.
var _done_printed := false
## Has the run been stopped by _die().
var _stopped := false
## The catcher of script errors.
var _errors := Catch.new()
## The squadron ids of --tp-trace=<id>/<id>: their state is printed every 10 s (to look into a finding).
var _traced: Array = []
## --tp-seed.
var tp_seed := 1
## --tp-deputy: the preset the person switches the Deputy on with ("" when not asked).
var deputy_opt := ""
## --tp-ways=turn: the ways back take turns over the absences.
var turn := false
## The scene of the big ship: the item's id, the tick it first stood in the list (-1: not yet), was it paid at once, and has
## the person let it go.
var _big_id := ""
## The tick the big ship first stood in the list (-1: not yet).
var _big_from := -1
## Was the big ship paid at the tick it first stood in the list.
var _big_paid := false
## Has the person let the big ship go (the end of the scene).
var _big_let_go := false
## W9: item id -> {"squad", "what"} of a ship item with the person's mark or a first order.
var _marked := {}
## W10: the texts of the person's orders refused on this tick, and "<word>|<code>" of their refusal events.
var _my_refused: Array = []
## W10: "<word>|<code>" of the refusal events of the person's orders on this tick.
var _my_codes: Array = []
## W10: this tick's refusals told to the screens ({"word", "msg"}) and the data of the Deputy's refusal events.
var _told: Array = []
## W10: the data of the refusal events of the Deputy's orders on this tick.
var _deputy_refused: Array = []
## W12: uid -> how many looks in a row a bought ship was in no squadron.
var _loose := {}
## W12: uid -> true of every bought ship looked at.
var _crews := {}
## Item id -> the ticks it stood unpaid with a first order in front of an item that waits its turn (printed only).
var _front := {}


## Keeps the first script error of the run (the game's or this script's): the run stops on it at once.
class Catch extends Logger:
	var first := ""

	## The engine calls this for every error and warning; only a script error is kept.
	func _log_error(_function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool, error_type: int, _backtraces: Array[ScriptBacktrace]) -> void:
		if error_type == Logger.ERROR_TYPE_SCRIPT and first == "":
			first = "%s:%d %s %s" % [file, line, code, rationale]


## Stop the whole run now, with one FAIL line.
func _die(text: String) -> void:
	if _stopped:
		return
	_stopped = true
	bad["stop"] = 1
	print("traceplay1_check: FAIL stop tick=%d t=%.1f %s" % [world.tick_count, world.time, text])
	get_tree().quit()


## Submit an order of the person's straight to the queue. `expected` is the refusal codes that may come back ("" means it
## is carried out); any other answer stops the run.
func _send(o: Dictionary, expected: Array = [""]) -> void:
	var why := world.orders.submit(o)
	var code := "" if why == "" else OrderKinds.reason_code(why)
	if why != "":
		_my_refused.append(why)
	if not expected.has(code):
		_die("order %s answered '%s', expected one of %s" % [str(o["kind"]), why, str(expected)])


## A command of the person's hangar (buy_hull, launch). Any refusal stops the run.
func _hangar(kind: String, args: Array = []) -> void:
	var why := HumanCmd.run(world, kind, args)
	if why != "":
		_die("hangar command %s answered '%s'" % [kind, why])


## main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w
	process_mode = Node.PROCESS_MODE_ALWAYS
	team = world.human_team
	replaying = world.orders.replaying
	tp_seed = int(Game.opt("tp-seed", 1))
	rng.seed = 1000 + tp_seed
	end_s = float(Game.opt("tp-secs", 1200.0))
	turn = str(Game.opt("tp-ways", "")) == "turn"
	OS.add_logger(_errors)
	var preset: Variant = Game.opt("tp-deputy")
	if preset != null:
		deputy_opt = str(preset)
		if not AdmiralProfileData.is_preset(deputy_opt):
			_die("--tp-deputy=%s is no preset of the Deputy's" % deputy_opt)
			return
	var folder: Variant = Game.opt("tp-log")
	if folder is String and not replaying and world.orders.log == null:
		if not world.orders.open_log((folder as String).path_join("tp.txt")):
			print("traceplay1_check: note --tp-log: the file could not be opened")
	for word in str(Game.opt("tp-trace", "")).split("/", false):
		_traced.append(int(word))
	for h: String in HULLS_NAMED:
		if not Ships.HULLS.has(h):
			_die("no hull '%s' in Ships.HULLS" % h)
			return
	for k in world.orders.handlers.keys():
		var orig: Callable = world.orders.handlers[k]
		world.orders.handlers[k] = func(o: Dictionary) -> String:
			var why := str(orig.call(o))
			_on_order(o, why)
			return why
	_cursor = world.events_rts.next_index(team)
	Events.admiral_result.connect(_on_result)
	_check_w9_case()
	print("traceplay1_check: start seed=%s tp-seed=%d map=%s deputy=%s ways=%s %s" % [str(Game.opt("seed", "-")), tp_seed, str(Game.opt("map", "standard")),
		deputy_opt if deputy_opt != "" else "-", "turn" if turn else "set", "playback" if replaying else "recording"])
	if not replaying:
		_drive()


## Count one more thing done under `tag`.
func _count(tag: String, n: int = 1) -> void:
	done[tag] = int(done.get(tag, 0)) + n


## Count a failure of `rule` and print it (the first PRINTS of each rule).
func _fail(rule: String, text: String) -> void:
	bad[rule] = int(bad.get(rule, 0)) + 1
	if int(bad[rule]) <= PRINTS:
		print("traceplay1_check: FAIL %s tick=%d t=%.1f %s" % [rule, world.tick_count, world.time, text])


## The screens are told how an order ended (W10 keeps the refusal texts; they reach no handler when the recheck or the
## submit refused).
func _on_result(of_team: int, word: String, ok: bool, message: String) -> void:
	if of_team == team and not ok:
		_told.append({"word": word, "msg": message})


## An order of this match was carried out or refused by its handler.
func _on_order(o: Dictionary, why: String) -> void:
	if int(o.get("team", -1)) != team:
		return
	var seat := int(o.get("seat", -9))
	if seat == OrderKinds.DEPUTY_SEAT:
		_theirs.append({"o": o, "why": why})
		return
	if seat != Rules.ADMIRAL_SEAT:
		return
	if why != "":
		_my_refused.append(why)
		return
	_mine.append({"o": o, "why": why})
	var kind := str(o["kind"])
	var s: Dictionary = o.get("settings", {})
	var tag := kind
	if kind == OrderKinds.RETREAT and int(s.get("cancel", 0)) == 1:
		tag = "CANCEL_RETREAT"
	elif kind == OrderKinds.HOLD_ITEM:
		tag = "ITEM_HOLD" if int(s.get("hold", 0)) == 1 else "ITEM_RESUME"
	elif kind == OrderKinds.SET_REPEAT:
		tag = "ROW_REPEAT"
	elif kind == OrderKinds.FIRST_ORDER:
		tag = "FIRST_" + str(s.get("order", ""))
	_count(tag)
	var mode := str(o.get("mode", "replace"))
	if mode == "append":
		_count("shift")
	elif mode == "front":
		_count("ctrl")
	var from := str(_tags.get(int(o.get("id", -1)), ""))
	if from != "":
		_count("from_" + from)


# --- the watcher ------------------------------------------------------------------------------

## The watcher's tick, after the World's.
func _physics_process(_dt: float) -> void:
	if world == null or _stopped:
		return
	if _errors.first != "":
		_die("script error: " + _errors.first)
		return
	if world.tick_count == _tick:
		return
	_tick = world.tick_count
	var now := Time.get_ticks_usec()
	if _tick > 3600 and _usec > 0:
		var ms := float(now - _usec) / 1000.0
		_worst = maxf(_worst, ms)
		if ms > 60.0:
			_slow += 1
	_usec = now
	_stage()
	_read_events()
	_watch_alarm()
	_watch_deputy()
	_watch_popup()
	_watch_squads()
	_watch_items()
	_watch_crews()
	_mine.clear()
	_theirs.clear()
	_my_refused.clear()
	_my_codes.clear()
	_told.clear()
	_deputy_refused.clear()
	if not replaying and world.time >= end_s:
		world.orders.close(world)
		get_tree().quit()


## The staged base alarm: two enemy frigates stand by our mothership for a while (both runs).
func _stage() -> void:
	_stage_big()
	var from := ALARM_FROM if end_s > TRIAL else 30
	var to := ALARM_TO if end_s > TRIAL else 45
	var ms := world.mothership(team)
	if ms == null or end_s < to:
		return
	if _tick == from * 60:
		var prod: Production = world.teams[1 - team].production
		for i in 2:
			var it := prod.spawn_now(FRIGATE, 1)
			var rec: Squad = null if it.is_empty() else world.squads.get(int(it.get("squad", -1))) as Squad
			if rec == null or rec.member_uids.is_empty():
				_die("spawn_now(%s) gave %s and no ship" % [FRIGATE, "no item" if it.is_empty() else "an item"])
				return
			_staged.append_array(rec.member_uids)
		print("traceplay1_check: note staged %d enemy frigates at tick %d" % [_staged.size(), _tick])
	if _tick >= from * 60 and _tick < to * 60:
		var dir := (Vector2(MapLayout.W, MapLayout.H) * 0.5 - ms.global_position).normalized()
		var i := 0
		for uid: int in _staged:
			var u: Variant = world.by_uid.get(uid)
			if u != null and is_instance_valid(u) and (u as Ship).alive:
				var s := u as Ship
				s.global_position = ms.global_position + dir * (ms.half_len + 3000.0) + dir.orthogonal() * (600.0 * i - 300.0)
				s.velocity = Vector2.ZERO
				s.visible_mask |= 1 << team
			i += 1
	if _tick == to * 60:
		for uid: int in _staged:
			var u: Variant = world.by_uid.get(uid)
			if u != null and is_instance_valid(u) and (u as Ship).alive:
				world.combat.kill_silently(u)


## Count the base alarms of the team.
func _watch_alarm() -> void:
	var on: bool = world.teams[team].defending(world.time)
	if on and not _was_alarm:
		_count("alarm")
		if _tick - _last_input >= Absence.away_ticks():
			_count("alarm_while_away")
	_was_alarm = on


## The team's new events: the person's last input, refusals and the two alerts W6 reads.
func _read_events() -> void:
	for e: Dictionary in world.events_rts.read_from(team, _cursor):
		var k := str(e["kind"])
		var d: Dictionary = e.get("data", {})
		if (k == "order_done" or k == "order_refused") and int(d.get("seat", -9)) == Rules.ADMIRAL_SEAT and not bool(d.get("own_end", false)):
			_last_input = maxi(_last_input, int(e["tick"]))
			if k == "order_refused":
				_count("refused")
				_my_codes.append("%s|%s" % [OrderKinds.action_word(str(d.get("kind", "")), Rules.ADMIRAL_SEAT), str(d.get("reason", ""))])
				_expected_refusal(str(d.get("kind", "")), str(d.get("reason", "")))
			elif str(d.get("kind", "")) == OrderKinds.GAME_SPEED:
				_count("speed")
		if k == "order_refused" and int(d.get("seat", -9)) == OrderKinds.DEPUTY_SEAT and not bool(d.get("own_end", false)):
			_deputy_refused.append(d)
		if k == "squadron_idle" and str(d.get("note", "")).begins_with("Target lost"):
			_check_lost(d)
		if k == "order_refused" and str(d.get("note", "")).begins_with("Order dropped"):
			_check_dropped(d)
	_cursor = world.events_rts.next_index(team)


## A person's order was refused: a person can be refused for money, a lock, room, a target that is gone or a dock, and a
## squadron order also for its own shape (nothing runs after a Hold, not retreating). Anything else is this script's fault.
func _expected_refusal(kind: String, code: String) -> void:
	_count("refused_" + code)
	if ["money", "unlock", "room", "gone", "time", "duplicate"].has(code):
		return
	if code == "value" and OrderKinds.BOUGHT_KINDS.has(kind):
		return
	_die("order %s was refused '%s', which this script does not expect" % [kind, code])


## W6: is what a "Target lost" event says so at this tick?
func _check_lost(d: Dictionary) -> void:
	_count("alert_target_lost")
	var sid := int(d.get("squad", 0))
	var uid := int(str(d.get("merge", "0")).get_slice(" ", 0))
	var u := world.orders.unit_by_uid(uid)
	var rec: Squad = world.squads.get(sid) as Squad
	var was: Dictionary = _seen.get(sid, {})
	if u == null or not u.alive:
		_fail("W6", "squad=%d 'Target lost' but target %d is dead or gone" % [sid, uid])
		return
	var unseen := _tick - int(was.get("seen_at", _tick))
	var far := false
	if rec != null and was.has("from"):
		far = _centre(rec).distance_to(was["from"]) > float(was["dist"]) + SquadronRules.CHASE_PAST - 300.0
	if unseen < SquadronRules.CHASE_UNSEEN_TICKS - 2 * SquadronRules.THINK_EVERY and not far:
		_fail("W6", "squad=%d 'Target lost' but target %d was seen %d ticks ago and is not far" % [sid, uid, unseen])
	if rec != null:
		var tip := str(d.get("tip", ""))
		var kind := str(rec.order.get("kind", ""))
		if tip.ends_with("It stops here.") and kind != OrderKinds.STOP:
			_fail("W6", "squad=%d tip says it stops, its order is '%s' goal '%s'" % [sid, kind, str(rec.goal.get("kind", ""))])
		elif tip.ends_with("It goes on to its next order.") and (kind == "" or kind == OrderKinds.STOP) and rec.order_list.is_empty():
			_fail("W6", "squad=%d tip says next order, it has none" % sid)
		elif tip.ends_with("It goes back to its goal.") and rec.goal.is_empty():
			_fail("W6", "squad=%d tip says back to its goal, it has none" % sid)


## W6: is what an "Order dropped" event says so at this tick?
func _check_dropped(d: Dictionary) -> void:
	_count("alert_order_dropped")
	var sid := int(d.get("squad", 0))
	var rec: Squad = world.squads.get(sid) as Squad
	var first: Dictionary = {}
	for id in _firsts:
		if int(_firsts[id]["squad"]) == sid:
			first = _firsts[id]["first"]
	var tip := str(d.get("tip", ""))
	if str(first.get("target_kind", "")) == "unit":
		var u := world.orders.unit_by_uid(int(first.get("target", 0)))
		var mother := u is Mothership
		# An Attack on an enemy thing that moves, or on one not found: the team is not told what became of it.
		if str(first.get("kind", "")) == OrderKinds.ATTACK and (u == null or (u.team != team and [Unit.K_SHIP, Unit.K_MINION, Unit.K_MINING_DRONE].has(u.kind))):
			if tip.contains("is gone"):
				_fail("W6", "squad=%d the tip says 'gone' of a dropped Attack on an enemy (target %d): the team is not told" % [sid, int(first.get("target", 0))])
		elif tip.contains("is out of sight") and (u == null or not u.alive or (u.visible_to(team) and not mother)):
			_fail("W6", "squad=%d 'out of sight' but target %s" % [sid, "is dead" if u == null or not u.alive else "is seen"])
		if tip.contains("is gone") and u != null and u.alive and u.team != team and u.visible_to(team) and not mother:
			_fail("W6", "squad=%d 'gone' but target %d lives and is seen" % [sid, int(first.get("target", 0))])
	if rec != null and (not rec.order.is_empty() or not rec.goal.is_empty()) and tip.ends_with("as usual."):
		_fail("W6", "squad=%d tip says it gathers as usual, it has order '%s' goal '%s'" % [sid, str(rec.order.get("kind", "")), str(rec.goal.get("kind", ""))])


## The scene of the big ship (--tp-deputy; both runs): at BIG_AT our team gets the Capital Ship Facility and the Destroyer's
## research. Until the Deputy's Destroyer stands in the list the treasury holds enough for it and for every item that waits
## (the Deputy queues it only then); from that tick it holds at most BIG_CAP for BIG_SECS, so the item waits unpaid while the
## Deputy's saving time runs out. The person acts on it at once (the recording; the playback has the order in the log).
func _stage_big() -> void:
	var from := (BIG_AT if end_s > TRIAL else BIG_AT_TRIAL) * 60
	if deputy_opt == "" or _tick < from:
		return
	var ts := world.teams[team] as TeamState
	if _tick == from:
		ts.facilities["capital"] = true
		ts.done["destroyerChassis"] = true
		print("traceplay1_check: note the Destroyer is staged at t=%.0f" % world.time)
	if _big_from < 0:
		var need := float(RtsHulls.price_of(RtsHulls.CAPITAL_PAIR[0], 1))
		for it: Dictionary in ts.production.items:
			if it["kind"] == Production.SHIP and str(it["what"]) == RtsHulls.CAPITAL_PAIR[0] and int(it["seat"]) == OrderKinds.DEPUTY_SEAT:
				_big_id = str(it["id"])
				_big_from = _tick
				_big_paid = bool(it["started"])
				_count("big_ship_queued")
				print("traceplay1_check: note the Deputy's Destroyer is queued at t=%.1f%s" % [world.time, ", and paid at once" if _big_paid else ""])
				break
			if not it["started"] and not it["held"]:
				need += float(it["price"])
		if _big_from < 0:
			# Not for ever: a Deputy that never queues it must not be fed for the rest of the match.
			if _tick < from + 60 * 60:
				ts.treasury = maxf(ts.treasury, need)
			return
		if not replaying and not _away:
			_big_act()
	if _tick < _big_from + _big_ticks():
		ts.treasury = minf(ts.treasury, BIG_CAP if tp_seed % 2 == 0 else BIG_CAP_ODD)
	elif _tick == _big_from + _big_ticks():
		var squads := 0
		for sq: Squad in world.squads.values():
			if sq.team == team and not sq.member_uids.is_empty():
				squads += 1
		var waiting := ts.production.items.filter(func(it: Dictionary) -> bool: return not it["started"]).size()
		print("traceplay1_check: note the big ship's scene ends at t=%.0f: %d squadrons, %d items waiting" % [world.time, squads, waiting])
	var big := ts.production.find(_big_id)
	if not big.is_empty():
		if bool(big["held"]) and int(done.get("big_ship_held", 0)) == 0:
			_count("big_ship_held")
		if big.has("first") and int(done.get("big_ship_first", 0)) == 0:
			_count("big_ship_first")


## How many ticks the treasury is held short.
func _big_ticks() -> int:
	return (BIG_SECS if end_s > TRIAL else BIG_SECS_TRIAL) * 60


## The person's one act on the Deputy's Destroyer (the recording only): the row's Hold for an even --tp-seed, else a first
## order to a point on a lane, with another ship waiting behind it. Sent straight to the queue, the order the build list
## itself sends.
func _big_act() -> void:
	if tp_seed % 2 == 0:
		_send(Order.make(OrderKinds.HOLD_ITEM, team, Rules.ADMIRAL_SEAT, true, {"hold": 1}, [], "item", _big_id))
	else:
		var lane := str(MapLayout.LANE_ORDER[rng.randi_range(0, MapLayout.LANE_ORDER.size() - 1)])
		var at := Order.point(GoalPoints.lane_anchor(world, team, lane))
		_send(Order.make(OrderKinds.FIRST_ORDER, team, Rules.ADMIRAL_SEAT, true, {"order": OrderKinds.MOVE, "at": "point", "x": at.x, "y": at.y}, [], "item", _big_id))
		_queue_behind()


## An odd --tp-seed keeps a second item waiting behind the big ship: if none does, the person orders Fighters.
func _queue_behind() -> void:
	var behind := false
	for it: Dictionary in (world.teams[team] as TeamState).production.items:
		if behind and not it["started"] and not it["held"]:
			return
		if str(it["id"]) == _big_id:
			behind = true
	_send(Order.make(OrderKinds.PRODUCE, team, Rules.ADMIRAL_SEAT, true, {"hull": "fighter", "count": 2, "rally": "mothership"}), ["", "room"])


## W9's one exception: a Deputy whose team earns nothing may hold an item that has a first order (it would block what waits
## behind it for good). Read from the Deputy's own words: the last "holds" line of its yard is of this second and says "the
## income 0 a second".
static func _held_for_nothing(lines: Array, second: int, of_team: int) -> bool:
	for i in range(lines.size() - 1, -1, -1):
		var line := str(lines[i])
		if line.contains(" holds "):
			return line.begins_with("YARD t=%d team=%d " % [second, of_team]) and line.contains("the income 0 a second")
	return false


## The check case of W9's exception, run at the start of every run: a hold said with no income is excused; one said with an
## income, one of another second, or one older than a later hold is not.
func _check_w9_case() -> void:
	var none := "YARD t=7 team=0 holds Fighter x2 (300): the treasury 3 and the income 0 a second do not pay it within 20 seconds, so the next item may start"
	var some := none.replace("income 0 a", "income 1 a")
	if not _held_for_nothing([none], 7, 0) or _held_for_nothing([some], 7, 0) or _held_for_nothing([none], 8, 0) or _held_for_nothing([none, some], 7, 0) or _held_for_nothing([], 7, 0):
		_die("W9's own case: the Deputy's words about its income are read wrong")


## W10: a refusal of an order of the Deputy's is not for the person: the pop-up must not show it. Read from the pop-up
## itself, set on this tick (its time is still whole).
func _watch_popup() -> void:
	if _deputy_refused.is_empty() or world.phase != "play":
		return
	if hud == null or not is_instance_valid(hud):
		hud = get_tree().root.find_child("Hud", true, false) as Hud
	if hud == null or hud.toast_box == null:
		return
	var box: HudToast = hud.toast_box
	# A refusal of the Deputy's: its event (seat and code, filed at the submit, the recheck or the handler) matched with a
	# text told to the screens on this tick.
	for d: Dictionary in _deputy_refused:
		var kind := str(d.get("kind", ""))
		var word := OrderKinds.action_word(kind, OrderKinds.DEPUTY_SEAT)
		var code := str(d.get("reason", ""))
		_count("deputy_refused")
		if _my_codes.has("%s|%s" % [word, code]):
			continue
		for told: Dictionary in _told:
			var why := str(told["msg"])
			if str(told["word"]) != word or OrderKinds.reason_code(why) != code or _my_refused.has(why):
				continue
			if box._danger and is_equal_approx(box._t, 3.5) and box._label.text == Rules.display_label(why):
				_fail("W10", "the pop-up shows '%s', the refusal of the Deputy's %s" % [box._label.text, kind])
				break


## W12: every bought ship of ours is in a squadron (looked at once a second; a failure needs two looks in a row).
func _watch_crews() -> void:
	if _tick % 60 != 0:
		return
	var loose := {}
	for s: Ship in world.ships:
		if not s.alive or s.team != team or s.profile == null or not s.profile.is_crew:
			continue
		_crews[s.uid] = true
		var rec: Squad = world.squads.get(s.profile.squad_id) as Squad
		if rec != null and rec.member_uids.has(s.uid):
			continue
		loose[s.uid] = int(_loose.get(s.uid, 0)) + 1
		if int(loose[s.uid]) == 2:
			_fail("W12", "ship %d %s is in no squadron (its record %d %s)" % [s.uid, s.hull_id, s.profile.squad_id, "is gone" if rec == null else "does not hold it"])
	_loose = loose


## W5: the deputy against the person's last input.
func _watch_deputy() -> void:
	var dep: Deputy = world.orders.deputy
	if dep == null:
		return
	var h := world.human
	if h != null and str(dep.absence.last_why) != "order" and str(dep.absence.last_why) != "start":
		_last_input = maxi(_last_input, dep.absence.last_input)
	var quiet := _tick - _last_input
	var gone := quiet >= Absence.away_ticks()
	if dep.away and quiet < Absence.away_ticks() - 2 and quiet > 2:
		_fail("W5", "deputy away %d ticks after the person's last input" % quiet)
	if quiet >= Absence.away_ticks() + 600 and (not dep.away or world.admiral_ai[team] == null):
		if not _held.has("late"):
			_held["late"] = _tick
			_fail("W5", "no deputy %d ticks after the person's last input (away=%s)" % [quiet, str(dep.away)])
	if not gone:
		_held.erase("late")
	for row: Dictionary in _theirs:
		if str(row["why"]) != "":
			continue
		var o: Dictionary = row["o"]
		var kind := str(o["kind"])
		if gone:
			_count("deputy_order")
		elif quiet > 2:
			if dep.preset == "off":
				_fail("W5", "deputy order %s with the person there (%d ticks quiet) and the deputy off" % [kind, quiet])
			elif OrderKinds.BOUGHT_KINDS.has(kind) or kind == OrderKinds.SIEGE or kind == OrderKinds.WAYPOINT or kind == OrderKinds.MOTHERSHIP_MOVE:
				_fail("W5", "deputy order %s with the person there" % kind)


## The living ships' middle of squadron `rec` (INF with none).
func _centre(rec: Squad) -> Vector2:
	var sum := Vector2.ZERO
	var n := 0
	for uid: int in rec.member_uids:
		var u: Variant = world.by_uid.get(uid)
		if u != null and is_instance_valid(u) and (u as Unit).alive:
			sum += (u as Unit).global_position
			n += 1
	return Vector2.INF if n == 0 else sum / float(n)


## The first living ship of `rec`, or null.
func _guide(rec: Squad) -> Ship:
	for uid: int in rec.member_uids:
		var u: Variant = world.by_uid.get(uid)
		if u != null and is_instance_valid(u) and (u as Unit).alive:
			return u as Ship
	return null


## A squadron's order in words.
func _text(o: Dictionary) -> String:
	if o.is_empty():
		return "none"
	return "%s %s %s (from tick %d%s)" % [str(o.get("kind", "")), str(o.get("target_kind", "")), str(o.get("target", "")), int(o.get("tick", -1)), ", person" if int(o.get("person", 0)) == 1 else ""]


## Is any living enemy unit within `r` of `p`?
func _enemy_near(p: Vector2, r: float) -> bool:
	for u: Unit in world.units:
		if u.alive and u.team != team and u.global_position.distance_squared_to(p) < r * r:
			return true
	return false


## The squadrons the person's orders of this tick name.
func _touched() -> Dictionary:
	var out := {}
	for row: Dictionary in _mine:
		var o: Dictionary = row["o"]
		for s in o.get("subjects", []):
			out[int(s)] = str(o["kind"])
		if str(o["kind"]) == OrderKinds.MERGE:
			out[int(o["target"])] = str(o["kind"])
	return out


## How far (world units) point `p` is from the edge of the nearest living rock (below 0: inside it).
func _rock_gap(p: Vector2) -> float:
	var f := world.asteroids
	var best := INF
	for i in f.pos.size():
		if f.alive[i] != 0:
			best = minf(best, f.pos[i].distance_to(p) - f.rad[i])
	return best


## What a squadron and its plan look like now, in one line (for a W2 finding and for --tp-trace).
func _diag(rec: Squad) -> String:
	var guide := _guide(rec)
	if guide == null:
		return "no ship"
	var e := rec.engine
	var p := SquadronThink.point_of(rec.order.get("target"))
	var far := PackedStringArray()
	for uid: int in rec.member_uids:
		var u: Variant = world.by_uid.get(uid)
		if u != null and is_instance_valid(u) and (u as Unit).alive:
			far.append("%.0f" % (u as Unit).global_position.distance_to(guide.global_position))
	var near := INF
	for u: Unit in world.units:
		if u.alive and u.team != team:
			near = minf(near, u.global_position.distance_to(guide.global_position))
	return "order %s list=%d goal=%s | mode=%s anchor=%s anchored=%s blocked=%s until=%s target=%s state=%d idle_t=%s stance=%d/%d jungle=%s | guide %s v=%.0f to_point=%.0f members_from_guide=[%s] nearest_enemy=%.0f rock_gap guide=%.0f point=%.0f" % [_text(rec.order), rec.order_list.size(), str(rec.goal.get("kind", "")),
		str(e.get("mode", "")), str(e.get("anchor", "")), str(e.get("anchored", "")), str(e.get("blocked", "")), str(e.get("blocked_until", "")), str(e.get("target", "")), rec.state, str(e.get("idle_t", "")), rec.move_stance, rec.fire_stance, str(e.get("jungle", "")),
		str(guide.global_position.round()), guide.velocity.length(), guide.global_position.distance_to(p), ",".join(far), near, _rock_gap(guide.global_position), _rock_gap(p)]


## W1 to W4 for every bought squadron of the team, against what it was at the last tick.
func _watch_squads() -> void:
	var touched := _touched()
	for sid: int in world.squads.keys():
		var rec: Squad = world.squads[sid]
		if rec.team != team or not SquadOrders.is_bought(rec):
			continue
		var guide := _guide(rec)
		if guide == null:
			_seen.erase(sid)
			continue
		if not _seen.has(sid):
			_seen[sid] = {"order": rec.order, "list": rec.order_list.duplicate(), "goal": rec.goal, "far": 0, "goal_off": false, "stand": Vector2.INF, "drift": 0, "had": false}
			# A squadron launched with a first order has it from the first look: its chase and its way start here.
			_chase_start(_seen[sid], rec, guide)
			_set_eta(_seen[sid], rec, guide)
			continue
		var w: Dictionary = _seen[sid]
		var was: Dictionary = w["order"]
		var mine := touched.has(sid)
		var note: Dictionary = rec.engine.get(SquadronThink.PULL_BACK_NOTE, {})
		var pulled := str(rec.order.get("kind", "")) == OrderKinds.RETREAT and int(rec.order.get("person", 0)) == 0 and bool(note.get("auto", false))
		var changed := not is_same(rec.order, was) and not (rec.order.is_empty() and was.is_empty())
		# The chase of the order that stood: seen and far, measured every tick.
		var ended := _ended(w, was, rec, guide)
		if changed:
			var was_kind := str(was.get("kind", ""))
			if not mine and int(was.get("person", 0)) == 1 and (was_kind == OrderKinds.MOVE or was_kind == OrderKinds.ATTACK or was_kind == OrderKinds.HOLD):
				if pulled:
					_count("pulled_back")
				elif not ended:
					_fail("W1", "squad=%d %s had %s, now %s list=%d goal=%s" % [sid, rec.hull_id, _text(was), _text(rec.order), rec.order_list.size(), str(rec.goal.get("kind", ""))])
			if pulled and not mine and int(was.get("person", 0)) != 1:
				_count("pulled_back")
			_chase_start(w, rec, guide)
		elif w.get("chase") != null:
			_chase_look(w, rec)
		# W3: what left the list.
		if not mine and not pulled:
			for e: Dictionary in w["list"]:
				if rec.order_list.any(func(x: Dictionary) -> bool: return is_same(x, e)) or is_same(rec.order, e):
					continue
				if str(e.get("kind", "")) == OrderKinds.ATTACK:
					var t := world.orders.unit_by_uid(int(e.get("target", 0)))
					if t == null or not t.alive:
						continue
				_fail("W3", "squad=%d %s waiting %s is gone; running %s" % [sid, rec.hull_id, _text(e), _text(rec.order)])
		if _traced.has(sid) and _tick % 600 == 0:
			print("traceplay1_check: trace tick=%d squad=%d %s" % [_tick, sid, _diag(rec)])
		# W2a: stuck on the way to a person's Move.
		var kind := str(rec.order.get("kind", ""))
		if kind == OrderKinds.MOVE and int(rec.order.get("person", 0)) == 1 and rec.aboard == 0:
			var p := SquadronThink.point_of(rec.order.get("target"))
			if changed:
				_set_eta(w, rec, guide)
				w["ways"] = []
			# The way still to fly, the last 20 samples (10 s); not taken while blocked, so that they stay those before it.
			if _tick % 30 == 0 and not bool(rec.engine.get("blocked", false)):
				_sample(w, guide, p)
			if _tick > int(w.get("eta", 1 << 30)) and guide.global_position.distance_to(p) > 400.0 and _tick % 30 == 0:
				# A squadron the game calls blocked that truly came no nearer is no fault: it has said so and holds.
				var held := bool(rec.engine.get("blocked", false)) and _truly_stuck(w)
				w["far"] = 0 if held or _enemy_near(guide.global_position, 2500.0) else int(w["far"]) + 30
				if int(w["far"]) == STUCK_AFTER:
					var stuck := "squad=%d %s stuck %.0f from its Move point, guide at %s, point %s" % [sid, rec.hull_id, guide.global_position.distance_to(p), str(guide.global_position.round()), str(p)]
					var known := _known_stuck(p, guide.global_position)
					if known == "":
						_fail("W2", stuck)
						print("traceplay1_check: diag tick=%d squad=%d %s" % [_tick, sid, _diag(rec)])
					else:
						if not w.get("excused", false):
							_count("known_stuck")
							print("traceplay1_check: note known exception tick=%d %s (%s)" % [_tick, stuck, known])
						w["excused"] = true
						# Counted anew, so that it is asked again after the same time: it may stick somewhere else later.
						w["far"] = 0
			elif guide.global_position.distance_to(p) <= 400.0:
				w["far"] = 0
		# W2b: a goal comes back that the person's plain order cancelled.
		if mine and rec.goal.is_empty() and not (w["goal"] as Dictionary).is_empty():
			w["goal_off"] = true
		elif not rec.goal.is_empty():
			if w["goal_off"] and not mine:
				_fail("W2", "squad=%d the cancelled goal is back: %s" % [sid, _text(rec.goal)])
			w["goal_off"] = false
		# W2c: nothing to do, yet it leaves the place it stands.
		var idle := (rec.order.is_empty() or kind == OrderKinds.STOP) and rec.order_list.is_empty() and rec.goal.is_empty() and rec.aboard == 0
		if idle and w["had"]:
			if (w["stand"] as Vector2) == Vector2.INF:
				w["stand"] = guide.global_position
				w["drift"] = 0
			elif _tick % 30 == 0 and guide.global_position.distance_to(w["stand"]) > 1500.0:
				w["drift"] = 0 if _enemy_near(guide.global_position, 2500.0) else int(w["drift"]) + 30
				if int(w["drift"]) == 600:
					_fail("W2", "squad=%d %s with nothing to do is %.0f from where it stood, order %s" % [sid, rec.hull_id, guide.global_position.distance_to(w["stand"]), _text(rec.order)])
					print("traceplay1_check: diag tick=%d squad=%d %s" % [_tick, sid, _diag(rec)])
		elif not idle:
			w["stand"] = Vector2.INF
			w["had"] = true
		# W4: a first order taken a second time.
		if _taken.has(sid) and not mine and (changed or not is_same(rec.goal, w["goal"])):
			var f: Dictionary = _taken[sid]
			var again: Dictionary = rec.order if changed else rec.goal
			var listed: bool = (w["list"] as Array).any(func(x: Dictionary) -> bool: return is_same(x, again))
			if not listed and str(again.get("kind", "")) == str(f["kind"]) and str(again.get("target", "")) == str(f["target"]) and (changed or str(rec.order.get("kind", "")) == ""):
				if int(again.get("tick", -1)) == _tick:
					_fail("W4", "squad=%d takes its first order %s a second time" % [sid, _text(again)])
		if mine:
			_taken.erase(sid)
		w["order"] = rec.order
		w["list"] = rec.order_list.duplicate()
		w["goal"] = rec.goal


## W2a: under a Move, note the tick by which the squadron could be at its point, flying straight.
func _set_eta(w: Dictionary, rec: Squad, guide: Ship) -> void:
	if str(rec.order.get("kind", "")) != OrderKinds.MOVE:
		return
	var p := SquadronThink.point_of(rec.order.get("target"))
	var v := 40.0 if guide.size_class >= Rules.SIZE_LARGE else 200.0
	w["eta"] = _tick + int(guide.global_position.distance_to(p) / v * 60.0)
	w["far"] = 0


## W2a: note how far `guide` still has to fly to `p`, by a route planned afresh (straight when none is found).
func _sample(w: Dictionary, guide: Ship, p: Vector2) -> void:
	var at := guide.global_position
	var sum := 0.0
	for q: Vector2 in world.map.route.path_level(at, p, PilotAI.level_of(guide), guide.radius):
		sum += at.distance_to(q)
		at = q
	var ways: Array = w.get_or_add("ways", [])
	ways.append(sum + at.distance_to(p))
	if ways.size() > 20:
		ways.pop_front()


## Why a squadron whose leader stands at `at` on its way to `p` is the known case of this map, or "".
func _known_stuck(p: Vector2, at: Vector2) -> String:
	if str(Game.opt("map", "standard")) != "trace":
		return ""
	for row: Array in KNOWN_STUCK:
		if p.distance_to(row[0]) < 1.0 and at.distance_to(row[1]) <= KNOWN_NEAR:
			return row[2]
	return ""


## Did the way still to fly shrink by less than the game's gain over the samples held?
func _truly_stuck(w: Dictionary) -> bool:
	var ways: Array = w.get("ways", [])
	return ways.size() >= 2 and float(ways[0]) - float(ways.min()) < SquadronRules.BLOCKED_GAIN


## Has the order `was` (the one that stood at the last tick) run its course by a rule?
func _ended(w: Dictionary, was: Dictionary, rec: Squad, guide: Ship) -> bool:
	var kind := str(was.get("kind", ""))
	if kind == OrderKinds.MOVE:
		var p := SquadronThink.point_of(was.get("target"))
		var waits: bool = not rec.goal.is_empty() or not (w["list"] as Array).is_empty()
		# It ends at its point, and also when the game's net gave this very order up and the squadron truly came no nearer.
		var given_up := int(rec.engine.get("net_gave", -1)) == int(was.get("tick", -2)) and _truly_stuck(w)
		# Under "move_net" the Move of a squadron that has arrived ends wherever its leader stands then, up to ANCHOR_FAR
		# from its own place in the shape (a big ship's lies far from the point).
		var parked := false
		if SquadronThink.net_rules(world, team):
			var e := rec.engine
			var own := p + SquadEngine.slot_offset(int(e.get("shape", 0)), 0, float(e.get("spacing", 110.0))).rotated(deg_to_rad(float(e.get("heading", 0.0))))
			parked = guide.global_position.distance_to(own) <= SquadronRules.ANCHOR_FAR + 100.0
		return waits and (guide.global_position.distance_to(p) <= SquadronRules.MOVE_END + 100.0 or parked or given_up)
	if kind == OrderKinds.ATTACK:
		var u := world.orders.unit_by_uid(int(was.get("target", 0)))
		if u == null or not u.alive:
			return true
		if u is Mothership:
			return bool(world.teams[team].known_ems()["lost"])
		if _tick - int(w.get("seen_at", _tick)) >= SquadronRules.CHASE_UNSEEN_TICKS - 2 * SquadronRules.THINK_EVERY:
			return true
		return w.has("from") and _centre(rec).distance_to(w["from"]) > float(w["dist"]) + SquadronRules.CHASE_PAST - 300.0
	return false


## Note where a new Attack started, for the ends its chase may have.
func _chase_start(w: Dictionary, rec: Squad, _g: Ship) -> void:
	w.erase("chase")
	w.erase("from")
	w.erase("seen_at")
	if str(rec.order.get("kind", "")) != OrderKinds.ATTACK:
		return
	var u := world.orders.unit_by_uid(int(rec.order.get("target", 0)))
	if u == null:
		return
	w["chase"] = u.uid
	w["from"] = _centre(rec)
	w["dist"] = (w["from"] as Vector2).distance_to(u.global_position)
	w["seen_at"] = _tick


## Note the last tick the team saw the Attack's target.
func _chase_look(w: Dictionary, rec: Squad) -> void:
	var u := world.orders.unit_by_uid(int(w["chase"]))
	if u != null and u.alive and u.visible_to(rec.team):
		w["seen_at"] = _tick


## W4, W5's holds and W7 for the items of the build list.
func _watch_items() -> void:
	var prod: Production = world.teams[team].production
	var touched := _touched()
	var named := {}
	for row: Dictionary in _mine:
		var o: Dictionary = row["o"]
		if str(o["target_kind"]) == "item":
			named[str(o["target"])] = str(o["kind"])
	var dep: Deputy = world.orders.deputy
	var deputy_on := dep != null and dep.preset != "off"
	var here := {}
	for it: Dictionary in prod.items:
		var id := str(it["id"])
		here[id] = true
		if it.has("first"):
			if not _firsts.has(id) and not named.has(id):
				_count("first_by_repeat")
			_firsts[id] = {"first": (it["first"] as Dictionary).duplicate(), "squad": int(it.get("squad", -1)), "count": int(it["count"])}
		elif named.has(id):
			_firsts.erase(id)
		# W5: a hold the person did not give.
		var held := bool(it["held"])
		if held and not bool(_was_held.get(id, false)) and not named.has(id) and deputy_on:
			_held[id] = 0
			_count("deputy_hold")
		if not held or named.has(id):
			_held.erase(id)
		_was_held[id] = held
		if _held.has(id) and not deputy_on:
			_held[id] = int(_held[id]) + 1
			if int(_held[id]) == 300:
				_fail("W5", "item %s (%s) is still held 5 s after the deputy is gone" % [id, str(it["what"])])
		# W9: what the person has marked or given a first order is remembered; a first order they took off is not.
		if it["kind"] == Production.SHIP and not bool(it.get("refit", false)):
			if it.has("person") or it.has("first"):
				_marked[id] = {"squad": int(it.get("squad", 0)), "what": str(it["what"])}
			elif _marked.has(id):
				if named.has(id):
					_marked.erase(id)
				else:
					_marked[id]["squad"] = int(it.get("squad", 0))
	# W9: the Deputy holds no item that has a first order.
	for row: Dictionary in _theirs:
		var o: Dictionary = row["o"]
		if str(row["why"]) == "" and str(o["kind"]) == OrderKinds.HOLD_ITEM and int((o["settings"] as Dictionary).get("hold", 0)) == 1 \
				and prod.find(str(o["target"])).has("first"):
			var ai := world.admiral_ai[team] as AdmiralAI
			if ai != null and _held_for_nothing(ai.production.log, int(world.time), team):
				_count("held_for_nothing")
			else:
				_fail("W9", "the Deputy holds item %s, which has a first order" % str(o["target"]))
	# An unpaid item with a first order stops what waits behind it: for how long, while a Deputy is on (printed only).
	var front := ""
	for it: Dictionary in (prod.items if deputy_on else []):
		if it["started"] or it["held"]:
			continue
		if front == "" and str(it["why"]) == "ore" and it.has("first"):
			front = str(it["id"])
		elif front != "" and str(it["why"]) == "turn":
			_front[front] = int(_front.get(front, 0)) + 1
			if int(_front[front]) % 60 == 0:
				_count("front_wait_s")
				done["front_wait_max"] = maxi(int(done.get("front_wait_max", 0)), floori(int(_front[front]) / 60.0))
			break
	# W9: a marked ship item leaves the list only cancelled by the person or with its ships.
	for id: String in _marked.keys():
		if here.has(id):
			continue
		var info: Dictionary = _marked[id]
		_marked.erase(id)
		var cancelled := _mine.any(func(row: Dictionary) -> bool: return str(row["o"]["kind"]) == OrderKinds.CANCEL and str(row["o"]["target"]) == id)
		if cancelled or world.phase != "play":
			continue
		var made: Squad = world.squads.get(int(info["squad"])) as Squad
		if made != null and not made.member_uids.is_empty():
			_count("marked_arrived")
			continue
		_fail("W9", "item %s (%s), the person's, is gone: they did not cancel it and no ship came of it" % [id, str(info["what"])])
	# W4: items with a first order that left the list.
	for id: String in _firsts.keys():
		if here.has(id):
			continue
		var info: Dictionary = _firsts[id]
		_firsts.erase(id)
		var rec: Squad = world.squads.get(int(info["squad"])) as Squad
		if named.has(id) or rec == null or rec.member_uids.is_empty():
			continue
		_check_taken(rec, info["first"], touched.has(rec.id))
	# W7: the drawn mark of every item's first order.
	if _tick % 30 == 7:
		if _probe == null:
			_probe = CommandOverlay.new()
			_probe.world = world
			_probe.team = team
		for it: Dictionary in prod.items:
			if not it.has("first"):
				continue
			_probe.build_pick = str(it["id"])
			var mark := OrderLines.first_line(_probe)
			if not mark.is_empty() and int(mark.get("uid", 0)) != 0:
				_count("mark_unit_seen")
				var u: Variant = world.by_uid.get(int(mark["uid"]))
				if u != null and is_instance_valid(u) and not (u as Unit).visible_to(team) and not FogOff.is_on():
					_fail("W7", "item %s mark on unit %d the team cannot see" % [str(it["id"]), int(mark["uid"])])


## The ships of a build with the first order `f` have launched as `rec`.
func _check_taken(rec: Squad, f: Dictionary, person_now: bool) -> void:
	var kind := str(f.get("kind", ""))
	_count("first_launched_" + kind)
	var goal := kind == OrderKinds.DEFEND or kind == OrderKinds.ESCORT or kind == OrderKinds.PUSH_LANE
	var got: Dictionary = rec.goal if goal else rec.order
	var ok := str(got.get("kind", "")) == kind
	if ok and kind != OrderKinds.STOP:
		if str(f.get("target_kind", "")) == "point":
			ok = SquadronThink.point_of(got.get("target")).distance_to(SquadronThink.point_of(f.get("target"))) < 2.0
		else:
			ok = str(got.get("target", "")) == str(f.get("target", ""))
	if ok:
		_count("first_taken_" + kind)
		_taken[rec.id] = {"kind": kind, "target": f.get("target", 0)}
		return
	var lives := true
	if str(f.get("target_kind", "")) == "unit":
		var u := world.orders.unit_by_uid(int(f.get("target", 0)))
		lives = u != null and u.alive and u.visible_to(team)
	if lives and not person_now:
		_fail("W4", "squad=%d %s launched without its first order %s (order %s, goal %s)" % [rec.id, rec.hull_id, _text(f), _text(rec.order), _text(rec.goal)])
	else:
		_count("first_dropped")


# --- the driver (the recording only) -----------------------------------------------------------

## Let `n` physics frames pass.
func _ticks(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


## Let `n` drawn frames pass.
func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


## Move the pointer to screen point `p`.
func _motion(p: Vector2) -> void:
	var ev := InputEventMouseMotion.new()
	ev.position = get_viewport().get_final_transform() * p
	ev.global_position = ev.position
	Input.parse_input_event(ev)
	Input.flush_buffered_events()


## Press and release a mouse button at screen point `p`.
func _click(p: Vector2, index: MouseButton = MOUSE_BUTTON_LEFT, shift: bool = false, ctrl: bool = false) -> void:
	_motion(p)
	for down: bool in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = index
		ev.pressed = down
		ev.position = get_viewport().get_final_transform() * p
		ev.global_position = ev.position
		ev.shift_pressed = shift
		ev.ctrl_pressed = ctrl
		Input.parse_input_event(ev)
		Input.flush_buffered_events()


## A click on the map at screen point `p`. Under the slim display it gives no order, so that is said and counted.
func _click_map(p: Vector2, index: MouseButton = MOUSE_BUTTON_LEFT, shift: bool = false, ctrl: bool = false) -> void:
	if view.is_slim():
		_count("slim_click")
		if int(done["slim_click"]) <= PRINTS:
			print("traceplay1_check: note map click at t=%.0f under the slim display: it gives no order" % world.time)
	_click(p, index, shift, ctrl)


## The screen point of world point `p`.
func _screen(p: Vector2) -> Vector2:
	return get_viewport().get_canvas_transform() * p


## Put the camera on world point `p` and let it settle.
func _look(p: Vector2) -> void:
	_motion(FREE)
	Groups.centre_on(world, p)
	var last := Vector2.INF
	for i in 120:
		await get_tree().process_frame
		if world.camera.global_position.distance_to(last) < 0.5:
			break
		last = world.camera.global_position
	await _frames(2)


## Note which click the next order comes from (after the click that submits it).
func _tag(from: String, before: Dictionary) -> void:
	var o: Dictionary = world.orders.last_submitted
	if not is_same(o, before):
		_tags[int(o.get("id", -1))] = from


## Right-click (or left-click) the map at world point `p`.
func _map_click(p: Vector2, index: MouseButton, mode: String = "replace") -> void:
	await _look(p)
	var before: Dictionary = world.orders.last_submitted
	_click_map(_screen(p), index, mode == "append", mode == "front")
	_tag("map", before)


## Right-click the minimap at world point `p`.
func _mini_click(p: Vector2, mode: String = "replace") -> void:
	var mm := hud.minimap
	var before: Dictionary = world.orders.last_submitted
	for down: bool in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_RIGHT
		ev.pressed = down
		ev.position = p * mm.k * mm.size_scale()
		ev.global_position = mm.get_global_transform_with_canvas() * ev.position
		ev.shift_pressed = mode == "append"
		ev.ctrl_pressed = mode == "front"
		mm._gui_input(ev)
	_tag("minimap", before)


## Press cell `id` of page `page` of the command card.
func _cell(page: String, id: String) -> void:
	var before: Dictionary = world.orders.last_submitted
	CardActions.run(view.card, page, id)
	_tag("card", before)


## Our bought squadrons with ships out and none aboard.
func _squads() -> Array:
	var out: Array = []
	for sid: int in world.squads.keys():
		var rec: Squad = world.squads[sid]
		if rec.team == team and SquadOrders.is_bought(rec) and rec.aboard == 0 and _guide(rec) != null:
			out.append(sid)
	out.sort()
	return out


## Select one to three squadrons (a parked one is left alone for a while). False when there is none.
func _select() -> bool:
	var pool := _squads().filter(func(s: int) -> bool: return _tick >= int(_parked.get(s, 0)))
	if pool.is_empty():
		return false
	var ids: Array[int] = []
	for i in rng.randi_range(1, mini(3, pool.size())):
		var j := rng.randi_range(0, pool.size() - 1)
		ids.append(int(pool[j]))
		pool.remove_at(j)
	view.overlay.disarm()
	view.overlay.next_mode = "replace"
	view.overlay.set_selection(ids, false)
	return true


## A list mode at random: mostly plain, sometimes Shift ("append") or Ctrl ("front").
func _mode() -> String:
	var r := rng.randf()
	return "append" if r < 0.2 else ("front" if r < 0.3 else "replace")


## A point of our half of the map, well inside its edges.
func _ground() -> Vector2:
	var ms := world.mothership(team).global_position
	var mid := Vector2(MapLayout.W, MapLayout.H) * 0.5
	var p := ms.lerp(mid, rng.randf_range(0.15, 1.1))
	p += Vector2(rng.randf_range(-6000.0, 6000.0), rng.randf_range(-7000.0, 7000.0))
	return Vector2(clampf(p.x, 3000.0, MapLayout.W - 3000.0), clampf(p.y, 3000.0, MapLayout.H - 3000.0)).round()


## An enemy unit the team sees now (ships and drones before structures), or null.
func _foe() -> Unit:
	var ships: Array = []
	var others: Array = []
	for u: Unit in world.units:
		if u.alive and u.team == 1 - team and u.visible_to(team) and not (u is Mothership):
			if u is Ship or u is Minion or u is MiningDrone:
				ships.append(u)
			elif u.kind == Unit.K_TURRET or u.kind == Unit.K_POST:
				others.append(u)
	var pool := ships if not ships.is_empty() and (others.is_empty() or rng.randf() < 0.8) else others
	return null if pool.is_empty() else pool[rng.randi_range(0, pool.size() - 1)] as Unit


## A ship of ours to escort that is in no selected squadron (a pilot's or a bought one), or null.
func _friend() -> Ship:
	var mine: Array = []
	for sid in view.overlay.sel_squads:
		var rec: Squad = world.squads.get(sid) as Squad
		if rec != null:
			mine.append_array(rec.member_uids)
	var pool: Array = []
	for s: Ship in world.ships:
		if s.alive and s.team == team and not mine.has(s.uid):
			pool.append(s)
	return null if pool.is_empty() else pool[rng.randi_range(0, pool.size() - 1)] as Ship


## A ship item of the build list with WORK_LEFT ticks of building still to do, or an empty Dictionary. One about to be finished
## would be gone before the click that follows.
func _item(with_first: bool = false) -> Dictionary:
	var pool: Array = (world.teams[team] as TeamState).production.items.filter(func(it: Dictionary) -> bool:
		return str(it["kind"]) == Production.SHIP and not bool(it.get("refit", false)) and (not with_first or not it.has("first")) and int(it["ticks"]) - int(it["done"]) >= WORK_LEFT \
			and (str(it["id"]) != _big_id or _big_let_go))
	return {} if pool.is_empty() else pool[rng.randi_range(0, pool.size() - 1)]


## The build list's row of item `id`, or null.
func _row(id: String) -> ProductionRow:
	view.prod.refresh()
	for i in view.prod._entries.size():
		if (view.prod._entries[i]["ids"] as Array).has(id):
			return view.prod._rows[i]
	return null


## Click the middle of a button of the build list.
func _click_control(c: Control) -> void:
	var before: Dictionary = world.orders.last_submitted
	_click(c.get_global_transform_with_canvas() * (c.size * 0.5))
	_tag("list", before)


## Order a squadron by its Build cell, with a random size and sometimes Repeat.
func _buy() -> void:
	var prod: Production = world.teams[team].production
	view.yard["count"] = rng.randi_range(2, 3)
	view.yard["repeat"] = rng.randf() < 0.12
	var hull := "fighter" if rng.randf() < 0.85 else "bomber"
	if prod.ship_items() < 3:
		_cell("build", hull)
		await _ticks(2)
		# Under the slim display (flying, the view closed) the card is always hidden, and Escape with nothing picked opens the
		# pause menu: nobody would close it.
		if not view.is_slim() and not view.card.is_visible_in_tree():
			_key(KEY_ESCAPE)


## Press one key.
func _key(code: Key) -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode = code
	ev.keycode = code
	ev.pressed = true
	get_viewport().push_input(ev)


## One act of the person, by its tag. False when it cannot be done now.
func _act(what: String) -> bool:
	match what:
		"MOVE", "from_map":
			if not _select():
				return false
			await _map_click(_ground(), MOUSE_BUTTON_RIGHT, _mode())
		"from_minimap":
			if not _select():
				return false
			var f := _foe()
			_mini_click(f.global_position if f != null and rng.randf() < 0.3 else _ground(), _mode())
		"shift", "ctrl":
			if not _select():
				return false
			await _map_click(_ground(), MOUSE_BUTTON_RIGHT, "replace")
			await _ticks(2)
			await _map_click(_ground(), MOUSE_BUTTON_RIGHT, "append" if what == "shift" else "front")
		"ATTACK":
			var f := _foe()
			if f == null or not _select():
				return false
			await _look(f.global_position)
			if not is_instance_valid(f) or not f.alive or not f.visible_to(team):
				return false
			var before: Dictionary = world.orders.last_submitted
			var mode := _mode()
			_click_map(_screen(CameraRig.pos(f)), MOUSE_BUTTON_RIGHT, mode == "append", mode == "front")
			_tag("map", before)
		"HOLD":
			if not _select():
				return false
			_cell("orders", "hold")
		"STOP":
			if not _select():
				return false
			_cell("orders", "stop")
		"RETREAT":
			if not _select():
				return false
			_cell("orders", "retreat")
		"CANCEL_RETREAT":
			if not _select():
				return false
			_cell("orders", "retreat")
			await _ticks(90)
			_cell("orders", "cancel_retreat")
		"SET_STANCE":
			if not _select():
				return false
			_cell("orders", "stance")
		"DEFEND", "ESCORT", "PUSH_LANE", "goal":
			if not _select():
				return false
			var cell := "goal" if what == "goal" else what.to_lower()
			var p := _ground()
			var charge: Ship = null
			if what == "ESCORT":
				charge = _friend()
				if charge == null:
					return false
				p = charge.global_position
			elif what == "PUSH_LANE":
				p = GoalPoints.lane_anchor(world, team, str(MapLayout.LANE_ORDER[rng.randi_range(0, MapLayout.LANE_ORDER.size() - 1)]))
			await _look(p)
			if charge != null:
				if not is_instance_valid(charge) or not charge.alive:
					return false
				p = CameraRig.pos(charge)
			_cell("orders", cell)
			var before: Dictionary = world.orders.last_submitted
			_click_map(_screen(p))
			_tag("map", before)
			view.overlay.disarm()
		"FIRST_MOVE", "FIRST_ATTACK", "FIRST_DEFEND", "FIRST_ESCORT", "FIRST_PUSH_LANE":
			var it := _item(true)
			if it.is_empty():
				await _buy()
				it = _item(true)
			if it.is_empty():
				return false
			var p := _ground()
			var f: Unit = null
			if what == "FIRST_ATTACK" or what == "FIRST_ESCORT":
				f = _foe() if what == "FIRST_ATTACK" else _friend()
				if f == null:
					return false
				p = f.global_position
			elif what == "FIRST_PUSH_LANE":
				p = GoalPoints.lane_anchor(world, team, str(MapLayout.LANE_ORDER[rng.randi_range(0, MapLayout.LANE_ORDER.size() - 1)]))
			await _look(p)
			var r := _row(str(it["id"]))
			if r == null:
				return false
			view.overlay.clear_selection()
			_click(r.get_global_transform_with_canvas() * Vector2(70.0, r.size.y * 0.5))
			await _frames(2)
			if view.overlay.build_pick != str(it["id"]):
				return false
			if what == "FIRST_MOVE" or what == "FIRST_ATTACK":
				if f != null and (not is_instance_valid(f) or not f.alive):
					return false
				var before: Dictionary = world.orders.last_submitted
				_click_map(_screen(p if f == null else CameraRig.pos(f)), MOUSE_BUTTON_RIGHT)
				_tag("map", before)
			else:
				_cell("orders", what.substr(6).to_lower())
				if f != null and (not is_instance_valid(f) or not f.alive):
					view.overlay.disarm()
					return false
				var before: Dictionary = world.orders.last_submitted
				_click_map(_screen(p if f == null else CameraRig.pos(f)))
				_tag("map", before)
				view.overlay.disarm()
			view.overlay.build_pick = ""
		"ITEM_HOLD", "ITEM_RESUME":
			var it := _item()
			if it.is_empty():
				await _buy()
				it = _item()
			var r: ProductionRow = null if it.is_empty() else _row(str(it["id"]))
			if r == null:
				return false
			await _frames(2)
			_click_control(r._hold)
			await _ticks(rng.randi_range(90, 400))
			r = _row(str(it["id"]))
			if r == null:
				return false
			await _frames(2)
			_click_control(r._hold)
		"ROW_REPEAT":
			var it := _item()
			var r: ProductionRow = null if it.is_empty() else _row(str(it["id"]))
			if r == null:
				return false
			await _frames(2)
			_click_control(r._repeat)
		"DRONE":
			_send(Order.make(OrderKinds.DRONE, team, Rules.ADMIRAL_SEAT, true, {"node": ""}), ["", "money", "room"])
		"PRODUCE":
			await _buy()
		_:
			return false
	return true


## The acts, with how often each is drawn once every kind has been done.
const ACTS := {"MOVE": 14, "ATTACK": 10, "from_minimap": 10, "shift": 6, "ctrl": 4, "HOLD": 5, "STOP": 4, "RETREAT": 3,
	"CANCEL_RETREAT": 3, "SET_STANCE": 2, "DEFEND": 4, "ESCORT": 3, "PUSH_LANE": 4, "goal": 3, "FIRST_MOVE": 6,
	"FIRST_ATTACK": 4, "FIRST_DEFEND": 3, "FIRST_ESCORT": 3, "FIRST_PUSH_LANE": 3, "ITEM_HOLD": 3, "ROW_REPEAT": 2, "PRODUCE": 10}


## The next act: often one not done yet, else one by its weight.
func _pick_act() -> String:
	var missing := ACTS.keys().filter(func(k: String) -> bool: return k != "goal" and int(done.get(k, 0)) == 0)
	if not missing.is_empty() and rng.randf() < 0.6:
		return str(missing[rng.randi_range(0, missing.size() - 1)])
	var total := 0
	for k: String in ACTS:
		total += int(ACTS[k])
	var n := rng.randi_range(1, total)
	for k: String in ACTS:
		n -= int(ACTS[k])
		if n <= 0:
			return k
	return "MOVE"


## Wait for the HUD, its command view and the minimap.
func _find_view() -> bool:
	for i in 600:
		hud = get_tree().root.find_child("Hud", true, false) as Hud
		if hud != null and hud.command_view != null and hud.command_view.is_showing() and hud.minimap != null:
			view = hud.command_view
			get_tree().root.size = WINDOW
			return true
		await get_tree().process_frame
	return false


## Beside the driver: stop the run when the match stands still. A paused game (an Escape that opened the menu, say) goes on
## with its frames, so the driver's waits would go on until the run's time limit.
func _watch_still() -> void:
	var last := -1
	var same := 0
	while not _stopped:
		await get_tree().physics_frame
		same = same + 1 if world.tick_count == last else 0
		last = world.tick_count
		if same >= STILL_FRAMES and world.phase == "play":
			_die("the match stands still, paused=%s, menu=%s, t=%.1f" % [str(get_tree().paused), str(hud.pause_menu != null and hud.pause_menu.active), world.time])


## The person: acts, goes away and comes back until the run's end.
func _drive() -> void:
	await get_tree().physics_frame
	if not await _find_view():
		_fail("W0", "no command view")
		return
	_watch_still()
	await _ticks(60)
	if deputy_opt != "":
		_deputy_on()
	# The match second the Deputy is switched on again (-1: not due).
	var again := -1.0
	var next_drone := 0.0
	var drones := 0
	var absence := 0
	var trial_step := 0
	var park_at := 120.0
	while world.time < end_s and not _stopped:
		var t := world.time
		if end_s <= TRIAL:
			if trial_step == 0 and t >= 20.0:
				trial_step = 1
				await _last_thing("speed")
			elif trial_step == 1 and t >= 25.0:
				trial_step = 2
				await _last_thing("refusal")
			elif trial_step == 2 and t >= 32.0:
				trial_step = 3
				await _last_thing("board")
				await _ticks(240)
				await _fly_back()
		if _big_from >= 0 and not _big_let_go and _tick >= _big_from + _big_ticks():
			# The person lets the item go (they are here: an order while away would bring them back).
			_big_let_go = true
			var big := (world.teams[team] as TeamState).production.find(_big_id)
			if not big.is_empty() and bool(big["held"]):
				_send(Order.make(OrderKinds.HOLD_ITEM, team, Rules.ADMIRAL_SEAT, true, {"hold": 0}, [], "item", _big_id), ["", "gone"])
		if deputy_opt != "" and tp_seed % 2 == 1 and _big_from >= 0 and _tick < _big_from + _big_ticks():
			_queue_behind()
		if again >= 0.0 and world.time >= again:
			again = -1.0
			_deputy_on()
		if absence < ABSENCES.size() and t >= float(ABSENCES[absence][0]):
			await _last_thing(str(ABSENCES[absence][3]))
			await _absent(float(ABSENCES[absence][1]), _way(absence))
			if deputy_opt != "" and _way(absence) == "button":
				again = world.time + 10.0
			absence += 1
			continue
		if _away:
			await _ticks(30)
			continue
		if not view.is_showing():
			# Flown: the board's orders are given straight to the queue.
			var ids: Array = _squads()
			if not ids.is_empty():
				_send(Order.make(OrderKinds.MOVE, team, Rules.ADMIRAL_SEAT, true, {}, [ids[rng.randi_range(0, ids.size() - 1)]], "point", Order.point(_ground())), ["", "gone", "time"])
			await _ticks(rng.randi_range(240, 480))
			continue
		if drones < 8 and t >= next_drone:
			await _act("DRONE")
			drones += 1
			next_drone = t + 30.0
		if t >= park_at:
			park_at = t + 170.0
			var pool := _squads()
			if not pool.is_empty() and _select():
				var one := int(view.overlay.sel_squads[0])
				view.overlay.set_selection([one] as Array[int], false)
				await _map_click(_ground(), MOUSE_BUTTON_RIGHT)
				_parked[one] = _tick + 150 * 60
		if _squads().size() < 3 or (world.teams[team] as TeamState).production.ship_items() == 0:
			await _buy()
		var act := _pick_act()
		if await _act(act):
			_count("act_" + act)
		await _ticks(rng.randi_range(90, 270))


## The way back from absence `i`: its own, or with --tp-ways=turn the way of absence (i + tp-seed) % 3.
func _way(i: int) -> String:
	return str(ABSENCES[(i + tp_seed) % ABSENCES.size() if turn else i][2])


## The person switches the Deputy on (--tp-deputy).
func _deputy_on() -> void:
	_send(Order.make(OrderKinds.DEPUTY, team, Rules.ADMIRAL_SEAT, true, {"preset": deputy_opt}))
	_count("deputy_on")


## Wait up to 20 s for a Move, Hold or Attack of the Deputy's that is 4 to 14 ticks from being carried out, so that the
## person's own order gets in ahead of it (W10). False when none came.
func _deputy_order_waits() -> bool:
	for i in 1200:
		for o: Dictionary in world.orders.queue:
			var ahead := int(o["apply_tick"]) - world.tick_count
			if int(o["team"]) == team and int(o["seat"]) == OrderKinds.DEPUTY_SEAT and ahead >= 4 and ahead <= 14 \
					and [OrderKinds.MOVE, OrderKinds.HOLD, OrderKinds.ATTACK].has(str(o["kind"])):
				return true
		await get_tree().physics_frame
	return false


## The last thing the person does before they go: "speed" (the game speed), "refusal" (a locked hull is ordered) or "board"
## (a flight of their own, then the Admiral board is opened while the ship flies).
func _last_thing(what: String) -> void:
	match what:
		"speed":
			_send(Order.make(OrderKinds.GAME_SPEED, team, Rules.ADMIRAL_SEAT, true, {"hundredths": 150}))
		"refusal":
			# With the Deputy's scene the Destroyer is open: the Battlecruiser is the locked one.
			var locked: String = RtsHulls.CAPITAL_PAIR[1] if deputy_opt != "" else "destroyer"
			if deputy_opt != "" and (world.teams[team] as TeamState).ship_unlocked(locked):
				print("traceplay1_check: note no refused order: the %s is open at t=%.0f" % [locked, world.time])
			else:
				_send(Order.make(OrderKinds.PRODUCE, team, Rules.ADMIRAL_SEAT, true, {"hull": locked, "count": 1, "rally": "mothership"}), ["unlock"])
		"board":
			# The person may still be out in the ship they came back to, or wait for a new one.
			var me := world.human
			for i in 60:
				if me.state == "docked" or me.state == "flying":
					break
				await _ticks(60)
			if me.state != "flying":
				_hangar("buy_hull", [Ships.DEFAULT_HULL])
				_hangar("launch")
			await _ticks(60)
			Input.action_press("thrust_forward")
			await _ticks(90)
			Input.action_release("thrust_forward")
			await _ticks(30)
			hud.panels.toggle_board()
			await _ticks(30)
			if not world.mode3():
				_die("the Admiral board did not open over the flight")
			else:
				_count("board_flight")
	await _ticks(5)


## The person comes back by flight: the board is closed and the engine key held for a moment.
func _fly_back() -> void:
	if world.board_open:
		hud.panels.toggle_board()
	world.view_open = false
	var h := world.human
	if h.ship == null or not is_instance_valid(h.ship) or not h.ship.alive:
		print("traceplay1_check: note the person's ship is gone at t=%.0f; launching again" % world.time)
		var bought := HumanCmd.run(world, "buy_hull", [Ships.DEFAULT_HULL])
		var launched := HumanCmd.run(world, "launch")
		if launched != "":
			print("traceplay1_check: note no second launch ('%s', '%s')" % [bought, launched])
		await _ticks(120)
	await _ticks(10)
	# W11: whose ship is out as the key goes down, and did the Deputy launch it or take it over in flight?
	var out: Ship = h.ship if h.ship != null and is_instance_valid(h.ship) and h.ship.alive else null
	var theirs := out != null and Deputy.mark(out) == "deputy"
	# The mended Deputy keeps a launched ship in the same fields; its driver says `launched`.
	var dep: Deputy = world.orders.deputy
	var taken := false
	if theirs and dep != null and dep._driver != null and dep._taken_ship == out:
		var said: Variant = dep._driver.get("launched")
		taken = not (said is bool and said)
	Input.action_press("thrust_forward")
	await _ticks(10)
	if theirs:
		var how := "had taken over" if taken else "had launched"
		_count("key_on_taken" if taken else "key_on_launched")
		if h.ship == null or not is_instance_valid(h.ship) or not h.ship.alive:
			print("traceplay1_check: note W11 not judged at t=%.0f: the ship the Deputy %s is gone" % [world.time, how])
		elif Deputy.mark(h.ship) == "deputy" or h.ship.controls.forward == 0.0:
			_fail("W11", "the Deputy %s the ship; 10 ticks after the engine key went down %s, forward %.1f" % [how,
				"the Deputy still has it" if Deputy.mark(h.ship) == "deputy" else "the person has it", h.ship.controls.forward])
	await _ticks(30)
	Input.action_release("thrust_forward")


## The person goes away and comes back at match second `until` by an order, the deputy's button or flight.
func _absent(until: float, how: String) -> void:
	_away = true
	view.overlay.disarm()
	while world.time < until and world.time < end_s:
		await _ticks(30)
	_away = false
	if world.time >= end_s:
		return
	var dep: Deputy = world.orders.deputy
	var was_away := dep != null and dep.away
	if world.human.ship != null and is_instance_valid(world.human.ship) and Deputy.mark(world.human.ship) == "deputy":
		_count("ship_taken_over")
	match how:
		"order":
			var ahead_of_it := false
			if turn:
				ahead_of_it = await _deputy_order_waits()
			if ahead_of_it:
				# The person's order goes straight to the queue, ahead of the Deputy's that waits there.
				var ids: Array = _squads()
				if ids.is_empty():
					_send(Order.make(OrderKinds.DRONE, team, Rules.ADMIRAL_SEAT, true, {"node": ""}), ["", "money", "room"])
				else:
					_send(Order.make(OrderKinds.MOVE, team, Rules.ADMIRAL_SEAT, true, {}, [ids[rng.randi_range(0, ids.size() - 1)]], "point", Order.point(_ground())), ["", "gone", "time"])
				_count("late_deputy")
			else:
				# A person who counts as flying (the Deputy may have their ship out) sees the slim display, where a map click is
				# no order: they open the whole command view first, and close it again.
				var opened: bool = not world.teams[team].admiral_docked and not world.mode3()
				if opened:
					hud.panels.toggle_view()
					_count("view_opened")
					await _ticks(30)
				if view.is_showing() and _select():
					await _map_click(_ground(), MOUSE_BUTTON_RIGHT)
				else:
					_send(Order.make(OrderKinds.DRONE, team, Rules.ADMIRAL_SEAT, true, {"node": ""}), ["", "money", "room"])
				if opened and world.view_open:
					await _ticks(5)
					hud.panels.toggle_view()
		"button":
			var before: Dictionary = world.orders.last_submitted
			if view.is_showing():
				DeputyToggle.toggle(view)
			else:
				_send(Order.make(OrderKinds.DEPUTY, team, Rules.ADMIRAL_SEAT, true, {"preset": "off"}))
			_tag("card", before)
		"flight":
			await _fly_back()
	await _ticks(10)
	if was_away and dep != null and not dep.away:
		_count("back_by_" + how)
	else:
		print("traceplay1_check: note absence '%s' at t=%.0f: deputy away before=%s, after=%s" % [how, world.time, str(was_away), str(dep != null and dep.away)])


# --- the end ------------------------------------------------------------------------------------

## The run is over: print the summary, the coverage and the playback's verdict.
func _exit_tree() -> void:
	if world == null or _done_printed:
		return
	_done_printed = true
	world.orders.flush()
	var q := world.orders
	done["crew_ships"] = _crews.size()
	done["front_wait_s"] = int(done.get("front_wait_s", 0))
	done["front_wait_max"] = int(done.get("front_wait_max", 0))
	var keys := done.keys()
	keys.sort()
	var parts := PackedStringArray()
	for k: String in keys:
		parts.append("%s=%d" % [k, int(done[k])])
	var rules := PackedStringArray()
	for r in ["W1", "W2", "W3", "W4", "W5", "W6", "W7", "W9", "W10", "W11", "W12"]:
		rules.append("%s=%d" % [r, int(bad.get(r, 0))])
	print("traceplay1_check: summary %s tp-seed=%d map=%s ticks=%d t=%.0f phase=%s squads=%d | %s | %s | slow_ticks=%d worst_ms=%.0f" % ["playback" if replaying else "recording",
		tp_seed, str(Game.opt("map", "standard")), world.tick_count, world.time, world.phase, _seen.size(), " ".join(parts), " ".join(rules), _slow, _worst])
	OS.remove_logger(_errors)
	if not _stopped and end_s > TRIAL and _crews.is_empty():
		_fail("W12", "no bought ship of ours was ever looked at")
	if not _stopped and deputy_opt != "":
		_judge_scene()
	if not replaying and not _stopped and end_s > TRIAL:
		var need := ["MOVE", "ATTACK", "HOLD", "STOP", "RETREAT", "CANCEL_RETREAT", "DEFEND", "ESCORT", "PUSH_LANE", "shift", "ctrl", "from_map", "from_minimap", "FIRST_MOVE", "FIRST_ATTACK", "FIRST_DEFEND", "FIRST_ESCORT", "FIRST_PUSH_LANE", "ITEM_HOLD", "ITEM_RESUME", "ROW_REPEAT", "PRODUCE", "speed", "refused", "alarm"]
		# A match may be over before the asked end: an absence whose end lies behind it was not reached, which is printed, not
		# failed. A match over before MUST_REACH has played too little and fails.
		var reached := minf(world.time, end_s)
		for i in ABSENCES.size():
			var due := float(ABSENCES[i][1])
			if reached >= due + 5.0:
				need.append("back_by_" + _way(i))
			elif end_s >= due + 5.0:
				print("traceplay1_check: note not reached: back_by_%s (due at t=%d, the match ended at t=%.0f)" % [_way(i), int(due), world.time])
		# With --tp-ways=turn a short match may tell something too: these are notes there.
		var mark := "note" if turn else "FAIL"
		if world.time < minf(end_s, MUST_REACH):
			if not turn:
				bad["short"] = 1
			print("traceplay1_check: %s the match ended at t=%.0f, before t=%.0f: too little was played" % [mark, world.time, minf(end_s, MUST_REACH)])
		var never := need.filter(func(k: String) -> bool: return int(done.get(k, 0)) == 0)
		if not never.is_empty():
			if not turn:
				bad["never_done"] = never.size()
			print("traceplay1_check: %s never done: %s" % [mark, ", ".join(PackedStringArray(never))])
		if q.log == null:
			if not turn:
				bad["log"] = 1
			print("traceplay1_check: %s the match log is not open" % mark)
	if Game.options.has("replay"):
		_verdict("the replay started", q.replay != null)
		if q.replay != null:
			var r := q.replay
			_verdict("fingerprint lines compared (%d)" % r.compared, r.compared > 0)
			_verdict("the replay's header agreed", r.header_ok)
			_verdict("no fingerprint line differed (%d differ)" % r.mismatches, r.mismatches == 0)
			_verdict("every order of the log was played (%d left over)" % r.left_over(), r.left_over() == 0)
			q.close(world)
			_verdict("the playback's own verdict", r.verdict_ok)
	if _probe != null:
		_probe.free()
	var saturday := 0
	var later := 0
	for r: String in bad:
		if ["stop", "W9", "W11", "W12", "replay"].has(r):
			saturday += int(bad[r])
		else:
			later += int(bad[r])
	print("traceplay1_check: saturday %d later %d" % [saturday, later])
	# A run that never met a ship the Deputy had launched says so here (a count, not a failure).
	print("traceplay1_check: %d failures, the Deputy's launched ship met %d times" % [saturday + later, int(done.get("key_on_launched", 0))])


## The scene of the big ship must have happened: the Deputy's Destroyer queued, not paid, early enough, and held (even
## --tp-seed) or given its first order (odd).
func _judge_scene() -> void:
	var by := BIG_BY if end_s > TRIAL else BIG_BY_TRIAL
	if _big_from < 0 and world.time < by:
		print("traceplay1_check: note the scene not reached: the match ended at t=%.0f" % world.time)
		return
	var asked := "big_ship_held" if tp_seed % 2 == 0 else "big_ship_first"
	if _big_from >= 0 and _big_from < by * 60 and not _big_paid and int(done.get(asked, 0)) > 0:
		return
	bad["scene"] = 1
	print("traceplay1_check: FAIL the scene did not happen: queued at t=%s, paid at once %s, %s=%d" % ["never" if _big_from < 0 else str(floori(_big_from / 60.0)), str(_big_paid), asked, int(done.get(asked, 0))])


## One PASS or FAIL line of the playback.
func _verdict(what: String, ok: bool) -> void:
	print("traceplay1_check: %s %s" % ["PASS" if ok else "FAIL", what])
	if not ok:
		bad["replay"] = int(bad.get("replay", 0)) + 1
