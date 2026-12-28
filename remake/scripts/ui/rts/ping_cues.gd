class_name PingCues
extends Node
## WHAT THIS IS: the ears and the refusal text of the team pings. Once a frame it looks at the pings of the human's team and
## plays a short cue for every new thing in them: a new ping plays the cue of its kind (Look here, Attack, Defend, Retreat,
## Danger), a merged repeat of a ping plays the same kind's quiet twin, an order the pilot took plays "On my way", and an
## order the pilot refused plays "Can't". When the refused order is the human's own and the refusal has a reason, the HUD also
## shows the reason as it is stored ("Retreating: pilot 3", "Too far: pilot 3": the reason, then the pilot number) in the
## refusal pop-up, and the refused order's mark has already left the map (PingDraw). A spectator (no viewing team) hears and
## sees none of it, but the node keeps what it knows current, so nothing bursts out when a viewer comes back.
##
## HOW IT WORKS: a Node the HUD adds to itself. It remembers every ping it has seen as {born, state} under the ping's number
## (_known). events() compares the pings of this moment with that memory: a number it has not seen is new; the same number
## with another birth tick was renewed by a merged repeat (PingBook.renew sets it, so the age restarts); the same birth tick
## with the state turned "accepted" or "refused" was answered. It then forgets what has left the list. Each event is
## {"cue" (the name Events.cue is sent under), "text" (the refusal text, or "")}. _process() sends each cue with
## Events.cue.emit(name, Vector2.ZERO): a position of zero is an interface sound, always heard, whatever the camera shows and
## the fog hides (Sfx._on_cue). It only reads the team's book: it never writes it and never submits an order, and it draws
## no random number. No ping cue is ever limited (Sfx.MIN_GAP names none), so three Danger pings in one frame are three cues.
##
## WHO USES IT: Hud.setup() makes one (kept as `ping_cues`); tests/ping_marks_b_check.gd reads events(), remember(),
## remembered_count(), cue_of() and sent_count().

## How many cues _process() has sent so far, all PingCues together (a check reads it through sent_count()).
static var _sent := 0

## The HUD this node belongs to (the refusal text is shown through it).
var hud: Hud
## The world whose pings are read.
var world: World
## What this node has seen: ping number -> {"born": int, "state": String}.
var _known := {}


## Called by Hud.setup(): remember the HUD and its world, and take in the pings of this moment silently (no cue for a
## ping that is already there).
func setup(h: Hud) -> void:
	hud = h
	world = h.world
	remember(_live_pings())


## How many cues _process() has sent so far (behaviour-neutral: only a check reads it).
static func sent_count() -> int:
	return _sent


## The name of the cue of a ping of kind `kind`: its own cue, or with `merged` (a repeat merged into a live ping) the quiet
## twin of the same kind. Sfx plays it under the same name (PingSounds.cue_name).
static func cue_of(kind: String, merged: bool) -> String:
	return PingSounds.cue_name(kind, merged)


## Remember the pings of this moment without a cue (the node's own start, a spectator's frames). It is not called seed
## because that is the name of a built-in function.
func remember(pings: Array) -> void:
	_known = _snapshot(pings)


## How many pings the node remembers now (behaviour-neutral: a check reads it to see that a ping that has left the list is
## forgotten).
func remembered_count() -> int:
	return _known.size()


## The new things in `pings` since the last call, oldest first: one {"cue", "text"} for each new ping (its kind's cue), each
## merged repeat (the kind's quiet twin), each order that turned "accepted" ("ping_accept") and each that turned "refused"
## ("ping_refuse", with the stored reason as the text when the ping was sent by seat `me_seat`, else ""). A pilot may answer in
## the same frame the order is made or merged (the frame sees the ping already answered): such a ping gives its kind's cue (or
## the quiet twin) and then the answer's cue and text, so no "On my way" or "Can't" is lost. The pings that are not in the list
## any more are forgotten, and every ping that is in it is remembered as it is now.
func events(pings: Array, me_seat: int) -> Array:
	var out: Array = []
	for p: Ping in pings:
		var seen: Variant = _known.get(p.id, null)
		var answered := false
		if seen == null:
			out.append({"cue": cue_of(p.what, false), "text": ""})
			answered = true
		else:
			var before: Dictionary = seen
			if int(before["born"]) != p.born:
				out.append({"cue": cue_of(p.what, true), "text": ""})
				answered = true
			elif str(before["state"]) != p.state:
				answered = true
		if answered:
			_answer_event(p, me_seat, out)
	_known = _snapshot(pings)
	return out


## Add to `out` the answer's event for ping `p` when it is "accepted" ("ping_accept") or "refused" ("ping_refuse", with the
## stored reason as the text when the ping was sent by seat `me_seat`, else ""). A ping still waiting ("sent") adds nothing.
func _answer_event(p: Ping, me_seat: int, out: Array) -> void:
	if p.state == PingData.STATE_ACCEPTED:
		out.append({"cue": PingSounds.cue_name("accept", false), "text": ""})
	elif p.state == PingData.STATE_REFUSED:
		out.append({"cue": PingSounds.cue_name("refuse", false), "text": p.reason if p.seat == me_seat else ""})


## Once a frame: read the human's team's live pings, and for each new thing send its cue and show its refusal text. A
## viewer with no team (a spectator) gets neither, but the memory is kept current.
func _process(_dt: float) -> void:
	if world == null or hud == null:
		return
	# The first-loss warning reads the squadrons once a frame (it gates itself: a viewing team with a human Admiral only).
	PingWarn.update(world)
	var list := _live_pings()
	if world.viewer_team < 0:
		remember(list)
		return
	var me_seat := world.human.slot if world.human != null else -1
	for e: Dictionary in events(list, me_seat):
		Events.cue.emit(str(e["cue"]), Vector2.ZERO)
		_sent += 1
		var text := str(e["text"])
		if not text.is_empty():
			hud.toast(text, true)


## The live pings of the human's team now, oldest first (an empty list when the book is not made: a null book never gives
## an error).
func _live_pings() -> Array:
	var out: Array = []
	if world == null or world.pings.size() <= world.human_team:
		return out
	var book := world.pings[world.human_team] as PingBook
	if book == null or book.is_empty():
		return out
	for p: Ping in book.live(world.tick_count):
		out.append(p)
	return out


## What to remember of `pings`: ping number -> {"born", "state"}.
func _snapshot(pings: Array) -> Dictionary:
	var out := {}
	for p: Ping in pings:
		out[p.id] = {"born": p.born, "state": p.state}
	return out
