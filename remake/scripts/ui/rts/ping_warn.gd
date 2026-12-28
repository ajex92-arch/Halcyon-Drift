class_name PingWarn
extends RefCounted
## WHAT THIS IS: the first-loss warning of the Admiral's squadrons. When a bought squadron of three that was whole loses its first
## ship (it dies; a dock, a merge or a transfer is not a loss) the Admiral sees a mark over the squadron on the map and the minimap
## and hears one short sound (Sfx.SQUAD_WARN). There is no alert row and no line of text: the "Ship lost" row that every crew
## death files is the match's own and is left alone. The mark stays while the squadron is short of ships and has none aboard.
##
## HOW IT WORKS: only static members, because PingDraw.team_marks (which the minimap calls with no node) is static. PingCues calls
## update() once a frame. update() keeps, for each squadron of the viewing team, the set of ship numbers, the aboard count and the
## place it saw last frame. It fires when ALL hold: last frame the set had three ships and none aboard; this frame a ship has left
## the set and is dead (a docked ship reads as not alive too, so the rise of `aboard` is taken off the dead count); it has not
## already fired since the squadron was last whole. A fire counts (fire_count), remembers the squadron (the mark is shown while it
## is short, none aboard and not empty), and sends the cue unless the 2,000-unit square of its place sounded less than GAP_TICKS
## ago (World ticks). marks() lists the shown marks as {kind, point, age, state} entries for PingDraw.team_marks; the age is held
## at PingGlyphs.PULSE_TICKS so the minimap (which pulses and fades by age) draws it steady at full strength. draw_marks() draws the
## world marks with their own birth settle and slow fade, from the birth tick this class keeps. The reader gates itself: a viewing
## team with a human Admiral only. It forgets everything when the World object changes or the tick count goes back (a new match in
## the same process), and reset() does the same. It only reads the match: no order, no event, no random number, no write.
##
## WHO USES IT: PingCues (update), PingDraw (marks, draw_marks), tests/ping_marks_b_check.gd.

## The kind word of the warning mark (the one place it is written is PingGlyphs).
const KIND := PingGlyphs.WARN_KIND
## The cue name of the warning sound (baked in Sfx).
const CUE := Sfx.SQUAD_WARN
## The side (world units) of the square the sound is limited in; the same square as the alert list's.
const CELL := 2000
## The fewest ticks between two warning sounds in one square (15 seconds at 60 ticks a second).
const GAP_TICKS := 900
## The age every entry in the list carries: inside PingGlyphs.PULSE_TICKS to FADE_FROM, so the minimap's own pulse and fade give size
## factor 1 and strength 1.0 (the minimap shows the mark steady).
const HELD_AGE := PingGlyphs.PULSE_TICKS
## Half of the slow fade of the world mark: ticks from full strength to the low strength (GUESS: the designer's 48, period 96).
const FADE_HALF := 48
## The low strength of the world mark's slow fade (GUESS: the designer's 0.55).
const ALPHA_LOW := 0.55

## True while the reader works; a check switches it off (off: no mark, no cue, nothing kept).
static var enabled := true
## How many fire decisions the reader has made (counted before the square's timer is asked).
static var fires := 0
## The id of the World object the state belongs to (0: none).
static var _world_id := 0
## The last tick count the reader saw.
static var _last_tick := -1
## Last frame's view of each squadron: squad id -> {"uids": Array, "aboard": int, "place": Vector2}.
static var _sets := {}
## The squadrons that fired and are not yet whole or gone: squad id -> the tick they fired (the mark's birth tick).
static var _fired := {}
## The tick each 2,000-unit square last sounded: Vector2i cell -> tick.
static var _stamps := {}


## Switch the reader on or off (a check uses it).
static func set_enabled(on: bool) -> void:
	enabled = on


## How many fire decisions have been made so far (behaviour-neutral: only a check reads it).
static func fire_count() -> int:
	return fires


## Forget everything held: the sets, the places, the fired memory (and with it the marks) and the square timers.
static func reset() -> void:
	_sets = {}
	_fired = {}
	_stamps = {}
	_world_id = 0
	_last_tick = -1


## Does the viewer of world `w` have a human Admiral (a team, the Admiral role, the human's own team)?
static func _active(w: World) -> bool:
	return w != null and w.viewer_team >= 0 and w.human_role == "admiral" and w.viewer_team == w.human_team


## Is ship `uid` alive in world `w` (the lookup the alert rules use: gone, freed or dead reads false; a docked ship reads false)?
static func _alive(w: World, uid: int) -> bool:
	var u: Variant = w.by_uid.get(uid)
	return u != null and is_instance_valid(u) and (u as Unit).alive


## The middle of the living ships of `sq`, or `fallback` when none lives.
static func _place(w: World, sq: Squad, fallback: Vector2) -> Vector2:
	var sum := Vector2.ZERO
	var n := 0
	for uid: int in sq.member_uids:
		if _alive(w, uid):
			sum += (w.by_uid[uid] as Unit).global_position
			n += 1
	return sum / float(n) if n > 0 else fallback


