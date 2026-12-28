extends Node
## WHAT THIS IS: the check of the loopback lockstep core. Two copies of the game on one PC can
## play one match from each other's orders: each copy runs the whole match, sends only its own
## team's order, flight-control and hangar-command lines a few ticks ahead over the loopback
## network, waits for the other copy's lines for a tick before it plays that tick, and compares the
## match fingerprint every 300 ticks. This check proves the parts (the packet form, the loopback
## peer, the hook that takes orders from outside, the lockstep node) one by one in a single game
## (the unit cases U00 to U14), and, when it is started with --net-role, plays its half of a pair
## (the role cases R01 to R06 and D01).
##
## HOW IT WORKS: main.gd calls setup() with the running match. Without --net-role the unit cases run
## and the check prints one PASS or FAIL line for each, a SKIP line for a case whose code is not
## there yet (the new things are reached by name through load(), so a missing script fails by
## assertion and never by a parse error), the line "net_lockstep_check: n cases skipped" and the
## count line "net_lockstep_check: N checks, M failures", then "net_lockstep_check: 0 failures"
## when M is 0. With --net-role=host or --net-role=client it builds the node of its team, gives
## it the team's scripted orders and the loopback port, and when the node has ended the match
## (every tick to the end, a found desync, a timeout or an early match end) it prints the role rows
## and the same count lines and quits. The scripted orders are a fixed list per team, in the form of
## the human Admiral's list of the replay check. Options: --net-role=host|client, --net-port=<n>
## (default 47615), --net-delay=<ticks> (4), --net-ticks=<ticks> (3600), --net-wait-ms=<ms> (20000)
## and --net-drop-order=<n> (each copy leaves out the nth order line it receives, so that a pair
## desyncs on purpose).
##
## WHO USES IT: main.gd loads it for --test=net_lockstep_check; the check list runs it once as the
## unit row, and a pair of copies runs it twice (host and client) at the same time.

## The scripts of the networking code, loaded by path so that a missing one is a SKIP and not a parse error.
const WIRE_PATH := "res://scripts/net/net_wire.gd"
## The loopback peer script.
const PEER_PATH := "res://scripts/net/net_peer.gd"
## The holder of orders that come from outside.
const REMOTE_PATH := "res://scripts/rts/remote_orders.gd"
## The lockstep node script.
const LOCKSTEP_PATH := "res://scripts/net/net_lockstep.gd"
## The ticks a bundle is sent ahead of the tick it is played on (the default of --net-delay).
const DELAY := 4
## The tick a pair plays to (the default of --net-ticks): 60 seconds of game time.
const END_TICK := 3600
## The port of a pair (the default of --net-port).
const PAIR_PORT := 47615
## The longest wait for a connection or a missing bundle, in milliseconds (the default of --net-wait-ms).
const WAIT_MS := 20000
## The ticks between two fingerprint lines.
const HASH_EVERY := 300

## A node that only counts its own physics steps and notes the world's tick count at each (U05b).
class Probe extends Node:
	## The match.
	var world: World
	## How many physics steps this node has had.
	var steps := 0
	## The world's tick count seen at each step, in order.
	var seen: Array = []


	## Godot calls this every physics frame: count it and note the tick count.
	func _physics_process(_dt: float) -> void:
		steps += 1
		seen.append(world.tick_count)


## The running match (set by setup()).
var world: World
## How many checks were counted.
var checks := 0
## How many checks failed.
var fails := 0
## How many cases were skipped because the code they need is not there.
var skipped := 0
## The lockstep node of a role run.
var _node: Node = null
## The role of this copy ("host" or "client"), empty in a unit run.
var _role := ""
## The order handler of U09 sees these targets, in the order the queue gave them.
var _seen: Array = []


## main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w
	process_mode = Node.PROCESS_MODE_ALWAYS
	_run()


## Print a PASS or FAIL line for the check `label`, with a `detail`, and count it.
func _check(label: String, ok: bool, detail: String = "") -> void:
	checks += 1
	if not ok:
		fails += 1
	print(("%s %s %s" % ["PASS" if ok else "FAIL", label, detail]).strip_edges())


## Print a SKIP line for the case `id`: the code it needs is not there yet. It is counted.
func _skip(id: String, why: String) -> void:
	skipped += 1
	print("SKIP %s: %s" % [id, why])


## The script at `path` (a GDScript to call static functions on or to make objects from), or null when the file is missing.
func _load(path: String) -> Variant:
	if not ResourceLoader.exists(path):
		return null
	return load(path)


## The names among `names` that object `obj` has no method for (empty when it has all of them).
func _lacks(obj: Object, names: Array) -> PackedStringArray:
	var out := PackedStringArray()
	for n: String in names:
		if not obj.has_method(n):
			out.append(n)
	return out


## One physics frame passes (the World takes the tick of the frame that follows).
func _frame() -> void:
	await get_tree().physics_frame


## The whole check, as a coroutine: the unit cases, or this copy's half of a pair.
func _run() -> void:
	var role := str(Game.opt("net-role", ""))
	if role != "":
		_start_role(role)
		return
	for i in 3:
		await _frame()
	await _u12()
	_u01()
	_u02()
	_u03()
	_u04()
	_u05a()
	_u05()
	await _u05b()
	_u06()
	_u07()
	await _u08()
	await _u09()
	await _u10()
	_u11()
	_u13()
	_u14()
	_u00()
	_finish()


## Print the closing lines and end the program.
func _finish() -> void:
	print("net_lockstep_check: %d cases skipped" % skipped)
	print("net_lockstep_check: %d checks, %d failures" % [checks, fails])
	if fails == 0:
		print("net_lockstep_check: 0 failures")
	get_tree().quit()


# --- the scripted orders ---------------------------------------------------------------------

