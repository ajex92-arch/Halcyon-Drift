class_name Unit
extends CharacterBody2D
## WHAT THIS IS: the shared starting point (the "base class") of every thing
## in the game that can fight, be shot or be destroyed: pilot ships, minions,
## mining and repair drones, wards, turrets, repair bays, the motherships,
## derelict camps (the neutral "jungle monsters") and their snub fighters.
## Each of those is its own script that says "extends Unit": it gets
## everything written here for free and adds its own behaviour on top.
##
## HOW IT WORKS:
##   - Birth: World makes a unit in three steps. World._attach() gives it an
##     id number (`uid`), tells it which world it lives in and puts it into
##     the scene tree; then the unit's own setup() fills in its team, kind,
##     size and hull; then World._index() adds it to World's lists.
##   - Life: every tick (the game moves forward in small steps called ticks,
##     60 per second) World calls sim_update(dt) on every living unit, where
##     dt is the length of the step in seconds. Units must not use Godot's
##     own _physics_process: World decides who moves first.
##   - Getting hurt: Combat.apply_damage() is the only thing that lowers the
##     hull (the unit's body, its "health"). Combat scales the hit (and
##     multiplies it by this unit's incoming_mults, which feature modules
##     may fill), then calls take_hit() here: the shield zone facing the
##     attacker soaks what it can, then the armour section at the point of
##     impact thins what is left, and the hull takes the rest.
##   - Death: when the hull reaches 0, Combat.kill() pays the bounties, calls
##     on_killed() and then World.remove_unit(), which frees the node.
##   - Moving: pilot ships use Godot's move_and_slide() (a CharacterBody2D
##     feature that slides along asteroids instead of passing through them).
##     Lighter units just set `position` directly.
##
## WHO USES IT: nearly everything. World spawns, updates and removes units;
## Combat damages and kills them (take_hit, log_damage, on_killed);
## Projectiles and Combat.beam() call hit_t(); Vision and World fill
## visible_mask and seen_mask; Economy reads damage_log and bounty_value();
## turrets and minions read aggro_time (the "aggro" rule); WeaponMount calls
## homing_target(); the HUD, minimap and AI pilots read hull_frac(),
## visible_to() and is_structure(); the AI pilots (PilotTargeting, PilotAI)
## also read total_frac(); feature modules (scripts/features/)
## fill incoming_mults and Combat reads incoming_mult_product().
##
## Functions marked "Override" are meant to be replaced: a script that
## extends Unit writes its own function with the same name, and that one runs
## instead of the plain version here.
##
## To add a new kind of unit: extend Unit, set kind / size_class / radius /
## hull in a setup function, override sim_update() and on_killed(), and
## handle its bounty in Economy.on_unit_killed().

# --- kinds of unit ---------------------------------------------------------------------

## Kind number: a pilot ship (Ship), flown by a human or an AI pilot.
const K_SHIP := 0
## Kind number: a minion (Minion), the small robot ships each mothership
## sends down the lanes in waves.
const K_MINION := 1
## Kind number: a mining drone (MiningDrone), which fetches ore (money).
const K_MINING_DRONE := 2
## Kind number: a repair drone (RepairDrone), which heals friendly units.
const K_REPAIR_DRONE := 3
## Kind number: a ward (Ward), a small vision beacon.
const K_WARD := 4
## Kind number: a turret (Turret), a gun platform that guards a lane.
const K_TURRET := 5
## Kind number: a repair bay (RepairBay), a station that repairs ships.
const K_BAY := 6
## Kind number: a mothership (Mothership), each team's huge home ship.
const K_MOTHERSHIP := 7
## Kind number: a derelict camp (Derelict), a neutral Scum den ship (a Scum Raider or Carrier).
## KIND_NAMES calls it "derelict".
const K_MONSTER := 8
## Kind number: a snub fighter (SnubFighter), the small neutral Scum Fighter that a
## Scum Carrier launches.
const K_SNUB := 9
## Kind number: a pilot's personal ore extractor (PilotExtractor; only with
## the pilot_mining:extractor feature). It is in World.units but in no
## kind list.
const K_EXTRACTOR := 10
## Kind number: a lane defense post (DefensePost), the unarmed station from
## which a lane's minion waves launch.
const K_POST := 11
## Kind number: a practice range's target drone (PracticeDrone), a neutral target that
## belongs to neither team and pays nothing when it is destroyed.
const K_PRACTICE_DRONE := 12
## A readable name for each kind number, in the same order as the K_*
## numbers above (KIND_NAMES[K_TURRET] is "turret"). The HUD, World's speed
## measurements and some tests print these.
const KIND_NAMES := ["ship", "minion", "mining drone", "repair drone", "ward", "turret", "repair bay", "mothership", "derelict", "snub fighter", "extractor", "defense post", "practice drone"]

