class_name PilotTargeting
extends RefCounted
## WHAT THIS IS: the part of an AI pilot's brain (PilotAI) that decides
## WHAT to shoot, and where to stand to shoot it.
##
## HOW IT WORKS:
##   - pick_target() gives every enemy in range a score and takes the
##     lowest. The score starts as the distance (in world units), then gets
##     bonuses (lower) for juicy targets and penalties (higher) for bad
##     ones: minions about to die (last hits) and weak pilots are juicy
##     ("weak" counts hull and shields together, Unit.total_frac()),
##     turrets only count while our minions tank them, and a target with a
##     rock between it and us is 700 worse (our shots would hit the rock; a
##     small ship leaves such a target alone: its pilot would fly straight at
##     it through the rock).
##     The pilot we are shooting now gets STICK_BONUS (250) off, and stays a
##     candidate out to STICK_RANGE (1.3) times the range, so two pilots of
##     about equal value don't make us swap every think. A bomber in the
##     lane leaves small craft alone (its slow torpedoes mostly miss them,
##     and do little to them while the damage modifiers are kept): only
##     turrets, repair bays and bigger hulls count.
##   - push_target() finds a structure worth attacking with the wave (an
##     enemy turret, or the enemy mothership). Feature modules may change
##     how the turrets are scored (World.push_weight_hooks); with none, the
##     nearest one wins, as always. A small ship only takes a turret that it
##     can hit from its stand-off point (no rock between).
##   - Two feature modules reach in here when their variant is on (nothing
##     changes otherwise): EffFeature adds a weapon-aware term to every
##     score in pick_target(), and MsNosmallFeature makes small non-bomber
##     ships leave the enemy mothership alone (pick_target and push_target).
##   - prey() finds an enemy pilot worth hunting (one behind a rock scores
##     700 worse, as in pick_target(); a small ship skips it).
##   - farm_target() finds an enemy minion near our wave's front minion
##     (within FARM_RADIUS of it) to fly out to and shoot when nothing else
##     is in range. It scores minions with minion_score(), the same score
##     pick_target() uses, so a minion about to die is the best pick. It
##     leaves alone any minion within the enemy mothership's gun reach (the
##     Ion lance's reach plus MOTHERSHIP_MARGIN, from its hull), so a pilot
##     that follows a minion fight toward the enemy base stops at the edge of
##     the mothership's guns.
##   - All four pass over the one unit that PilotCombat gave up on because
##     it stayed hidden behind rocks (PilotAI.skip_id), for 6 seconds.
##   - main_reach(), engage_range() and standoff() are plain calculations
##     about our guns ("static": they need no memory, only the ship).
##
## WHO USES IT: PilotGoals (lane, jungle and home thinking) calls
## pick_target, push_target, prey and farm_target, and uses standoff and
## engage_range; PilotCombat uses main_reach. It asks PilotSenses about
## turrets, minions and odds, runs the feature modules'
## World.push_weight_hooks, and asks the asteroid field
## (AsteroidField.segment_blocked) whether a rock blocks the line to a
## candidate (pick_target, prey, farm_target). It reads how hurt a pilot is
## from Unit.total_frac() (pick_target, prey), and the Ion lance's reach from
## the weapon table (Weapons.reach) and the distance to the enemy
## mothership's hull from Mothership.hull_dist (farm_target).
##
## Words used here:
##   tanking   our minions stand in an enemy turret's range, so it shoots
##             them instead of us.
##   backdoor  while the damage modifiers are kept, turrets take only 30%
##             damage from pilots unless a minion of the pilots' team is
##             within 1,800 (TurretData.BACKDOOR_RADIUS). With the damage
##             modifiers removed there is no such damage rule, and the AI
##             still likes to push a turret with a minion wave of its own.
##   PD        point defense: small, fast automatic guns that shoot down
##             torpedoes and shred strike craft (and, while the damage
##             modifiers are kept, barely scratch big ships).

