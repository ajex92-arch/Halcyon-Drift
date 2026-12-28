class_name NetLockstep
extends Node
## WHAT THIS IS: the lockstep node of a pair of copies of the game on one PC. Each copy runs the WHOLE match and
## sends only its own team's input (the order, flight-control and hangar-command lines of the match log) a few
## ticks ahead over the loopback peer; before it plays a tick it waits until the other copy's input for that tick
## is in; both copies compare the match fingerprint every 300 ticks, and a difference stops both with a desync
## report. It is made only by tests/net_lockstep_check.gd when that check is given --net-role: no autoload, no
## scene, nothing in a normal match makes it.
##
## HOW IT WORKS: the node sits under the world with an early physics priority and keeps running while the tree is
## paused, so each physics frame its step comes before the world's. The step (1) polls the peer and files every
## packet, (2) after a tick, sends its own team's bundle for tick + DELAY (empty when it has nothing) and files the same
## orders into the world's RemoteOrders, so both copies take every order, their own too, from the one path and in the
## one order, (3) at every multiple of 300 ticks sends the `h` line and compares it with the peer's, (4) holds the world
## (the tree's pause flag, set and released only by this node) while the peer's bundle for the next tick is
## missing, and (5) at the end tick sends the `end` line, waits (bounded) for the peer's and ends. Before the
## connection nothing is sent and the world is held. The first DELAY bundles are empty ones sent at the connection.
## A mismatch makes the copy send a `d` packet, keep servicing the connection for up to 3 seconds for the peer's, then
## print the NET_DESYNC report and stop. Every wait is bounded by the wait option. The end, once: the match stops, the
## NET_END line is printed (exactly one), the copy services the connection for a few frames, then on_done is called.
## Lines it prints: NET_CONNECTED role=<r> bind=<address> port=<n> peer=<address>; NET_TIMEOUT role=<r> tick=<t>
## waiting=<what>; NET_DESYNC role=<r> tick=<t> mine=<units> <hash8> theirs=<units> <hash8> and NET_DESYNC last_orders:
## with the last 3 order lines; NET_END role=<r> tick=<t> <units> <hash8> stopped=<none|desync|timeout> or
## NET_END role=<r> reason=<match_over|peer_gone>. THE ID RULE (see RemoteOrders): ids never travel on the wire.
## The core only: no prediction, no lobby, no relay, the c and b lines are carried and read back, not applied.
##
## WHO USES IT: tests/net_lockstep_check.gd.

## Ticks between two fingerprint lines.
const HASH_EVERY := 300
## Frames the node keeps servicing the connection after its last send before it ends.
const LINGER_FRAMES := 10
## The longest a copy waits for the peer's `d` packet after sending its own, in milliseconds.
const D_WAIT_MS := 3000

## Called once when the node has ended (after its NET_END line and the lingering frames); the check prints its rows then.
var on_done: Callable = Callable()

## The match.
var world: World = null
## "host" or "client".
var role := ""
## This copy's team: 0 for the host, 1 for the client.
var team := 0
## Ticks a bundle is sent ahead of the tick it is played on.
var delay := 4
## The tick the match is played to.
var end_tick := 3600
## The longest wait for the connection, a missing bundle or the peer's end line, in milliseconds.
var wait_ms := 20000
## When above 0, this copy leaves out the nth `o` line it receives (a desync on purpose).
var drop_order := 0