# --- who and what this unit is ---------------------------------------------------------

## This unit's id number, unique for the whole match (World.next_uid()).
## 0 until World._attach() sets it.
var uid := 0
## Which side it is on: 0 or 1 for the two teams, or Rules.NEUTRAL (2) for
## neutral units such as derelicts.
var team := Rules.NEUTRAL
## What kind of unit this is: one of the K_* numbers above.
var kind := K_SHIP
## Its size class, one of Rules.SIZE_* (small, medium, large, capital,
## structure, mothership). While the damage modifiers are kept it picks the
## column of the damage table, so a weapon can be strong against small ships
## and weak against big ones; with them removed it changes no damage. Lists
## such as the shield delay and the focus cooldown are read by it either way.
var size_class := Rules.SIZE_SMALL
## How big its body is, as a circle radius in world units (1 world unit is
## about one pixel at normal zoom). Used for spacing and for bumping into
## rocks, walls and other ships. What rounds, beams and blasts see is
## hit_radius(), which is the same for every unit but the small pilot ships.
var radius := 10.0
## Hull points left (its health). 0 means destroyed.
var hull := 100.0
## Hull points when fully repaired.
var hull_max := 100.0
## The fraction (0..1) of hull damage it shrugs off, whatever hits it (gear and
## the structures' own rows; a pilot hull's own armour is its sections instead).
## take_hit() never lets it go above 0.9.
var hull_resist := 0.0
## Its armour sections (see ArmourSections), or null for a unit with none: a
## null unit takes hull hits with only its hull_resist, as hull damage always
## worked for it.
var armour: ArmourSections = null
## Its parts (guns, engine pods, sensor; see ShipSystems), or null for a unit with none: a
## null unit takes hits exactly as before. The four big hulls get one while Rules.parts_on(); the other pilot hulls only with damage_model "on".
## (Named `parts`, not `systems`: Ship.systems_off() already means the overload.)
var parts: ShipSystems = null
## Its crew and air (ShipCrew), or null: only corvettes and larger pilot ships launched with damage_model "on".
var air_crew: ShipCrew = null
## True while air is venting from the ship (a breach open and air left). Ship sets it with its crew's tick; the drawing asks
## this one flag first, so a ship with no breach costs nothing more.
var leaking := false
## True for a pilot ship that dies by lost function (damage_model "on", with a crew or parts): its hull is only the
## picture of the meter (Ship.follow_meter()), and nothing heals it.
var by_function := false
## The length of its hull's spine, in world units: the line along the ship that
## the point of impact is measured from when the shield zone and the armour
## section are picked. 0 = the hull is a circle.
var spine_len := 0.0
## The radius of its capsule hit shape, in world units: rounds, beams and blasts
## see its spine (length spine_len, middle spine_off ahead of the centre) with a
## round end at each end and this radius. 0 = no capsule: it is hit as a circle
## of hit_radius().
var hit_r := 0.0
## How far the middle of its spine sits ahead of its centre, along the hull, in
## world units (negative = astern). 0 where the drawing is centred.
var spine_off := 0.0
## Its shields (see ShieldZones), or null for units without shields.
var shields: ShieldZones = null
## How far it can see, in world units. 0 means it lights up no fog.
var vision_radius := 0.0
## False once it is dead (or, for pilot ships, docked). Dead units are
## skipped everywhere.
var alive := true
## The name shown on screen (a pilot's callsign, for example).
var display_name := ""
## The game world it lives in (set by World._attach()).
var world: World = null

