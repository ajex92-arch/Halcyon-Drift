class_name ShipCrew
extends RefCounted
## WHAT THIS IS: the crew and the air of one ship (corvettes and larger, made only with damage_model "on"), and its
## breaches: armour sections with no armour left, through which air leaves and crew die.
## HOW IT WORKS: whole numbers only, no random numbers, no match clock. Crew is counted in thousandths of a person. Air is
## counted in ticks (60 a second): one breach takes one a tick, so two empty it twice as fast. A breach takes some crew as
## it opens for the first time; a hit into it takes more; once the air is gone the crew drains, shared over the open
## breaches, the left-over thousandths in turn. The crew comes back by docking (the next launch makes a new ship). For
## later builds: seal() closes a breach (a section it leaves black opens again at the next hit), set_alive() puts a crew
## aboard, opener and lost_by say which pilot is owed how much, zero_tick says when the meter first read 0, can_repair()
## is the repair stop.
## WHO USES IT: Ship makes and ticks it; Unit.take_hit() tells it of breaches and hits; ShipStats and Ship read
## work_factor(); ShipMeter reads share().

## Ticks in one second.
const TICKS_PER_S := 60

## The full crew, in thousandths of a person.
var full := 0
## The healthy crew now, in thousandths of a person.
var alive := 0
## The air left, in ticks of one breach.
var air := 0
## The air when full, in the same ticks.
var air_full := 0
## Percent of the hull's share of the crew that a hit through a breach kills (CrewData.HULLS).
var hit_pct := 100
## The open breaches: armour section numbers, in the order they opened.
var open := PackedInt32Array()
## For each section ever breached: the uid of the pilot who opened it last (-1 for none). A section with a key here has
## had its at-once loss.
var opener_uid := {}
## For each pilot who has opened a breach, by uid: their profile, and the crew (thousandths) lost through the breaches
## while they held them. Opening a section again moves nothing already counted.
var opener := {}
## The crew (thousandths) lost through each pilot's breaches, by uid (see opener).
var lost_by := {}
## The attackers' uids in the order each first opened a breach (ties in what they are owed go to the earlier one).
var opened := PackedInt32Array()
## For each of them, by uid: the size of their ship when they opened a breach.
var opener_size := {}
## The drain not yet a whole thousandth of a person.
var drain_acc := 0
## Which open breach takes the next left-over thousandth of the drain.
var turn := 0
## The drain loop's iterations so far (the cost count).
var steps := 0
## The match tick on which the ship's function meter first read 0, or -1.
var zero_tick := -1
## The crew the last zero check saw (-1 before the first).
var checked := -1
## The work step (0..CrewData.WORK_STEPS), rounded up from the crew share.
var step := CrewData.WORK_STEPS
## True when the work step changed (the ship works its numbers out again, and clears it).
var dirty := false


## The crew of a hull `hid`, full and with all its air, or null for a hull that has none.
static func make(hid: String) -> ShipCrew:
	if not CrewData.HULLS.has(hid):
		return null
	var c := ShipCrew.new()
	var row: Array = CrewData.HULLS[hid]
	c.full = int(row[0]) * 1000
	c.alive = c.full
	c.air_full = int(row[1]) * TICKS_PER_S
	c.air = c.air_full
	c.hit_pct = int(row[2])
	return c


## True when section `sec` is an open breach.
func is_open(sec: int) -> bool:
	return open.has(sec)


## Section `sec` has just been opened by the attacker `uid` (`profile` may be null): its last armour is gone, or it was
## sealed and is hit again.
func open_breach(sec: int, uid: int, profile: RefCounted, size: int = Rules.SIZE_SMALL) -> void:
	if sec < 0 or open.has(sec):
		return
	open.append(sec)
	var first := not opener_uid.has(sec)
	opener_uid[sec] = uid
	opener[uid] = profile
	opener_size[uid] = size
	if not lost_by.has(uid):
		lost_by[uid] = 0
		opened.append(uid)
	if first:
		_take(sec, full * CrewData.BREACH_LOSS_PCT / 100)


## A hit of `hull_dmg` hull points got through the open breach `sec` of a hull of `hull_max` points.
func hit_inside(sec: int, hull_dmg: float, hull_max: float) -> void:
	var units := int(hull_dmg * 256.0)
	var top := int(hull_max * 256.0)
	if not open.has(sec) or hull_dmg <= 0.0 or top <= 0:
		return
	# No hit rounds away: the smallest one takes a thousandth of a person.
	_take(sec, maxi(1, full * maxi(1, units) * hit_pct / (top * 100)))


## Close the breach of section `sec`: no more air or crew through it (field repair, a later build).
func seal(sec: int) -> void:
	var at := open.find(sec)
	if at >= 0:
		open.remove_at(at)


## One tick: the air leaks; with none left the crew drains. A constant number of steps for each open breach.
func tick() -> void:
	var n := open.size()
	if n == 0:
		return
	if air > 0:
		air = maxi(0, air - n)
		return
	if alive <= 0:
		return
	drain_acc += full * CrewData.DRAIN_PCT_PER_S
	var take := drain_acc / (100 * TICKS_PER_S)
	drain_acc -= take * 100 * TICKS_PER_S
	take = mini(take, alive)  # capped before it is shared, so every breach gets its part of what is left
	var rem := take % n
	var first := turn % n
	for k in n:
		steps += 1
		_take(open[k], take / n + (1 if (k - first + n) % n < rem else 0))
	turn = first + rem


## Write the tick `tick_now` the first time the ship's function meter reads 0: no crew, or every part out and every
## armour section black. Called after a hit and, by the drain, once the crew is gone; the same crew again does nothing.
func note_zero(parts: ShipSystems, armour: ArmourSections, tick_now: int) -> void:
	if zero_tick >= 0 or alive == checked:
		return
	checked = alive
	if alive > 0:
		if parts == null or armour == null:
			return
		for i in armour.count:
			if not armour.is_black(i):
				return
		for i in parts.count():
			if parts.state(i) != ShipSystems.OFF:
				return
	zero_tick = tick_now


## Put `milli` thousandths of a person aboard (never more than the full crew, never under none).
func set_alive(milli: int) -> void:
	alive = clampi(milli, 0, full)
	var s := (alive * CrewData.WORK_STEPS + full - 1) / full
	if s != step:
		step = s
		dirty = true


## Take up to `milli` thousandths of a person, credited to the opener of breach `sec`.
func _take(sec: int, milli: int) -> void:
	var n := mini(milli, alive)
	if n <= 0:
		return
	var uid: int = opener_uid[sec]
	lost_by[uid] = int(lost_by[uid]) + n
	set_alive(alive - n)


## The healthy crew share, 0..1.
func share() -> float:
	return float(alive) / float(full)


## The share of full work the guns, the thrust and the turning do (exactly 1.0 at the top work step).
func work_factor() -> float:
	if step >= CrewData.WORK_STEPS:
		return 1.0
	return CrewData.WORK_FLOOR + (1.0 - CrewData.WORK_FLOOR) * float(step) / float(CrewData.WORK_STEPS)


## May this crew repair its own ship? Not used until field repair.
func can_repair() -> bool:
	return alive * 100 >= full * CrewData.REPAIR_STOP_PCT