## The first free spot near team `team`'s mothership where a ward may go, or Vector2.INF.
func _spot_for(team: int) -> Vector2:
	var home := world.mothership(team).global_position
	for r in [500.0, 800.0, 1100.0, 1400.0]:
		for k in 12:
			var p := home + Vector2.from_angle(float(k) * TAU / 12.0) * float(r)
			if world.command.ward_blocker(team, p) == "":
				return p
	return Vector2.INF


## One scripted order entry: carried out on `tick`, an order record of `kind` for `team` from the Admiral's seat, a human's.
func _o(tick: int, kind: String, team: int, target_kind: String, target, settings: Dictionary) -> Dictionary:
	var rec := Order.make(kind, team, Rules.ADMIRAL_SEAT, true, settings, [], target_kind, target)
	rec["apply_tick"] = tick
	rec["tick"] = tick - Order.INPUT_DELAY
	rec["id"] = -1
	return {"tick": tick, "form": "o", "o": rec}


## The scripted list of team `team`: orders (the `o` lines), flight controls (the `c` lines) and a hangar command (the `b` line)
## of the team's own pilot seat, every tick whole and at or under END_TICK. Whole numbers only, no random number.
func _plan_for(team: int) -> Array:
	var plan: Array = []
	plan.append(_o(100, OrderKinds.DRONE, team, "none", 0, {"node": ""}))
	plan.append(_o(600, OrderKinds.MODULE, team, "id", "research", {}))
	plan.append(_o(900, OrderKinds.DRONE, team, "none", 0, {"node": ""}))
	plan.append(_o(1800, OrderKinds.PRODUCE, team, "none", 0, {"hull": "fighter", "count": 2, "rally": "mothership"}))
	var spot := _spot_for(team)
	if spot != Vector2.INF:
		plan.append(_o(2400, OrderKinds.WARD, team, "point", Order.point(spot), {}))
	if spot != Vector2.INF:
		plan.append(_o(3000, OrderKinds.WARD, team, "point", Order.point(spot), {}))
	var mid := Order.point(Vector2(MapLayout.CX, MapLayout.CY + (-1400.0 if team == 0 else 1400.0)))
	plan.append(_o(3300, OrderKinds.WAYPOINT, team, "point", mid, {"siege": 1}))
	for t in [300, 900]:
		var ctl := ShipControls.new()
		ctl.aim_point = Vector2(1000.0 + 100.0 * float(team), 2000.0)
		ctl.face_point = ctl.aim_point
		ctl.forward = 1.0
		ctl.fire = t == 900
		plan.append({"tick": t, "form": "c", "line": "c %d %d %s" % [t, team, HumanLines.controls_body(ctl)]})
	plan.append({"tick": 1500, "form": "b", "line": HumanLines.command_line(1500, team, "buy_hull", ["fighter"], "ok")})
	return plan


# --- sample lines ----------------------------------------------------------------------------

## A sample `o` line of team `team` for apply tick `tick`, made by Order.to_line.
func _sample_o(team: int, tick: int) -> String:
	var o := Order.make(OrderKinds.WARD, team, Rules.ADMIRAL_SEAT, true, {}, [], "point", Vector2i(1200, -80))
	o["apply_tick"] = tick
	o["tick"] = tick - 1
	o["id"] = -1
	return Order.to_line(o, "ok")


## A sample `c` line for tick `tick` and seat `seat`, made as the match log makes it.
func _sample_c(tick: int, seat: int) -> String:
	var ctl := ShipControls.new()
	ctl.aim_point = Vector2(1500.0, 2500.0)
	ctl.face_point = ctl.aim_point
	ctl.forward = 1.0
	return "c %d %d %s" % [tick, seat, HumanLines.controls_body(ctl)]


## A sample `b` line for tick `tick` and seat `seat`.
func _sample_b(tick: int, seat: int) -> String:
	return HumanLines.command_line(tick, seat, "buy_hull", ["fighter"], "ok")


# --- the unit cases ---------------------------------------------------------------------------

## U01: a bundle of o, c and b lines round-trips byte for byte, and an empty bundle too.
func _u01() -> void:
	var id := "U01"
	var label := "U01 wire: a bundle of o, c and b lines round-trips byte for byte, and an empty bundle too"
	var wire: Variant = _load(WIRE_PATH)
	if wire == null:
		_skip(id, "scripts/net/net_wire.gd is missing")
		return
	var lines := PackedStringArray([_sample_o(0, 304), _sample_c(304, 0), _sample_b(304, 0)])
	var pkt: PackedByteArray = wire.encode_bundle(304, 1, lines)
	var d: Dictionary = wire.decode(pkt)
	var ok := bool(d.get("ok", false)) and str(d.get("kind", "")) == "bundle" and int(d.get("tick", -1)) == 304 and int(d.get("team", -1)) == 1
	ok = ok and d.get("lines", PackedStringArray()) == lines
	var again: PackedByteArray = wire.encode_bundle(int(d.get("tick", 0)), int(d.get("team", 0)), d.get("lines", PackedStringArray()))
	ok = ok and again == pkt
	var empty_pkt: PackedByteArray = wire.encode_bundle(5, 0, PackedStringArray())
	var e: Dictionary = wire.decode(empty_pkt)
	ok = ok and bool(e.get("ok", false)) and (e.get("lines", PackedStringArray(["x"])) as PackedStringArray).is_empty() and int(e.get("tick", -1)) == 5
	ok = ok and wire.encode_bundle(5, 0, e.get("lines", PackedStringArray())) == empty_pkt
	_check(label, ok, "bundle %d bytes, empty bundle %d bytes" % [pkt.size(), empty_pkt.size()])


