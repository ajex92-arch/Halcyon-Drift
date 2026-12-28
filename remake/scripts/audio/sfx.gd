class_name Sfx
extends Node
## WHAT THIS IS: the sound player. It plays the short beeps, zaps and booms
## of the match (shots, hits, explosions, button clicks). There are no
## sound files: every sound is made by maths when the game starts (ported
## from version 1 of the game).
##
## HOW IT WORKS:
##   1. _ready() makes 14 "voices" (AudioStreamPlayer nodes; each plays one
##      sound at a time) and builds ("bakes") every sound once from simple
##      tones and hiss, using SfxSynth.
##   2. The simulation sends Events.cue(name, pos) whenever something makes
##      a noise. _on_cue() hands them to _play(), which plays the ones the player would hear: on or near
##      the screen, not hidden in the fog of war, and louder near the middle
##      of the view (_gain_at). Cues at Vector2.ZERO are interface sounds
##      and are always heard (so is the "alarm" HudAlarm sounds for a Bomber's
##      run aimed at your ship). Unknown cue names are ignored. The two hit
##      cues "hit" and "shield_hit" are not played from here: hits arrive by
##      the hit route (see step 6).
##   3. Noisy cue names have a short minimum gap between two plays
##      (MIN_GAP), so a 30-ship brawl doesn't turn into noise.
##   4. The voices take turns; when all 14 are busy, the sound that started
##      longest ago is cut off to play the new one.
##   5. Spoken team calls arrive as Events.callout(line, team). _on_callout()
##      plays a line only when the team on screen is the team that said it
##      (CalloutData.hears). A call ignores position and fog, so it is heard
##      wherever the speaker is on the map. Each line is a short placeholder
##      tone pattern baked from CalloutData until recorded voices exist.
##   6. The hit route. While the human flies (the hit crosses' own test), a hit
##      of your own ship on another unit plays ONE of three new sounds and never
##      the old one: shot_shield (the shields took it all), shot_hull (the
##      enemy's hull took damage) or shot_ping (the hit broke a shield zone,
##      zone over hull over shield), and a unit your shot kills plays shot_ping
##      too. These three are heard at full volume with no place, distance or fog
##      fade, like an interface sound. A hit on your ship plays today's "hit" (the
##      hull was hurt) or "shield_hit" (the shields took it all) at your ship.
##      Another ship's hit while you fly plays nothing. While the human does not
##      fly (the command view, docked, a spectator, an all-computer match with a
##      window), every hit sounds as it always did. hit_route() and kill_route()
##      decide this from plain values; the simulation's own cues are unchanged.
##
## WHO USES IT: main.gd makes one only when there is a window (and the HUD
## scene exists) and calls setup(world). It listens to Events.cue, which
## weapons, combat, effects, ships, the mothership and the hangar send, to
## Events.hit_landed and Events.unit_killed, which combat sends (the hit
## route), and to Events.callout, which CalloutData.say sends.
##
## To add a sound: bake it in _ready() under the cue name the simulation
## sends. The pilot's ring sends two warning beeps: "torp_warn" (a torpedo is
## coming, TORP_WARN_HZ) and "energy_empty" (the battery cannot pay a gun,
## ENERGY_EMPTY_HZ, a lower tone so the two are told apart by ear). The same ring sends "lance_ready" (a two-note rise) when your
## Lance's bolt has recharged. WeaponMount sends "lance_fire" (a short crack) when that bolt leaves.
## The team pings have seven cues of their own (PingSounds: Look here, Attack, Defend, Retreat, Danger, "On my way" and
## "Can't"), each done within 0.25 s, and a quiet twin of each kind for a merged repeat; PingCues sends them by name
## ("ping_attack", "ping_attack_soft", ...) and no ping cue has a MIN_GAP entry. They are baked after the callouts, from their own
## random numbers seeded 1 (never _rng), so the older sounds and their play-time pitch draws stay as they were.
##
## Note: the hiss sounds and the small random pitch changes use Sfx's own
## random numbers (_rng), never the game's shared random sequence. So
## sounds can't change the match: with or without a window, the same
## --seed plays the same match.

