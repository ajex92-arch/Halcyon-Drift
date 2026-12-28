class_name NetWire
extends RefCounted
## WHAT THIS IS: the packet text two copies of the game send each other in a lockstep pair. A packet is
## UTF-8 text of at most 4096 bytes, lines separated by one line feed. A bundle holds one tick's input
## of one team: the line `tick <apply_tick> <team>`, then zero to 32 lines that are exactly the match log's own
## lines (`o` from Order.to_line, `c` as OrderLog.controls writes it, `b` from HumanLines.command_line), then
## the line `end`. A fingerprint packet is one `h <tick> <units> <hash8>` line (the log's own form), a final packet
## one `end <tick> <units> <hash8>` line, a desync packet one `d <tick> <units> <hash8>` line (the sender's own
## fingerprint for the tick it found different).
##
## HOW IT WORKS: static functions only. encode_bundle() and the three fingerprint makers build packets;
## decode() reads one and answers {"ok": true, "kind": "bundle" | "h" | "end" | "d", ...fields} or
## {"ok": false, "why": the reason}, never an error. The order lines stay the payload byte for byte; the
## bundle header, the closing `end` and the `h`, `end` and `d` lines are framing only and hold no game state
## beyond the 300-tick fingerprint. Order ids never travel: a line holds whatever id its record had, and the
## receiver gives its own ids (RemoteOrders).
##
## WHO USES IT: NetLockstep sends and reads packets with it; tests/net_lockstep_check.gd checks it.

## The longest packet, in bytes.
const MAX_BYTES := 4096
## The most lines one bundle holds.
const MAX_LINES := 32


## The packet of the bundle for apply tick `tick` of team `team` holding `lines` (match log lines, zero to 32).
static func encode_bundle(tick: int, team: int, lines: PackedStringArray) -> PackedByteArray:
	var rows := PackedStringArray(["tick %d %d" % [tick, team]])
	rows.append_array(lines)
	rows.append("end")
	return "\n".join(rows).to_utf8_buffer()


## The packet of a fingerprint line: `h <tick> <units> <hash8>` from OrderLog.fingerprint_pair `pair` ("<units>,<hash8>").
static func fingerprint_packet(tick: int, pair: String) -> PackedByteArray:
	return _fp_packet("h", tick, pair)


## The packet of the final line: `end <tick> <units> <hash8>`.
static func final_packet(tick: int, pair: String) -> PackedByteArray:
	return _fp_packet("end", tick, pair)


## The packet that says the sender found a different fingerprint: `d <tick> <units> <hash8>` (the sender's own).
static func desync_packet(tick: int, pair: String) -> PackedByteArray:
	return _fp_packet("d", tick, pair)


## One fingerprint-form packet: `<word> <tick> <units> <hash8>`, the comma of `pair` turned to a space as the log does.
static func _fp_packet(word: String, tick: int, pair: String) -> PackedByteArray:
	return ("%s %d %s" % [word, tick, pair.replace(",", " ")]).to_utf8_buffer()


## Read a packet. Returns {"ok": true, "kind": "bundle", "tick": int, "team": int, "lines": PackedStringArray},
## {"ok": true, "kind": "h" | "end" | "d", "tick": int, "units": int, "hash8": String} or {"ok": false, "why": String}.
static func decode(packet: PackedByteArray) -> Dictionary:
	if packet.is_empty():
		return _bad("empty packet")
	if packet.size() > MAX_BYTES:
		return _bad("packet longer than %d bytes" % MAX_BYTES)
	var text := packet.get_string_from_utf8()
	if text.to_utf8_buffer() != packet:
		return _bad("not UTF-8 text")
	var rows := text.split("\n", true)
	var head := rows[0].split(" ", true)
	match head[0]:
		"tick":
			return _decode_bundle(rows, head)
		"h", "end", "d":
			return _decode_fingerprint(rows, head)
	return _bad("unknown first word")


## Read a bundle: `rows` are its lines, `head` the words of the first.
static func _decode_bundle(rows: PackedStringArray, head: PackedStringArray) -> Dictionary:
	if head.size() != 3 or not head[1].is_valid_int() or not head[2].is_valid_int():
		return _bad("bundle header is not tick <number> <team>")
	var tick := int(head[1])
	var team := int(head[2])
	if tick < 0 or team < 0 or team > 1:
		return _bad("bundle tick or team out of range")
	if rows.size() < 2 or rows[rows.size() - 1] != "end":
		return _bad("bundle is cut short: no closing end line")
	var lines := PackedStringArray()
	for i in range(1, rows.size() - 1):
		var row := rows[i]
		if not (row.begins_with("o ") or row.begins_with("c ") or row.begins_with("b ")):
			return _bad("bundle line %d is not an o, c or b line" % i)
		lines.append(row)
	if lines.size() > MAX_LINES:
		return _bad("bundle holds more than %d lines" % MAX_LINES)
	return {"ok": true, "kind": "bundle", "tick": tick, "team": team, "lines": lines}


## Read an h, end or d packet: one line of four words.
static func _decode_fingerprint(rows: PackedStringArray, head: PackedStringArray) -> Dictionary:
	if rows.size() != 1 or head.size() != 4:
		return _bad("%s packet is not <word> <tick> <units> <hash8>" % head[0])
	if not head[1].is_valid_int() or not head[2].is_valid_int() or int(head[1]) < 0 or int(head[2]) < 0:
		return _bad("%s packet tick or units is not a number" % head[0])
	if head[3].length() != 8 or not head[3].is_valid_hex_number(false):
		return _bad("%s packet hash is not 8 hex digits" % head[0])
	return {"ok": true, "kind": head[0], "tick": int(head[1]), "units": int(head[2]), "hash8": head[3]}


## A refused packet's answer.
static func _bad(why: String) -> Dictionary:
	return {"ok": false, "why": why}