## The loopback peer, or null in a unit case (no socket).
var _peer: NetPeer = null
## The port of the pair.
var _port := 0
## The scripted input of this team: entries {"tick", "form": "o" | "c" | "b", "o" or "line"}.
var _plan: Array = []
## The holder every order of the match is filed in (the world's queue reads it while this node is in the tree).
var _remote := RemoteOrders.new()
## "connect", "run", "end_wait", "d_wait", "linger" or "done".
var _phase := "run"
## True while this node itself holds the tree paused.
var _we_paused := false
## The clock (msec) when the current hold began, or -1.
var _hold_since := -1
## The highest tick count this node has seen.
var _last_tc := 0
## The ticks for which the peer's bundle is in.
var _recv_seen := {}
## The peer's fingerprints by tick ("<units> <hash8>").
var _peer_h := {}
## This copy's fingerprints by tick.
var _my_h := {}
## The peer's `end` line: "<tick> <units> <hash8>", or "".
var _peer_end := ""
## This copy's NET_END fingerprint: "<tick> <units> <hash8>", or "".
var _my_end := ""
## The peer's `d` packets by tick ("<units> <hash8>").
var _peer_d := {}
## True once this copy sent its `d` packet.
var _d_sent := false
## The clock (msec) when the `d` wait began.
var _d_started := 0
## How many service passes the `d` wait has made since the send.
var _d_polls := 0
## True when the peer's `d` was in before the NET_DESYNC line was printed.
var _d_before_report := false
## True once a mismatch was found (a compare answered false, or a `d` came).
var _desync_found := false
## The tick of the first mismatch.
var _desync_tick := 0
## The first NET_DESYNC line, or "".
var _report := ""
## True when the stop flag is set.
var _stopped := false
## "" while the match runs, else "match_over" or "peer_gone".
var _end_reason := ""
## "none", "desync", "timeout" or "early": how the match ended.
var _stopped_word := "none"
## What a timeout waited for, or "".
var _timeout_what := ""
## True once NET_CONNECTED was printed.
var _connected_ok := false
## True once the NET_END line was printed.
var _end_printed := false
## True once on_done was called.
var _done_called := false
## True when a test has reported the peer gone (the peer's own gone flag is read in a pair).
var _peer_gone_flag := false
## The clock (msec) when the end wait began.
var _end_started := 0
## Frames left to linger.
var _linger_left := 0
## How many fingerprints were compared, and how many differed.
var _compared := 0
## How many compared fingerprints differed.
var _differ := 0
## Orders this copy sent and its own at_once accepted.
var _sent_o := 0
## Order lines received from the peer (including one left out on purpose).
var _recv_o := 0
## Orders this copy's at_once refused (not sent).
var _refused_send := 0
## `c` lines received and read back.
var _recv_c := 0
## `b` lines received and read back.
var _recv_b := 0
## Lines or packets that could not be read.
var _bad_lines := 0
## How many order lines were left out on purpose.
var _dropped := 0
## Order lines seen, for --net-drop-order.
var _drop_seen := 0
## Every order line filed: [apply tick, line], for the desync report.
var _filed: Array = []
## How many packets this copy handed to the peer.
var _sent_packets := 0
## The reason of the last refused send, or "".
var _send_failed := ""


## The node steps before the world and while the tree is paused.
func _init() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_physics_priority = -100


## Set the options. Returns "" or the reason; makes no peer and no socket.
func configure(w: World, role_word: String, delay_ticks: int, end_at: int, wait: int, drop: int) -> String:
	if role_word != "host" and role_word != "client":
		return "--net-role must be host or client, got '%s'" % role_word
	if delay_ticks < 1 or end_at < 1 or wait < 1 or drop < 0:
		return "--net-delay, --net-ticks and --net-wait-ms must be above 0 and --net-drop-order not below 0"
	world = w
	role = role_word
	team = 0 if role_word == "host" else 1
	delay = delay_ticks
	end_tick = end_at
	wait_ms = wait
	drop_order = drop
	return ""


## Give the node this team's scripted input: entries {"tick", "form": "o" | "c" | "b", "o" (a record) or "line"}.
func set_plan(plan: Array) -> void:
	_plan = plan


## Make the loopback peer on `port` (the host binds, the client connects). Returns "" or the reason.
func start_peer(port: int) -> String:
	var p := NetPeer.new()
	var why := p.open_host(port) if role == "host" else p.open_client(port)
	if why != "":
		return why
	_peer = p
	_port = port
	_phase = "connect"
	return ""


## The node entered the tree: let the world's queue read the held orders and hear of the match end.
func _enter_tree() -> void:
	if world != null:
		world.orders.remote = _remote
	if not Events.match_over.is_connected(_on_match_over):
		Events.match_over.connect(_on_match_over)


## The node leaves the tree: release the pause this node set, hand the queue back and close the peer.
func _exit_tree() -> void:
	_release()
	if world != null and world.orders.remote == _remote:
		world.orders.remote = null
	if Events.match_over.is_connected(_on_match_over):
		Events.match_over.disconnect(_on_match_over)
	if _peer != null:
		_peer.close()
		_peer = null


## The match ended by the game's own rules.
func _on_match_over(_winner: int, _reason: String) -> void:
	_finish_early("match_over")


## One physics step, before the world's.
func _physics_process(_dt: float) -> void:
	if world == null:
		return
	match _phase:
		"connect":
			_step_connect()
		"run":
			_step_run()
		"end_wait":
			_step_end_wait()
		"d_wait":
			_step_d_wait()
		"linger":
			_step_linger()


# --- the steps ---------------------------------------------------------------------------------