## How loud all sounds are, as a 0..1 share of full volume.
const MASTER := 0.22
## How many sounds can play at the same time.
const VOICES := 14
## The smallest gap (seconds of real time) between two plays of the same
## cue. Cues not listed here have no gap.
const MIN_GAP := {"fire": 0.06, "pd": 0.08, "flak": 0.08, "shell": 0.1, "torp": 0.12, "hit": 0.05,
	"shield_hit": 0.05, "boom": 0.08, "bump": 0.2, "alarm": 0.6, "torp_warn": 0.34, "energy_empty": 0.4,
	"shot_shield": 0.08, "shot_hull": 0.08, "shot_ping": 0.12, "lance_ready": 0.2, "lance_fire": 0.1, "life_warn": 1.0}
## The fixed seed of the Lance fire crack's hiss layer: its own random numbers, never _rng, so no older sound moves.
const LANCE_CRACK_SEED := 2207
## The pitch (Hz) of the torpedo warning's beep.
const TORP_WARN_HZ := 1040.0
## The pitch (Hz) of the empty-energy beep: an octave under the torpedo warning's, so the two sound different.
const ENERGY_EMPTY_HZ := 520.0
## The cue name of the first-loss warning sound (PingWarn sends it; a stream of its own, not a PingSounds cue).
const SQUAD_WARN := "squad_warn"
## The three falling notes of the warning sound, each [pitch in Hz, length in seconds, start in seconds] (GUESS: stand-ins,
## sine tones, no hiss).
const SQUAD_WARN_NOTES := [[440.0, 0.08, 0.0], [352.0, 0.08, 0.10], [280.0, 0.10, 0.20]]
## The loudness of each warning note (GUESS: about 0.41 of the Danger ping's peak by the game's bake).
const SQUAD_WARN_PEAK := 0.037
## The length in seconds of the baked warning sound (GUESS).
const SQUAD_WARN_LEN := 0.30
## The cue name of the dry field alert's sound (AlertRules sends it): two soft sine notes, one after the other.
const DRONE_WAIT := "drone_wait"
## The cue name of the sound for your own shot that the shields took all of (a short glassy tick).
const SHOT_SHIELD := "shot_shield"
## The cue name of the sound for your own shot that damaged the enemy's hull (a dull thunk).
const SHOT_HULL := "shot_hull"
## The cue name of the sound for your own shot that broke a shield zone, or killed a unit (a rising ping).
const SHOT_PING := "shot_ping"

## The running match (for the camera, the fog and the viewing team). Set
## by setup().
var world: World = null
## The baked sounds: cue name -> sound (AudioStreamWAV).
var _streams := {}
## The voices (sound player nodes), used in turn.
var _players: Array[AudioStreamPlayer] = []
## Which voice plays the next sound (an index into _players).
var _next := 0
## When each cue name last played: cue name -> seconds since the game
## started (real time, not match time).
var _last := {}
## Sfx's own random numbers (hiss and pitch changes). _ready() seeds it, so
## the sounds are the same every run.
var _rng := RandomNumberGenerator.new()
## How many times each spoken line was started: line id -> count. Kept so a
## check can read what played.
var callouts_heard := {}
## How many times each sound cue was started: cue name -> count (raised only when a sound really starts, after the
## gap and the loudness test). Kept so a check can read what played.
var cues_heard := {}
## When each spoken line last played: line id -> seconds since the game
## started (real time, not match time).
var _last_callout := {}