# --- who can see it --------------------------------------------------------------------

## Which teams can see this unit right now, stored as a "bitmask": a whole
## number whose binary digits are on/off switches, one per team. The switch
## for a team is the value (1 << team): 1 for team 0, 2 for team 1, so 3
## means both teams see it. World refreshes it from Vision.
var visible_mask := 0
## The same kind of bitmask, for the teams that have EVER seen this unit.
## Structures a team has seen once stay drawn as "ghosts" in its fog.
var seen_mask := 0
## The last game tick (WorldVisibility.ticks) up to which this unit is seen by
## everyone because it fired from inside a cover patch (Vision.note_shot).
## -1 means never.
var revealed_until := -1

# --- memory of fights ------------------------------------------------------------------

## The longest "recent damage" window a reader asks for, in seconds (a derelict's 30; Economy): each attacker's damage is kept by the
## second for at least this long.
const DAMAGE_KEEP_S := 30.0
## Who hurt us: attacker uid -> [total damage, match time of their last hit in seconds, their PilotProfile or null, that damage by
## the game second as one flat list: newest hit time of the second, its damage, and so on, oldest first]. Economy uses it to share
## kill rewards (assists; the list, so that only recent damage counts), and a Derelict uses it to remember who attacked it.
var damage_log := {}
## Match time (seconds) of the last hit of any kind. -999 means never.
var last_damage_time := -999.0
## Match time (seconds) of the last hit that came from an enemy, shield hits included: a unit or a strike of another team
## (a neutral one counts), never a crash, a hit from our own side or a hit of 0 points. -999 means never. A repair bay's
## drone reads it (RepairData.BAY_CALM_S).
var last_enemy_hit_time := -999.0
## Match time (seconds) of the last hit that got through to the hull.
## -999 means never.
var last_hull_damage_time := -999.0
## Match time (seconds) when this unit last damaged an enemy pilot SHIP
## (Combat sets it). Turrets and minions near the victim then prefer to
## shoot this unit: the "aggro" rule. -999 means never.
var aggro_time := -999.0
## Where that victim ship was at the time (world position), so turrets and
## minions can tell whether the attack happened near them.
var aggro_victim_pos := Vector2.ZERO
## Seconds left on the "I was hit" flash (only for drawing: the painters turn
## the unit's outline toward white while it is above 0).
var flash := 0.0
## For drawing only (CameraRig.pos and rot, the render pose layer): where this unit stood and which way it pointed at the start of the
## last world tick. World writes them for every unit at the start of the tick, before anything moves; the pictures draw a place between
## these and the current one. The simulation never reads them. Until the first tick they hold a far-away value that the layer treats
## as "not yet known".
var prev_pos := Vector2(1.0e12, 1.0e12)
var prev_rot := 0.0
## Feature hook: extra multipliers on all the damage this unit takes, by
## name: key -> multiplier (0.2 = takes a fifth of the damage, 1.25 = a
## quarter more). Empty (the default) = normal damage. Combat.apply_damage()
## multiplies every hit on this unit by all of them together
## (incoming_mult_product()), right after the damage rules and before the
## shields, so they also count for assists and damage totals. A feature
## module adds one with  unit.incoming_mults["fortify"] = 0.2  and takes it
## away with  unit.incoming_mults.erase("fortify").  (incoming_mult()
## below is a different thing: a unit's own effects, such as Brace.)
var incoming_mults := {}


## Per-tick simulation: move, think, shoot. World calls it every tick on
## every living unit. Override.
func sim_update(_dt: float) -> void:
	pass


## Called once by Combat.kill() just before the unit is removed. Override to
## drop loot, spawn effects or tell owners.
func on_killed(_info: DamageInfo) -> void:
	pass


## A multiplier on every incoming hit (e.g. 0.62 while a Flak ship's Brace
## is on). 1.0 = normal damage. Ship overrides it; take_hit() applies it.
func incoming_mult() -> float:
	return 1.0


