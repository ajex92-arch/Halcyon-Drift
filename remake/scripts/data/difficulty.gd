class_name Difficulty
extends RefCounted
## WHAT THIS IS: the difficulty levels of a single-player match, and the three things
## each level changes for the enemy team: how much it earns, how skilled its computer pilots are, and whether they fly the break
## turn. The enemy earns more only on Very Hard (x1.5) and Extreme (x2.0); on Easy, Medium and Hard it earns its normal income (x1.0).
## A level adds its skill step to each of those pilots (SKILL_STEP: Easy -0.15, Medium 0, Hard +0.10, Very Hard +0.10,
## Extreme +0.15), kept within SkillJitter's limits; a crew and the Admiral's own ship get no step. Before the step the five
## pilots of a team are nearly equally good (PilotAI.SEAT_LOW and SEAT_SPAN, about 0.60 to 0.80). The break turn is on for Hard,
## Very Hard and Extreme (BREAK_TURN). The test option --ai-level gives a team a level in a match with no human.
##
## HOW IT WORKS: the chosen level is held in one place, Game.difficulty (a level id
## such as "hard"). It comes from the launch option --difficulty=<level>, or from
## the picker on the start screen, which remembers the last pick between runs
## (Game.choose_difficulty()). The five multipliers are the named constants below,
## and INCOME lists them by level id. When WorldSetup builds a match it asks
## team_income_mult() once for each team and stores the answer in
## TeamState.income_mult and in the income_mult of each of the team's pilots. Every
## credit then goes through one of three gates that multiplies it:
##   PilotProfile.earn()         every payment to a pilot that has a message
##                               (kills, assists, minions, monsters, turrets, ore ...);
##   PilotProfile.earn_quietly() the steady trickle and the feature modules' running pay;
##   TeamState.earn()            everything that lands in a team's treasury (the
##                               mothership's income, the ore share, destroyed turrets
##                               and repair bays).
## The enemy team is the team with no human on it. In a match with no human seat (tests,
## determinism and tour runs) both teams get exactly 1.0 unless --ai-level names one, and so does the human's
## own team in every match. Multiplying a number by exactly 1.0 changes nothing, so
## those matches, and Medium, play exactly as they did without a difficulty.
## Nothing is rounded: credits are fractional numbers in this game, and each payment
## is multiplied as it arrives, so the enemy's total over a match is exactly the
## level's multiple of what it would have earned at the normal rate. What is not
## income is never multiplied: the credits and the treasury a team starts with,
## what a pilot gets back for selling gear or trading in a hull or a module, ship
## insurance, the refund of an expired admiral order, and money moved between the
## pilots of one team.
##
## The screens that say which level a match is played at take every word from here:
## tag_mult() and tag_level() read the number and the level the match really uses (the enemy
## team's TeamState.income_mult and TeamState.difficulty_level, not Game.difficulty) and the
## *_tag, blurb_for(), result_line() and help_text() functions turn them into text. The level
## is stored because Easy, Medium and Hard share the number 1.0, so the number alone cannot
## name a level. A number that is none of the five, with no level, reads "Custom".
##
## WHO USES IT: Game (the setting, the launch option, the remembered pick),
## WorldSetup (makes the multipliers), the start screen (the picker and its
## texts), the top bar, the scoreboard, the end screen and the help panel (the
## difficulty tag), tests/difficulty_check.gd and tests/difficulty_probe.gd.

## The id of the Easy level (the id is what --difficulty and the settings file say).
const EASY := "easy"
## The id of the Medium level, the standard game.
const MEDIUM := "medium"
## The id of the Hard level.
const HARD := "hard"
## The id of the Very Hard level.
const VERY_HARD := "very_hard"
## The id of the Extreme level.
const EXTREME := "extreme"

## How much the enemy team earns on Easy, as a multiplier: the normal income (1.0).
const EASY_INCOME := 1.0
## On Medium: the normal income. A match on Medium plays as one without a difficulty.
const MEDIUM_INCOME := 1.0
## On Hard: the normal income (1.0); Hard differs from Medium by the break turn and the skill step.
const HARD_INCOME := 1.0
## On Very Hard (1.5 = 150% of normal).
const VERY_HARD_INCOME := 1.5
## On Extreme (2.0 = 200% of normal).
const EXTREME_INCOME := 2.0

