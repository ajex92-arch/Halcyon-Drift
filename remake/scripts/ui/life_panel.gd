class_name LifePanel
extends RefCounted
## WHAT THIS IS: what the player is shown of the things that kill a ship with the damage model on: the crew, the air and its breaches,
## or a small craft's cockpit. The reading, the readout's top row, the leak marks, the hovers and the numbers they hold.
## HOW IT WORKS: static functions only. read() answers {} for a ship that does not die by function (Ship.by_function), so with the
## model off nothing here shows. It reads the ship and writes nothing. The numbers are DRAFT.
## WHO USES IT: ShipStatus (the readout), LifeWatch (the warnings), ShipRing (the danger sign), ShipAbilities (the kit's refusals).

## At this share of the crew or the cockpit (percent) the danger sign shows and the warning is given.
const WARN_PCT := 25
## The least seconds between two warnings of a new breach.
const AGAIN_S := 10.0
## The warning's sound is today's "warn" at this pitch.
const PITCH := 0.75

## The cells of the readout's top row (the readout's own pixels).
const FUNCTION_RECT := Rect2(140, 6, 136, 14)
const CREW_RECT := Rect2(282, 6, 67, 14)
const AIR_RECT := Rect2(353, 6, 67, 14)
const COCKPIT_RECT := Rect2(282, 6, 138, 14)
## The streaks of venting air on the ship in the world: how long one is and how far it slides (screen pixels), how many
## slides a second and how far apart in angle the three of one breach stand.
const STREAK_PX := 14.0
const STREAK_SLIDE_PX := 8.0
const STREAK_RATE := 1.5
const STREAK_FAN := 0.14
## The width the danger sign, and the leak mark, take at the left of a cell's words.
const SIGN_ROOM := 13.0
const MARK_ROOM := 13.0

## A kit drone's refusals, told to the human who pressed for a kit that would not help.
const KIT_CREW := "Kit kept: under 40% crew a ship cannot repair itself. Dock, or find a repair drone."
const KIT_NOTHING := "Kit kept: nothing to repair. Only docking brings crew back."
## The same for a ship with no crew.
const KIT_NOTHING_SMALL := "Kit kept: nothing to repair."
const KIT_WORKING := "Kit kept: one is already at work."

## The reading of a ship with nothing to read: one shared, read-only dictionary, so asking with the model off makes none.
const NONE := {}

## This tick's meter readings (meter()): ship uid -> ShipMeter.read()'s answer, and the tick and world they are of.
static var _meters := {}
static var _meters_tick := -1
static var _meters_world := 0

## The hovers of the cells.
const HOVER_FUNCTION := "How much of your ship still works. At 0% it is lost."
const HOVER_CREW := "Under 40% crew your ship cannot repair itself. Only docking brings crew back."
const HOVER_COCKPIT := "Cockpit: at 0% you die with the ship. Drones repair it to half first, the rest last."
const HOVER_NO_BREACH := "No breach."
const HOVER_AIR := "%s. With no air the crew dies. Seal them all or dock. One breach takes about %s."


## The full meter reading of `ship` (ShipMeter.read()), made at most once a ship in a tick and shared by every screen that asks
## in it: a reading walks every part and section, and the screens ask at every frame. Nobody may write into what it gives.
static func meter(ship: Ship) -> Dictionary:
	var w := ship.world
	if w == null:
		return ShipMeter.read(ship)
	if w.tick_count != _meters_tick or w.get_instance_id() != _meters_world:
		_meters_tick = w.tick_count
		_meters_world = w.get_instance_id()
		_meters.clear()
	var got: Variant = _meters.get(ship.uid)
	if got == null:
		got = ShipMeter.read(ship)
		_meters[ship.uid] = got
	return got


## The seconds the air of crew `c` lasts, -1 with no breach and with no air left.
static func air_s(c: ShipCrew) -> int:
	var holes := c.open.size()
	return int(ceil(float(c.air) / float(holes) / float(ShipCrew.TICKS_PER_S))) if holes > 0 and c.air > 0 else -1


## The seconds crew `c` lasts without air, -1 while it does not drain.
static func crew_s(c: ShipCrew) -> int:
	if c.open.is_empty() or c.air != 0 or c.alive <= 0:
		return -1
	return int(ceil(float(c.alive) * 100.0 / float(c.full * CrewData.DRAIN_PCT_PER_S)))