## How far from our station (world units) we go for a push target.
const PUSH_RANGE := 3500.0
## Pilot hunting by size class (small, medium, large, capital): how far we
## look for prey (SEEK), and how far from our station we'll chase it
## (LEASH), in world units. Big ships don't chase: they hold position and
## let targets come into their guns (0 = never hunt).
const SEEK := [2600.0, 2000.0, 0.0, 0.0]
## How far from our station we chase prey, per size class (world units;
## see SEEK above; 0 = never).
const LEASH := [3200.0, 2400.0, 0.0, 0.0]
## How far (world units) from our wave's front minion an enemy minion may be
## and still be worth flying out to and shooting. With nothing else in range,
## a lane pilot farms the best minion inside this circle instead of waiting
## at its station. A tuning knob: more sends the pilots further up the lane
## after minions; less keeps them closer to the front.
const FARM_RADIUS := 1500.0
## A safety margin (world units) added to the longest reach of the enemy
## mothership's guns, the Ion lance (Weapons "ms_ion", 2,600). A minion
## closer to the mothership's hull than that sum is not worth farming: the
## pilot would have to fly into the mothership's guns to shoot it. The margin
## keeps a pilot that drifts a little while it fires outside the guns too.
const MOTHERSHIP_MARGIN := 250.0
## How much better (lower score) the pilot we are shooting now counts than
## any other target: a new pilot has to beat it by this much before we
## swap. A tuning knob: more makes pilots finish duels, less makes them
## swap more.
const STICK_BONUS := 250.0
## How much worse (higher score) a target outside every main arc of a ship of the line scores than one
## inside an arc. A tuning knob: more makes the captain pick targets it can already shoot.
const ARC_PENALTY := 600.0
## The pilot we are shooting now stays a candidate out to this many times
## the search range (so a step back or a dodge doesn't end the duel). A
## tuning knob.
const STICK_RANGE := 1.3
## How much better (lower score) a drone with a full hold scores than an empty
## one, on top of the flat 200 every drone already gets; scaled by how full the
## hold is (drone_ore_pull). A tuning knob: more sends the pilots after the drones
## that hold the most ore; 0 rates every drone the same.
const DRONE_ORE_PULL := 200.0

## The pilot brain this part belongs to (we read its state and world, and
## set its lock_target). It is reached through a weak link: see `_ai_ref`.
## Speed: every use of `ai` goes through the weak link (a small lookup), so each function below looks it up once into a local, `brain`, and uses that.
var ai: PilotAI:
	get:
		return _ai_ref.get_ref() as PilotAI

## A "weak" link to the brain. The brain holds this part with a normal
## (strong) link. If the part held the brain strongly too, each would keep
## the other alive forever and Godot could never free them (a memory leak).
## A weak link points at the brain without keeping it alive.
var _ai_ref: WeakRef
## A reusable list that the spatial hash (the world's grid for finding
## nearby units fast) fills with nearby units. PilotSenses has its own, so
## asking it questions while we walk through this list is safe.
var _scratch: Array = []
## The big ship whose part this pilot is aiming at (the parts build, see part_delta()), or null.
var part_unit: Unit = null
## The number of that part in the ship's parts (-1 = none: aim at the middle).
var part_idx := -1
## The match tick (World.tick_count) until which the choice is held.
var part_until := -1


## Remember which brain we belong to.
func _init(owner: PilotAI) -> void:
	_ai_ref = weakref(owner)