## All of this unit's feature multipliers (incoming_mults) multiplied
## together: 1.0 when there are none. Combat.apply_damage() multiplies
## every hit on this unit by it (it only asks when the list is not empty).
func incoming_mult_product() -> float:
	var m := 1.0
	for key in incoming_mults:
		m *= float(incoming_mults[key])
	return m


## Extra shield resistance, as a 0..1 fraction (energy routing gives ships
## this). Override.
func shield_resist_bonus() -> float:
	return 0.0


## How much this unit is worth in credits when someone kills it (used for
## kill bounties). Override for ships.
func bounty_value() -> float:
	return 0.0


## The unit a freshly fired homing torpedo should chase, or null for none.
## Pilot ships and turrets override it. WeaponMount asks this when it fires.
func homing_target() -> Unit:
	return null


## The direction the unit's nose points, as a length-1 arrow (vector).
func forward() -> Vector2:
	return Vector2.from_angle(rotation)


## Hull left as a 0..1 fraction (1 = undamaged). 0 if hull_max is 0.
func hull_frac() -> float:
	return hull / hull_max if hull_max > 0.0 else 0.0


## Shield points left over all zones (0 for units without shields).
func shield_total() -> float:
	return shields.total() if shields != null else 0.0


## The states of this unit's armour sections for the hull's damage art, one
## ArmourSections state (0 undamaged to 3 broken through) per section in section
## order, or an empty list for a unit with no sections. The drawing code reads this.
func armour_states() -> PackedInt32Array:
	return armour.states() if armour != null else PackedInt32Array()


## Hull plus shields left as a 0..1 fraction of their maximum together
## (1 = undamaged). Unlike hull_frac(), which stays at 1 until the shields
## are gone, this one falls as soon as the shields do. 0 if the unit has
## neither hull nor shields.
func total_frac() -> float:
	var most := hull_max + (shields.max_total if shields != null else 0.0)
	return (hull + shield_total()) / most if most > 0.0 else 0.0


## True for buildings: turrets, defense posts, repair bays and motherships.
func is_structure() -> bool:
	return kind == K_TURRET or kind == K_POST or kind == K_BAY or kind == K_MOTHERSHIP


## Can the team `viewer_team` see this unit right now? Our own team (and a
## viewer team below 0, meaning "see everything") always can; others check
## their switch in visible_mask.
func visible_to(viewer_team: int) -> bool:
	if viewer_team < 0 or viewer_team == team:
		return true
	return (visible_mask & (1 << viewer_team)) != 0


## Hit test for a fast-moving round. A round moves from point `a` to point
## `b` in one tick; a "swept" test checks the whole line between them, so a
## fast round can't skip past us. Returns where along that line it first
## touches us, as a 0..1 fraction (0 = at a, 1 = at b), or -1 for a miss.
## `pad` (world units) makes us a little bigger. A circle of hit_radius() by
## default; the mothership overrides this with its long hull, and a ship with a
## capsule hit shape (hit_r above 0) with its capsule (Ship.hit_t()).
func hit_t(a: Vector2, b: Vector2, pad: float) -> float:
	return Util.seg_circle_t(a, b, global_position, hit_radius() + pad)


## The size, as a circle radius in world units, that rounds, beams and blasts
## see, and that the AI aims and fires against: the body's `radius` for every
## unit, except that a small pilot ship overrides it (Ship.hit_radius()).
## Every "is it in reach of my gun?" test of a target asks this, and so does the hit
## test of every unit with a circle hit shape; a capsule hull's own hit test reads its
## capsule instead (hit_t(), hit_reach()), and spacing, rocks, walls, docking and
## vision keep using `radius`.
func hit_radius() -> float:
	return radius


## How far from its centre the shape that rounds, beams and blasts hit reaches,
## in world units: hit_radius() for a circle; for a capsule hull (hit_r above 0)
## the farthest point of its spine from the centre plus the capsule's radius. The
## search for what a round could hit (the cheap reject and the hash a unit is
## filed in) reads this, never the circle's size.
func hit_reach() -> float:
	if hit_r <= 0.0:
		return hit_radius()
	return absf(spine_off) + spine_len * 0.5 + hit_r