## The reading of `ship`, {} for none, a dead one and one that does not die by function. "kind" is "crew" or "cockpit"; "function",
## "crew", "air" and "cockpit" are whole percents (-1 where the kind has none); "holes" counts the breaches; "air_s" is the seconds
## the air lasts and "crew_s" the seconds the crew lasts without air (-1 for none); "danger" is true at WARN_PCT or less, or while
## the crew drains.
static func read(ship: Ship) -> Dictionary:
	if ship == null or not is_instance_valid(ship) or not ship.by_function or not ship.alive:
		return NONE
	var shown := ship.hull_frac() if ship.parts == null else float(meter(ship)["function"])
	var out := {"kind": "", "function": ShipMeter.pct(shown), "crew": -1, "air": -1, "cockpit": -1, "holes": 0, "air_s": -1, "crew_s": -1, "danger": false}
	var c := ship.air_crew
	if c != null:
		out.merge({"kind": "crew", "crew": ShipMeter.pct(c.share()), "air": ShipMeter.pct(float(c.air) / float(c.air_full)), "holes": c.open.size(), "air_s": air_s(c), "crew_s": crew_s(c)}, true)
		out["danger"] = int(out["crew_s"]) >= 0 or c.alive * 100 <= c.full * WARN_PCT
	elif ship.parts != null and ship.parts.cockpit >= 0:
		var i: int = ship.parts.cockpit
		var top := int((ship.parts.rows[i] as Dictionary)["hp_max"])
		out.merge({"kind": "cockpit", "cockpit": ShipMeter.pct(float(ship.parts.hp[i]) / float(top))}, true)
		out["danger"] = ship.parts.hp[i] * 100 <= top * WARN_PCT
	return out


## How many kits it takes to seal the breach that is being worked on: the work left, over the work of one kit drone (its real
## ticks) at the ship's own repair rate, rounded up.
static func kits_for(ship: Ship) -> int:
	if ship.repair == null:
		return 0
	return _kits_of(_seal_work(ship.size_class) - ship.repair.seal_work, ShipRepair.kit_work(ship))


## The work that seals one breach of a hull of size `size_class`, in the units ShipRepair counts.
static func _seal_work(size_class: int) -> int:
	return int(RepairData.SEAL_S[Rules.size_index(size_class)]) * 60 * 100


## The kit drones that do the work `left`, each the work `one`, rounded up.
static func _kits_of(left: int, one: int) -> int:
	return 0 if one <= 0 else (left + one - 1) / one


## How many kits one whole breach takes, from the fewest to the most over the hulls that have a crew, in words ("2 or 3 kits").
static func kit_range() -> String:
	var fewest := 1 << 30
	var most := 0
	for hid: String in CrewData.HULLS:
		var size := int(Ships.HULLS[hid]["size"])
		var n := _kits_of(_seal_work(size), ShipRepair._kit_ticks(Rules.size_index(size)) * RepairData.KIT_RATE_PCT)
		fewest = mini(fewest, n)
		most = maxi(most, n)
	if fewest == most:
		return "1 kit" if most == 1 else "%d kits" % most
	return "%d or %d kits" % [fewest, most]


## The hover words of the part `part` ("life_function", "life_crew", "life_air" or "life_cockpit") of `ship`.
static func hover(part: String, ship: Ship) -> String:
	match part:
		"life_function":
			return HOVER_FUNCTION
		"life_crew":
			return HOVER_CREW
		"life_cockpit":
			return HOVER_COCKPIT
	var holes := 0 if ship.air_crew == null else ship.air_crew.open.size()
	if holes == 0:
		return HOVER_NO_BREACH
	var kits := kits_for(ship)
	return HOVER_AIR % ["1 breach" if holes == 1 else "%d breaches" % holes, "1 kit" if kits == 1 else "%d kits" % kits]


## The cell under `p` for reading `r`, "" for none.
static func part_at(r: Dictionary, p: Vector2) -> String:
	if FUNCTION_RECT.has_point(p):
		return "life_function"
	if r["kind"] == "cockpit":
		return "life_cockpit" if COCKPIT_RECT.has_point(p) else ""
	if CREW_RECT.has_point(p):
		return "life_crew"
	return "life_air" if AIR_RECT.has_point(p) else ""


## `px` when `text` fits `room` pixels at that size, else one size smaller.
static func fit_px(f: Font, text: String, px: int, room: float) -> int:
	return px if f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x <= room else px - 1


## The leak marks of `ship` round `centre`, as pairs of points: three short strokes fanning out at the middle of each open section,
## between radius 26 and 29.5 (inside the widest shield arc).
static func leak_lines(ship: Ship, centre: Vector2) -> PackedVector2Array:
	var out := PackedVector2Array()
	if ship.air_crew == null or ship.armour == null:
		return out
	for sec: int in ship.air_crew.open:
		var span := ship.armour.section_span(sec)
		var mid := (span.x + span.y) * 0.5 - PI * 0.5
		for k in [-1.0, 0.0, 1.0]:
			out.append(centre + Vector2.from_angle(mid) * 26.0)
			out.append(centre + Vector2.from_angle(mid + float(k) * 0.12) * 29.5)
	return out


## May the streaks of `ship` be drawn? Only for a player who may know what is inside it (PartRings.known_to()), and never in a
## replay or for a spectator.
static func streaks_shown(ship: Ship) -> bool:
	var w := ship.world
	return w != null and w.human_role != "spectator" and not w.orders.replaying and not w.orders.replaying_ai \
			and PartRings.known_to(Game.human_team, ship)