## The best enemy within r of us to shoot, or null. Lower score = better.
## Last hits, weak pilots and drones (more so the more ore a drone holds,
## drone_ore_pull) are juicy; turrets only while our
## minions tank them; an enemy with a rock between it and us (a shot would
## hit the rock) scores 700 worse. The pilot we are shooting now (the
## brain's target) counts STICK_BONUS better and may be up to STICK_RANGE
## times r away; a bomber in the lane skips small craft. Also sets the
## brain's lock_target to the answer.
func pick_target(ship: Ship, r: float) -> Unit:
	var brain := ai
	var world := brain.world
	var best: Unit = null
	var best_s := INF
	# Ships with big guns for big hulls and structures (they hurt those a lot
	# while the damage modifiers are kept; this is the AI's choice either way).
	var heavy_hitter := Ships.has_role(ship.hull_id, "heavy_hitter")
	# A ship of the line (not a yard crew's) prefers targets inside its main arcs and leaves a small ship
	# across its bow to its point defence and flak.
	var line_ship := PilotCombat.is_line(ship, brain.profile)
	# Are we inside an enemy turret's range ourselves (plus 150)?
	var me_covered := brain.senses.enemy_turret_at(ship.global_position, ship.team, 150.0) != null
	# The pilot we are shooting now, if it is still a live ship: it counts
	# STICK_BONUS better and stays a candidate out to STICK_RANGE times r.
	var prev: Unit = brain.target
	if prev != null and not is_instance_valid(prev):
		prev = null
	var stick_on := prev != null and prev.kind == Unit.K_SHIP and prev.alive
	# A bomber in the lane leaves small craft alone: its torpedoes miss them 8
	# times in 10, and do only x0.35 to them while the damage modifiers are
	# kept (minions, drones, wards and small pilots).
	var bomber_lane := Ships.has_role(ship.hull_id, "torpedo") and brain.state == "lane"
	var small := ship.is_small()
	# Feature hook (eff:on): the weapon-aware target score, see EffFeature.
	var eff_on := FeatureRegistry.active_for(world, ship.team, "eff")
	var best_adj := 0.0
	for u: Unit in world.unit_hash.query(ship.global_position, r * STICK_RANGE if stick_on else r, _scratch):
		# Step 1: only live, visible enemies truly within r (the pilot we
		# stick to: within STICK_RANGE times r).
		# Neutral units (jungle monsters) only count while jungling.
		if not u.alive or u.team == ship.team:
			continue
		if u.team == Rules.NEUTRAL and brain.state != "jungle":
			continue
		# A jungler helping a lane leaves the jungle's monsters alone unless they shoot at it.
		if u.team == Rules.NEUTRAL and brain.goals.helping_lane and not _shoots_at(u, ship):
			continue
		# A target given up on (hidden behind rocks) waits 6 s.
		if brain.skip_id != 0 and u.get_instance_id() == brain.skip_id and world.time < brain.skip_until:
			continue
		if not u.visible_to(ship.team):
			continue
		var d := ship.global_position.distance_to(u.global_position)
		if d > r and not (stick_on and u == prev and d <= r * STICK_RANGE):
			continue
		if bomber_lane and u.size_class == Rules.SIZE_SMALL and u.kind != Unit.K_TURRET and u.kind != Unit.K_BAY:
			continue
		# Step 2: start from the distance, then adjust by kind.
		var s := d
		match u.kind:
			Unit.K_SHIP:
				# Pilots: +200, but up to 600 less the more damaged they are
				# (hull and shields together: the hull alone stays at 100%
				# until the shields are gone).
				s += 200.0 - (1.0 - u.total_frac()) * 600.0
				# A pilot that is overloaded or venting cannot fire back: prize it.
				if u is Ship and (u as Ship).systems_off():
					s -= float(PilotVentRules.row(brain.profile)["target_bonus"])
				# Much bigger hulls (2+ size classes up) are a poor match,
				# unless our weapons are made for them.
				if u.size_class > ship.size_class + 1 and not heavy_hitter:
					s += 500.0
				# Torpedoes are wasted on strike craft (easy to dodge, and x0.35
				# damage while the damage modifiers are kept).
				if Ships.has_role(ship.hull_id, "torpedo") and u.size_class == Rules.SIZE_SMALL:
					s += 800.0
				# Shooting a pilot under their turret makes the turret pick us.
				# Small and medium ships skip that, unless the pilot is nearly
				# dead (25% hull or less) and we are healthy (60% or more).
				if ship.size_class < Rules.SIZE_LARGE and (me_covered or brain.senses.enemy_turret_at(u.global_position, ship.team, 0.0) != null):
					if u.hull_frac() > 0.25 or ship.hull_frac() < 0.6:
						continue
				# A small ship outside every main arc is left to the point defence, the flak and the
				# other guns, unless it sits in the stern arc with no point defence on it.
				if line_ship and u.size_class == Rules.SIZE_SMALL and not PilotCombat.in_main_arc(ship, u.global_position):
					var rel := Util.wrap_angle((u.global_position - ship.global_position).angle() - ship.rotation)
					if absf(rel) <= PI / 2.0 or PilotCombat.pd_covers(ship, rel):
						continue
			Unit.K_MINION:
				# Minions: see minion_score() (a last hit scores best).
				s = minion_score(u, d, heavy_hitter)
			Unit.K_TURRET:
				# Turrets: small and medium ships only shoot ones our minions
				# tank; heavy hitters and tanked turrets score better.
				var tanked := brain.senses.minions_tanking(u as Turret, ship.team)
				if not tanked and ship.size_class < Rules.SIZE_LARGE:
					continue
				s += 300.0 - (500.0 if heavy_hitter else 0.0) - (300.0 if tanked else 0.0)
			Unit.K_POST:
				# Defense posts: small and medium ships only shoot one that no
				# untanked turret guards; heavy hitters score it better.
				if ship.size_class < Rules.SIZE_LARGE and not brain.senses.post_safe(u, ship.team, false):
					continue
				s += 300.0 - (500.0 if heavy_hitter else 0.0)
			Unit.K_MINING_DRONE:
				s -= 200.0
				# A fuller hold is worth more to shoot (the hold is shown to anyone
				# who looks at the drone).
				if Rules.drone_ore_steal():
					s -= drone_ore_pull((u as MiningDrone).cargo, (u as MiningDrone).capacity)
			Unit.K_WARD:
				s -= 100.0
			Unit.K_REPAIR_DRONE:
				s += 100.0
			Unit.K_MONSTER, Unit.K_SNUB:
				s += 100.0
		# Feature hook (eff:on): prefer targets our main gun hurts most.
		var adj := 0.0
		if eff_on:
			adj = EffFeature.adjust(ship, u)
			s += adj
		# A ship of the line scores a target outside every main arc ARC_PENALTY worse.
		if line_ship and not PilotCombat.in_main_arc(ship, u.global_position):
			s += ARC_PENALTY
		# The pilot we are shooting now counts STICK_BONUS better.
		if stick_on and u == prev:
			s -= STICK_BONUS
		# Step 3: keep the lowest score so far. A candidate that would win
		# gets 700 added if a rock blocks the line to it (checked only then,
		# to save the cost); it may lose its lead because of that. A small
		# ship leaves such a candidate alone altogether: its pilot would fly
		# straight at it, into the rock wall between them.
		if s < best_s:
			if world.asteroids.segment_blocked(ship.global_position, u.global_position):
				if small:
					continue
				s += 700.0
				if s >= best_s:
					continue
			best_s = s
			best = u
			best_adj = adj
	# Step 4: the enemy mothership, once we are in range (80% of r from its
	# hull) and in our sight (TeamState.ms_in_sight). It isn't in the spatial hash, so it is checked on its own. Big
	# ships and bombers want it much more (+100 instead of +900).
	var ems := world.mothership(1 - ship.team)
	# (ms:nosmall: small non-bomber ships leave the mothership alone.)
	# (Not while it is the unit we have just given up: PilotAI.skip_id; and only while our team sees it: TeamState.ms_in_sight.)
	if ems != null and ems.alive and world.teams[ship.team].ms_in_sight(ems) and not (brain.skip_id != 0 and ems.get_instance_id() == brain.skip_id and world.time < brain.skip_until) and ems.hull_dist(ship.global_position) < r * 0.8 and not (FeatureRegistry.active_for(world, ship.team, "ms") and MsNosmallFeature.skips(ship)):
		var s2 := ems.hull_dist(ship.global_position) + (100.0 if ship.size_class >= Rules.SIZE_LARGE or Ships.has_role(ship.hull_id, "siege") else 900.0)
		if s2 < best_s:
			best = ems
			best_adj = 0.0
	# eff:on: count the picks where the weapon-aware term moved the score a lot.
	if eff_on and best != null and absf(best_adj) >= EffFeature.MATERIAL:
		Game.count_usage("eff_picks")
	brain.lock_target = best
	return best


