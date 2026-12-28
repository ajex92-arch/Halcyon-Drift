class_name LifeWatch
extends RefCounted
## WHAT THIS IS: the warnings of the damage model to the human about their own ship: a new breach, the air gone, the crew low,
## the breaches sealed and, for a small craft, the cockpit low. Words and one sound; it changes nothing in the match.
## HOW IT WORKS: Hud puts its life_tick() among the world's tick hooks, so it samples once every simulation tick. It reads the
## crew and the cockpit themselves, never the meter. step() is pure: it compares two samples and names the moment, on the raw
## thousandths of crew. A new ship starts silent. A further breach on a holed ship sounds at most once in LifePanel.AGAIN_S
## seconds and always shows; a whole or sealed ship's next breach sounds at once. With the crew low a breach's words carry the crew
## too. The other warnings come once, and again after a sealing; the cockpit's once until it is mended above the warning's share.
## With the model off a tick costs one flag.
## WHO USES IT: Hud.

## The words of each moment; %d marks the real seconds or percent of that moment.
const WORDS := {
	"breach": "Breach: air for %d s. Dock, or find a repair drone.",
	"breach_low": "Crew at %d%%, another breach: air for %d s. Dock now.",
	"no_air": "No air: the crew is dying, %d s left. Dock, or find a repair drone.",
	"low_drain": "Crew at %d%%: %d s left. Dock now.",
	"low": "Crew at %d%%. Dock now: only docking brings crew back.",
	"sealed": "Breaches sealed: the crew is safe until the next hit.",
	"cockpit": "Cockpit at %d%%. At 0%% you die with the ship. Dock, or use a repair kit.",
}

## The moments whose words name the abandon key, for a ship with an escape Scout (ShipWreck).
const ABANDON_LINES := ["low", "low_drain", "breach_low"]

## The last sample, {} with no ship to watch.
var _before := {}
## The warnings already given since the last sealing.
var _said := {}
## The match time of the last breach warning.
var _breach_at := -INF
## The words of the warning last shown, "" for none.
var _shown := ""
## The match times of the breaches of the human's ship, kept for its death card: {"uid", "breach" (the first of the breaches
## that are open now), "air" (when the air ran out)}.
var _times := {}


## One tick of the human's live ship `ship` (null for none): write down when it was first breached and when its air ran out.
## With every breach sealed both times are forgotten.
func note(ship: Ship) -> void:
	if ship == null or ship.air_crew == null:
		return
	if _times.get("uid", -1) != ship.uid:
		_times = {"uid": ship.uid}
	var c := ship.air_crew
	if c.open.is_empty():
		_times.erase("breach")
		_times.erase("air")
		return
	if not _times.has("breach"):
		_times["breach"] = ship.world.time
	if c.air == 0 and not _times.has("air"):
		_times["air"] = ship.world.time


## The times note() wrote for the ship `uid`, {} for another ship.
func times_of(uid: int) -> Dictionary:
	return _times if _times.get("uid", -1) == uid else {}


## A sample of `ship`, none for no ship, a dead one, one that does not die by function and one with nothing to warn about. A ship
## with a crew gives its crew, air and breaches; a small craft its cockpit (whole percent, and whether it is at the warning's share).
## "abandon": the words may name the key, which is when it would start the count: not while one runs (it means "stay aboard"
## then) and not in the Admiral's command view.
static func sample(ship: Ship) -> Dictionary:
	if ship == null or not is_instance_valid(ship) or not ship.by_function or not ship.alive:
		return LifePanel.NONE
	var c := ship.air_crew
	if c != null:
		return {"uid": ship.uid, "holes": c.open.size(), "air": c.air, "alive": c.alive, "full": c.full, "air_s": LifePanel.air_s(c), "crew_s": LifePanel.crew_s(c), "abandon": ship.can_abandon and ship.abandon_at == 0 and not ship.world.mode3()}
	if ship.parts == null or ship.parts.cockpit < 0:
		return LifePanel.NONE
	var i: int = ship.parts.cockpit
	var top := int((ship.parts.rows[i] as Dictionary)["hp_max"])
	return {"uid": ship.uid, "holes": 0, "cockpit": ShipMeter.pct(float(ship.parts.hp[i]) / float(top)), "low": ship.parts.hp[i] * 100 <= top * LifePanel.WARN_PCT}


