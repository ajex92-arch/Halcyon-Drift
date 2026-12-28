class_name Builds
extends RefCounted
## WHAT THIS IS: the build records of the parts rework (stage B): one "stock build"
## for each of the ten hulls (the ship as it is sold, nothing fitted) and 23
## "templates", the two-module fits the computer pilots buy today, written as data.
## Nothing in the game reads these records yet; Fit (data/fit.gd) and the check in
## tests/fit_check.gd do.
##
## HOW IT WORKS: a build record is a plain dictionary:
##   v       the record format version (1)
##   hull    the hull id (from ships.gd)
##   parts   slot id -> part id: what the pilot fitted. A slot that is not named
##           keeps its stock (the hull's own gun, its special, the standard drive).
##           An empty text "" empties a slot.
##   order   the part ids in the order they are bought. Empty = the slots' own
##           order. A template lists its two modules here in buying order.
##   name    the pilot's own name for the build ("" = none)
##   role    "stock" or "template"
##   tags    for a template, the temperament it belongs to (one entry)
## STOCK holds the ten stock builds and, for the bomber listing, two more (the Light and the Heavy Bomber), keyed by hull id. TEMPLATES holds the 23
## templates, in a list: one for each (temperament, hull) pair of the AI's hull wish
## list (Ships.HULL_PREF, 21 pairs) and for each late first pick (Ships.WISH_LATE_FIRST,
## 2 pairs). A template's two modules are the ones Ships.MOD_PREF names for its hull,
## in that order, each in the slot Fit.build_from_modules gives it: a utility part in util1 then
## util2, a core part in the hull's slot of its kind (armour, engine, shield, reactor).
## This file is data only: it calls no other script.
##
## WHO USES IT: only tests/fit_check.gd for now, which proves every record valid
## and equal to what the game buys today. CPU_TEMPLATES (CS7, the cut form) holds the computer's passive
## templates, read by PilotShopping only with the cpu_templates switch on (Rules.VARIANT_DEFAULTS); the check
## tests/cpu_template_check.gd proves them valid.

## The ten stock builds: hull id -> record.
const STOCK := {
	"scout": {"v": 1, "hull": "scout", "parts": {}, "order": [], "name": "", "role": "stock", "tags": []},
	"fighter": {"v": 1, "hull": "fighter", "parts": {}, "order": [], "name": "", "role": "stock", "tags": []},
	"lance": {"v": 1, "hull": "lance", "parts": {}, "order": [], "name": "", "role": "stock", "tags": []},
	"bomber": {"v": 1, "hull": "bomber", "parts": {}, "order": [], "name": "", "role": "stock", "tags": []},
	"logistics": {"v": 1, "hull": "logistics", "parts": {}, "order": [], "name": "", "role": "stock", "tags": []},
	"support": {"v": 1, "hull": "support", "parts": {}, "order": [], "name": "", "role": "stock", "tags": []},
	"flak": {"v": 1, "hull": "flak", "parts": {}, "order": [], "name": "", "role": "stock", "tags": []},
	"ion": {"v": 1, "hull": "ion", "parts": {}, "order": [], "name": "", "role": "stock", "tags": []},
	"destroyer": {"v": 1, "hull": "destroyer", "parts": {}, "order": [], "name": "", "role": "stock", "tags": []},
	"battlecruiser": {"v": 1, "hull": "battlecruiser", "parts": {}, "order": [], "name": "", "role": "stock", "tags": []},
	# The two bomber hulls of the bomber listing (Ships.HANGAR_LIST):
	"bomber_light": {"v": 1, "hull": "bomber_light", "parts": {}, "order": [], "name": "", "role": "stock", "tags": []},
	"bomber_heavy": {"v": 1, "hull": "bomber_heavy", "parts": {}, "order": [], "name": "", "role": "stock", "tags": []},
}