## How much better (lower score) a drone holding `cargo` ore in a hold of `capacity`
## scores in pick_target(): 0 for an empty hold (or less), DRONE_ORE_PULL for a full
## one, in proportion between, and never more than DRONE_ORE_PULL.
static func drone_ore_pull(cargo: float, capacity: float) -> float:
	if cargo <= 0.0:
		return 0.0
	return DRONE_ORE_PULL * clampf(cargo / maxf(capacity, 1.0), 0.0, 1.0)


## Where to aim on `target` instead of its middle: the offset (world units, from the target's middle) of the part a
## strike craft pilot should shoot at, or Vector2.ZERO to aim at the middle as before. Only a small ship aiming at a
## big ship that has parts gets one (not the small ships' parts; the capital AI keeps its aim at the unit). The choice is made by PartAim and held
## for PartAim.HOLD_TICKS ticks, so the aim does not flicker; an offline part is dropped at once.
func part_delta(ship: Ship, target: Unit) -> Vector2:
	if target == null or target.parts == null or not target.parts.big or not ship.is_small() or not target.alive:
		return Vector2.ZERO
	var world := ai.world
	var parts: ShipSystems = target.parts
	var now := world.tick_count
	if part_unit != target or now >= part_until or parts.is_offline(part_idx):
		_pick_part(ship, target, parts, now)
	if part_unit != target or part_idx < 0:
		return Vector2.ZERO
	var off: Vector2 = (parts.rows[part_idx] as Dictionary)["off"]
	return off.rotated(target.rotation)