## Waiting for the connection: the world is held; once connected print NET_CONNECTED and send the first empty bundles.
func _step_connect() -> void:
	_hold()
	var why := _peer.wait_connected(wait_ms)
	if why != "":
		_timeout("connection")
		return
	var addr := _peer.remote_address()
	if addr != "127.0.0.1":
		_timeout("loopback")
		return
	_connected_ok = true
	print("NET_CONNECTED role=%s bind=%s port=%d peer=%s" % [role, _peer.bind_address(), _port, addr])
	_last_tc = world.tick_count
	for t in range(_last_tc + 1, _last_tc + delay + 1):
		_send(NetWire.encode_bundle(t, team, PackedStringArray()))
	_phase = "run"


## The match runs: file what came, send this tick's input and fingerprint, hold when the peer's bundle is missing.
func _step_run() -> void:
	_poll_and_file()
	if _phase != "run":
		return
	check_end()
	if _phase != "run":
		return
	var tc := world.tick_count
	if tc > _last_tc:
		_on_new_tick(tc)
		if _phase != "run":
			return
	if tc >= end_tick:
		_begin_end()
		return
	if not _recv_seen.has(tc + 1):
		_hold()
		var now := Time.get_ticks_msec()
		if _hold_since < 0:
			_hold_since = now
		if _peer != null and _peer.peer_gone() and not _desync_found:
			_finish_early("peer_gone")
		elif now - _hold_since >= wait_ms:
			_timeout("bundle")
		return
	_release()
	_hold_since = -1


## A tick was taken (tick count `tc`): send this team's bundle for tc + delay, and at every 300 ticks the fingerprint.
func _on_new_tick(tc: int) -> void:
	_last_tc = tc
	if _peer != null:
		_send_own_bundle(tc + delay)
	if tc % HASH_EVERY == 0:
		var pair := OrderLog.fingerprint_pair(world)
		_my_h[tc] = pair.replace(",", " ")
		if _peer != null:
			_send(NetWire.fingerprint_packet(tc, pair))
		if _peer_h.has(tc):
			_compare_h(tc)


## The end tick is reached: hold, send the `end` line and wait for the peer's.
func _begin_end() -> void:
	_hold()
	var pair := OrderLog.fingerprint_pair(world)
	_my_end = "%d %s" % [world.tick_count, pair.replace(",", " ")]
	if _peer != null:
		_send(NetWire.final_packet(world.tick_count, pair))
	_phase = "end_wait"
	_end_started = Time.get_ticks_msec()


## Waiting for the peer's `end` line (bounded).
func _step_end_wait() -> void:
	_hold()
	_poll_and_file()
	if _phase != "end_wait":
		return
	if _peer_end != "":
		if _peer_end == _my_end:
			_end_line("none")
			return
		var mine := _my_end.get_slice(" ", 1) + " " + _my_end.get_slice(" ", 2)
		var theirs := _peer_end.get_slice(" ", 1) + " " + _peer_end.get_slice(" ", 2)
		if compare(world.tick_count, mine, theirs):
			compare(world.tick_count, "tick " + _my_end.get_slice(" ", 0), "tick " + _peer_end.get_slice(" ", 0))
		_differ += 1
		_begin_desync(world.tick_count)
		return
	if _peer != null and _peer.peer_gone():
		_finish_early("peer_gone")
	elif Time.get_ticks_msec() - _end_started >= wait_ms:
		_timeout("end")


## After a mismatch: keep servicing for the peer's `d` packet (at least one pass after the send, at most D_WAIT_MS), then report and end.
func _step_d_wait() -> void:
	_hold()
	_poll_and_file()
	_d_polls += 1
	var got := not _peer_d.is_empty()
	if _d_polls >= 1 and (got or Time.get_ticks_msec() - _d_started >= D_WAIT_MS):
		_d_before_report = got
		_print_desync()
		_end_line("desync")


## Keep servicing the connection for a few frames after the last send, then end.
func _step_linger() -> void:
	_hold()
	if _peer != null:
		_peer.poll()
	_linger_left -= 1
	if _linger_left <= 0:
		_phase = "done"
		_call_done()


# --- the end -----------------------------------------------------------------------------------

## Print NET_TIMEOUT for what was waited for, then the NET_END line.
func _timeout(what: String) -> void:
	_timeout_what = what
	print("NET_TIMEOUT role=%s tick=%d waiting=%s" % [role, world.tick_count, what])
	var seen := PackedStringArray()
	for t: int in _recv_seen:
		seen.append(str(t))
	print("NET_TRACE role=%s sent=%d last_send_error='%s' bundles_in=[%s] bad=%d peer_gone=%s events=%d" % [role, _sent_packets, _send_failed, ",".join(seen), _bad_lines, str(_peer != null and _peer.peer_gone()), _peer.event_count() if _peer != null else 0])
	_end_line("timeout")