## Is the squad's record short of ships with none aboard and not empty (the mark's show test)?
static func _short(sq: Squad) -> bool:
	return sq.member_uids.size() < sq.max_members and sq.aboard == 0 and not sq.member_uids.is_empty()


## Once a frame: read the viewing team's squadrons, fire on a first loss, keep what it saw. Nothing is written to the match.
static func update(w: World) -> void:
	if w == null:
		return
	if w.get_instance_id() != _world_id or w.tick_count < _last_tick:
		reset()
		_world_id = w.get_instance_id()
	_last_tick = w.tick_count
	if not enabled or not _active(w):
		_sets = {}
		_fired = {}
		return
	var seen := {}
	for sid: Variant in w.squads.keys():
		var sq := w.squads[sid] as Squad
		if sq == null or sq.team != w.viewer_team or sq.kind != "squadron" or sq.max_members != 3:
			continue
		seen[sid] = true
		_think(w, sq)
	for sid: Variant in _sets.keys():
		if not seen.has(sid):
			_sets.erase(sid)
			_fired.erase(sid)


## One squadron's frame: fire on a first loss, then remember the set, the aboard count and the place.
static func _think(w: World, sq: Squad) -> void:
	var prev: Variant = _sets.get(sq.id, null)
	var place := _place(w, sq, (prev["place"] as Vector2) if prev != null else Vector2.ZERO)
	if prev != null and (prev["uids"] as Array).size() == 3 and int(prev["aboard"]) == 0 and not _fired.has(sq.id):
		var dead := 0
		for uid: Variant in (prev["uids"] as Array):
			if not sq.member_uids.has(uid) and not _alive(w, int(uid)):
				dead += 1
		dead -= maxi(sq.aboard - int(prev["aboard"]), 0)
		if dead >= 1:
			_fire(w, sq, (prev["place"] as Vector2) if sq.member_uids.is_empty() else place)
	if sq.member_uids.size() >= sq.max_members or (sq.member_uids.is_empty() and sq.aboard == 0):
		_fired.erase(sq.id)
	_sets[sq.id] = {"uids": sq.member_uids.duplicate(), "aboard": sq.aboard, "place": place}


## A first loss: count it, remember the squadron, and send the cue unless the square sounded lately.
static func _fire(w: World, sq: Squad, at: Vector2) -> void:
	fires += 1
	_fired[sq.id] = w.tick_count
	var cell := Vector2i(floori(at.x / float(CELL)), floori(at.y / float(CELL)))
	if w.tick_count - int(_stamps.get(cell, w.tick_count - GAP_TICKS)) >= GAP_TICKS:
		_stamps[cell] = w.tick_count
		Events.cue.emit(CUE, Vector2.ZERO)


## The marks to show now for team `t`: one {"point", "born"} for each squadron that fired and is still short with none aboard.
static func _entries(w: World, t: int) -> Array:
	var out: Array = []
	if not enabled or not _active(w) or t != w.viewer_team or w.get_instance_id() != _world_id or w.tick_count < _last_tick:
		return out
	for sid: Variant in _fired.keys():
		var sq := w.squads.get(sid) as Squad
		if sq == null or not _short(sq):
			continue
		var prev: Variant = _sets.get(sid, null)
		out.append({"point": _place(w, sq, (prev["place"] as Vector2) if prev != null else Vector2.ZERO), "born": int(_fired[sid])})
	return out


## The warning entries of team `t` for PingDraw.team_marks: {kind, point, age, state}, the age held steady (see HELD_AGE).
static func marks(w: World, t: int) -> Array:
	var out: Array = []
	for e: Dictionary in _entries(w, t):
		out.append({"kind": KIND, "point": e["point"], "age": HELD_AGE, "state": PingData.STATE_SENT})
	return out


## The strength of the world mark `age` ticks after it was born: a slow fade between 1.0 and ALPHA_LOW (steady 1.0 under reduced motion).
static func steady_alpha(age: int) -> float:
	if Blink.reduced_motion:
		return 1.0
	var k := float(posmod(age, FADE_HALF * 2)) / float(FADE_HALF)
	return lerpf(1.0, ALPHA_LOW, k if k <= 1.0 else 2.0 - k)


## Draw the world marks of team `t` on canvas item `ci` (PingDraw's own draw calls it once for all of them): the birth settle from
## the squadron's own birth tick, then the slow fade; `px` canvas units to a screen pixel.
static func draw_marks(ci: CanvasItem, w: World, t: int, px: float) -> void:
	for e: Dictionary in _entries(w, t):
		var age := w.tick_count - int(e["born"])
		var size := PingGlyphs.size_of(KIND, false) * (1.0 if Blink.reduced_motion else PingGlyphs.pulse_scale(age))
		PingGlyphs.draw_mark(ci, KIND, e["point"], size, steady_alpha(age), px, false)