## U02: the lines are the match log's own forms and read back through the log's own readers.
func _u02() -> void:
	var label := "U02 wire: the lines are the match log's own forms (o through Order, c through HumanLines.parse_controls, b through HumanLines.parse_command)"
	var ok := true
	var detail := PackedStringArray()
	var made: Array = [
		Order.make(OrderKinds.WARD, 1, 5, true, {}, [], "point", Vector2i(1200, -80)),
		Order.make(OrderKinds.PRODUCE, 0, 5, true, {"hull": "fighter", "count": 3, "rally": "mothership"}, [], "none", 0),
		Order.make(OrderKinds.DRONE, 1, 5, true, {"node": ""}, [], "none", 0),
		Order.make(OrderKinds.FIRST_ORDER, 0, 5, true, {"order": "PUSH_LANE", "at": "lane", "lane": "mid"}, [], "item", "t0i3"),
	]
	for o: Dictionary in made:
		o["apply_tick"] = 777
		o["tick"] = 776
		o["id"] = -1
		var back := Order.from_line(Order.to_line(o, "ok"))
		var same: bool = not back.is_empty() and back["kind"] == o["kind"] and int(back["team"]) == int(o["team"]) and int(back["seat"]) == int(o["seat"])
		same = same and int(back["apply_tick"]) == 777 and back["subjects"] == o["subjects"] and back["target_kind"] == o["target_kind"]
		same = same and back["target"] == o["target"] and back["settings"] == o["settings"]
		if not same:
			ok = false
			detail.append("order %s did not read back equal" % str(o["kind"]))
	var ctl := ShipControls.new()
	ctl.aim_point = Vector2(1500.0, 2500.0)
	ctl.face_point = ctl.aim_point
	ctl.forward = 1.0
	ctl.fire = true
	var c_line := "c 300 0 %s" % HumanLines.controls_body(ctl)
	var c_words := c_line.split(" ", false, 3)
	var vec := HumanLines.parse_controls(c_words[3]) if c_words.size() >= 4 else {}
	var c_ok: bool = not vec.is_empty() and (vec["aim"] as Vector2) == ctl.aim_point and is_equal_approx(float(vec["forward"]), 1.0) and int(vec["flags"]) == HumanLines.flags_of(ctl)
	if not c_ok:
		ok = false
		detail.append("the c line did not read back")
	var b_cmd := HumanLines.parse_command(_sample_b(1500, 0))
	var b_ok: bool = not b_cmd.is_empty() and int(b_cmd["tick"]) == 1500 and str(b_cmd["kind"]) == "buy_hull" and b_cmd["args"] == ["fighter"] and str(b_cmd["result"]) == "ok"
	if not b_ok:
		ok = false
		detail.append("the b line did not read back")
	_check(label, ok, "; ".join(detail))


## U03: a bad packet is refused with a reason and changes nothing.
func _u03() -> void:
	var id := "U03"
	var label := "U03 wire: a bad packet (empty, cut short, a tick that is not a number, an unknown first word, more than 4096 bytes, more than 32 lines) is refused with a reason and changes nothing"
	var wire: Variant = _load(WIRE_PATH)
	if wire == null:
		_skip(id, "scripts/net/net_wire.gd is missing")
		return
	var many := PackedStringArray()
	for i in 33:
		many.append("o 1 0 5 h -1 PING {} ok")
	var thirty_two := PackedStringArray()
	for i in 32:
		thirty_two.append("o 1 0 5 h -1 PING {} ok")
	var bad := {
		"empty": PackedByteArray(),
		"cut short": "tick 5 0\no 5 0 5 h -1 PING {} ok".to_utf8_buffer(),
		"tick not a number": "tick x 0\nend".to_utf8_buffer(),
		"unknown first word": "bogus 1 2 3".to_utf8_buffer(),
		"too long": ("tick 1 0\no " + "x".repeat(5000) + "\nend").to_utf8_buffer(),
		"33 lines": wire.encode_bundle(1, 0, many),
	}
	var ok := true
	var detail := PackedStringArray()
	for key: String in bad:
		var d: Dictionary = wire.decode(bad[key])
		if bool(d.get("ok", true)) or str(d.get("why", "")) == "":
			ok = false
			detail.append("%s was not refused with a reason" % key)
	var good: Dictionary = wire.decode(wire.encode_bundle(1, 0, thirty_two))
	if not bool(good.get("ok", false)):
		ok = false
		detail.append("a bundle of 32 lines was refused")
	_check(label, ok, "; ".join(detail))


## U04: the h, end and d packets carry the tick, the units and the hash8 and read back equal to the world's fingerprint.
func _u04() -> void:
	var id := "U04"
	var label := "U04 wire: the h, end and d packets carry the tick, the units and the hash8 and read back equal to OrderLog.fingerprint_pair of the same world"
	var wire: Variant = _load(WIRE_PATH)
	if wire == null:
		_skip(id, "scripts/net/net_wire.gd is missing")
		return
	var pair := OrderLog.fingerprint_pair(world)
	var units := int(pair.get_slice(",", 0))
	var hash8 := pair.get_slice(",", 1)
	var ok := true
	var h_pkt: PackedByteArray = wire.fingerprint_packet(300, pair)
	ok = ok and h_pkt.get_string_from_utf8() == "h 300 %s" % pair.replace(",", " ")
	var kinds := {"h": h_pkt, "end": wire.final_packet(300, pair), "d": wire.desync_packet(300, pair)}
	for kind: String in kinds:
		var d: Dictionary = wire.decode(kinds[kind])
		ok = ok and bool(d.get("ok", false)) and str(d.get("kind", "")) == kind and int(d.get("tick", -1)) == 300
		ok = ok and int(d.get("units", -1)) == units and str(d.get("hash8", "")) == hash8
	_check(label, ok, "fingerprint %s" % pair)


## The first port of a block of a hundred the cases pick from, one block per case, by process.
func _port(block_start: int) -> int:
	return block_start + OS.get_process_id() % 100


