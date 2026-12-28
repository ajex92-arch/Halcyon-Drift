extends RefCounted
## WHAT THIS IS: the fun probe's defense-post part. It destroys one team's middle post at a set time
## (--post-kill=<0|1>:<second>), gives middle posts their own rebuild timer (--post-lock-mid=<seconds>), and prints
## what happens to every fallen post (lines that start POST_, and PRE_FALL for a middle post that fell by itself
## before the kill time).
##
## HOW IT WORKS: start() reads the two options. With neither it does nothing at all. It writes two things only: the
## kill, and PostSite.ready_tick of a middle post that falls when the timer option is given. It draws no random number.
##
## WHO USES IT: tests/fun_probe.gd; tests/capruns_check.gd.

## The lane of the kill and of the shorter timer.
const LANE := "mid"

## True when either option is given.
var on := false
## The team whose middle post the kill takes, -1 for no kill.
var kill_team := -1
## The match second of the kill.
var kill_at := 0.0
## The rebuild timer of a fallen middle post in seconds, 0 for the game's own.
var lock_secs := 0
## Seconds after a post is back at which its inhibitor turret is read again.
var after_secs := 120.0
## Every line printed, for the check.
var lines: Array[String] = []
## True once the kill has been tried.
var _tried := false
## True while the kill itself is running.
var _forcing := false
## The turret readings still due: [match second, team, lane, the fall's tick].
var _after: Array = []
## The posts that are down: "team/lane" -> the tick they fell.
var _down := {}
## The match (start() sets it).
var _world: World


## Read the two options and listen for the posts' changes.
func start(world: World) -> void:
	_world = world
	var kill: Variant = Game.opt("post-kill")
	if kill != null:
		var kv := str(kill).split(":")
		if kv.size() == 2 and (kv[0] == "0" or kv[0] == "1") and kv[1].is_valid_int() and int(kv[1]) > 0:
			kill_team = int(kv[0])
			kill_at = float(int(kv[1]))
		else:
			print("warning: --post-kill needs <0|1>:<second>; ignored")
	var lock: Variant = Game.opt("post-lock-mid")
	if lock != null:
		if str(lock).is_valid_int() and int(str(lock)) > 0:
			lock_secs = int(str(lock))
		else:
			print("warning: --post-lock-mid needs seconds above 0; ignored")
	on = kill_team >= 0 or lock_secs > 0
	if on:
		Events.post_state_changed.connect(_on_state)


## Every tick: the kill when its time has come, and the turret reading after a post is back.
func tick(world: World) -> void:
	if not on:
		return
	if kill_team >= 0 and not _tried and world.time >= kill_at:
		try_kill(world)
	for i in range(_after.size() - 1, -1, -1):
		var a: Array = _after[i]
		if world.time >= float(a[0]):
			_line("POST_AFTER", {"s": int(world.time), "t": a[1], "lane": a[2], "fall": a[3], "turret": turret_state(int(a[1]), str(a[2]))})
			_after.remove_at(i)


## Destroy the named team's middle post if the match is still running and a finished one stands; else say it was not
## done. POST_KILL carries what each team's treasury and every pilot got from the kill (after minus before).
func try_kill(world: World) -> void:
	_tried = true
	var ps := world.defense_posts.site_of(kill_team, LANE)
	if world.phase != "play":
		_line("POST_KILL", {"s": int(world.time), "t": kill_team, "done": false, "why": "match over"})
		return
	if not ps.is_standing():
		_line("POST_KILL", {"s": int(world.time), "t": kill_team, "done": false, "why": "not standing", "state": ps.state})
		return
	var purse: Array = [world.teams[0].treasury, world.teams[1].treasury]
	var had: Array = []
	for p: PilotProfile in world.profiles:
		had.append(p.credits)
	var info := DamageInfo.new()
	info.source_team = Rules.enemy_of(kill_team)
	_forcing = true
	world.combat.kill(ps.post, info)
	_forcing = false
	var pay: Array = []
	for i in had.size():
		var p: PilotProfile = world.profiles[i]
		pay.append([p.team, p.slot, snappedf(p.credits - float(had[i]), 0.1)])
	_line("POST_KILL", {"s": int(world.time), "t": kill_team, "done": true, "tick": ps.destroyed_tick,
		"treasury": [snappedf(world.teams[0].treasury - float(purse[0]), 0.1), snappedf(world.teams[1].treasury - float(purse[1]), 0.1)], "pay": pay})