## Score the parts of `target` for pilot `ship` (PartAim) and keep the best one for PartAim.HOLD_TICKS ticks.
func _pick_part(ship: Ship, target: Unit, parts: ShipSystems, now: int) -> void:
	var main: WeaponMount = ship.mounts[0] if not ship.mounts.is_empty() else null
	var strength := 0.0
	var pierces := false
	if main != null:
		var d: Dictionary = main.def
		# The strength against armour: a weapon's own "strength" (the Lance's bolt), else its
		# damage, else half its damage a second (a stream beam).
		if d.has("strength"):
			strength = float(d["strength"])
		elif d.has("dmg"):
			strength = float(d["dmg"])
		else:
			strength = float(d.get("dps", 0.0)) * 0.5
		pierces = int(d.get("pierce", 0)) >= 100
	var away := target.global_position - ship.global_position
	var leaving := away.length() > 1.0 and target.velocity.dot(away.normalized()) > PartAim.LEAVING_SPEED
	var last := part_idx if part_unit == target else -1
	var cands: Array = []
	for i in parts.count():
		var row: Dictionary = parts.rows[i]
		var off: Vector2 = row["off"]
		var wp := target.global_position + off.rotated(target.rotation)
		var sec := int(row["sec"])
		var a_eff := 0.0
		if target.armour != null and sec >= 0 and target.armour.a_max[sec] > 0:
			a_eff = float(target.armour.armour_value) * float(target.armour.a_hp[sec]) / float(target.armour.a_max[sec])
		var zone := ShipParts.zone_of(off, target.spine_len, target.spine_off)
		var up := target.shields != null and target.shields.max_total > 0.0 and target.shields.values[zone] > 0.0
		cands.append({"id": i, "cls": int(row["cls"]), "offline": parts.is_offline(i), "exposed": bool(row["exposed"]),
			"shield_up": up, "a_eff": a_eff, "friends": parts.friends_on(i, ship.team, ship.uid, now),
			"dist": ship.global_position.distance_to(wp)})
	var k := PartAim.choose(cands, leaving, Ships.has_role(ship.hull_id, "torpedo"), strength, pierces, last)
	part_unit = target
	part_idx = int((cands[k] as Dictionary)["id"]) if k >= 0 else -1
	part_until = now + PartAim.HOLD_TICKS
	if part_idx >= 0:
		parts.mark_aim(ship.uid, ship.team, part_idx, part_until)