## Godot calls this when Sfx is added to the game. Make the voices, bake
## every sound, and start listening for cues. The hiss layers take their
## random numbers from _rng in bake order, so keep the order to keep the
## same sounds.
func _ready() -> void:
	# Step 1: the voices.
	for i in VOICES:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_players.append(p)
	# Step 2: bake the sounds, with our random numbers started from the same
	# seed every run. Each one is a length in seconds and a list of
	# layers that are mixed together:
	#   SfxSynth.tone(pitch in Hz, length s, wave shape, loudness 0..1,
	#                 pitch slide in Hz)
	#   SfxSynth.noise(length s, loudness 0..1, random numbers)   (hiss)
	# Weapons: "fire" (bolts, lances and every other weapon kind without a
	# sound of its own), point defence, torpedo, flak, shell.
	_rng.seed = 1
	_streams["fire"] = SfxSynth.bake(0.09, [SfxSynth.tone(560.0, 0.07, "square", 0.08, -300.0)])
	_streams["pd"] = SfxSynth.bake(0.05, [SfxSynth.tone(900.0, 0.04, "square", 0.04, -200.0)])
	_streams["torp"] = SfxSynth.bake(0.24, [SfxSynth.tone(140.0, 0.22, "saw", 0.12, -60.0), SfxSynth.noise(0.12, 0.08, _rng)])
	_streams["flak"] = SfxSynth.bake(0.1, [SfxSynth.noise(0.09, 0.12, _rng), SfxSynth.tone(220.0, 0.08, "square", 0.06, -80.0)])
	_streams["shell"] = SfxSynth.bake(0.18, [SfxSynth.tone(110.0, 0.16, "saw", 0.12, -40.0), SfxSynth.noise(0.1, 0.1, _rng)])
	# Hits and explosions: a hull hit, a shield hit, a ship blowing up.
	_streams["hit"] = SfxSynth.bake(0.06, [SfxSynth.noise(0.05, 0.1, _rng)])
	_streams["shield_hit"] = SfxSynth.bake(0.07, [SfxSynth.tone(1200.0, 0.05, "sine", 0.05, -500.0)])
	_streams["boom"] = SfxSynth.bake(0.32, [SfxSynth.noise(0.28, 0.2, _rng), SfxSynth.tone(90.0, 0.3, "sine", 0.16, -40.0)])
	# Interface: a click, a purchase (two rising notes), a warning buzz.
	_streams["ui"] = SfxSynth.bake(0.06, [SfxSynth.tone(680.0, 0.05, "square", 0.05, 0.0)])
	_streams["buy"] = SfxSynth.bake(0.12, [SfxSynth.tone(520.0, 0.06, "triangle", 0.07, 0.0), SfxSynth.tone(780.0, 0.1, "triangle", 0.06, 0.0)])
	_streams["warn"] = SfxSynth.bake(0.16, [SfxSynth.tone(320.0, 0.14, "saw", 0.07, -80.0)])
	# Ship actions: launch (rising), special ability (rising), repair (two
	# soft notes), bumping into something (a thud).
	_streams["launch"] = SfxSynth.bake(0.2, [SfxSynth.tone(200.0, 0.18, "saw", 0.08, 220.0)])
	_streams["special"] = SfxSynth.bake(0.18, [SfxSynth.tone(300.0, 0.16, "triangle", 0.08, 400.0)])
	_streams["repair"] = SfxSynth.bake(0.2, [SfxSynth.tone(440.0, 0.12, "sine", 0.06, 0.0), SfxSynth.tone(660.0, 0.18, "sine", 0.05, 0.0)])
	_streams["bump"] = SfxSynth.bake(0.1, [SfxSynth.noise(0.08, 0.14, _rng), SfxSynth.tone(70.0, 0.08, "sine", 0.1, 0.0)])
	# The alarm for the pilot a Bomber's run is aimed at: two short tones, one
	# after the other (the second tone's samples are added to the end of the first).
	var alarm := SfxSynth.tone(880.0, 0.08, "square", 0.07, 0.0)
	alarm.append_array(SfxSynth.tone(660.0, 0.1, "square", 0.07, 0.0))
	_streams["alarm"] = SfxSynth.bake(0.3, [alarm])
	# The beep of the pilot's torpedo warning (ShipRing): one short high tone, sent faster as the nearest torpedo gets closer.
	_streams["torp_warn"] = SfxSynth.bake(0.07, [SfxSynth.tone(TORP_WARN_HZ, 0.05, "square", 0.06, 0.0)])
	# The beep of the pilot's empty-energy warning (ShipRing): one short low tone with no hiss layer, so it draws no random number.
	_streams["energy_empty"] = SfxSynth.bake(0.1, [SfxSynth.tone(ENERGY_EMPTY_HZ, 0.08, "square", 0.06, 0.0)])
	# The Battlecruiser's Broadside charge: the explosion's own sound (nothing new is baked, so the
	# random numbers above stay in order), played lower and longer in _play().
	_streams["broadside_charge"] = _streams["boom"]
	# The damage model's warning (LifeWatch): today's "warn", played lower.
	_streams["life_warn"] = _streams["warn"]
	# The spoken callout lines: one placeholder stream per line of CalloutData.
	# They take no random numbers, so every sound above keeps its own.
	for id: String in CalloutData.ORDER:
		_streams["callout_" + id] = _bake_callout(CalloutData.LINES[id]["notes"])
	# The team pings' cues (PingSounds): seven sounds and a quiet twin of each kind of ping. They are baked after
	# everything above and from their own random numbers (seeded 1), never _rng, so no older sound changes and the
	# pitch draws made at play time do not move. They have no minimum gap (MIN_GAP names no ping cue).
	var ping_rng := RandomNumberGenerator.new()
	ping_rng.seed = 1
	for ping_id: String in PingSounds.IDS:
		_streams[PingSounds.cue_name(ping_id, false)] = PingSounds.bake(ping_id, false, ping_rng)
		if ping_id in PingSounds.SOFT_IDS:
			_streams[PingSounds.cue_name(ping_id, true)] = PingSounds.bake(ping_id, true, ping_rng)
	# The three sounds for your own shots (starting values, to be tuned): tones only with no hiss layer, so they draw no
	# random number and every older sound keeps its own bytes. They come after the callouts for the same reason.
	_streams[SHOT_SHIELD] = SfxSynth.bake(0.06, [SfxSynth.tone(1500.0, 0.04, "sine", 0.05, -300.0)])
	_streams[SHOT_HULL] = SfxSynth.bake(0.07, [SfxSynth.tone(300.0, 0.05, "square", 0.07, -120.0)])
	_streams[SHOT_PING] = SfxSynth.bake(0.14, [SfxSynth.tone(880.0, 0.12, "triangle", 0.07, 660.0)])
	# The Lance's "ready" sound (ShipRing sends it when the bolt's recharge ends): a two-note rise, tones only (no random number),
	# baked after the shot sounds so every older stream keeps its bytes. The second note starts 0.06 s in.
	_streams["lance_ready"] = SfxSynth.bake(0.16, [SfxSynth.tone(660.0, 0.06, "triangle", 0.06, 0.0), SfxSynth.delayed(SfxSynth.tone(990.0, 0.08, "triangle", 0.06, 0.0), 0.06)])
	# The Lance's fire crack (WeaponMount sends "lance_fire" when the bolt leaves): a short hiss and a falling square tone. The hiss
	# comes from its own generator with a fixed seed, never _rng, so every older stream (the seeded hiss layers included) is as before.
	var crack_rng := RandomNumberGenerator.new()
	crack_rng.seed = LANCE_CRACK_SEED
	_streams["lance_fire"] = SfxSynth.bake(0.08, [SfxSynth.noise(0.04, 0.12, crack_rng), SfxSynth.tone(2200.0, 0.03, "square", 0.06, -1600.0)])
	# The first-loss warning (PingWarn sends SQUAD_WARN): three falling sine notes, tones only (no random number, so every older
	# stream keeps its bytes), baked after the ping block and the sounds that follow it; it is not a PingSounds cue.
	var warn_layers: Array = []
	for n: Array in SQUAD_WARN_NOTES:
		warn_layers.append(SfxSynth.delayed(SfxSynth.tone(float(n[0]), float(n[1]), "sine", SQUAD_WARN_PEAK, 0.0), float(n[2])))
	_streams[SQUAD_WARN] = SfxSynth.bake(SQUAD_WARN_LEN, warn_layers)
	# The dry field alert (GUESS: two notes, a lower then a higher one, as loud as the warning above). Tones only and baked
	# last, so every older stream keeps its bytes.
	_streams[DRONE_WAIT] = SfxSynth.bake(0.22, [SfxSynth.tone(392.0, 0.08, "sine", SQUAD_WARN_PEAK, 0.0), SfxSynth.delayed(SfxSynth.tone(523.0, 0.1, "sine", SQUAD_WARN_PEAK, 0.0), 0.11)])
	# Step 3: listen for cues, spoken calls, hits and kills from the simulation.
	Events.cue.connect(_on_cue)
	Events.callout.connect(_on_callout)
	Events.hit_landed.connect(_on_hit_landed)
	Events.unit_killed.connect(_on_unit_killed)


