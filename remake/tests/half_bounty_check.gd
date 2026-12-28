extends Node
## WHAT THIS IS: the half-bounty check. With the rule switch "bounties" on, a pilot who dies pays out the running bounty they
## carried (their score above a buffer of 100 points, at most 700). The rule is: the team that is AHEAD collects only half of
## that running bounty, and the team that is behind collects it whole. "Behind" is the director's word (ComebackDirector
## .is_behind); when no team is behind, including the first 14 minutes of a match, nobody collects the half and the whole running
## bounty is paid. This check pins which team gets the half.
##
## HOW IT WORKS: setup() builds the bounty feature by hand on the running match (a ComebackBountiesFeature with the match's own
## director), makes one team "behind" by giving it a behind-until time far in the future, gives a made-up pilot a score and calls
## the pay hook (_accrued_bounty) the way the economy does when that pilot's ship dies. Every expected number is worked here from the
## rule's own text: a score of 400 is 300 above the buffer of 100, half of 300 is 150, and a score of 2000 is cut to the cap of 700.
## It prints one PASS or FAIL line for each of the 7 checks, then "half_bounty_check: N checks, M failures" and, when M is 0,
## "half_bounty_check: 0 failures". The director's own behind times are put back before it ends.
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --all-ai --no-pilots --no-jungle --no-admiral-ai --seed=7 --test=half_bounty_check
##
## WHO USES IT: main.gd loads it for --test=half_bounty_check (it calls setup()); it is a row of the check list.

## How many checks ran.
var _checks := 0
## How many checks failed.
var _fails := 0


## main.gd calls this once, right after the World is built. Every case runs here at once, with no waiting.
func setup(w: World) -> void:
	var director := ComebackDirector.ensure(w)
	var kept: Array = director.behind_until.duplicate()
	# The numbers, worked from the rule's text.
	var whole := 400.0 - ComebackBountiesFeature.ACC_BUFFER
	var half := whole * 0.5
	var capped := minf(2000.0 - ComebackBountiesFeature.ACC_BUFFER, ComebackBountiesFeature.ACC_CAP)
	# The killer's team is behind: the team it killed (the victim's) is ahead of it, so the whole running bounty is paid.
	var h01 := _pay(w, 1, 0, 400.0)
	_check("H01 killer's team behind (victim on team 1, team 0 behind): the running bounty is paid whole", is_equal_approx(h01, whole), "paid %s, want %s" % [str(h01), str(whole)])
	# The killer's team is ahead: the team it killed is the one behind, and the killer's team collects only half.
	var h02 := _pay(w, 1, 1, 400.0)
	_check("H02 killer's team ahead (victim on team 1, team 1 behind): half", is_equal_approx(h02, half), "paid %s, want %s" % [str(h02), str(half)])
	# Nobody is behind: nobody collects the half.
	var h03 := _pay(w, 1, -1, 400.0)
	_check("H03 neither team behind: whole", is_equal_approx(h03, whole), "paid %s, want %s" % [str(h03), str(whole)])
	# The same two cases with the teams swapped.
	var h04 := _pay(w, 0, 1, 400.0)
	_check("H04 killer's team behind, mirrored (victim on team 0, team 1 behind): whole", is_equal_approx(h04, whole), "paid %s, want %s" % [str(h04), str(whole)])
	var h05 := _pay(w, 0, 0, 400.0)
	_check("H05 killer's team ahead, mirrored (victim on team 0, team 0 behind): half", is_equal_approx(h05, half), "paid %s, want %s" % [str(h05), str(half)])
	# A score under the buffer pays nothing, and every death sets the score back to 0.
	var f := _feature(w, 0)
	var small := PilotProfile.new("V", 1, 190, false)
	f.score[small] = 50.0
	var h06 := f._accrued_bounty(small, null)
	var rich := PilotProfile.new("V", 1, 191, false)
	f.score[rich] = 400.0
	f._accrued_bounty(rich, null)
	var ok06 := is_equal_approx(h06, 0.0) and is_equal_approx(float(f.score.get(small, -1.0)), 0.0) and is_equal_approx(float(f.score.get(rich, -1.0)), 0.0)
	_check("H06 a score under the buffer pays 0 and every death sets the score to 0", ok06, "small paid %s, scores %s and %s" % [str(h06), str(f.score.get(small, "none")), str(f.score.get(rich, "none"))])
	# The cap: a score of 2000 pays 700, whole to a killer's team that is behind.
	var h07 := _pay(w, 1, 0, 2000.0)
	_check("H07 the cap: a score of 2000 pays 700 whole to a killer's team that is behind", is_equal_approx(h07, capped), "paid %s, want %s" % [str(h07), str(capped)])
	director.behind_until = kept
	print("half_bounty_check: %d checks, %d failures" % [_checks, _fails])
	if _fails == 0:
		print("half_bounty_check: 0 failures")
	get_tree().create_timer(0.3).timeout.connect(func() -> void: get_tree().quit())


## Count one check and print its PASS or FAIL line.
func _check(what: String, ok: bool, detail: String = "") -> void:
	_checks += 1
	if ok:
		print("PASS ", what)
	else:
		_fails += 1
		print("FAIL ", what, ("  (" + detail + ")") if detail != "" else "")


## A bounty feature built by hand on the match `w`, with the match's own director. Team `behind` (0 or 1) is made behind for the
## next 1000 seconds and the other team is not; -1 makes neither team behind.
func _feature(w: World, behind: int) -> ComebackBountiesFeature:
	var f := ComebackBountiesFeature.new()
	f.world = w
	f.director = ComebackDirector.ensure(w)
	f.director.behind_until = [-1.0, -1.0]
	if behind >= 0:
		f.director.behind_until[behind] = w.time + 1000.0
	return f


## What the pay hook pays for a pilot of team `victim_team` who carries `points` of score when their ship dies, with team
## `behind_team` behind (-1: nobody).
func _pay(w: World, victim_team: int, behind_team: int, points: float) -> float:
	var f := _feature(w, behind_team)
	var victim := PilotProfile.new("V", victim_team, 90 + _checks, false)
	f.score[victim] = points
	return f._accrued_bounty(victim, null)