## A structure our team can see that is worth attacking now (DESIGN A9: push the wave into turrets),
## or null. Either the nearest enemy turret within PUSH_RANGE of our
## station whose backdoor protection is off (our minions are within 1,440
## of it; the AI wants this whether or not the damage modifiers are kept) and
## which our minions are tanking (big ships only need the minions near a PD
## turret, which can't hurt them much while the damage modifiers are kept);
## or else the nearest enemy defense post within PUSH_RANGE of our station
## with our minions near it and no untanked turret guarding it
## (PilotSenses.post_safe); or else the enemy
## mothership when its hull is within 5,000 of our station and we are a big
## ship, a bomber, or 3+ of our minions are at its hull. (With ms:nosmall,
## which the standard rules set, the third case never applies: a small ship
## that is not a bomber does not get the mothership, whatever the minions do.)
## Feature hook: when World.push_weight_hooks has functions in it, each
## turret that passes the tests gets a score (its distance, changed by
## every hook in turn; lower = better, INF = never) and the lowest score
## wins instead of the nearest. With no hooks this is today's choice.
func push_target(ship: Ship, station: Vector2) -> Unit:
	var brain := ai
	var world := brain.world
	# Not when hurt (below 45% hull), and not in a scout or logistics ship.
	if ship.hull_frac() < 0.45 or Ships.has_role(ship.hull_id, "no_hunt"):
		return null
	# Nor with under half its guns (HurtRule): it starts nothing. The assault on the mothership still counts.
	if HurtRule.minds(ship) and HurtRule.weak(ship):
		return null
	# Feature hooks that re-score the turrets (usually none).
	var hooks := world.push_weight_hooks
	var weighted := not hooks.is_empty()
	# Step 1: the nearest (or, with hooks, the best-scored) enemy turret
	# that passes every test. `bd` is the best score so far: without hooks
	# the distance, starting at PUSH_RANGE so farther turrets are skipped
	# before the costlier tests.
	var best: Unit = null
	var bd := INF if weighted else PUSH_RANGE
	for t: Turret in world.turrets:
		if not t.alive or t.team == ship.team or t.team == Rules.NEUTRAL or not t.is_built() or not t.visible_to(ship.team):
			continue
		if brain.skip_id != 0 and t.get_instance_id() == brain.skip_id and world.time < brain.skip_until:
			continue
		var d := station.distance_to(t.global_position)
		if d > (PUSH_RANGE if weighted else bd):
			continue
		if not brain.senses.minions_near(t.global_position, ship.team, TurretData.BACKDOOR_RADIUS * 0.8):
			continue
		var big_vs_pd := ship.size_class >= Rules.SIZE_LARGE and t.ttype == "pd"
		if not big_vs_pd and not brain.senses.minions_tanking(t, ship.team):
			continue
		# A small ship (a bomber) has to be able to hit the turret from its
		# stand-off point: not one with a rock between that spot and the turret.
		if ship.is_small() and world.asteroids.segment_blocked(standoff(ship, t, station), t.global_position):
			continue
		# Its score: the distance, or with hooks what they make of it (a
		# score of INF means "never this one").
		var s := d
		if weighted:
			s = _hooked_score(hooks, ship, t, d)
			if s == INF or s > bd:
				continue
		bd = s
		best = t
	if best != null:
		return best
	# Step 1b: no turret: the nearest enemy defense post that our minions are
	# near and no untanked turret guards (an unarmed post needs no tanking
	# itself: its guard does).
	var post: Unit = null
	var post_d := PUSH_RANGE
	for p: DefensePost in world.posts:
		if not p.alive or p.team == ship.team or not p.visible_to(ship.team):
			continue
		if brain.skip_id != 0 and p.get_instance_id() == brain.skip_id and world.time < brain.skip_until:
			continue
		var pd := station.distance_to(p.global_position)
		if pd > post_d:
			continue
		if not brain.senses.minions_near(p.global_position, ship.team, TurretData.BACKDOOR_RADIUS * 0.8):
			continue
		if not brain.senses.post_safe(p, ship.team, ship.size_class >= Rules.SIZE_LARGE):
			continue
		post_d = pd
		post = p
	if post != null:
		return post
	# Step 2: no turret or post: the enemy mothership, if it is close enough.
	var ems := world.mothership(1 - ship.team)
	if ems != null and brain.skip_id != 0 and ems.get_instance_id() == brain.skip_id and world.time < brain.skip_until:
		return null
	if ems != null and ems.alive and ems.visible_to(ship.team) and ems.hull_dist(station) < PUSH_RANGE + 1500.0:
		if not ship.is_small() or Ships.has_role(ship.hull_id, "siege") or brain.senses.minions_at_hull(ems, ship.team, 2500.0) >= 3:
			# (ms:nosmall: a small non-bomber ship never pushes the mothership.)
			if FeatureRegistry.active_for(world, ship.team, "ms") and MsNosmallFeature.skips(ship):
				return null
			return ems
	return null


## Feature hook helper for push_target(): run turret `t`'s `score` (its
## distance from our station, in world units) through every function in
## `hooks` (World.push_weight_hooks), in order, each getting the last one's
## answer. Returns the final score (lower = better; INF = never pick it).
func _hooked_score(hooks: Array[Callable], ship: Ship, t: Unit, score: float) -> float:
	var s := score
	for f: Callable in hooks:
		s = float(f.call(ship, t, s))
	return s