## Stop listening to hits and kills when Sfx leaves the tree (the way HitMarkers does).
func _exit_tree() -> void:
	if Events.hit_landed.is_connected(_on_hit_landed):
		Events.hit_landed.disconnect(_on_hit_landed)
	if Events.unit_killed.is_connected(_on_unit_killed):
		Events.unit_killed.disconnect(_on_unit_killed)


## Remember the running match `w`. main.gd calls this right after adding
## Sfx to the game.
func setup(w: World) -> void:
	world = w


## Bake one spoken line's placeholder sound from its `notes` (CalloutData.LINES: each note is
## [pitch in Hz, length in seconds, wave shape]). The notes are joined one after the other, the way
## the alarm's two tones are. Takes no random numbers.
func _bake_callout(notes: Array) -> AudioStreamWAV:
	# Step 1: one tone per note, its samples added to the end of the line.
	var samples := PackedFloat32Array()
	var total := 0.0
	for n: Array in notes:
		samples.append_array(SfxSynth.tone(float(n[0]), float(n[1]), str(n[2]), 0.07, 0.0))
		total += float(n[1])
	# Step 2: mix the line into one sound.
	return SfxSynth.bake(total, [samples])


## A spoken team call arrived (Events.callout): play line `line` if the team on screen is the team
## `team` that said it. Position, camera and fog play no part: a call is heard wherever the speaker is.
func _on_callout(line: String, team: int) -> void:
	# Step 1: an id with no baked stream is ignored.
	if not _streams.has("callout_" + line):
		return
	# Step 2: only the sender's team hears it (a spectator as CalloutData.SPECTATOR_HEARS says).
	var viewer := world.viewer_team if world != null else -1
	if not CalloutData.hears(viewer, team):
		return
	# Step 3: too soon after the same line? Skip it (Danger has no gap).
	var now := Time.get_ticks_msec() / 1000.0
	if now - float(_last_callout.get(line, -1.0)) < CalloutData.gap_of(line):
		return
	# Step 4: play it on the next voice in turn, at its own loudness and the normal pitch.
	_last_callout[line] = now
	var p := _players[_next]
	_next = (_next + 1) % _players.size()
	p.stream = _streams["callout_" + line]
	p.volume_db = linear_to_db(MASTER * CalloutData.VOICE_GAIN)
	p.pitch_scale = 1.0
	p.play()
	callouts_heard[line] = int(callouts_heard.get(line, 0)) + 1


