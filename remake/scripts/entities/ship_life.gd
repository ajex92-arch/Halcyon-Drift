class_name ShipLife
extends RefCounted
## WHAT THIS IS: who is owed for the crew a pilot ship lost through its breaches, and the note of a slow death (the
## drain took the last of the crew, no hit did). Only with the rule variant damage_model "on".
## HOW IT WORKS: it reads the ship's ShipCrew (whole thousandths of a person, the breaches' openers in the order they
## first opened one). One pilot's ships are added together; a turret, a minion or a bought ship stands on its own, by
## its own uid. A pilot who is no longer in the match is left out. It writes nothing, so it may be asked at any moment.
## WHO USES IT: Ship (the slow death), Economy (the helpers' list) and the checks.


## Who is owed for `ship`: {"pilots": {PilotProfile: share of all the crew lost}, "first": PilotProfile or null,
## "uid": int, "size": int}. "pilots" holds enemy pilots with at least the assist share. "first" is the source that cost
## the most crew, the one that opened a breach first among equals; it is null when that is no enemy pilot. "uid" and
## "size" are that source's uid and ship size (-1 and small for none).
static func credit(ship: Ship) -> Dictionary:
	var out := {"pilots": {}, "first": null, "uid": -1, "size": Rules.SIZE_SMALL}
	var crew := ship.air_crew
	if crew == null or ship.world == null:
		return out
	# One entry per source, in the order its first breach opened: [thousandths lost, pilot or null, uid].
	var entries: Array = []
	var at := {}
	var total := 0
	for uid: int in crew.opened:
		var lost := int(crew.lost_by.get(uid, 0))
		total += lost
		var p := crew.opener.get(uid) as PilotProfile
		if p != null and p.is_crew:
			p = null  # a bought ship's crew is no pilot: it stands on its own, as a turret does
		elif p != null and not ship.world.profiles.has(p):
			continue  # this pilot has left the match
		if p != null and at.has(p):
			(entries[at[p]] as Array)[0] += lost
			continue
		if p != null:
			at[p] = entries.size()
		entries.append([lost, p, uid])
	if total <= 0:
		return out
	var top: Array = []
	for e: Array in entries:
		if top.is_empty() or int(e[0]) > int(top[0]):
			top = e
	if not top.is_empty():
		var first := top[1] as PilotProfile
		out["first"] = first if first != null and first.team != ship.team else null
		out["uid"] = int(top[2])
		out["size"] = int(crew.opener_size.get(int(top[2]), Rules.SIZE_SMALL))
	var least := float(Rules.tune("assist_min_fraction", Rules.ASSIST_MIN_FRACTION))
	for e: Array in entries:
		var p := e[1] as PilotProfile
		var share := float(int(e[0])) / float(total)
		if p != null and p.team != ship.team and share >= least:
			(out["pilots"] as Dictionary)[p] = share
	return out


## The note of `ship`'s slow death: DamageInfo.slow, no attacking unit, and as its killer the pilot whose breaches cost
## the most crew (none when a turret, a minion or a bought ship cost more).
static func slow_note(ship: Ship) -> DamageInfo:
	var got := credit(ship)
	var d := DamageInfo.new()
	d.slow = true
	d.kind = Rules.W_PURE
	d.from_pos = ship.global_position
	d.source_size = int(got["size"])
	var first := got["first"] as PilotProfile
	if first != null:
		d.source_profile = first
		d.source_uid = int(got["uid"])
		d.source_team = first.team
		d.source_is_pilot = true
	return d