## The 23 templates, in the order of the hull wish lists: heavy, heavy_ion, striker,
## support, dog, lancer, jungle, then the two late picks (dog on a flak frigate,
## lancer on an ion frigate).
const TEMPLATES := [
	# heavy: battlecruiser, destroyer, flak, ion, fighter
	{"v": 1, "hull": "battlecruiser", "parts": {"armour": "plating", "shield": "shield_booster"}, "order": ["plating", "shield_booster"], "name": "", "role": "template", "tags": ["heavy"]},
	{"v": 1, "hull": "destroyer", "parts": {"armour": "plating", "util1": "weapons"}, "order": ["plating", "weapons"], "name": "", "role": "template", "tags": ["heavy"]},
	{"v": 1, "hull": "flak", "parts": {"armour": "plating", "shield": "shield_booster"}, "order": ["plating", "shield_booster"], "name": "", "role": "template", "tags": ["heavy"]},
	{"v": 1, "hull": "ion", "parts": {"reactor": "capacitor", "armour": "plating"}, "order": ["capacitor", "plating"], "name": "", "role": "template", "tags": ["heavy"]},
	{"v": 1, "hull": "fighter", "parts": {"util1": "weapons", "engine": "engines"}, "order": ["weapons", "engines"], "name": "", "role": "template", "tags": ["heavy"]},
	# heavy_ion: battlecruiser, destroyer, ion, flak, fighter
	{"v": 1, "hull": "battlecruiser", "parts": {"armour": "plating", "shield": "shield_booster"}, "order": ["plating", "shield_booster"], "name": "", "role": "template", "tags": ["heavy_ion"]},
	{"v": 1, "hull": "destroyer", "parts": {"armour": "plating", "util1": "weapons"}, "order": ["plating", "weapons"], "name": "", "role": "template", "tags": ["heavy_ion"]},
	{"v": 1, "hull": "ion", "parts": {"reactor": "capacitor", "armour": "plating"}, "order": ["capacitor", "plating"], "name": "", "role": "template", "tags": ["heavy_ion"]},
	{"v": 1, "hull": "flak", "parts": {"armour": "plating", "shield": "shield_booster"}, "order": ["plating", "shield_booster"], "name": "", "role": "template", "tags": ["heavy_ion"]},
	{"v": 1, "hull": "fighter", "parts": {"util1": "weapons", "engine": "engines"}, "order": ["weapons", "engines"], "name": "", "role": "template", "tags": ["heavy_ion"]},
	# striker: bomber, lance, fighter
	{"v": 1, "hull": "bomber", "parts": {"util1": "weapons", "shield": "shield_booster"}, "order": ["weapons", "shield_booster"], "name": "", "role": "template", "tags": ["striker"]},
	{"v": 1, "hull": "lance", "parts": {"reactor": "capacitor", "util1": "weapons"}, "order": ["capacitor", "weapons"], "name": "", "role": "template", "tags": ["striker"]},
	{"v": 1, "hull": "fighter", "parts": {"util1": "weapons", "engine": "engines"}, "order": ["weapons", "engines"], "name": "", "role": "template", "tags": ["striker"]},
	# support: support, logistics, fighter
	{"v": 1, "hull": "support", "parts": {"util1": "sensor_suite", "shield": "shield_booster"}, "order": ["sensor_suite", "shield_booster"], "name": "", "role": "template", "tags": ["support"]},
	{"v": 1, "hull": "logistics", "parts": {"shield": "shield_booster", "armour": "plating"}, "order": ["shield_booster", "plating"], "name": "", "role": "template", "tags": ["support"]},
	{"v": 1, "hull": "fighter", "parts": {"util1": "weapons", "engine": "engines"}, "order": ["weapons", "engines"], "name": "", "role": "template", "tags": ["support"]},
	# dog: fighter
	{"v": 1, "hull": "fighter", "parts": {"util1": "weapons", "engine": "engines"}, "order": ["weapons", "engines"], "name": "", "role": "template", "tags": ["dog"]},
	# lancer: lance, fighter
	{"v": 1, "hull": "lance", "parts": {"reactor": "capacitor", "util1": "weapons"}, "order": ["capacitor", "weapons"], "name": "", "role": "template", "tags": ["lancer"]},
	{"v": 1, "hull": "fighter", "parts": {"util1": "weapons", "engine": "engines"}, "order": ["weapons", "engines"], "name": "", "role": "template", "tags": ["lancer"]},
	# jungle: lance, fighter
	{"v": 1, "hull": "lance", "parts": {"reactor": "capacitor", "util1": "weapons"}, "order": ["capacitor", "weapons"], "name": "", "role": "template", "tags": ["jungle"]},
	{"v": 1, "hull": "fighter", "parts": {"util1": "weapons", "engine": "engines"}, "order": ["weapons", "engines"], "name": "", "role": "template", "tags": ["jungle"]},
	# the two late first picks: dog on a flak frigate, lancer on an ion frigate
	{"v": 1, "hull": "flak", "parts": {"armour": "plating", "shield": "shield_booster"}, "order": ["plating", "shield_booster"], "name": "", "role": "template", "tags": ["dog"]},
	{"v": 1, "hull": "ion", "parts": {"reactor": "capacitor", "armour": "plating"}, "order": ["capacitor", "plating"], "name": "", "role": "template", "tags": ["lancer"]},
]