## U05a: the raw ENet calls exist and a client that retries reaches a host that binds late (needs none of the new code).
func _u05a() -> void:
	var label := "U05a spike: the raw ENet calls exist"
	var port := _port(47800)
	var client := ENetConnection.new()
	var host := ENetConnection.new()
	var notes := PackedStringArray()
	var c_err: int = client.create_host_bound("127.0.0.1", 0, 1, 1)
	notes.append("client_create=%d" % c_err)
	var t0 := Time.get_ticks_msec()
	var host_up := false
	var h_err := -1
	var peer_c: ENetPacketPeer = null
	var peer_h: ENetPacketPeer = null
	var c_conn := false
	var h_conn := false
	var phase := "attempt"
	var attempt_at := 0
	var drain_at := 0
	var attempts := 0
	var connect_at := -1
	var sent := false
	var got_c := false
	var got_h := false
	var addr_c := ""
	var addr_h := ""
	var text_c := ""
	var text_h := ""
	while c_err == OK and Time.get_ticks_msec() - t0 < 8000 and not (got_c and got_h):
		var now := Time.get_ticks_msec() - t0
		if not host_up and now >= 1500:
			h_err = host.create_host_bound("127.0.0.1", port, 1, 1)
			host_up = true
			notes.append("host_create=%d at %d ms" % [h_err, now])
		if not c_conn:
			if phase == "attempt":
				if attempts == 0 or (peer_c == null and now - attempt_at >= 1000):
					peer_c = client.connect_to_host("127.0.0.1", port, 1)
					attempts += 1
					attempt_at = now
				elif peer_c != null and now - attempt_at >= 1000:
					peer_c.peer_disconnect_now()
					peer_c = null
					phase = "drain"
					drain_at = now
			elif phase == "drain":
				if client.get_peers().is_empty() or now - drain_at >= 500:
					phase = "attempt"
		for k in 8:
			var ev: Array = client.service(10 if k == 0 else 0)
			var t: int = ev[0]
			if t == ENetConnection.EVENT_NONE or t == ENetConnection.EVENT_ERROR:
				break
			if t == ENetConnection.EVENT_CONNECT:
				c_conn = true
				peer_c = ev[1]
				connect_at = now
			elif t == ENetConnection.EVENT_RECEIVE:
				text_c = (ev[1] as ENetPacketPeer).get_packet().get_string_from_utf8()
				got_c = true
		if host_up:
			for k in 8:
				var ev2: Array = host.service(10 if k == 0 else 0)
				var t2: int = ev2[0]
				if t2 == ENetConnection.EVENT_NONE or t2 == ENetConnection.EVENT_ERROR:
					break
				if t2 == ENetConnection.EVENT_CONNECT:
					h_conn = true
					peer_h = ev2[1]
				elif t2 == ENetConnection.EVENT_RECEIVE:
					text_h = (ev2[1] as ENetPacketPeer).get_packet().get_string_from_utf8()
					got_h = true
		if c_conn and h_conn and not sent:
			sent = true
			addr_c = peer_c.get_remote_address()
			addr_h = peer_h.get_remote_address()
			peer_c.send(0, "to-host".to_utf8_buffer(), ENetPacketPeer.FLAG_RELIABLE)
			peer_h.send(0, "to-client".to_utf8_buffer(), ENetPacketPeer.FLAG_RELIABLE)
	var total := Time.get_ticks_msec() - t0
	if c_conn and peer_c != null:
		peer_c.peer_disconnect_now()
	for k in 5:
		if host_up:
			host.service(10)
	if client.has_method("destroy"):
		client.destroy()
	if host.has_method("destroy"):
		host.destroy()
	var ok := c_err == OK and h_err == OK and c_conn and h_conn and got_c and got_h and text_h == "to-host" and text_c == "to-client"
	ok = ok and addr_c == "127.0.0.1" and addr_h == "127.0.0.1" and attempts >= 2
	_check(label, ok, "%s; attempts=%d connected_at=%d ms total=%d ms remote host peer=%s client peer=%s" % ["; ".join(notes), attempts, connect_at, total, addr_h, addr_c])


## U05: the address is loopback only: 127.0.0.1 with a port from 47000 to 47999 is accepted, anything else refused and no socket made.
func _u05() -> void:
	var id := "U05"
	var label := "U05 peer: the address is loopback only: 127.0.0.1 with a port from 47000 to 47999 is accepted; 0.0.0.0, a name, an empty text, 192.168.0.1, a port of 0, 46999 and 48000 are refused with a reason and no socket is made"
	var peer: Variant = _load(PEER_PATH)
	if peer == null:
		_skip(id, "scripts/net/net_peer.gd is missing")
		return
	var ok: bool = str(peer.address_ok("127.0.0.1", 47615)) == "" and str(peer.address_ok("127.0.0.1", 47000)) == "" and str(peer.address_ok("127.0.0.1", 47999)) == ""
	var refused := [["0.0.0.0", 47615], ["localhost", 47615], ["", 47615], ["192.168.0.1", 47615], ["127.0.0.1", 0], ["127.0.0.1", 46999], ["127.0.0.1", 48000]]
	var detail := PackedStringArray()
	for r: Array in refused:
		if str(peer.address_ok(str(r[0]), int(r[1]))) == "":
			ok = false
			detail.append("accepted %s:%d" % [str(r[0]), int(r[1])])
	var host: RefCounted = peer.new()
	var client: RefCounted = peer.new()
	var h_why := str(host.call("open_host", 0))
	var c_why := str(client.call("open_client", 48000))
	if h_why == "" or c_why == "" or str(host.call("bind_address")) != "" or str(client.call("bind_address")) != "":
		ok = false
		detail.append("a refused open still made a socket or gave no reason")
	_check(label, ok, "; ".join(detail))