## An enemy pilot worth hunting, or null: visible, within SEEK of us and
## LEASH of our station, not sheltering under an enemy turret, and not in a
## fight we'd lose. Lower score = better: nearer, and more damaged, and 700
## worse when a rock is between it and us.
func prey(ship: Ship, station: Vector2) -> Unit:
	var brain := ai
	# Step 1: only small and medium ships hunt, with at least half their
	# hull, and never in a scout or logistics ship.
	var si := Rules.size_index(ship.size_class)
	var seek: float = SEEK[si]
	if seek <= 0.0 or ship.hull_frac() < 0.5 or Ships.has_role(ship.hull_id, "no_hunt"):
		return null
	var leash: float = LEASH[si]
	var best: Unit = null
	var best_s := INF
	# (World.ship_hash: only the pilot ships, in unit_hash's order; F311.)
	for u: Unit in brain.world.ship_hash.query(ship.global_position, seek, _scratch):
		# Step 2: live, visible enemy pilot ships only.
		if u.kind != Unit.K_SHIP or not u.alive or u.team == ship.team or u.team == Rules.NEUTRAL:
			continue
		if not u.visible_to(ship.team):
			continue
		if brain.skip_id != 0 and u.get_instance_id() == brain.skip_id and brain.world.time < brain.skip_until:
			continue
		# Step 3: close to us, close to our station, not under a turret
		# (with 200 to spare).
		var d := ship.global_position.distance_to(u.global_position)
		if d > seek or u.global_position.distance_to(station) > leash:
			continue
		if brain.senses.enemy_turret_at(u.global_position, ship.team, 200.0) != null:
			continue
		# Step 4: score: distance, minus up to 800 the more damaged it is
		# (hull and shields together).
		var s := d - (1.0 - u.total_frac()) * 800.0
		# Match-ups: bombers hunt big hulls; everyone else avoids frigates
		# and capitals unless they're nearly dead (30% hull or less), since
		# flak shreds strike craft.
		if Ships.has_role(ship.hull_id, "torpedo"):
			if u.size_class == Rules.SIZE_SMALL:
				continue
			s -= 400.0
		elif u.size_class >= Rules.SIZE_LARGE and u.hull_frac() > 0.3:
			continue
		# Step 5: skip fights where the odds there (with us joining) are
		# worse than -1.
		if brain.senses.odds_at(u.global_position, ship) < -1:
			continue
		# A pilot behind a rock scores 700 worse (checked only for a
		# candidate that would otherwise win); a small ship does not hunt one
		# at all, it would fly straight at it through the rock.
		if s < best_s and brain.world.asteroids.segment_blocked(ship.global_position, u.global_position):
			if ship.is_small():
				continue
			s += 700.0
		if s < best_s:
			best_s = s
			best = u
	return best