## Every level id, in the order the start screen lists them.
const ORDER := [EASY, MEDIUM, HARD, VERY_HARD, EXTREME]
## The level a new game starts on.
const DEFAULT := MEDIUM
## The enemy team's income multiplier of each level: level id -> multiplier.
const INCOME := {EASY: EASY_INCOME, MEDIUM: MEDIUM_INCOME, HARD: HARD_INCOME, VERY_HARD: VERY_HARD_INCOME, EXTREME: EXTREME_INCOME}
## Which levels give the enemy team's computer pilots the break turn (PilotCombat.break_on()): level id -> on.
const BREAK_TURN := {
	## Easy: no break turn.
	EASY: false,
	## Medium: no break turn.
	MEDIUM: false,
	## Hard: the enemy's computer pilots break away from a tail.
	HARD: true,
	## Very Hard: the same.
	VERY_HARD: true,
	## Extreme: the same.
	EXTREME: true,
}
## The skill step of a level's computer pilots (drafts for the designer), kept within SkillJitter's limits.
const SKILL_STEP := {
	EASY: -0.15,
	MEDIUM: 0.0,
	HARD: 0.10,
	VERY_HARD: 0.10,
	EXTREME: 0.15,
}
## Each level's name for players (the start screen's buttons).
const LABELS := {EASY: "Easy", MEDIUM: "Medium", HARD: "Hard", VERY_HARD: "Very hard", EXTREME: "Extreme"}
## The sentence the start screen ends every level's description with. The levels it names are typed here (a
## constant cannot be built), and tests/difficulty_check.gd checks them against BREAK_TURN.
const SCOPE_NOTE := "The enemy earns more only on Very hard and Extreme, and its computer pilots fly worse on Easy and better from Hard up, in single player only. On Hard, Very hard and Extreme the enemy team's computer pilots also break away when a small ship sits on their tail."
## The name of an enemy multiplier that is none of the five (a tuned value): the
## tags then read "Custom" and the sentence "Custom: the enemy earns 140% ...".
const CUSTOM_LABEL := "Custom"


## Is `id` one of the levels (a key of INCOME)?
static func is_level(id: String) -> bool:
	return INCOME.has(id)


## The enemy income multiplier of level `level` (1.0 for a word that is not a level).
static func income_mult(level: String) -> float:
	return float(INCOME.get(level, MEDIUM_INCOME))


## The multiplier for everything team `team` earns in a match whose one human sits
## on team `human_team` (-1 = nobody is human): the chosen level's multiplier for
## the team without the human, exactly 1.0 for the human's team and for the neutral
## team. With no human a team has a level only from --ai-level. WorldSetup calls it
## once per team.
static func team_income_mult(human_team: int, team: int) -> float:
	return income_mult(team_level(human_team, team))


## Does level `level` give the enemy's computer pilots the break turn (false for a word that is not a level)?
static func break_turn(level: String) -> bool:
	return bool(BREAK_TURN.get(level, false))


## Does team `team` fly the break turn in a match whose one human sits on team `human_team` (-1 = nobody is
## human)? The chosen level's answer for the team without the human; false for the human's team and for the
## neutral team. With no human a team has a level only from --ai-level. PilotCombat.break_on() calls it.
static func team_break_turn(human_team: int, team: int) -> bool:
	return break_turn(team_level(human_team, team))


## The level `team` plays at: with a human seat (`human_team` 0 or 1) the chosen level for the team without the
## human; with none (-1) the level --ai-level gave it. "" otherwise, which counts as Medium.
static func team_level(human_team: int, team: int) -> String:
	if team < 0 or team > 1 or team == human_team:
		return ""
	return Game.difficulty if human_team >= 0 else str(Game.ai_levels.get(team, ""))


## `base` plus `step`, kept between the lowest and highest skill; a step of 0 gives `base` itself.
static func stepped_skill(base: float, step: float) -> float:
	if step == 0.0:
		return base
	return clampf(base + step, SkillJitter.MIN_SKILL, SkillJitter.MAX_SKILL)


## A computer pilot's skill: `base` plus its team's level step. A crew and the Admiral's own ship keep `base`.
static func seat_skill(base: float, human_team: int, team: int, role: String, crew: bool) -> float:
	if crew or role == "admiral":
		return base
	return stepped_skill(base, float(SKILL_STEP.get(team_level(human_team, team), 0.0)))


## The start screen's description of level `level`: what the enemy earns, then
## SCOPE_NOTE.
static func blurb(level: String) -> String:
	return _blurb(String(LABELS.get(level, level)), income_mult(level))


## The whole percent of multiplier `mult` (1.25 -> 125).
static func percent(mult: float) -> int:
	return roundi(mult * 100.0)


## The id of the level whose multiplier is `mult` ("" when `mult` is none of the
## five: a tuned value that is not in INCOME). Easy, Medium and Hard share 1.0: a bare 1.0
## reads Medium (DEFAULT is tested first); a match names its own level through tag_level().
static func level_of(mult: float) -> String:
	if is_equal_approx(income_mult(DEFAULT), mult):
		return DEFAULT
	for id: String in ORDER:
		if is_equal_approx(income_mult(id), mult):
			return id
	return ""