## U05b: a node with an early priority steps while the tree is paused, the world does not, and the early node steps before the world (needs none of the new code).
func _u05b() -> void:
	var label := "U05b probe: a node with an early priority holds the world while the tree is paused"
	var early := Probe.new()
	early.world = world
	early.process_physics_priority = -100
	early.process_mode = Node.PROCESS_MODE_ALWAYS
	var late := Probe.new()
	late.world = world
	late.process_physics_priority = 100
	late.process_mode = Node.PROCESS_MODE_ALWAYS
	world.add_child(early)
	world.add_child(late)
	var tree := get_tree()
	var was := tree.paused
	await _frame()
	await _frame()
	var e0 := early.steps
	var l0 := late.steps
	var t0 := world.tick_count
	tree.paused = true
	for i in 10:
		await _frame()
	var e1 := early.steps
	var l1 := late.steps
	var t1 := world.tick_count
	tree.paused = was
	var t2 := world.tick_count
	var e_from := early.seen.size()
	var l_from := late.seen.size()
	for i in 6:
		await _frame()
	var t3 := world.tick_count
	var ordered := true
	for k in 3:
		if e_from + k >= early.seen.size() or l_from + k >= late.seen.size():
			ordered = false
			break
		if int(late.seen[l_from + k]) - int(early.seen[e_from + k]) != 1:
			ordered = false
	var ran := e1 - e0 >= 9 and l1 - l0 >= 9
	var held := t1 == t0
	var resumed := t3 - t2 >= 3
	tree.paused = was
	world.remove_child(early)
	world.remove_child(late)
	early.free()
	late.free()
	_check(label, ran and held and resumed and ordered, "probe steps while paused %d and %d of 10, ticks while paused %d, ticks after %d, early node before the world: %s" % [e1 - e0, l1 - l0, t1 - t0, t3 - t2, str(ordered)])


## U06: a host and a client in this process connect and exchange 100 packets each way, in order and whole, within 2 seconds.
func _u06() -> void:
	var id := "U06"
	var label := "U06 peer: a host and a client in this process connect and exchange 100 packets each way, in order and whole, within 2 s"
	var peer: Variant = _load(PEER_PATH)
	if peer == null:
		_skip(id, "scripts/net/net_peer.gd is missing")
		return
	var port := _port(47700)
	var host: RefCounted = peer.new()
	var client: RefCounted = peer.new()
	var why := str(host.call("open_host", port))
	var why2 := str(client.call("open_client", port))
	if why != "" or why2 != "":
		_check(label, false, "open refused: %s %s" % [why, why2])
		return
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 2000 and not (bool(host.call("connected")) and bool(client.call("connected"))):
		host.call("poll")
		client.call("poll")
		OS.delay_msec(2)
	var up := bool(host.call("connected")) and bool(client.call("connected"))
	var got_h: Array = []
	var got_c: Array = []
	if up:
		for i in 100:
			host.call("send", ("h%03d" % i).to_utf8_buffer())
			client.call("send", ("c%03d" % i).to_utf8_buffer())
		while Time.get_ticks_msec() - t0 < 2000 and (got_h.size() < 100 or got_c.size() < 100):
			host.call("poll")
			client.call("poll")
			got_h.append_array(host.call("take_packets"))
			got_c.append_array(client.call("take_packets"))
			OS.delay_msec(1)
	var in_order := got_h.size() == 100 and got_c.size() == 100
	if in_order:
		for i in 100:
			if (got_h[i] as PackedByteArray).get_string_from_utf8() != "c%03d" % i or (got_c[i] as PackedByteArray).get_string_from_utf8() != "h%03d" % i:
				in_order = false
				break
	var dt := Time.get_ticks_msec() - t0
	client.call("close")
	for i in 5:
		host.call("poll")
		OS.delay_msec(5)
	host.call("close")
	_check(label, up and in_order and dt <= 2000, "connected=%s, packets host got %d and client got %d, %d ms" % [str(up), got_h.size(), got_c.size(), dt])


## U07: a client with nobody to answer ends its wait at the clock bound it was given, with a reason, and no engine event comes.
func _u07() -> void:
	var id := "U07"
	var label := "U07 peer: a client with nobody to answer ends its wait at the clock bound it was given (300 ms) with a reason text made from that clock, and no engine event comes"
	var peer: Variant = _load(PEER_PATH)
	if peer == null:
		_skip(id, "scripts/net/net_peer.gd is missing")
		return
	var port := _port(47900)
	var client: RefCounted = peer.new()
	var why := str(client.call("open_client", port))
	if why != "":
		_check(label, false, "open refused: %s" % why)
		return
	var t0 := Time.get_ticks_msec()
	var reason := str(client.call("wait_connected", 300))
	var dt := Time.get_ticks_msec() - t0
	var events := int(client.call("event_count"))
	var connected := bool(client.call("connected"))
	client.call("close")
	_check(label, reason != "" and not connected and dt >= 250 and dt <= 1500 and events == 0, "reason '%s', %d ms, %d engine events (an event is a flaw)" % [reason, dt, events])


## U08: in a normal world the queue has a member `remote` that is null, and the queue does what it did (nothing fed, nothing changes).
func _u08() -> void:
	var id := "U08"
	var label := "U08 hook: in a normal world the queue has a member remote that is null and run_due carries out exactly what it did"
	if not ("remote" in world.orders):
		_skip(id, "the order queue has no member remote yet")
		return
	var q := world.orders
	var size0 := q.queue.size()
	var applied0 := q.applied
	for i in 60:
		await _frame()
	var ok: bool = world.orders.get("remote") == null and q.queue.size() == size0 and q.applied == applied0
	_check(label, ok, "queue %d to %d, applied %d to %d" % [size0, q.queue.size(), applied0, q.applied])