## An enemy minion worth flying out to and shooting, or null: a live minion
## we can see within FARM_RADIUS of `front` (our wave's front minion). Not
## one within the enemy mothership's gun reach (the Ion lance's reach plus
## MOTHERSHIP_MARGIN, measured from its hull), not one under an enemy turret
## that our minions are not tanking, not one a rock hides, and not one where
## the odds are against us (a fight with enemy pilots there would be a bad
## one). A hurt ship (under half hull), a scout and a logistics ship stay out
## of it, and a bomber leaves small minions alone, as in pick_target(). Lower
## score = better: minion_score() from the ship's own position, so a minion
## about to die wins.
func farm_target(ship: Ship, front: Minion) -> Unit:
	var brain := ai
	var world := brain.world
	if ship.hull_frac() < 0.5 or Ships.has_role(ship.hull_id, "no_hunt") or (HurtRule.minds(ship) and HurtRule.weak(ship)):
		return null
	var heavy_hitter := Ships.has_role(ship.hull_id, "heavy_hitter")
	# The enemy mothership's reach: no minion closer to its hull (where the team knows it) than this is farmed.
	var ems := world.mothership(1 - ship.team)
	var ts := world.teams[ship.team]
	var ms_reach := Weapons.reach(Weapons.get_def("ms_ion")) + MOTHERSHIP_MARGIN
	var best: Unit = null
	var best_s := INF
	for m: Minion in world.minions:
		# Step 1: a live enemy minion we can see, close to our front minion.
		if m.team == ship.team or not m.alive or not m.visible_to(ship.team):
			continue
		if m.global_position.distance_to(front.global_position) > FARM_RADIUS:
			continue
		if brain.skip_id != 0 and m.get_instance_id() == brain.skip_id and world.time < brain.skip_until:
			continue
		if Ships.has_role(ship.hull_id, "torpedo") and m.size_class == Rules.SIZE_SMALL:
			continue
		# Step 2: not within the enemy mothership's guns.
		if ems != null and ems.alive and ts.known_ems_hull_dist(m.global_position) < ms_reach:
			continue
		# Step 3: not under an enemy turret, unless our minions tank it (the
		# same 250 margin as the station's keep-out in PilotGoals.think_lane).
		var cover := brain.senses.enemy_turret_at(m.global_position, ship.team, 250.0)
		if cover != null and not brain.senses.minions_tanking(cover, ship.team):
			continue
		# Step 4: score it. A candidate that would win gets 700 added if a rock
		# blocks the line to it, and is dropped if the odds there are worse
		# than -1 (the same test as prey()); both are checked only then, to
		# save the cost.
		var s := minion_score(m, ship.global_position.distance_to(m.global_position), heavy_hitter)
		if s < best_s:
			if world.asteroids.segment_blocked(ship.global_position, m.global_position):
				s += 700.0
				if s >= best_s:
					continue
			if brain.senses.odds_at(m.global_position, ship) < -1:
				continue
			best_s = s
			best = m
	return best


## The score pick_target() and farm_target() give an enemy minion `u` that is
## `d` world units from us (lower = better): its distance plus 250; a last
## hit, a minion with less than two of our volleys of hull and shield left
## (a volley is about 30), 700 better; and, for a heavy hitter, the bigger
## minions (medium size and up, such as the Patrol Leaders) 300 better.
static func minion_score(u: Unit, d: float, heavy_hitter: bool) -> float:
	var s := d + 250.0
	if u.hull + u.shield_total() < 30.0 * 2.0:
		s -= 700.0
	if heavy_hitter and u.size_class >= Rules.SIZE_MEDIUM:
		s -= 300.0
	return s


## How far our main guns reach (world units): the longest reach of our
## aimed guns (fixed and turret mounts), times our range bonus. Automatic
## guns (flak and point defense, which pick their own targets) don't count.
## 600 if we have no aimed gun.
static func main_reach(ship: Ship) -> float:
	var r := 0.0
	for m in ship.mounts:
		if m.mount_type != WeaponMount.AUTO:
			r = maxf(r, m.reach * ship.range_mult)
	return r if r > 0.0 else 600.0


## How far around us we look for targets: 1.25 times our main reach, but at
## least 900 world units.
static func engage_range(ship: Ship) -> float:
	return maxf(900.0, main_reach(ship) * 1.25)


## Where to fly to attack `t`: inside our weapon reach, on the side of it
## facing our station. Medium and bigger ships stand at 80% of their reach
## from its edge, small ships at 60%. For a mothership we measure from the
## closest point on its spine (the line from bow to stern) plus half its
## width.
static func standoff(ship: Ship, t: Unit, station: Vector2) -> Vector2:
	var reach := main_reach(ship)
	var tp := t.global_position
	var pad := t.radius
	if t is Mothership:
		var ms := t as Mothership
		var f := Vector2.from_angle(ms.rotation) * ms.half_len
		tp = Util.closest_on_segment(station, ms.global_position + f, ms.global_position - f)
		pad = ms.beam * 0.5
	# The direction from the target toward our station (or toward us, if
	# the station is right on top of it).
	var dir := (station - tp).normalized()
	if dir == Vector2.ZERO:
		dir = (ship.global_position - tp).normalized()
	return tp + dir * (reach * (0.8 if ship.size_class >= Rules.SIZE_MEDIUM else 0.6) + pad)


## Is the neutral unit `u` shooting at `ship`: a camp whose target it is, or a fighter of such a camp?
static func _shoots_at(u: Unit, ship: Ship) -> bool:
	if u is Derelict:
		return (u as Derelict).target == ship
	if u is SnubFighter:
		var c := (u as SnubFighter).carrier
		return c != null and is_instance_valid(c) and c.target == ship
	return false
