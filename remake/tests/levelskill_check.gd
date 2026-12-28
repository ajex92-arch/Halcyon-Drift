extends Node
## The levels' skill step (Difficulty.SKILL_STEP) and --ai-level (Game.ai_levels). Without --ai-level it makes
## brains itself (--no-pilots); with it, it reads the match the option built.

const STEPS := {"easy": -0.15, "medium": 0.0, "hard": 0.1, "very_hard": 0.1, "extreme": 0.15}

var world: World
var checks := 0
var failures := 0
var _made := 0
var _diff: Script = load("res://scripts/data/difficulty.gd")


func setup(w: World) -> void:
	world = w
	world.set_physics_process(false)
	_run.call_deferred()


func _run() -> void:
	for _i in 5:
		await get_tree().process_frame
	var live: bool = Game.opt("ai-level") != null
	var tag := "levelskill_live" if live else "levelskill_check"
	if live:
		_check_live()
	else:
		_check_steps()
		_check_brains()
		_check_option()
		_check_spread()
	print("%s: %d checks, %d failures" % [tag, checks, failures])
	if failures == 0:
		print("%s: 0 failures" % tag)
	get_tree().quit()


func _expect(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		print("levelskill_check: FAIL %s" % what)


## Seat `slot`'s Medium skill (PilotAI step 2).
func _seat(slot: int) -> float:
	return PilotAI.SEAT_LOW + PilotAI.SEAT_SPAN * fmod(float(slot) * 0.618 + 0.15, 1.0)


func _stepped(slot: int, step: float) -> float:
	return _seat(slot) if step == 0.0 else clampf(_seat(slot) + step, 0.3, 0.98)


func _profile(team: int, slot: int, role: String, crew: bool) -> PilotProfile:
	_made += 1
	var p := PilotProfile.new("ls-%d" % _made, team, slot, false)
	p.role = role
	p.is_crew = crew
	return p


func _skill(team: int, slot: int, role := "mid", crew := false) -> float:
	return PilotAI.new(world, _profile(team, slot, role, crew)).skill


## True when seats 0 to 4 of `team` have their Medium skill plus `step`.
func _seats(team: int, step: float) -> bool:
	for slot in 5:
		if absf(_skill(team, slot) - _stepped(slot, step)) > 0.0001:
			return false
	return true


## The match a case reads: the human's team (-1 = none) and seat, the level, the --ai-level table.
func _state(human: int, level: String, arms: Dictionary, role := "pilot") -> void:
	world.human_team = maxi(human, 0)
	world.human_role = role if human >= 0 else "spectator"
	Game.difficulty = level
	Game.set("ai_levels", arms)


func _incomes(human: int, a: float, b: float) -> bool:
	return is_equal_approx(Difficulty.team_income_mult(human, 0), a) and is_equal_approx(Difficulty.team_income_mult(human, 1), b)


func _breaks(human: int, a: bool, b: bool) -> bool:
	return Difficulty.team_break_turn(human, 0) == a and Difficulty.team_break_turn(human, 1) == b


func _check_steps() -> void:
	for level: String in STEPS:
		_state(0, level, {})
		print("levelskill_check REACHED %s: team 1 seat 1 %.4f seat 3 %.4f" % [level, _skill(1, 1), _skill(1, 3)])
		_expect(_seats(1, STEPS[level]), "%s: the enemy's seats have the step" % level)
		_expect(_seats(0, 0.0), "%s: the human's own team is unchanged" % level)
	_state(1, "hard", {})
	_expect(_seats(0, 0.1) and _seats(1, 0.0), "human on team 1: the step is on team 0 only")
	_state(0, "hard", {}, "admiral")
	_expect(_seats(1, 0.1) and _seats(0, 0.0), "human Admiral: the step is on the enemy")
	_state(0, "extreme", {})
	_expect(is_equal_approx(_skill(1, 1, "mid", true), _seat(1)), "an enemy crew keeps the seat value")
	_expect(is_equal_approx(_skill(1, 5, "admiral"), _seat(5)), "the enemy Admiral's ship keeps the seat value")
	_expect(is_equal_approx(WingmanAI.new(world, _profile(1, 1, "mid", false)).skill, 0.77), "an enemy wingman keeps 0.77")
	_state(-1, "extreme", {})
	_expect(_seats(0, 0.0) and _seats(1, 0.0) and _incomes(-1, 1.0, 1.0) and _breaks(-1, false, false), "no human, no option: unchanged")
	var table: Dictionary = _diff.get_script_constant_map().get("SKILL_STEP", {})
	var same := table.size() == STEPS.size()
	for level: String in STEPS:
		same = same and is_equal_approx(float(table.get(level, 9.0)), STEPS[level])
	_expect(same, "SKILL_STEP holds the five steps: %s" % str(table))
	var clamps := false
	for md: Dictionary in _diff.get_script_method_list():
		clamps = clamps or String(md["name"]) == "stepped_skill"
	if clamps:
		clamps = is_equal_approx(float(_diff.call("stepped_skill", 0.9956, 0.15)), 0.98) and is_equal_approx(float(_diff.call("stepped_skill", 0.35, -0.15)), 0.3) and is_equal_approx(float(_diff.call("stepped_skill", 0.5, 0.0)), 0.5)
	_expect(clamps, "stepped_skill() keeps 0.30 to 0.98")


## Jitter at the top clamp; one brain over launches, its replacement, a deputy's.
func _check_brains() -> void:
	var old_seed: Variant = Game.options.get("seed", "7")
	Game.options["skill-jitter"] = "0.5"
	var found := false
	for n in 200:
		Game.options["seed"] = str(n)
		if SkillJitter.offset(1) >= 0.3:
			found = true
			break
	_state(0, "easy", {})
	seed(777)
	var first := randf()
	var second := randf()
	seed(777)
	var jit := PilotAI.new(world, _profile(1, 1, "mid", false))
	var next := randf()
	print("levelskill_check REACHED jitter: found %s, seed %s, skill %.4f" % [found, Game.options["seed"], jit.skill])
	_expect(found and is_equal_approx(jit.skill, 0.83), "jitter at the top clamp, then the Easy step: 0.83")
	_expect(is_equal_approx(jit.think_t, first * 0.3) and is_equal_approx(next, second), "the first think timer and the next shared draw are unchanged")
	Game.options.erase("skill-jitter")
	Game.options["seed"] = old_seed
	_state(0, "hard", {})
	var p := _profile(1, 1, "mid", false)
	var one := PilotAI.new(world, p)
	one._reset_after_launch()
	one._reset_after_launch()
	var deputy := PilotAI.new(world, _profile(0, 5, "admiral", false))
	deputy._reset_after_launch()
	var stood := absf(one.skill - _stepped(1, 0.1)) <= 0.0001 and absf(PilotAI.new(world, p).skill - _stepped(1, 0.1)) <= 0.0001
	_expect(stood and is_equal_approx(deputy.skill, _seat(5)), "the step stands once; a deputy has none")


func _parsed(text: String) -> Dictionary:
	return Game.call("read_ai_levels", text) if Game.has_method("read_ai_levels") else {}


func _gives(text: String, levels: Dictionary) -> bool:
	var got := _parsed(text)
	return not got.is_empty() and got["levels"] == levels and str(got["error"]) == ""


func _check_option() -> void:
	_expect(_gives("0:easy;1:hard", {0: "easy", 1: "hard"}), "--ai-level reads two teams")
	_expect(_gives("aurelian:extreme", {0: "extreme"}) and _gives("vhorr:easy", {1: "easy"}), "--ai-level reads team names")
	var refused := true
	for text: String in ["0:eazy", "2:easy", "easy", "0:easy;0:hard", "0:easy;", "0:easy,1:hard", "0:easy; 1:hard", "true"]:
		var got := _parsed(text)
		if got.is_empty() or not (got["levels"] as Dictionary).is_empty() or str(got["error"]) == "":
			refused = false
			print("levelskill_check REACHED bad value taken: '%s'" % text)
	_expect(refused, "a bad --ai-level: no level, one error line")
	_state(-1, "medium", {1: "extreme"})
	_expect(_seats(1, 0.15) and _seats(0, 0.0), "one arm: the step on that team only")
	_expect(_incomes(-1, 1.0, 2.0), "one arm: the income on that team only")
	_expect(_breaks(-1, false, true), "one arm: the break turn on that team only")
	_state(-1, "medium", {0: "easy", 1: "very_hard"})
	_expect(_seats(0, -0.15) and _seats(1, 0.1) and _incomes(-1, 1.0, 1.5) and _breaks(-1, false, true), "two arms at once")
	_state(0, "very_hard", {0: "extreme", 1: "extreme"})
	_expect(_seats(0, 0.0) and _seats(1, 0.1) and _incomes(0, 1.0, 1.5) and _breaks(0, false, true), "a human seat: the level, not the arms")
	Game.options["ai-level"] = "0:easy;1:hard"
	var back := {}
	ReplayOptions._sim_options(back, OrderLog.opts_word())
	_expect(str(back.get("ai-level", "")) == "0:easy;1:hard", "the header's opts= carries ai-level")
	Game.options.erase("ai-level")


## The five seats of a team on Medium are nearly equally good, in the order they always had.
func _check_spread() -> void:
	_state(0, "medium", {})
	var own: Array[float] = []
	var five: Array[float] = []
	var total := 0.0
	for slot in 5:
		own.append(_skill(0, slot))
		five.append(_skill(1, slot))
		total += five[slot]
	var width: float = five.max() - five.min()
	print("levelskill_check REACHED seats: %.4f %.4f %.4f %.4f %.4f, spread %.4f, average %.4f" % [five[0], five[1], five[2], five[3], five[4], width, total / 5.0])
	_expect(own == five and width <= 0.16, "s1 the five seats differ by at most 0.16, both teams alike")
	_expect(absf(total / 5.0 - 0.674) <= 0.001, "s2 the five seats average 0.674")
	_expect(five[1] > five[4] and five[4] > five[2] and five[2] > five[0] and five[0] > five[3], "s3 the seats keep their order (1, 4, 2, 0, 3)")


## The match the command line built with --ai-level=0:easy;1:extreme.
func _check_live() -> void:
	var got: Variant = Game.get("ai_levels")
	_expect(got is Dictionary and got == {0: "easy", 1: "extreme"}, "live: Game.ai_levels is read from the command line")
	var paid := is_equal_approx(world.teams[0].income_mult, 1.0) and is_equal_approx(world.teams[1].income_mult, 2.0)
	for p: PilotProfile in world.profiles:
		if p.team == 0 or p.team == 1:
			paid = paid and is_equal_approx(p.income_mult, world.teams[p.team].income_mult)
	_expect(paid, "live: team 1 and its pilots earn x2, team 0 x1")
	var seen := 0
	var flown := true
	var broke := true
	for key in world.pilot_ai:
		var brain: PilotAI = world.pilot_ai[key]
		if brain.get_script() != PilotAI:
			continue
		var p: PilotProfile = brain.profile
		seen += 1
		var want := _seat(p.slot) if p.role == "admiral" or p.is_crew else _stepped(p.slot, -0.15 if p.team == 0 else 0.15)
		flown = flown and absf(brain.skill - want) <= 0.0001
		broke = broke and PilotCombat.break_on(brain) == (p.team == 1)
	print("levelskill_check REACHED live: %d brains" % seen)
	_expect(seen >= 10 and flown, "live: every computer pilot has its team's step")
	_expect(seen >= 10 and broke, "live: the break turn on team 1 only")
	_expect(OrderLog.opts_word().contains("ai-level:0:easy;1:extreme"), "live: the header's opts= carries ai-level")