## U09: an order filed for tick T is carried out on tick T and not before, is logged marked h, and two orders of one tick get ids in (team, seq) order.
func _u09() -> void:
	var id := "U09"
	var label := "U09 hook: an order filed for tick T is carried out on tick T and not before, is logged marked h, and two orders of the same tick get ids in the (team, seq) order whatever order they were filed in"
	var remote_script: Variant = _load(REMOTE_PATH)
	if remote_script == null or not ("remote" in world.orders):
		_skip(id, "the remote orders holder or the queue's member remote is missing")
		return
	var q := world.orders
	var remote: RefCounted = remote_script.new()
	var missing := _lacks(remote, ["add", "due", "left_over"])
	if not missing.is_empty():
		_check(label, false, "RemoteOrders lacks %s" % ", ".join(missing))
		return
	var path := "user://net_lockstep_u09.log"
	var opened := q.open_log(path)
	if opened and q.log != null:
		q.log.header()
	var tick_t := world.tick_count + 6
	var ticks_seen: Array = []
	_seen.clear()
	q.handlers[OrderKinds.PING] = func(r: Dictionary) -> String:
		_seen.append(r["target"])
		ticks_seen.append(world.tick_count)
		return ""
	q.set("remote", remote)
	# Filed in the wrong order: team 1 first, then team 0 seq 1, then team 0 seq 0.
	var specs := [[1, 0, Vector2i(3, 3)], [0, 1, Vector2i(2, 2)], [0, 0, Vector2i(1, 1)]]
	for s: Array in specs:
		var o := Order.make(OrderKinds.PING, int(s[0]), 1, true, {}, [], "point", s[2])
		o["apply_tick"] = tick_t
		o["tick"] = tick_t - Order.INPUT_DELAY
		o["id"] = -1
		o["seq"] = int(s[1])
		remote.call("add", o)
	var before := ticks_seen.size()
	while world.tick_count < tick_t - 1:
		await _frame()
	var early_ok := ticks_seen.size() == before
	for i in 4:
		await _frame()
	q.handlers.erase(OrderKinds.PING)
	q.set("remote", null)
	q.flush()
	var read := OrderLog.read(path)
	var h_lines := 0
	for o: Dictionary in read["orders"]:
		if Order.marker(o) == "h" and str(o["kind"]) == OrderKinds.PING:
			h_lines += 1
	q.log = null
	var order_ok: bool = _seen == [Vector2i(1, 1), Vector2i(2, 2), Vector2i(3, 3)]
	var on_tick := not ticks_seen.is_empty()
	for t in ticks_seen:
		if int(t) != tick_t:
			on_tick = false
	_check(label, opened and early_ok and on_tick and order_ok and h_lines >= 3 and int(remote.call("left_over")) == 0, "opened=%s not before T=%s on tick T=%s (%s) order=%s logged h lines=%d" % [str(opened), str(early_ok), str(on_tick), str(ticks_seen), str(_seen), h_lines])


## U10: with the peer's bundle missing the world's tick count stays put for 30 frames; given the bundle the world ticks once per bundle and no more.
func _u10() -> void:
	var id := "U10"
	var label := "U10 lockstep: with the peer's bundle for the next tick missing the world's tick count stays put for 30 physics frames and the node's own pause is released afterwards; given the bundle, the world ticks once per bundle and no more"
	var script: Variant = _load(LOCKSTEP_PATH)
	if script == null or not ("remote" in world.orders):
		_skip(id, "the lockstep node or the queue's member remote is missing")
		return
	var node: Node = script.new()
	var missing := _lacks(node, ["configure", "feed_bundle", "holding"])
	if not missing.is_empty():
		_check(label, false, "NetLockstep lacks %s" % ", ".join(missing))
		node.free()
		return
	node.process_physics_priority = -100
	node.process_mode = Node.PROCESS_MODE_ALWAYS
	var why := str(node.call("configure", world, "host", DELAY, world.tick_count + 100000, WAIT_MS, 0))
	if why != "":
		_check(label, false, "configure refused: %s" % why)
		node.free()
		return
	world.add_child(node)
	var t0 := world.tick_count
	for i in 30:
		await _frame()
	var held_tick := world.tick_count
	var holding_now := bool(node.call("holding"))
	node.call("feed_bundle", {"ok": true, "kind": "bundle", "tick": t0 + 1, "team": 1, "lines": PackedStringArray()})
	for i in 6:
		await _frame()
	var after_one := world.tick_count
	world.remove_child(node)
	node.free()
	var released := not get_tree().paused
	_check(label, held_tick == t0 and holding_now and after_one == t0 + 1 and released, "tick %d, after 30 frames %d (holding %s), after one bundle %d, tree unpaused %s" % [t0, held_tick, str(holding_now), after_one, str(released)])


## U11: two different fingerprints for one tick make one NET_DESYNC report with the tick, both fingerprints and the role, and the stop flag; equal ones make none.
func _u11() -> void:
	var id := "U11"
	var label := "U11 lockstep: two different fingerprints for the same tick make one NET_DESYNC report with the tick, both fingerprints and the role, and the stop flag; equal ones make none"
	var script: Variant = _load(LOCKSTEP_PATH)
	if script == null:
		_skip(id, "scripts/net/net_lockstep.gd is missing")
		return
	var node: Node = script.new()
	var missing := _lacks(node, ["configure", "compare", "report", "stopped"])
	if not missing.is_empty():
		_check(label, false, "NetLockstep lacks %s" % ", ".join(missing))
		node.free()
		return
	node.call("configure", world, "host", DELAY, END_TICK, WAIT_MS, 0)
	var same := bool(node.call("compare", 300, "208 aaaaaaaa", "208 aaaaaaaa"))
	var quiet := str(node.call("report")) == "" and not bool(node.call("stopped"))
	var differ := bool(node.call("compare", 600, "208 aaaaaaaa", "209 bbbbbbbb"))
	var rep := str(node.call("report"))
	var want := "NET_DESYNC role=host tick=600 mine=208 aaaaaaaa theirs=209 bbbbbbbb"
	var once: bool = bool(node.call("compare", 900, "1 cccccccc", "2 dddddddd")) == false and str(node.call("report")) == rep
	var ok: bool = same and quiet and not differ and rep == want and bool(node.call("stopped")) and once
	node.free()
	_check(label, ok, "report '%s'" % rep)