## A sound cue arrived (Events.cue): play sound `cue` for world position
## `pos`, if the player would hear it. Vector2.ZERO = an interface sound.
## The hit cues "hit" and "shield_hit" are not played here: the simulation still sends them for every hit, but the sound of a hit
## arrives by the hit route (_on_hit_landed), which decides who hears which one.
func _on_cue(cue: String, pos: Vector2) -> void:
	if cue == "hit" or cue == "shield_hit":
		return
	_play(cue, pos)


## Which sound a hit makes (a pure function of plain values). `flying`: the human flies a living ship; `shooter`: the hit is your
## own ship's; `target`: the hit landed on your ship; `hull_dmg`: what the hull took (0 when the shields took it all);
## `zone_broke`: the hit emptied a shield zone. Not flying: today's sounds for every hit ("hit" when the hull took damage, else
## "shield_hit"). Flying and your shot: SHOT_PING when a zone broke, else SHOT_HULL when the hull took damage, else SHOT_SHIELD.
## Flying and a hit on you: "hit" or "shield_hit" as today. Flying and neither: "" (silent).
static func hit_route(flying: bool, shooter: bool, target: bool, hull_dmg: float, zone_broke: bool) -> String:
	var old := "hit" if hull_dmg > 0.0 else "shield_hit"
	if not flying:
		return old
	if shooter:
		if zone_broke:
			return SHOT_PING
		return SHOT_HULL if hull_dmg > 0.0 else SHOT_SHIELD
	if target:
		return old
	return ""


## Which sound a kill makes: SHOT_PING only when the human flies and the killing blow is your own ship's, else "" (silent).
static func kill_route(flying: bool, shooter: bool) -> String:
	return SHOT_PING if flying and shooter else ""


## Does the human fly a living ship now (the hit crosses' own test)?
func _flying() -> bool:
	var me := world.human if world != null else null
	return not (me == null or me.state != "flying" or me.ship == null or not is_instance_valid(me.ship) or not me.ship.alive)


## Is `info` a blow of the human's own ship? (A hit by your drones or other things you launched is not your shot.)
func _is_my_shot(info: RefCounted) -> bool:
	var d := info as DamageInfo
	return d != null and world != null and world.human != null and d.source != null and is_instance_valid(d.source) and d.source == world.human.ship