## Print the one NET_END line of the form with the stopped word, and start the lingering frames.
func _end_line(stopped_word: String) -> void:
	if _end_printed:
		return
	_end_printed = true
	_stopped = true
	_stopped_word = stopped_word
	var fp := OrderLog.fingerprint_pair(world).replace(",", " ")
	print("NET_END role=%s tick=%d %s stopped=%s" % [role, world.tick_count, fp, stopped_word])
	if _my_end == "":
		_my_end = "%d %s" % [world.tick_count, fp]
	_hold()
	_phase = "linger"
	_linger_left = LINGER_FRAMES


## End at once for a reason that carries no fingerprint ("match_over" or "peer_gone"): print the NET_END line and call on_done.
func _finish_early(reason: String) -> void:
	if _end_printed:
		return
	_end_printed = true
	_stopped = true
	_stopped_word = "early"
	_end_reason = reason
	print("NET_END role=%s reason=%s" % [role, reason])
	_phase = "done"
	_call_done()


## Call on_done once.
func _call_done() -> void:
	if _done_called:
		return
	_done_called = true
	if on_done.is_valid():
		on_done.call()


## One pass of the early-end test: the match is over by the game's rules, or the peer was reported gone (and no desync was found).
func check_end() -> void:
	if _end_printed:
		return
	if world != null and world.phase != "play":
		_finish_early("match_over")
	elif _peer_gone_flag and not _desync_found:
		_finish_early("peer_gone")


## Report the peer gone (a unit case's way; in a pair the peer's own disconnect is read).
func note_peer_gone() -> void:
	_peer_gone_flag = true


# --- packets -------------------------------------------------------------------------------------

## Send a packet (nothing in a unit case, where there is no peer; a refused send is the peer's gone).
func _send(packet: PackedByteArray) -> void:
	if _peer != null:
		var why := _peer.send(packet)
		_sent_packets += 1
		if why != "":
			_send_failed = why


## Poll the peer and file every packet it holds.
func _poll_and_file() -> void:
	if _peer == null:
		return
	_peer.poll()
	for pkt: PackedByteArray in _peer.take_packets():
		var d := NetWire.decode(pkt)
		if not bool(d.get("ok", false)):
			_bad_lines += 1
			continue
		match str(d["kind"]):
			"bundle":
				feed_bundle(d)
			"h":
				feed_fingerprint(d)
			"end":
				_peer_end = "%d %d %s" % [int(d["tick"]), int(d["units"]), str(d["hash8"])]
			"d":
				_on_peer_d(d)


## File a decoded bundle as the peer's: mark its tick in, file its order lines, read its `c` and `b` lines back.
func feed_bundle(d: Dictionary) -> void:
	if not bool(d.get("ok", false)) or str(d.get("kind", "")) != "bundle" or int(d.get("team", -1)) != 1 - team:
		return
	_recv_seen[int(d["tick"])] = true
	var lines: PackedStringArray = d["lines"]
	for i in lines.size():
		var line := lines[i]
		if line.begins_with("o "):
			_recv_o += 1
			_drop_seen += 1
			if drop_order > 0 and _drop_seen == drop_order:
				_dropped += 1
				continue
			var o := Order.from_line(line)
			if o.is_empty():
				_bad_lines += 1
				continue
			o["seq"] = i
			_file(o, line)
		elif line.begins_with("c "):
			var words := line.split(" ", false, 3)
			if words.size() >= 4 and not HumanLines.parse_controls(words[3]).is_empty():
				_recv_c += 1
			else:
				_bad_lines += 1
		elif line.begins_with("b "):
			if HumanLines.parse_command(line).is_empty():
				_bad_lines += 1
			else:
				_recv_b += 1


## File an order record and its line (for the desync report).
func _file(o: Dictionary, line: String) -> void:
	_remote.add(o)
	_filed.append([int(o["apply_tick"]), line])


## Build and send this team's bundle for apply tick `apply_tick`: the plan's lines for it, the orders checked as a screen's would be.
func _send_own_bundle(apply_tick: int) -> void:
	var lines := PackedStringArray()
	for e: Dictionary in _plan:
		if int(e["tick"]) != apply_tick:
			continue
		if str(e["form"]) == "o":
			var rec: Dictionary = (e["o"] as Dictionary).duplicate(true)
			if OrderChecks.at_once(world, world.orders, rec) == "":
				lines.append(Order.to_line(rec, "ok"))
				_sent_o += 1
			else:
				_refused_send += 1
		else:
			lines.append(str(e["line"]))
	for i in lines.size():
		if lines[i].begins_with("o "):
			var o := Order.from_line(lines[i])
			o["seq"] = i
			_file(o, lines[i])
	_send(NetWire.encode_bundle(apply_tick, team, lines))