## The computer's passive templates (CS7, the cut form; tests/cpu_template_check.gd): two or three for each
## (temperament, hull) pair of the wish lists and the two late first picks, each of two passive parts (no gun, no
## active part) in their slots. "tags" holds every temperament that flies the template, and the tag anti_strike on
## the six that carry the PD Module (the Admiral's "anti_strike" call prefers them). The first record of each hull
## holds the parts of that hull's TEMPLATES records, in their order (its tags list every temperament that flies it). PilotShopping reads this table only with the cpu_templates switch on, and a pilot buys
## only the parts that are for sale (Parts.for_sale), so a template's other parts wait for their sale.
const CPU_TEMPLATES := [
	# fighter: every temperament that flies it
	{"v": 1, "hull": "fighter", "parts": {"util1": "weapons", "engine": "engines"}, "order": ["weapons", "engines"], "name": "", "role": "template", "tags": ["heavy", "heavy_ion", "striker", "support", "dog", "lancer", "jungle"]},
	{"v": 1, "hull": "fighter", "parts": {"engine": "interceptor_drive", "shield": "rapid_shield"}, "order": ["interceptor_drive", "rapid_shield"], "name": "", "role": "template", "tags": ["heavy", "heavy_ion", "striker", "support", "dog", "lancer", "jungle"]},
	{"v": 1, "hull": "fighter", "parts": {"engine": "vector_drive", "reactor": "hot_core"}, "order": ["vector_drive", "hot_core"], "name": "", "role": "template", "tags": ["heavy", "heavy_ion", "striker", "support", "dog", "lancer", "jungle"]},
	# lance: striker, lancer, jungle
	{"v": 1, "hull": "lance", "parts": {"reactor": "capacitor", "util1": "weapons"}, "order": ["capacitor", "weapons"], "name": "", "role": "template", "tags": ["striker", "lancer", "jungle"]},
	{"v": 1, "hull": "lance", "parts": {"reactor": "deep_cells", "shield": "bulwark_shield"}, "order": ["deep_cells", "bulwark_shield"], "name": "", "role": "template", "tags": ["striker", "lancer", "jungle"]},
	{"v": 1, "hull": "lance", "parts": {"reactor": "hot_core", "engine": "interceptor_drive"}, "order": ["hot_core", "interceptor_drive"], "name": "", "role": "template", "tags": ["striker", "lancer", "jungle"]},
	# bomber: striker
	{"v": 1, "hull": "bomber", "parts": {"util1": "weapons", "shield": "shield_booster"}, "order": ["weapons", "shield_booster"], "name": "", "role": "template", "tags": ["striker"]},
	{"v": 1, "hull": "bomber", "parts": {"armour": "heavy_plating", "shield": "bulwark_shield"}, "order": ["heavy_plating", "bulwark_shield"], "name": "", "role": "template", "tags": ["striker"]},
	# logistics: support
	{"v": 1, "hull": "logistics", "parts": {"shield": "shield_booster", "armour": "plating"}, "order": ["shield_booster", "plating"], "name": "", "role": "template", "tags": ["support"]},
	{"v": 1, "hull": "logistics", "parts": {"util1": "repair_drone_bay", "util2": "pd_module"}, "order": ["repair_drone_bay", "pd_module"], "name": "", "role": "template", "tags": ["support", "anti_strike"]},
	# support: support
	{"v": 1, "hull": "support", "parts": {"util1": "sensor_suite", "shield": "shield_booster"}, "order": ["sensor_suite", "shield_booster"], "name": "", "role": "template", "tags": ["support"]},
	{"v": 1, "hull": "support", "parts": {"util1": "command_array", "util2": "pd_module"}, "order": ["command_array", "pd_module"], "name": "", "role": "template", "tags": ["support", "anti_strike"]},
	{"v": 1, "hull": "support", "parts": {"util1": "sensor_mast", "shield": "bulwark_shield"}, "order": ["sensor_mast", "bulwark_shield"], "name": "", "role": "template", "tags": ["support"]},
	# flak: heavy, heavy_ion, and dog (its late first pick)
	{"v": 1, "hull": "flak", "parts": {"armour": "plating", "shield": "shield_booster"}, "order": ["plating", "shield_booster"], "name": "", "role": "template", "tags": ["heavy", "heavy_ion", "dog"]},
	{"v": 1, "hull": "flak", "parts": {"util1": "pd_module", "armour": "heavy_plating"}, "order": ["pd_module", "heavy_plating"], "name": "", "role": "template", "tags": ["heavy", "heavy_ion", "dog", "anti_strike"]},
	# ion: heavy, heavy_ion, and lancer (its late first pick)
	{"v": 1, "hull": "ion", "parts": {"reactor": "capacitor", "armour": "plating"}, "order": ["capacitor", "plating"], "name": "", "role": "template", "tags": ["heavy", "heavy_ion", "lancer"]},
	{"v": 1, "hull": "ion", "parts": {"reactor": "deep_cells", "util1": "pd_module"}, "order": ["deep_cells", "pd_module"], "name": "", "role": "template", "tags": ["heavy", "heavy_ion", "lancer", "anti_strike"]},
	# destroyer: heavy, heavy_ion
	{"v": 1, "hull": "destroyer", "parts": {"armour": "plating", "util1": "weapons"}, "order": ["plating", "weapons"], "name": "", "role": "template", "tags": ["heavy", "heavy_ion"]},
	{"v": 1, "hull": "destroyer", "parts": {"util1": "pd_module", "shield": "bulwark_shield"}, "order": ["pd_module", "bulwark_shield"], "name": "", "role": "template", "tags": ["heavy", "heavy_ion", "anti_strike"]},
	# battlecruiser: heavy, heavy_ion
	{"v": 1, "hull": "battlecruiser", "parts": {"armour": "plating", "shield": "shield_booster"}, "order": ["plating", "shield_booster"], "name": "", "role": "template", "tags": ["heavy", "heavy_ion"]},
	{"v": 1, "hull": "battlecruiser", "parts": {"util1": "pd_module", "armour": "heavy_plating"}, "order": ["pd_module", "heavy_plating"], "name": "", "role": "template", "tags": ["heavy", "heavy_ion", "anti_strike"]},
]
