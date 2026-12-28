class_name CombatScaling
extends RefCounted
## WHAT THIS IS: the damage calculator. It turns the raw damage of a hit
## into the final damage, using all of the game's damage rules. A part of
## Combat (steps 1-4 of Combat.apply_damage), kept in its own file.
##
## HOW IT WORKS: it depends on the damage-modifiers switch
## (Rules.damage_modifiers_removed()).
## With the damage modifiers removed, the final damage IS the raw damage in
## the DamageInfo note: no weapon kind against target size table, no extra
## multiplier for who hits what (minions, turrets, the mothership), no bonus
## against painted ships. What still changes a hit comes from elsewhere: the
## damage a weapon is fired with (specials, gear, research, ace, support
## aura, energy routing), then the target's own defences
## (feature multipliers in Unit.incoming_mults, shield zones, resistances;
## see Combat.apply_damage). Feature modules can plug more rules in on top
## (RoleScaling).
## With the damage modifiers kept, start from the raw damage in the
## DamageInfo note, then multiply, in this order:
##   1. the damage table, Rules.DAMAGE[weapon kind][target size class]: for
##      example torpedoes do x1.6 to large ships but only x0.35 to small
##      ones. Against SMALL targets also the weapon's small_bonus (the
##      fighter's twin autocannon has 1.25).
##   2-3. one special rule, picked by what the target is:
##      - a mothership: x0.5 from minions (Rules.MOTHERSHIP_MINION_MULT);
##        from anyone else, by the attacker's size
##        (Rules.MOTHERSHIP_ATTACKER: small x0.3, medium x0.8, large and
##        capital x2.0 (a tuned number, "mothership_attacker_large"; the
##        ms_soft:mult variant raises it), others x1.0). So strike craft
##        barely scratch it and
##        big ships tear it apart.
##      - a turret or a defense post: x0.35 from minions (Rules.TURRET_MINION_MULT). From a
##        pilot, x0.3 when no minion of the pilot's team is within 1800
##        world units of the turret (TurretData.BACKDOOR_MULT and
##        BACKDOOR_RADIUS). This "backdoor protection" means turrets must
##        be pushed together with a minion wave.
##      - a pilot ship hit by a minion: x0.6 (Rules.MINION_VS_SHIP_MULT;
##        playtest: minions were the top killer of pilots).
##      - a minion hit by a minion: x1.8 (Rules.MINION_VS_MINION_MULT;
##        playtest: at x1 wave clashes took about 40 s and waves piled up).
##   4. a torpedo hitting a "painted" ship (Ship.paint_t above 0): x1.3
##      (Combat.PAINT_BONUS).
##
## WHO USES IT: only Combat.apply_damage(), through Combat.scaling.

## The world (we search its spatial hash for minions near a turret, when the
## damage modifiers are kept).
var world: World
## A reusable list that the spatial hash fills for the backdoor check (only
## used while the damage modifiers are kept). It must not be the list
## CombatBeamArea uses: apply_damage() runs inside area()'s loop over that
## list, and this check must not overwrite it.
var _scratch_backdoor: Array = []


## Remember the world. Combat makes this part once.
func _init(w: World) -> void:
	world = w


## The final damage of hit `info` on `target`: the raw damage when the damage
## modifiers are removed, else the raw damage after the rules 1-4 above.
## When it comes out as 0 or less (for example when the raw damage was 0),
## Combat ignores the hit.
func final_amount(target: Unit, info: DamageInfo) -> float:
	# With the damage modifiers removed, a hit does its raw damage.
	if Rules.damage_modifiers_removed():
		return info.amount
	# Step 1: the damage table, and the bonus against small targets.
	var tc := target.size_class
	var amount := info.amount * Rules.damage_mult(info.kind, tc)
	if tc == Rules.SIZE_SMALL:
		amount *= info.small_bonus
	# Steps 2-3: at most one special rule, by what the target is.
	if target.kind == Unit.K_MOTHERSHIP:
		if info.source_is_minion:
			amount *= Rules.MOTHERSHIP_MINION_MULT
		else:
			var att := float(Rules.MOTHERSHIP_ATTACKER[clampi(info.source_size, 0, 6)])
			# Large and capital attackers: a feature (ms_soft:mult) may raise
			# the x2.0 (tuned "mothership_attacker_large").
			if info.source_size == Rules.SIZE_LARGE or info.source_size == Rules.SIZE_CAPITAL:
				att = float(Rules.tune("mothership_attacker_large", att))
			amount *= att
	elif target.kind == Unit.K_TURRET or target.kind == Unit.K_POST:
		# Backdoor protection: only checked for pilots (the minion search
		# is skipped for everyone else).
		if info.source_is_minion:
			amount *= Rules.TURRET_MINION_MULT
		elif info.source_is_pilot and not friendly_minion_near(target.global_position, info.source_team):
			amount *= TurretData.BACKDOOR_MULT
	elif target.kind == Unit.K_SHIP and info.source_is_minion:
		amount *= Rules.MINION_VS_SHIP_MULT
	elif target.kind == Unit.K_MINION and info.source_is_minion:
		amount *= Rules.MINION_VS_MINION_MULT
	# Step 4: torpedoes hurt painted ships more.
	if info.kind == Rules.W_TORP and target is Ship and (target as Ship).paint_t > 0.0:
		amount *= Combat.PAINT_BONUS
	return amount


## True if a live minion of team `team` is within
## TurretData.BACKDOOR_RADIUS (1800 world units) of point `pos`.
## A unit that died since the hash was filled may be freed but still stand in it, so each entry is checked before it is read.
func friendly_minion_near(pos: Vector2, team: int) -> bool:
	for mv: Variant in world.unit_hash.query(pos, TurretData.BACKDOOR_RADIUS, _scratch_backdoor):
		if mv == null or not is_instance_valid(mv):
			continue
		var u := mv as Unit
		if u.kind == Unit.K_MINION and u.team == team and u.alive and u.global_position.distance_to(pos) < TurretData.BACKDOOR_RADIUS:
			return true
	return false
