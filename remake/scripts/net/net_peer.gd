class_name NetPeer
extends RefCounted
## WHAT THIS IS: the loopback transport of a lockstep pair, over Godot's raw ENet connection class (no scene
## multiplayer, no multiplayer peer, no RPC, no signal-based join). One copy is the host, the other the client,
## and both sit on 127.0.0.1 only: the address and the port are checked (address_ok) before any socket is
## made, the host binds 127.0.0.1 on the pair's port, the client binds 127.0.0.1 on a port the system picks
## and connects to the host's.
##
## HOW IT WORKS: open_host() or open_client() makes the socket and, for the client, makes the first connect
## attempt. poll() makes one service pass and files every event: the first EVENT_CONNECT makes connected()
## true, a packet is kept for take_packets(), a disconnect after the connection makes peer_gone() true. send()
## sends one reliable packet on channel 0 (refused before the connection). The client does not give up at the
## first try: a closed port gives no event of any kind, so the client keeps its own clock; when 1000 ms after an
## attempt no connection has come it ends the peer once, services its connection for up to 500 ms until
## it holds no peer, and only then connects again on the same object (never in the pass of the disconnect).
## wait_connected() polls in a bounded loop and answers "" or a reason made from the clock. A peer is dead
## once its disconnect event has been read: it is never ended a second time. The host never ends its peer.
##
## WHO USES IT: NetLockstep; tests/net_lockstep_check.gd checks it.

## The only address a copy may use.
const LOOPBACK := "127.0.0.1"
## The lowest port a pair may use.
const PORT_MIN := 47000
## The highest port a pair may use.
const PORT_MAX := 47999
## How long the client waits for a connection after an attempt before it tries again, in milliseconds.
const ATTEMPT_MS := 1000
## The longest the client services its connection after ending a peer, before the next attempt, in milliseconds.
const DRAIN_MS := 500

## The ENet connection (the host's socket, or the client's), or null before open and after close.
var _conn: ENetConnection = null
## The packet peer of the other copy: the client's attempt, then the connected peer; null when there is none.
var _peer: ENetPacketPeer = null
## "host" or "client", empty before open.
var _role := ""
## The port the host listens on or the client connects to.
var _port := 0
## True from the first EVENT_CONNECT.
var _connected := false
## True once a disconnect event was read after the connection.
var _gone := false
## Packets received and not yet taken.
var _packets: Array = []
## How many events of any kind the service passes returned.
var _events := 0
## The client's retry state: "attempt" while an attempt is open, "drain" while it waits for its slot to free.
var _phase := ""
## The clock (msec) when the current attempt began.
var _attempt_at := 0
## The clock (msec) when the drain began.
var _drain_at := 0
## The address the code passed to the bind call, empty while no socket was made.
var _bound := ""


## Why `address` and `port` may not be used, or "" when they may: only 127.0.0.1 with a port from 47000 to 47999.
static func address_ok(address: String, port: int) -> String:
	if address != "127.0.0.1":
		return "address refused: not 127.0.0.1 (0.0.0.0 binds every address)"
	if port < PORT_MIN or port > PORT_MAX:
		return "port refused: %d is outside %d to %d" % [port, PORT_MIN, PORT_MAX]
	return ""


## Make the host: bind 127.0.0.1 on `port` with one peer slot. Returns "" or the reason; no socket is made when the address is refused.
func open_host(port: int) -> String:
	var why := address_ok("127.0.0.1", port)
	if why != "":
		return why
	_conn = ENetConnection.new()
	var err: int = _conn.create_host_bound("127.0.0.1", port, 1, 1)
	if err != OK:
		_conn = null
		return "cannot bind 127.0.0.1:%d (error %d)" % [port, err]
	_role = "host"
	_port = port
	_bound = "127.0.0.1"
	return ""