## File a decoded `h` packet as the peer's fingerprint and compare when this copy's is known.
func feed_fingerprint(d: Dictionary) -> void:
	if not bool(d.get("ok", false)) or str(d.get("kind", "")) != "h":
		return
	var tick := int(d["tick"])
	_peer_h[tick] = "%d %s" % [int(d["units"]), str(d["hash8"])]
	if _my_h.has(tick) and not _desync_found:
		_compare_h(tick)


## Compare the two fingerprints known for `tick`; a difference begins the desync.
func _compare_h(tick: int) -> void:
	_compared += 1
	if compare(tick, str(_my_h[tick]), str(_peer_h[tick])):
		return
	_differ += 1
	_begin_desync(tick)


## The peer's `d` packet: note it, and when this copy's fingerprint for that tick differs begin the desync.
func _on_peer_d(d: Dictionary) -> void:
	var tick := int(d["tick"])
	var theirs := "%d %s" % [int(d["units"]), str(d["hash8"])]
	_peer_d[tick] = theirs
	if _desync_found or not _my_h.has(tick):
		return
	if not compare(tick, str(_my_h[tick]), theirs):
		_differ += 1
		_begin_desync(tick)


## The first mismatch: send this copy's `d` packet and go to the `d` wait.
func _begin_desync(tick: int) -> void:
	_desync_found = true
	if not _d_sent:
		_d_sent = true
		var mine: String = _my_h.get(tick, OrderLog.fingerprint_pair(world).replace(",", " "))
		_send(NetWire.desync_packet(tick, mine))
	_phase = "d_wait"
	_d_started = Time.get_ticks_msec()
	_d_polls = 0
	_hold()


## Print the NET_DESYNC report and the last 3 order lines this copy applied up to that tick.
func _print_desync() -> void:
	print(_report)
	print("NET_DESYNC last_orders:")
	var upto: Array = []
	for row: Array in _filed:
		if int(row[0]) <= _desync_tick:
			upto.append(row)
	upto.sort_custom(func(a: Array, b: Array) -> bool: return int(a[0]) < int(b[0]))
	for i in range(maxi(0, upto.size() - 3), upto.size()):
		print((upto[i] as Array)[1])


# --- the tree hold and the small answers ---------------------------------------------------------

## Hold the world: pause the tree, remembering that this node did it (nothing when it is already paused by someone else).
func _hold() -> void:
	if not is_inside_tree():
		return
	var tree := get_tree()
	if not tree.paused:
		tree.paused = true
		_we_paused = true


## Release the pause, but only when this node set it.
func _release() -> void:
	if _we_paused and is_inside_tree():
		get_tree().paused = false
	_we_paused = false


## True while this node itself holds the tree paused.
func holding() -> bool:
	return _we_paused


## Are the two fingerprints ("<units> <hash8>") for `tick` equal? On the first difference make the report and set the stop flag.
func compare(tick: int, mine: String, theirs: String) -> bool:
	if mine == theirs:
		return true
	if _report == "":
		_report = "NET_DESYNC role=%s tick=%d mine=%s theirs=%s" % [role, tick, mine, theirs]
		_desync_tick = tick
		_desync_found = true
		_stopped = true
	return false


## The first NET_DESYNC line, or "" when there is none.
func report() -> String:
	return _report


## True when the stop flag is set (a mismatch, a timeout or an early end).
func stopped() -> bool:
	return _stopped


## "" while the match runs, "match_over" or "peer_gone" when it ended early.
func end_reason() -> String:
	return _end_reason


## True once the node has ended and called on_done.
func finished() -> bool:
	return _phase == "done"


## What the check reads for its rows.
func stats() -> Dictionary:
	return {
		"connected": _connected_ok, "timeout": _timeout_what, "tick": world.tick_count, "compared": _compared, "differ": _differ,
		"end_reason": _end_reason, "stopped": _stopped_word, "my_end": _my_end, "peer_end": _peer_end,
		"sent_o": _sent_o, "recv_o": _recv_o, "refused_send": _refused_send, "recv_c": _recv_c, "recv_b": _recv_b,
		"bad_lines": _bad_lines, "desync_tick": _desync_tick, "d_before_report": _d_before_report,
		"dropped": _dropped, "reported": _report != "",
	}