## The middle point of the capsule hit shape, in world units (the centre moved
## spine_off along the hull). Only meaningful when hit_r is above 0.
func capsule_centre() -> Vector2:
	return global_position + Vector2.from_angle(rotation) * spine_off


## How far point `p` is from the edge of the shape rounds, beams and blasts hit,
## in world units: the distance to the centre minus hit_radius() for a circle,
## the distance to the capsule's edge for a capsule hull. Negative inside; it is
## the number a blast measures its reach from.
func edge_dist(p: Vector2) -> float:
	if hit_r <= 0.0:
		return p.distance_to(global_position) - hit_radius()
	return Util.capsule_edge_dist(p, capsule_centre(), Vector2.from_angle(rotation), spine_len * 0.5, hit_r)


## Take a hit that Combat has already scaled. The shield zone facing the
## attacker soaks first; then the armour section at the point of impact and
## the hull take what is left.
## The share of the hit that the weapon pierces (info.pierce) skips the
## shield and goes to the hull. An ion hit only ever loads the shield: what
## the shield cannot hold is lost, never reaching the hull (Rules.ION_SHIELD_ONLY).
## The order of a hit is: the shield zone, then a part hit directly at the point of impact
## (a light part: ShipSystems.direct_hit()), then the armour section and the hull, and last
## the share of what got through the section that the parts behind it take (ShipSystems.share()).
## Returns the damage the hull took.
func take_hit(info: DamageInfo, amount: float) -> float:
	if not alive:
		return 0.0
	# Step 1: special effects (e.g. Brace) change the size of the hit, and
	# we start the hit flash. The shot's strength against armour is its own
	# strength, or else the size of the hit as it arrived.
	var strength := info.strength if info.strength > 0.0 else amount
	amount *= incoming_mult()
	flash = 0.09
	var raw := amount
	# Step 2: work out where the hit touched us "in our own frame" (as if we
	# always faced right and our spine ran along the x axis), pick the shield zone
	# on that side, and let it soak the hit. `raw` becomes what got past the shield. A weapon with
	# "pierce" sends that share of the hit past the shields to the hull; with
	# a full pierce (the pilots' torpedo) the shields are not touched at all (they do
	# not even restart their refill wait).
	var has_shield := shields != null and shields.max_total > 0.0
	var local := Vector2.ZERO
	var raw_local := Vector2.ZERO
	if has_shield or armour != null:
		raw_local = (info.impact_point() - global_position).rotated(-rotation)
		local = ArmourSections.from_spine(raw_local, spine_len, spine_off)
	if has_shield:
		var through := amount * info.pierce
		if through < amount:
			var zone := ShieldZones.zone_for_local(local)
			raw = shields.absorb(zone, amount - through, shield_resist_bonus(), info.kind != Rules.W_ION) + through
		else:
			raw = through
	# An ion hit loads the shield and nothing else: whatever the shield could
	# not hold is lost, and a unit with no shield takes nothing from it.
	if Rules.ION_SHIELD_ONLY and info.kind == Rules.W_ION:
		raw = 0.0
	# Step 3: the armour section at the point of impact thins what reaches the
	# hull (it wears as it does); a unit with no sections, or a point where no
	# section is found, passes the hit on whole. Then the flat resistance, and
	# the hull takes it.
	# A capsule hull sorts a hit on its flank by where it is along the hull; every
	# other unit (the mothership included) picks by the angle only.
	var holed := -1
	var section := -1
	if armour != null and raw > 0.0:
		section = armour.section_on_spine(raw_local, spine_len, spine_off) if hit_r > 0.0 else armour.section_at(local)
	# A part that sits at the point of impact takes the hit first (a light part hit directly);
	# what it cannot hold goes on to the armour.
	if parts != null and raw > 0.0:
		raw = parts.direct_hit(raw_local, section, armour, strength, raw)
	if armour != null and raw > 0.0:
		if section >= 0:
			raw = armour.hit(section, strength, raw, _now())
			holed = section  # the section whose armour this hit reached, for the crew below
			if parts != null:
				parts.share(section, raw, armour.last_glance, armour)
	var hull_dmg := raw * (1.0 - clampf(hull_resist, 0.0, 0.9))
	if hull_dmg > 0.0:
		hull -= hull_dmg
		last_hull_damage_time = _now()
	if air_crew != null:
		# The crew a hit through an open breach kills, and the first moment the ship's function reads 0.
		if holed >= 0 and armour.is_black(holed):  # no armour left there: a new breach, or a hit into an open one
			if air_crew.is_open(holed):
				air_crew.hit_inside(holed, hull_dmg, hull_max)
			else:
				air_crew.open_breach(holed, info.source_uid, info.source_profile, info.source_size)
		air_crew.note_zero(parts, armour, world.tick_count if world != null else 0)
	# (Not for a hit the shield soaked whole: it reached no section and nothing changed, and a reading of the meter costs.)
	if by_function and (section >= 0 or hull_dmg > 0.0):
		after_hit(section, hull_dmg)  # the hull is written again from the meter
	last_damage_time = _now()
	# An enemy's hit (a crash has no attacker and is neutral; a barrage has a team and no attacking unit).
	if amount > 0.0 and info.source_team != team and (info.source_uid >= 0 or info.source_team != Rules.NEUTRAL):
		last_enemy_hit_time = last_damage_time
	var hit_ship := self as Ship
	if hit_ship != null and hit_ship.profile != null:
		hit_ship.profile.taken_at = last_damage_time
	return hull_dmg