## The moment between sample `before` and sample `now`, "" for none. Of two at once the later of "breach", "no_air" and "low"
## (or "low_drain") wins; "sealed" is named only when none of them is. A "breach" is every growth of the count of breaches,
## but for one that comes with the air already gone: it changes nothing the player is told.
static func step(before: Dictionary, now: Dictionary) -> String:
	if before.is_empty() or now.is_empty() or before["uid"] != now["uid"]:
		return ""
	if now.has("cockpit"):
		return "cockpit" if now["low"] and not before["low"] else ""
	var out := ""
	var holed: bool = now["holes"] > 0
	var drains: bool = holed and now["air"] == 0 and now["alive"] > 0
	if now["holes"] > before["holes"] and (before["holes"] == 0 or now["air"] > 0):
		out = "breach"
	if drains and not (before["holes"] > 0 and before["air"] == 0):
		out = "no_air"
	if now["alive"] > 0 and now["alive"] * 100 <= now["full"] * LifePanel.WARN_PCT and before["alive"] * 100 > before["full"] * LifePanel.WARN_PCT:
		out = "low_drain" if drains else "low"
	if out == "" and before["holes"] > 0 and not holed:
		out = "sealed"
	return out


## The words of moment `key` with the numbers of sample `now`.
static func words(key: String, now: Dictionary) -> String:
	if key == "cockpit":
		return WORDS[key] % now["cockpit"]
	if bool(now.get("abandon", false)) and ABANDON_LINES.has(key):
		var plain := now.duplicate()
		plain.erase("abandon")
		return words(key, plain) + " %s: abandon ship." % ShipWreck.key_name()
	var pct := ShipMeter.pct(float(now["alive"]) / float(now["full"]))
	match key:
		"breach":
			return WORDS[key] % now["air_s"]
		"breach_low":
			return WORDS[key] % [pct, now["air_s"]]
		"no_air":
			return WORDS[key] % now["crew_s"]
		"low_drain":
			return WORDS[key] % [pct, now["crew_s"]]
		"low":
			return WORDS[key] % pct
	return WORDS[key]


## One tick: `ship` is the human's live ship, or null where nothing is to be said (no ship, a replay, a spectator).
func tick(ship: Ship, hud: Hud) -> void:
	# With the model off this is all a tick costs.
	if (ship == null or not ship.by_function) and _before.is_empty():
		return
	var now := sample(ship)
	# A warning of a ship that is gone (docked, dead, replaced) comes off the screen.
	if _shown != "" and (now.is_empty() or (not _before.is_empty() and now["uid"] != _before["uid"])):
		hud.toast_box.drop(_shown)
		_shown = ""
	if now.is_empty() or _before.is_empty() or now["uid"] != _before["uid"]:
		_said.clear()
		_breach_at = -INF
		_before = now
		return
	var key := step(_before, now)
	# Was a breach open already? A ship that was whole or sealed is in new danger at its next one.
	var was_holed: bool = _before["holes"] > 0
	_before = now
	if now["holes"] == 0:
		_said.clear()
	if key == "":
		return
	var said := key
	var sound := key != "sealed"
	if key == "breach":
		# The low crew's line must not be lost under a breach's: the words carry both.
		if now["alive"] * 100 <= now["full"] * LifePanel.WARN_PCT:
			said = "breach_low"
		# A further breach soon after the last sound always shows, with no second sound.
		sound = not was_holed or ship.world.time - _breach_at >= LifePanel.AGAIN_S
		if sound:
			_breach_at = ship.world.time
	elif key != "sealed":
		var slot := "low" if key == "low_drain" else key
		if _said.has(slot):
			return
		_said[slot] = true
	_shown = words(said, now)
	hud.toast(_shown, key != "sealed")
	if sound:
		Events.cue.emit("life_warn", Vector2.ZERO)