## Make the client: bind 127.0.0.1 on a port the system picks, and make the first attempt to connect to the host on `port`.
## Returns "" or the reason; no socket is made when the address is refused.
func open_client(port: int) -> String:
	var why := address_ok("127.0.0.1", port)
	if why != "":
		return why
	_conn = ENetConnection.new()
	var err: int = _conn.create_host_bound("127.0.0.1", 0, 1, 1)
	if err != OK:
		_conn = null
		return "cannot bind 127.0.0.1 (error %d)" % err
	_role = "client"
	_port = port
	_bound = "127.0.0.1"
	_start_attempt(Time.get_ticks_msec())
	return ""


## One connection attempt: connect to the host and note the clock. A null answer leaves no peer, and the next retry tries again.
func _start_attempt(now: int) -> void:
	_peer = _conn.connect_to_host("127.0.0.1", _port, 1)
	_attempt_at = now
	_phase = "attempt"


## The client's retry clock, one step per poll: end the stale attempt once after ATTEMPT_MS, drain, then connect again.
func _retry_step() -> void:
	if _role != "client" or _connected or _gone:
		return
	var now := Time.get_ticks_msec()
	if _phase == "attempt":
		if now - _attempt_at >= ATTEMPT_MS:
			if _peer != null:
				_peer.peer_disconnect_now()
				_peer = null
			_phase = "drain"
			_drain_at = now
	elif _phase == "drain":
		if _conn.get_peers().is_empty() or now - _drain_at >= DRAIN_MS:
			_start_attempt(now)


## One service pass: the client's retry step, then every event the connection has, filed. The first EVENT_CONNECT makes connected() true.
func poll() -> void:
	if _conn == null:
		return
	_retry_step()
	for k in 256:
		var ev: Array = _conn.service(10 if (k == 0 and _phase == "drain") else 0)
		var kind: int = ev[0]
		if kind == ENetConnection.EVENT_NONE or kind == ENetConnection.EVENT_ERROR:
			break
		_events += 1
		if kind == ENetConnection.EVENT_CONNECT:
			_peer = ev[1]
			_connected = true
			_phase = ""
		elif kind == ENetConnection.EVENT_RECEIVE:
			_packets.append((ev[1] as ENetPacketPeer).get_packet())
		elif kind == ENetConnection.EVENT_DISCONNECT:
			if _connected:
				_gone = true
			_peer = null


## Send one reliable packet on channel 0. Returns "" or the reason; before the connection it is refused and nothing is sent.
func send(packet: PackedByteArray) -> String:
	if not _connected or _peer == null or _gone:
		return "not connected"
	var err: int = _peer.send(0, packet, ENetPacketPeer.FLAG_RELIABLE)
	if err != OK:
		return "send error %d" % err
	if _conn.has_method("flush"):
		_conn.flush()
	return ""


## The packets received since the last call, in order (each a PackedByteArray); the list is emptied.
func take_packets() -> Array:
	var out := _packets
	_packets = []
	return out


## True from the first EVENT_CONNECT seen on this copy (the host: its client joined).
func connected() -> bool:
	return _connected


## Poll in a bounded loop until connected() or `wait_ms` runs out by the clock. Returns "" or a reason made from that clock.
func wait_connected(wait_ms: int) -> String:
	var t0 := Time.get_ticks_msec()
	while not _connected:
		poll()
		if _connected:
			break
		if Time.get_ticks_msec() - t0 >= wait_ms:
			return "no connection within %d ms" % wait_ms
		OS.delay_msec(2)
	return ""


## True when a disconnect event was seen after the connection.
func peer_gone() -> bool:
	return _gone


## The address the code passed to the bind call (always 127.0.0.1), empty while no socket was made.
func bind_address() -> String:
	return _bound


## The address of the connected peer as the engine reports it, empty before the connection or after the peer is gone.
func remote_address() -> String:
	if _peer == null or not _connected or _gone:
		return ""
	return _peer.get_remote_address()


## How many events of any kind the service passes returned (a closed port gives none).
func event_count() -> int:
	return _events


## Close: the client ends its peer once (never a peer already dead), then the connection is destroyed. The host ends nothing.
func close() -> void:
	if _conn == null:
		return
	if _role == "client" and _peer != null and not _gone:
		_peer.peer_disconnect_now()
		_peer = null
		_conn.service(5)
	if _conn.has_method("destroy"):
		_conn.destroy()
	_conn = null
	_peer = null