## Every 5 s: one POST_WATCH line for each post that has fallen and is not back.
func sample(world: World) -> void:
	if not on:
		return
	for key: String in _down.keys():
		var team := int(key.get_slice("/", 0))
		var lane := key.get_slice("/", 1)
		var ps := world.defense_posts.site_of(team, lane)
		var row := {"s": int(world.time), "t": team, "lane": lane, "state": ps.state, "why": world.command.post_blocker(team, lane),
			"treasury": int(world.teams[team].treasury)}
		row.merge(_around(world, team, lane))
		_line("POST_WATCH", row)


## Around the post of `team` on `lane` now: "foe" the nearest enemy ship or minion, "atk" the nearest enemy pilot's
## ship or minion (both -1 for none), "home" [seat, distance from the own Mothership] for each living pilot of `team`,
## "gap" the distance between the Motherships. Empty without both Motherships.
func _around(world: World, team: int, lane: String) -> Dictionary:
	var enemy := Rules.enemy_of(team)
	var ps := world.defense_posts.site_of(team, lane)
	var ms := world.mothership(team)
	var other := world.mothership(enemy)
	if ms == null or other == null:
		return {}
	var foe := -1.0
	var atk := -1.0
	for s: Ship in world.ships:
		if is_instance_valid(s) and s.alive and s.team == enemy:
			var d := s.global_position.distance_to(ps.pos)
			if foe < 0.0 or d < foe:
				foe = d
			if s.profile != null and not s.profile.is_crew and s.profile.role != "admiral" and (atk < 0.0 or d < atk):
				atk = d
	for m: Minion in world.minions:
		if is_instance_valid(m) and m.alive and m.team == enemy:
			var d := m.global_position.distance_to(ps.pos)
			if foe < 0.0 or d < foe:
				foe = d
			if atk < 0.0 or d < atk:
				atk = d
	var home: Array = []
	for p: PilotProfile in world.profiles:
		if p.is_ai_pilot() and p.team == team and p.ship != null and is_instance_valid(p.ship) and p.ship.alive:
			home.append([p.slot, int(p.ship.global_position.distance_to(ms.global_position))])
	return {"foe": int(foe), "atk": int(atk), "home": home, "gap": int(ms.global_position.distance_to(other.global_position))}


## Team `team`'s inhibitor turret on `lane`: "standing" (built), "building" (a replacement in work) or "none".
func turret_state(team: int, lane: String) -> String:
	var found := "none"
	for n: ResourceNode in _world.nodes:
		if n.lane == lane and n.node_kind == "inhibitor" and n.side == team:
			for t in n.slots:
				if t != null and is_instance_valid(t) and t.alive and t.team == team:
					if t.is_built():
						return "standing"
					found = "building"
	return found


## The head line: the seed, the kill, the timer and the time limit.
func header() -> void:
	if on:
		_line("POST_HEAD", {"seed": int(Game.opt("seed", -1)), "kill": str(Game.opt("post-kill", "")), "lock": lock_secs, "secs": int(Game.opt("secs", 3600))})


## The last line, at the end of the watch.
func finish(world: World) -> void:
	if on:
		_line("POST_END", {"s": int(world.time), "winner": world.winner if world.phase != "play" else -1})


## A post changed state (Events.post_state_changed): note the fall, shorten its timer and print the change.
func _on_state(team: int, lane: String, state: String, tick_now: int) -> void:
	var ps := _world.defense_posts.site_of(team, lane)
	var key := "%d/%s" % [team, lane]
	var fell := {}
	if state == PostSite.DESTROYED:
		_down[key] = ps.destroyed_tick
		if lane == LANE and kill_team >= 0 and not _tried and not _forcing:
			_line("PRE_FALL", {"s": int(_world.time), "tick": tick_now, "t": team, "lane": lane})
		if lane == LANE and lock_secs > 0:
			ps.ready_tick = ps.destroyed_tick + lock_secs * TurretSite.TICKS_PER_SECOND
		fell = _around(_world, team, lane)
	elif state == PostSite.STANDING and _down.has(key):
		_after.append([_world.time + after_secs, team, lane, _down[key]])
		_down.erase(key)
	var row := {"s": int(_world.time), "tick": tick_now, "t": team, "lane": lane, "state": state, "forced": _forcing,
		"treasury": int(_world.teams[team].treasury), "turret": turret_state(team, lane)}
	row.merge(fell)
	_line("POST_STATE", row)


## Print one line, the tag then the JSON, and keep it.
func _line(tag: String, data: Dictionary) -> void:
	var text := tag + " " + JSON.stringify(data)
	lines.append(text)
	print(text)