## Called by take_hit() on a unit that dies by function (by_function), after the hit has been through the armour and
## the parts: `section` is the armour section hit (-1 for none), `hull_dmg` what got through. Ship overrides it.
func after_hit(_section: int, _hull_dmg: float) -> void:
	pass


## Repair the hull by `amount` points (never above hull_max). Returns how
## much was actually repaired. Dead units can't be healed, and neither can
## turrets and defense posts: nothing repairs them (this is the one place every
## repair goes through: the repair drones and Emergency Repair). A ship that dies
## by function is not healed here either: its hull follows its parts and crew.
func heal(amount: float) -> float:
	if not alive or amount <= 0.0 or kind == K_TURRET or kind == K_POST or by_function:
		return 0.0
	var before := hull
	hull = minf(hull_max, hull + amount)
	return hull - before


## Remember who hurt us and how much (for assists, derelict rewards and
## turret bounties). Hits with no known source (uid below 0) are ignored.
func log_damage(info: DamageInfo, amount: float) -> void:
	if info.source_uid < 0:
		return
	# The attacker's entry, made on their first hit.
	var uid := info.source_uid
	if not damage_log.has(uid):
		damage_log[uid] = [0.0, 0.0, null, []]
	var e: Array = damage_log[uid]
	if e.size() < 4:
		# An entry written by hand (a check): its total so far counts as one second's.
		e.resize(3)
		e.append([float(e[1]), float(e[0])])
	# Add to the running total and stamp the time; keep the pilot's profile once we know it.
	var now := _now()
	e[0] = float(e[0]) + amount
	e[1] = now
	if info.source_profile != null:
		e[2] = info.source_profile
	var by_second: Array = e[3]
	var last := by_second.size() - 2
	if last >= 0 and int(float(by_second[last])) == int(now):
		by_second[last] = now
		by_second[last + 1] = float(by_second[last + 1]) + amount
		return
	# A new second: first drop the seconds that no window can reach any more.
	var keep := maxf(DAMAGE_KEEP_S, maxf(float(Rules.tune("assist_window", Rules.ASSIST_WINDOW)), float(Rules.tune("derelict_assist_window", DAMAGE_KEEP_S))))
	while not by_second.is_empty() and now - float(by_second[0]) > keep:
		by_second.pop_front()
		by_second.pop_front()
	by_second.append(now)
	by_second.append(amount)


## The match clock in seconds (0 if we are not in a world yet).
func _now() -> float:
	return world.time if world != null else 0.0