## The name for players of the level whose multiplier is `mult`: its LABELS entry,
## or CUSTOM_LABEL when `mult` is none of the five.
static func name_of(mult: float) -> String:
	var id := level_of(mult)
	return String(LABELS[id]) if id != "" else CUSTOM_LABEL


## The enemy income multiplier a match really uses, for the screens that name the
## level (the top bar's tag, the scoreboard's enemy heading, the end screen's line):
## the enemy team's TeamState.income_mult, which WorldSetup set from the level the
## match was built with. It is not Game.difficulty, so a loaded saved game shows its
## own level even when the start screen holds another. Returns -1.0 when the match
## names no level: no human seat (a test, a determinism run, a tour, the spectator
## seat), or humans on both teams (an online match, where both teams earn 1.0).
static func tag_mult(world: World) -> float:
	if world == null or world.human == null or world.human_role == "spectator" or world.orders.human_seats() > 1:
		return -1.0
	return world.teams[Rules.enemy_of(world.human_team)].income_mult


## The level a match really uses, for the screens that name it: the enemy team's
## TeamState.difficulty_level, which WorldSetup set from the level the match was built
## with ("" when the match names no level, or the level was none of the five). Guarded
## exactly as tag_mult() is.
static func tag_level(world: World) -> String:
	if world == null or world.human == null or world.human_role == "spectator" or world.orders.human_seats() > 1:
		return ""
	return world.teams[Rules.enemy_of(world.human_team)].difficulty_level


## The word of a tag: the LABELS entry of `level` when it is one of the levels, else the
## name of the multiplier `mult` (so a tuned Custom number still reads "Custom").
static func _word(mult: float, level: String) -> String:
	return String(LABELS[level]) if is_level(level) else name_of(mult)


## The short tag for level `level`: the level's word alone, "Hard" (the sentence about the
## enemy's income is blurb(), shown when the tag is pointed at).
static func short_tag(level: String) -> String:
	return String(LABELS.get(level, level))


## The short tag for the enemy multiplier `mult` and the match's level `level`: the level's
## word, or "Custom" for a number that is none of the five when no level is given.
static func short_tag_for(mult: float, level: String = "") -> String:
	return _word(mult, level)


## The sentence the top bar's tag shows when pointed at: blurb() for the multiplier.
static func blurb_for(mult: float, level: String = "") -> String:
	return _blurb(_word(mult, level), mult)


## The end of the scoreboard's enemy heading for multiplier `mult` and level `level`:
## "Very hard: earns 150%", or "Hard: normal income".
static func heading_tag(mult: float, level: String = "") -> String:
	return "%s: %s" % [_word(mult, level), "normal income" if percent(mult) == 100 else "earns %d%%" % percent(mult)]


## The end screen's line for multiplier `mult` and level `level`: "Difficulty: Very hard. The
## enemy earned 150% of its normal income."
static func result_line(mult: float, level: String = "") -> String:
	var what := "its normal income" if percent(mult) == 100 else "%d%% of its normal income" % percent(mult)
	return "Difficulty: %s. The enemy earned %s." % [_word(mult, level), what]


## The How to play entry "Difficulty": the five levels, their multipliers (from
## INCOME, in the order of the start screen) and the sentence that on the levels
## of BREAK_TURN the enemy team's computer pilots also break away from a tail.
static func help_text() -> String:
	var parts := PackedStringArray()
	var breaking := PackedStringArray()
	for id: String in ORDER:
		parts.append("%s %d%%" % [String(LABELS[id]), percent(income_mult(id))])
		if break_turn(id):
			breaking.append(String(LABELS[id]))
	var break_levels := breaking[0]
	for i in range(1, breaking.size()):
		break_levels += (" and " if i == breaking.size() - 1 else ", ") + breaking[i]
	return "Single player only. The level picked on the start screen changes how much the enemy team earns, as a share of its normal income: %s. Your own team earns the normal income, and prices and rules stay the same. The enemy team's computer pilots also fly less well on Easy and better on Hard, Very hard and Extreme. On %s the enemy team's computer pilots also break away when a small ship sits on their tail. The level shows as one word in the strip at the top right (the Admiral) or under the next-wave line in the top bar (a pilot); point at it for the full sentence. It shows on the scoreboard and on the end screen too." % [", ".join(parts), break_levels]


## The description of the level called `label` that earns `mult`: what the enemy
## earns, then SCOPE_NOTE.
static func _blurb(label: String, mult: float) -> String:
	var pct := percent(mult)
	var what := "the enemy earns its normal income, as in the standard game." if pct == 100 else "the enemy earns %d%% of its normal income." % pct
	return "%s: %s %s" % [label, what, SCOPE_NOTE]
