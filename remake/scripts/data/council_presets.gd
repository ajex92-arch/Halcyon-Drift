class_name CouncilPresets
extends RefCounted
## WHAT THIS IS: the game's standard rules and the other rule sets ("presets")
## that stay reachable as launch options for tests and research (the fun
## council made them: docs/FUN_PLAN.md section 6; docs/RELEASE_NOTES.md has the
## evidence). A preset is a named bundle of rule variants: the switches that
## turn the feature modules on (scripts/features/, FeatureRegistry).
##   pick    "Council's pick": the STANDARD RULES. Every match that is not
##           given another --preset plays it, so no screen offers a choice. It
##           is "within" plus persistent nodes (node_persist: a destroyed
##           turret's node stays locked for 150 s instead of 60, a rebuilt
##           turret comes back at half hull and then repairs only slowly,
##           and the AI admiral rebuilds the nodes nearest its own mothership
##           first) plus small ships that leave the enemy mothership to the
##           bombers and the bigger hulls (ms:nosmall: a Scout, Fighter or
##           Lance Fighter no longer shoots the mothership or pushes it with
##           the wave) plus the surrender vote (surrender:vote: from 15:00 a
##           team that is far behind may hold a vote, which passes at 80% of
##           the team's seats, 5 of 6, and ends the match; a failed vote is
##           followed by 3 minutes without one) plus camps that grow with the match
##           (jungle_scale: a later addition to the finished-game page; more pay
##           and strength every 5 minutes up to 30:00, computer jungler
##           ambushes after 20:00) plus catch-up pay (bounties:on: capped
##           structure pay for the team behind). Within the requirements,
##           except ms:nosmall, surrender:vote and bounties:on. It also
##           switches lane speed on (slipstream:on: a pilot ship well behind
##           its team's front flies faster along its lane).
##   within  "Within requirements": minions stop out-scaling pilots
##           (minion_cap), two
##           Bomber seats fly Fighters and pilot torpedoes hurt small craft
##           more (bomber_role:both), the AI admiral spends a big treasury
##           on wards (admiral_sinks:fleet),
##           hyperspace launches to a repair bay spool for 4 s instead of 6
##           and the AI admiral builds the Hyperspace Module early (redeploy;
##           AI pilots can also jump to a turret, a human's hangar offers
##           repair bays only),
##           and every gear item has a Mk II upgrade (gear_mk2). None of these
##           changes a requirement. (The fleet limit is not a rule set any more:
##           it is RtsHulls.CAP_IN_FORCE.)
##   none    the old standard rules: no pairs at all, so every variant is at
##           its default (Rules.VARIANT_DEFAULTS). That is the game as v0.1.0
##           played it except for the new damage model, a variant of its own
##           and on by default since 2026-12-23: --variant=damage_model:off
##           takes it away. For comparisons with older results.
## Only two requirement-changing ideas (REQ-CHANGE) are in a preset, both in
## "pick" alone: ms:nosmall (it makes taking a mothership a job for the bombers
## and the bigger hulls) and surrender:vote (the rule that only destroying the
## mothership ends a match gets a second way: a passed surrender vote). Every
## other one stays a single --variant switch, off by default. Lane speed
## (slipstream:on) is in "pick" too and changes no requirement.
## Two of the keys carry a damage modifier: minion_cap (the cap on a
## minion's strength) and bomber_role (the x0.6 torpedo number). They do their
## damage part only while the damage modifiers are kept
## (Rules.damage_modifiers_removed() is false); with the damage modifiers
## removed, minion_cap does nothing and the Bomber keeps its seats and its
## targeting rule.
##
## HOW IT WORKS: each preset is one --variant string (VARIANTS). Game builds
## a match's variants in this order: the defaults, then the pairs of the
## preset, then the pairs of --variant, so --variant can still change one key
## of a preset (--preset=pick --variant=gear_mk2:off is the pick without the Mk II gear). The preset comes from the launch option --preset=<name>; without
## it, STANDARD is played. A name that is not in VARIANTS makes FeatureRegistry
## refuse the match (exit code 3), so a typo never quietly plays another set of
## rules.
## While the damage modifiers are kept, variant_string() ends with the pairs
## of DAMAGE_MODIFIER_VARIANTS, so those rules never depend on VARIANTS
## still listing them.
##
## WHO USES IT: Game (autoload) reads it for --preset; NoteWriter names the
## rules of a match with LABELS; FeatureRegistry.install() refuses an unknown
## name (Game.preset_error); the start screen shows no choice, only a line
## when the launch option was not understood. The council's 80-seed validation
## runs these same strings as --variant.

## The preset a match plays when --preset is not given: Council's pick, the
## standard rules.
const STANDARD := "pick"

## The launch name of the old standard rules (a preset with no pairs).
const OLD_RULES := "none"

## The names --preset accepts.
const ORDER := [OLD_RULES, "within", STANDARD]

## Each preset's --variant string: preset name -> "key:value,key:value,...".
## The keys and values are those of Rules.VARIANT_DEFAULTS. (The strings of
## "within" and "pick" list minion_cap:on; with the damage modifiers removed
## that key does nothing, but it stays so that the strings load.) "none" has no
## pairs, so it plays every variant at its default.
const VARIANTS := {
	"none": "",
	"within": "minion_cap:on,bomber_role:both,admiral_sinks:fleet,redeploy:on,gear_mk2:on",
	"pick": "minion_cap:on,bomber_role:both,admiral_sinks:fleet,redeploy:on,gear_mk2:on,node_persist:on,ms:nosmall,surrender:vote,jungle_scale:on,bounties:on,slipstream:on",
}

## Each preset's name in the notes (NoteWriter), where a match records which
## rules it played.
const LABELS := {
	"none": "the old standard rules apart from the damage model (--preset=none)",
	"within": "Within requirements (--preset=within)",
	"pick": "the standard rules (Council's pick)",
}

## The pairs a preset also gets while the damage modifiers are kept: the
## variants whose rules have a damage part (minion_cap and
## bomber_role:both, as the presets listed them). variant_string() adds them
## after the preset's own pairs, so that rules which apply the damage modifiers
## do not depend on VARIANTS still listing them. --variant is applied after
## them and can still change one.
const DAMAGE_MODIFIER_VARIANTS := "minion_cap:on,bomber_role:both"


## Is `preset_name` one of the presets (a key of VARIANTS)?
static func is_preset(preset_name: String) -> bool:
	return VARIANTS.has(preset_name)


## The --variant string of preset `preset_name`, or "" when there is no such
## preset or it has no pairs ("none"). While the damage modifiers are kept a
## preset with pairs ends with DAMAGE_MODIFIER_VARIANTS (see there).
static func variant_string(preset_name: String) -> String:
	var s := str(VARIANTS.get(preset_name, ""))
	if s != "" and not Rules.damage_modifiers_removed():
		s += "," + DAMAGE_MODIFIER_VARIANTS
	return s
