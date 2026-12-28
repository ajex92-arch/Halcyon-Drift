extends Node
## WHAT THIS IS: the game's notice board (the autoload "Events"). When
## something happens in the match (a ship is destroyed, research finishes,
## a weapon fires), the game posts a "signal" here, and any screen, the
## sound player or a test that cares can listen for it.
##
## HOW IT WORKS: a "signal" is a named message with a few values attached.
## The simulation (the part of the code that runs the match) "emits"
## (sends) them; a listener "connects" one of its functions, which Godot
## then calls with those values. The simulation never waits for a listener
## or depends on one, so a run with no window (no HUD, no sound) plays
## exactly the same match. An "autoload" is a script Godot starts before
## everything else; every file can reach it by its name, `Events`.
##
## WHO USES IT: each signal below names who sends it and who listens. The
## main listeners are the HUD (hud.gd and its parts), the sound player
## (Sfx), main.gd (match_over) and several tests.
##
## The object values have loose types (Node, RefCounted), so this small
## file does not need the game's own classes; each note names the real
## type.

## A line for the news feed. `tone` is "info" (news for everyone) or
## "team" (one team's news: the HUD shows it in another colour and hides
## it from the other team's screen). The HUD treats every tone other than
## "info" the same way. `team` is whose news it is (-1 = everyone's).
## Sent by match_rules.gd, mothership.gd, team_defense.gd, team_drones.gd,
## team_strain.gd and admiral_siege.gd; the HUD news feed shows it.
signal feed(text: String, tone: String, team: int)
## A short pop-up message for the human, such as "Flight assist on". Sent
## by the hangar screens, the admiral board, the command overlay, the
## player controller and WorldHangar; the HUD shows it.
signal toast(text: String)
## A unit (a Unit) died. `info` is the DamageInfo of the killing blow
## (who hit it, from which team, with what). Sent by combat.gd; the HUD
## (kill lines), Sfx (the ping for a unit your own shot killed) and several tests listen.
signal unit_killed(unit: Node, info: RefCounted)
## A captain has left their ship (`ship`, now a wreck: ShipWreck.abandon()); the HUD and the death card's log listen.
signal ship_abandoned(ship: Node)
## A turret (a Turret) was destroyed. `by_team` is the other team, which
## gets the reward. Sent by economy.gd; the HUD and tests/match_probe.gd
## listen.
signal turret_destroyed(turret: Node, by_team: int)
## Team `team` finished research `id` (a tech id). Sent by team_tech.gd;
## the HUD listens.
signal research_done(team: int, id: String)
## Team `team` finished building facility `id` onto its mothership. Sent
## by team_tech.gd; the HUD listens.
signal facility_done(team: int, id: String)
## A pilot (`profile`, a PilotProfile) earned `amount` credits. `reason` is
## a short word such as "minion", "assist", "ore" or "stipend". Sent by
## PilotProfile.earn(); the HUD listens.
signal credits_earned(profile: RefCounted, amount: float, reason: String)
## A dead pilot (`profile`, a PilotProfile) is back in the hangar, ready to
## launch. Sent by MatchRules (match_rules.gd); the HUD listens.
signal respawned(profile: RefCounted)
## The match is over. `winner` is the winning team (0 = Aurelian,
## 1 = Vhorr); `reason` is the text, such as "The Cinder mothership was
## destroyed." (internal label; the end screen swaps it for Vhorr). Sent by MatchRules; main.gd and the HUD listen.
signal match_over(winner: int, reason: String)
## A turret site changed state: `site_id` is the site's id (the ResourceNode's
## node_id), `state` its new state (TurretSite.OPEN, BUILDING, HELD, LOCKED, and at
## a shared jungle site CONTESTED or CLEAR), `team` the team the state belongs to
## (the holder; the team inside for CLEAR; -1 for nobody) and `tick` the World's
## tick number (World.tick_count) at the change. One message per change. Sent by
## TurretSite.update(); tests and the news feed listen.
signal site_state_changed(site_id: String, state: String, team: int, tick: int)
## A lane defense post changed state: `team` and `lane` name the post, `state`
## is its new state (PostSite.STANDING, DESTROYED, READY or BUILDING) and `tick`
## the World's tick number (World.tick_count) at the change. One message per
## change. Sent by PostSite.update(); tests and the HUD listen.
signal post_state_changed(team: int, lane: String, state: String, tick: int)
## A minion (`m`, a Minion) has just launched from its mothership with a
## minion wave. Sent by MinionDirector
## right after the minion is made and before it takes its first step; only
## feature modules listen (BreachFeature, BreachExtraFeature,
## LanespawnFeature). `wave_id` is the director's next_wave at that moment,
## the same number for every minion of one wave.
signal minion_launched(m: Node, wave_id: float)
## A sound cue at world position `pos` (in world units; 1 world unit is
## about one pixel at normal zoom). Vector2.ZERO means an interface sound
## that is always heard. The names sent today: "fire", "pd", "flak",
## "shell" and "torp" (weapon shots, by weapon kind), "hit", "shield_hit",
## "boom", "bump", "launch", "ui", "buy", "warn", "special" and "repair", and the Lance's
## "lance_ready" (your own bolt has recharged; an interface sound) and "lance_fire" (a Lance's bolt leaves).
## Sent by weapons, combat, effects, ships, the mothership and the hangar;
## only Sfx listens and plays them.
signal cue(name: String, pos: Vector2)
## A spoken team call or reply: `line` is an id of CalloutData.ORDER, `team` the team that says it.
## Sent by CalloutData.say; only Sfx listens, and it plays the line only for the team on screen.
signal callout(line: String, team: int)
## An admiral order finished. `action` names the order, `ok` says whether
## it worked, and `message` is "" on success or the reason it failed. Sent
## by AdmiralCommand; the HUD listens.
signal admiral_result(team: int, action: String, ok: bool, message: String)
## The computer admiral of `team` took the field in its own ship (`started`
## true, `reason` is why: "defend", "pilots_down" or a test's forced name) or
## its trip ended (`started` false, `reason` is how: "docked", "destroyed"
## or "match_end"). Sent by AdmiralField, once per trip start and end; tests
## listen (tests/seats_probe.gd, tests/admiral_audit.gd). The trips are also
## kept in AdmiralField.trips.
signal admiral_field(team: int, started: bool, reason: String)
## Measurement only: a hit was applied to `target` (a Unit). `info` is the
## hit's DamageInfo (who hit, with what), `amount` the damage after every
## damage rule and feature hook (before shields), and `hull_dmg` what the
## hull took after the shields and armour (0 when the shields soaked it
## all). Sent by Combat.apply_damage(), but ONLY while
## world.combat.emit_damage_events is true, which only probes turn on
## (tests/fun_probe.gd and tests/pilot_audit.gd); the game itself never
## listens. For a killing hit
## it comes just before unit_killed.
signal damage_applied(target: Node, info: RefCounted, amount: float, hull_dmg: float)
## S7A: a hit was applied to `target` (a Unit): `info` is the hit's DamageInfo, `hull_dmg` what the hull took (0 when the shields
## soaked it all) and `zone_broke` is true when the hit emptied a shield zone of the target (the zone's flash had just started). Sent
## by Combat.apply_damage() for every applied hit, whatever emit_damage_events says, but never in --sim-only runs (nothing is drawn
## there). Only the HUD's hit markers (HitMarkers) and the sound player (Sfx, its hit route) listen; the simulation never does, and the emit writes no field.
signal hit_landed(target: Node, info: RefCounted, hull_dmg: float, zone_broke: bool)
## Something happened that a team may want to hear about: `ev` is one record of
## the World's event stream (RtsEvents): {tick, kind, team, pos, uid, data}, for
## example an order carried out or refused, research done, a turret lost, a ship
## lost, the mothership under attack. Sent by RtsEvents.push() for every record;
## the alert list reads the same stream, and a screen may connect to show a
## toast. Nothing in the simulation listens.
signal rts_event(ev: Dictionary)