## U12: every order of each team's scripted list is answered by at_once with the empty text at the tick it is due (the list is carried out as a pair would, so later answers see what the earlier ones spent).
func _u12() -> void:
	var label := "U12 script: every order of each team's scripted list is answered by OrderChecks.at_once with the empty text at the tick it is due, and the list holds at least 4 o orders, 2 c lines and 1 b line per team, all whole numbers, every tick at or under END"
	var q := world.orders
	var plans := [_plan_for(0), _plan_for(1)]
	var shape_ok := true
	var shape := PackedStringArray()
	var due: Array = []
	for team in 2:
		var n_o := 0
		var n_c := 0
		var n_b := 0
		for e: Dictionary in plans[team]:
			var tick := int(e["tick"])
			if tick < 60 or tick > END_TICK:
				shape_ok = false
				shape.append("team %d tick %d out of range" % [team, tick])
			match str(e["form"]):
				"o":
					n_o += 1
					var rec: Dictionary = e["o"]
					var whole := typeof(rec["target"]) in [TYPE_VECTOR2I, TYPE_INT, TYPE_STRING]
					for key: String in rec["settings"]:
						whole = whole and typeof(rec["settings"][key]) in [TYPE_INT, TYPE_STRING]
					if not whole:
						shape_ok = false
						shape.append("team %d %s is not whole numbers" % [team, str(rec["kind"])])
					due.append({"due": tick, "team": team, "rec": rec})
				"c":
					n_c += 1
				"b":
					n_b += 1
		if n_o < 4 or n_c < 2 or n_b < 1:
			shape_ok = false
			shape.append("team %d has %d o, %d c, %d b" % [team, n_o, n_c, n_b])
	due.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a["due"]) != int(b["due"]):
			return int(a["due"]) < int(b["due"])
		return int(a["team"]) < int(b["team"]))
	var accepted := 0
	var refused := PackedStringArray()
	var i := 0
	while i < due.size():
		var go_at: int = int(due[i]["due"]) - DELAY
		if world.tick_count < go_at:
			await _frame()
			continue
		var rec2: Dictionary = (due[i]["rec"] as Dictionary).duplicate(true)
		var why := q.apply_later(rec2, DELAY)
		if why == "":
			accepted += 1
		else:
			refused.append("team %d %s at %d: %s" % [int(due[i]["team"]), str(rec2["kind"]), int(due[i]["due"]), why])
		i += 1
	for k in DELAY + 4:
		await _frame()
	var ok_sum := 0
	var refused_apply := 0
	var counters := q.counters()
	for team_key: String in counters:
		for kind: String in counters[team_key]:
			var row: Dictionary = counters[team_key][kind]
			ok_sum += int(row["ok"])
			for code: String in row["refused"]:
				refused_apply += int(row["refused"][code])
	print("INFO U12: the queue then carried out %d of the %d accepted orders (%d refused when applied)" % [ok_sum, accepted, refused_apply])
	var detail := "%d of %d accepted at_once" % [accepted, due.size()]
	if not refused.is_empty():
		detail += "; refused: " + "; ".join(refused)
	if not shape_ok:
		detail += "; " + "; ".join(shape)
	_check(label, shape_ok and accepted == due.size(), detail)


## U13: the options help list of game.gd names the six network options.
func _u13() -> void:
	var id := "U13"
	var label := "U13 options: the options help list of game.gd names --net-role, --net-port, --net-delay, --net-ticks, --net-wait-ms and --net-drop-order"
	if _load(LOCKSTEP_PATH) == null:
		_skip(id, "scripts/net/net_lockstep.gd is missing")
		return
	var text := FileAccess.get_file_as_string("res://scripts/autoload/game.gd")
	var lost := PackedStringArray()
	for word in ["--net-role", "--net-port", "--net-delay", "--net-ticks", "--net-wait-ms", "--net-drop-order"]:
		if not text.contains(word):
			lost.append(word)
	_check(label, lost.is_empty(), "missing from the list: %s" % ", ".join(lost))


## U14: the early end: a finished match ends the copy at once (reason match_over), a peer reported gone ends it (reason peer_gone), a running match neither.
func _u14() -> void:
	var id := "U14"
	var label := "U14 lockstep: the early end: with world.phase set to end the node reads match_over and stops, with a peer reported gone it reads peer_gone, with the match running it makes neither"
	var script: Variant = _load(LOCKSTEP_PATH)
	if script == null:
		_skip(id, "scripts/net/net_lockstep.gd is missing")
		return
	var a: Node = script.new()
	var b: Node = script.new()
	var c: Node = script.new()
	var missing := _lacks(a, ["configure", "check_end", "end_reason", "stopped", "note_peer_gone"])
	if not missing.is_empty():
		_check(label, false, "NetLockstep lacks %s" % ", ".join(missing))
		a.free()
		b.free()
		c.free()
		return
	for n: Node in [a, b, c]:
		n.call("configure", world, "host", DELAY, END_TICK, WAIT_MS, 0)
	b.call("check_end")
	var running_quiet := str(b.call("end_reason")) == "" and not bool(b.call("stopped"))
	var phase_was := world.phase
	world.phase = "end"
	a.call("check_end")
	world.phase = phase_was
	var over := str(a.call("end_reason")) == "match_over" and bool(a.call("stopped"))
	c.call("note_peer_gone")
	c.call("check_end")
	var gone := str(c.call("end_reason")) == "peer_gone" and bool(c.call("stopped"))
	a.free()
	b.free()
	c.free()
	_check(label, running_quiet and over and gone, "running quiet %s, match_over %s, peer_gone %s" % [str(running_quiet), str(over), str(gone)])