## A hit landed (Events.hit_landed): play the sound the hit route gives, if any. Your own shots play a new sound with no place
## (heard at full volume, like an interface sound); a hit on your ship plays the old sound at your ship; with no world it routes as
## not flying (today's sounds).
func _on_hit_landed(target: Node, info: RefCounted, hull_dmg: float, zone_broke: bool) -> void:
	if target == null or not is_instance_valid(target):
		return
	var flying := _flying()
	var shooter := flying and _is_my_shot(info)
	var mine := flying and world.human.ship == target
	var cue := hit_route(flying, shooter, mine, hull_dmg, zone_broke)
	if cue == "":
		return
	if cue in [SHOT_SHIELD, SHOT_HULL, SHOT_PING]:
		_play(cue, Vector2.ZERO)
	else:
		_play(cue, (target as Node2D).global_position if target is Node2D else Vector2.ZERO)


## A unit was destroyed (Events.unit_killed): a unit your own shot killed plays SHOT_PING (a killing hit that also broke a zone
## plays one ping, because the ping's gap holds the second back).
func _on_unit_killed(_unit: Node, info: RefCounted) -> void:
	var flying := _flying()
	var cue := kill_route(flying, flying and _is_my_shot(info))
	if cue != "":
		_play(cue, Vector2.ZERO)


## Play sound `cue` for world position `pos`, if the player would hear it. Vector2.ZERO = an interface sound.
func _play(cue: String, pos: Vector2) -> void:
	# Step 1: unknown names are ignored.
	if not _streams.has(cue):
		return
	# Step 2: too soon after the same cue? Skip it (MIN_GAP).
	var now := Time.get_ticks_msec() / 1000.0
	if now - float(_last.get(cue, -1.0)) < float(MIN_GAP.get(cue, 0.0)):
		return
	# Step 3: how loud, from where it is (interface sounds: full volume).
	# Too quiet to matter (0.02 or less, such as off screen or in the fog)?
	# Skip it.
	var gain := 1.0
	if pos != Vector2.ZERO and world != null and world.camera != null:
		gain = _gain_at(pos)
		if gain <= 0.02:
			return
	# Step 4: play it on the next voice in turn. Volume is set in decibels
	# (the usual loudness scale), turned from the 0..1 loudness.
	_last[cue] = now
	var p := _players[_next]
	_next = (_next + 1) % _players.size()
	p.stream = _streams[cue]
	p.volume_db = linear_to_db(MASTER * gain)
	# Shots and hits get a small random pitch change, so a burst of the
	# same sound doesn't sound robotic.
	p.pitch_scale = _rng.randf_range(0.93, 1.07) if cue in ["fire", "pd", "hit", "flak"] else 1.0
	# The Broadside charge is the explosion sound pitched well down: low and long.
	if cue == "broadside_charge":
		p.pitch_scale = 0.6
	elif cue == "life_warn":
		p.pitch_scale = LifePanel.PITCH
	p.play()
	cues_heard[cue] = int(cues_heard.get(cue, 0)) + 1


## How loud (0..1) a sound at world position `pos` should be. Full volume
## (1) in the middle third of the view, falling to 0.5 at the screen's
## edge and about 0.28 at 1.3 times that distance; further away it is
## silent (0). Also silent inside the viewing team's fog of war.
func _gain_at(pos: Vector2) -> float:
	# Step 1: half the view's size, in world units (screen pixels / zoom).
	var cam := world.camera
	var half := get_viewport().get_visible_rect().size * 0.5 / cam.zoom.x
	# Step 2: how far out the point is: 0 at the centre, 1 on the edge of
	# the screen (measured across or up-down, whichever is further out).
	var off := (pos - cam.global_position).abs()
	var k := maxf(off.x / maxf(1.0, half.x), off.y / maxf(1.0, half.y))
	if k > 1.3:
		return 0.0
	# Step 3: hidden in the fog for the team on screen? Silent. (A
	# spectator, viewer_team -1, hears everything, and so does anyone while the No fog option is on: FogOff.)
	if world.viewer_team >= 0 and not FogOff.is_on() and not world.vision.is_visible(world.viewer_team, pos):
		return 0.0
	# Step 4: fade with distance from the centre, never below 0.15.
	return clampf(1.25 - k * 0.75, 0.15, 1.0)
