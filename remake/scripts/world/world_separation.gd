class_name WorldSeparation
extends RefCounted
## WHAT THIS IS: gentle shoves that stop units from sitting inside each
## other: pilot ships push apart from pilot ships, and minions from
## minions.
##
## HOW IT WORKS:
##   - Pilot ships, every tick: when two ships overlap (their centres are
##     closer than their two radii added together), both are moved apart
##     until they just touch. The bigger ship moves less: each ship's
##     "weight" is its radius x radius. If they are flying into each
##     other, half of that closing speed is taken away too (a soft bump).
##   - Minions, 20 times a second: a minion closer to another minion than
##     their two radii plus 10 world units moves itself away by half of
##     the overlap (the other minion moves on its own turn).
##
## WHO USES IT: World makes one (World.separation) and calls separate()
## every tick, after all units have moved and before the projectiles. The
## ships are searched in World.ship_hash, the minions in World.unit_hash.

## The narrow search is tried only when its width is under this; else today's search is made at once.
const NARROW_BELOW := 150.0

## The world whose ships and minions we push.
var world: World
## Seconds until the next minion push (counts down every tick).
var minion_t := 0.0
## A reusable list the spatial hash fills with nearby units.
var scratch: Array = []


## Remember the world. World makes this part once.
func _init(w: World) -> void:
	world = w


## Light shoves between overlapping pilot ships (every tick), and between
## minions (every 1/20 s). `dt` is the tick's length in seconds.
## In the minions' loop a unit that died since the hash was filled may be freed but still stand in it, so each entry is checked before it is read.
func separate(dt: float) -> void:
	# Speed: a ship that overlaps nothing is found out with a narrow search. World.ship_hash files each ship where it
	# stood before this tick moved it, and the shoves move ships again, so an overlapping ship is filed no farther off
	# than the two radii (the other's at most `big`) plus `moved`: how far any ship stands from where it was filed,
	# raised by every shove. Never wider than BODY_UNIT_RADIUS, which is also what a ship launched after the filing
	# gives.
	var big := 0.0
	var moved := 0.0
	for k in world.ships:
		big = maxf(big, k.radius)
		moved = maxf(moved, k.global_position.distance_to(k.filed_at))
	var full := Projectiles.BODY_UNIT_RADIUS
	var wide := minf(full, big + moved + 1.0)
	for a in world.ships:
		if not a.alive:
			continue
		# Each pair is handled once: only by the ship with the lower id. The search
		# adds the widest body there may be, so a big ship that overlaps `a` is found
		# even though its centre is far away. World.ship_hash holds only the pilot
		# ships, in unit_hash's order, so this finds the same ships in the same
		# order as a unit_hash search would (F311: speed, same answer).
		# Speed (F311): with a full fleet at its rally a search finds a hundred
		# ships, so `a`'s id, radius and position are read once into locals (the
		# position again after each push that moves it), and the id test, the
		# cheapest, comes first. The tests and the sums are the same as before.
		var auid := a.uid
		var ar := a.radius
		var pa := a.global_position
		# The narrow search only answers "does anything overlap this ship now?". If nothing does, nothing is pushed
		# and `a` does not move. If something does, the full search is made before anything moves and the loop below
		# works through it: a shove moves `a`, and the same list may then hold a ship it has come to overlap.
		if wide < minf(full, NARROW_BELOW):
			var touching := false
			for k: Ship in world.ship_hash.query(pa, ar + wide, scratch):
				if k.uid <= auid or not k.alive:
					continue
				var gap := pa.distance_to(k.global_position)
				if gap < ar + k.radius and gap >= 0.001:
					touching = true
					break
			if not touching:
				continue
		for b: Ship in world.ship_hash.query(pa, ar + full, scratch):
			if b.uid <= auid or not b.alive:
				continue
			# Overlapping? (Skip exact same spots: no direction to push.)
			var pb := b.global_position
			var d := pa.distance_to(pb)
			var min_d := ar + b.radius
			if d >= min_d or d < 0.001:
				continue
			# Push both apart along the line between them, split by weight:
			# `n` is that direction, `pen` how deep they overlap.
			var n := (pb - pa) / d
			var ma := ar * ar
			var mb := b.radius * b.radius
			var pen := min_d - d
			a.global_position -= n * pen * mb / (ma + mb)
			b.global_position += n * pen * ma / (ma + mb)
			# If they are closing in, take away half the closing speed.
			var rel := (b.velocity - a.velocity).dot(n)
			if rel < 0.0:
				a.velocity += n * rel * 0.5 * mb / (ma + mb)
				b.velocity -= n * rel * 0.5 * ma / (ma + mb)
			pa = a.global_position
			# The two ships moved `pen` between them.
			moved += pen
			wide = minf(full, big + moved + 1.0)
	# Minions: only every 1/20 s.
	minion_t -= dt
	if minion_t > 0.0:
		return
	minion_t = 1.0 / 20.0
	for a in world.minions:
		if not a.alive:
			continue
		# Speed: `a`'s place and radius are read once (the place again after each push that moves it).
		var pa := a.global_position
		var ar := a.radius
		for mini_v: Variant in world.unit_hash.query(pa, ar * 2.0 + 40.0, scratch):
			if mini_v == null or not is_instance_valid(mini_v):
				continue
			var b := mini_v as Unit
			if b == a or not b.alive or b.kind != Unit.K_MINION:
				continue
			# Closer than both radii plus 10? Step back by half the overlap.
			var pb := b.global_position
			var d := pa.distance_to(pb)
			var min_d := ar + b.radius + 10.0
			if d >= min_d or d < 0.001:
				continue
			a.global_position -= (pb - pa) / d * (min_d - d) * 0.5
			pa = a.global_position