## U00: the net code exists (runs last: it needs the final skipped count). It fails while any of the four scripts is missing.
func _u00() -> void:
	var missing := PackedStringArray()
	for pair: Array in [["NetWire", WIRE_PATH], ["NetPeer", PEER_PATH], ["RemoteOrders", REMOTE_PATH], ["NetLockstep", LOCKSTEP_PATH]]:
		if not ResourceLoader.exists(str(pair[1])):
			missing.append(str(pair[0]))
	var label := "U00 net code exists"
	if not missing.is_empty():
		_check(label, false, "missing: %s; %d cases skipped" % [", ".join(missing), skipped])
		return
	_check(label, true, "all four scripts are there; %d cases skipped" % skipped)
	if skipped != 0:
		_check("no case is skipped", false, "%d cases skipped" % skipped)


# --- the role run -----------------------------------------------------------------------------

## Start this copy's half of a pair: build the lockstep node of the team, give it the scripted list and the loopback port.
func _start_role(role: String) -> void:
	_role = role
	if role != "host" and role != "client":
		_check("options", false, "--net-role must be host or client, got '%s'" % role)
		_finish()
		return
	var script: Variant = _load(LOCKSTEP_PATH)
	if script == null:
		_check("net code", false, "scripts/net/net_lockstep.gd is missing")
		_finish()
		return
	var team := 0 if role == "host" else 1
	var port := int(Game.opt("net-port", PAIR_PORT))
	var delay := int(Game.opt("net-delay", DELAY))
	var ticks := int(Game.opt("net-ticks", END_TICK))
	var wait_ms := int(Game.opt("net-wait-ms", WAIT_MS))
	var drop := int(Game.opt("net-drop-order", 0))
	_node = script.new()
	_node.process_physics_priority = -100
	_node.process_mode = Node.PROCESS_MODE_ALWAYS
	var why := str(_node.call("configure", world, role, delay, ticks, wait_ms, drop))
	if why == "":
		_node.call("set_plan", _plan_for(team))
		_node.set("on_done", Callable(self, "_role_done"))
		why = str(_node.call("start_peer", port))
	if why != "":
		_check("options", false, why)
		_finish()
		return
	world.add_child(_node)


## The sum of the carried-out ("ok") and the refused counts the order queue holds, as [ok, refused].
func _queue_counts() -> Array:
	var ok_sum := 0
	var refused := 0
	var counters := world.orders.counters()
	for team_key: String in counters:
		for kind: String in counters[team_key]:
			var row: Dictionary = counters[team_key][kind]
			ok_sum += int(row["ok"])
			for code: String in row["refused"]:
				refused += int(row["refused"][code])
	return [ok_sum, refused]


## The lockstep node has ended the match (its NET_END line is printed): print the role rows and the count lines and quit.
func _role_done() -> void:
	var s: Dictionary = _node.call("stats")
	var drop := int(Game.opt("net-drop-order", 0))
	var desync_run := drop > 0
	var early := str(s["end_reason"]) == "match_over"
	var end_tick := int(Game.opt("net-ticks", END_TICK))
	_check("R01 pair: the two copies connected (host and client)", bool(s["connected"]), "role=%s" % _role)
	if early:
		_check("end: match_over", true)
	if desync_run:
		for r in ["R02", "R03", "R04", "R05", "R06"]:
			print("%s n/a (desync run)" % r)
		if bool(s["reported"]):
			var tick := int(s["desync_tick"])
			_check("D01 desync: the first compared fingerprint after the dropped order made a NET_DESYNC report and the peer's d packet arrived before it was printed", tick > 0 and tick % HASH_EVERY == 0 and bool(s["d_before_report"]), "tick=%d d_before_report=%s" % [tick, str(s["d_before_report"])])
		else:
			print("D01 n/a (the dropped order changed nothing: the copy ended at tick %d with %d fingerprints equal)" % [int(s["tick"]), int(s["compared"])])
			_check("D01 the drop had no effect", false, "")
	else:
		if early:
			for r in ["R02", "R03", "R04"]:
				print("%s n/a (early match end)" % r)
		else:
			_check("R02 pair: every tick to END had its peer bundle, no NET_TIMEOUT", int(s["tick"]) >= end_tick and str(s["timeout"]) == "" and str(s["stopped"]) == "none", "tick %d of %d, timeout '%s', stopped %s" % [int(s["tick"]), end_tick, str(s["timeout"]), str(s["stopped"])])
			_check("R03 pair: the fingerprints at every 300 ticks were equal", int(s["compared"]) >= 11 and int(s["differ"]) == 0, "%d compared, %d differ" % [int(s["compared"]), int(s["differ"])])
			_check("R04 pair: the NET_END line of this copy and the end packet received from the peer carry the same tick, units and hash8", str(s["my_end"]) != "" and str(s["my_end"]) == str(s["peer_end"]), "this copy '%s', peer '%s'" % [str(s["my_end"]), str(s["peer_end"])])
		var counts := _queue_counts()
		var accepted := int(s["sent_o"]) + int(s["recv_o"])
		_check("R05 pair: every order either copy sent and its own at_once accepted was carried out by both copies", int(counts[0]) == accepted and accepted > 0, "carried out %d, accepted orders %d (sent %d, received %d, refused when applied %d, refused by the sender %d)" % [int(counts[0]), accepted, int(s["sent_o"]), int(s["recv_o"]), int(counts[1]), int(s["refused_send"])])
		_check("R06 pair: the c and b lines sent by the peer arrived and read back through HumanLines (carried, not applied: no second human seat exists)", int(s["recv_c"]) >= 2 and int(s["recv_b"]) >= 1 and int(s["bad_lines"]) == 0, "%d c lines, %d b lines read back, %d unreadable" % [int(s["recv_c"]), int(s["recv_b"]), int(s["bad_lines"])])
	_finish()