## The streaks of venting air of `ship`, as pairs of points round its middle in world units: three at each open section while
## air is left, outward from the hull's edge. `half` is half the drawn hull's length and width, `px` the world units of one
## screen pixel, `rot` the way the nose points, `t` the match time they slide by and `still` holds them where they are.
static func streak_lines(ship: Ship, half: Vector2, px: float, rot: float, t: float, still: bool) -> PackedVector2Array:
	var out := PackedVector2Array()
	if ship.air_crew == null or ship.armour == null or ship.air_crew.air <= 0:
		return out
	for sec: int in ship.air_crew.open:
		var span := ship.armour.section_span(sec)
		var mid := (span.x + span.y) * 0.5
		for k in 3:
			var edge := Vector2.from_angle(mid + float(k - 1) * STREAK_FAN)
			# The hull's edge in this direction, taken as an ellipse.
			var rad := half.x * half.y / maxf(0.001, Vector2(half.y * edge.x, half.x * edge.y).length())
			var slid := float(k) / 3.0 if still else fposmod(t * STREAK_RATE + float(k) / 3.0, 1.0)
			var dir := edge.rotated(rot)
			var from := dir * (rad + slid * STREAK_SLIDE_PX * px)
			out.append(from)
			out.append(from + dir * STREAK_PX * px)
	return out


## Draw the top row of the readout `ci` for reading `r`: the function bar, then crew and air, or the cockpit. `boxed` puts the box
## of a fallen reading round the function bar.
static func draw_row(ci: CanvasItem, f: Font, r: Dictionary, boxed: bool) -> void:
	var frac := float(r["function"]) / 100.0
	_cell(ci, f, FUNCTION_RECT, frac, Palette.REPAIR.lerp(Palette.CINDER, clampf(1.0 - frac * 1.6, 0.0, 1.0)), "Ship function %d%%" % r["function"], 11, "")
	if boxed:
		ci.draw_rect(FUNCTION_RECT.grow(1.0), Palette.ICE, false, 2.0)
	var fill := Palette.ICE.darkened(0.5)
	if r["kind"] == "cockpit":
		_cell(ci, f, COCKPIT_RECT, float(r["cockpit"]) / 100.0, fill, "Cockpit %d%%" % r["cockpit"], 10, "sign" if r["danger"] else "")
		return
	if r["kind"] != "crew":
		return
	var drains: bool = r["crew_s"] >= 0
	_cell(ci, f, CREW_RECT, float(r["crew"]) / 100.0, fill, "Crew %d%%" % r["crew"], 10, "sign" if r["danger"] and r["crew"] <= WARN_PCT else "")
	var x := CREW_RECT.position.x + CREW_RECT.size.x * float(CrewData.REPAIR_STOP_PCT) / 100.0
	ci.draw_line(Vector2(x, CREW_RECT.position.y), Vector2(x, CREW_RECT.end.y), Palette.ICE, 1.0)
	var words: String = "Air %d%%" % r["air"]
	var lead := ""
	if drains:
		words = "%d s left" % r["crew_s"]
		lead = "sign"
	elif r["air_s"] >= 0:
		words = "Air %d s" % r["air_s"]
		lead = "leak"
	_cell(ci, f, AIR_RECT, float(r["air"]) / 100.0, Palette.MIST.darkened(0.45), words, 10, lead)


## One cell: a bar filled to `frac`, its words and, at their left, the danger sign with its frame ("sign") or the leak mark ("leak").
static func _cell(ci: CanvasItem, f: Font, rect: Rect2, frac: float, col: Color, words: String, px: int, lead: String) -> void:
	ci.draw_rect(rect, Palette.INK)
	ci.draw_rect(Rect2(rect.position, Vector2(rect.size.x * clampf(frac, 0.0, 1.0), rect.size.y)), col)
	ci.draw_rect(rect, Palette.LINE if lead != "sign" else Palette.DANGER, false, 1.0)
	var at := rect.position + Vector2(3.0, 11.0)
	if lead == "sign":
		Glyphs.danger(ci, rect.position + Vector2(7.0, 8.0), 10.0)
		at.x += SIGN_ROOM - 1.0
	elif lead == "leak":
		var from := rect.position + Vector2(3.0, 7.0)
		for dy: float in [-4.0, 0.0, 4.0]:
			ci.draw_line(from, from + Vector2(8.0, dy), Palette.ICE, 1.0, true)
		at.x += MARK_ROOM - 2.0
	var size := fit_px(f, words, px, rect.end.x - at.x - 1.0)
	ci.draw_string(f, at + Vector2(1, 1), words, HORIZONTAL_ALIGNMENT_LEFT, -1, size, Palette.VOID)
	ci.draw_string(f, at, words, HORIZONTAL_ALIGNMENT_LEFT, -1, size, Palette.ICE)
