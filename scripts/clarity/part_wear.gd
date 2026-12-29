class_name PartWear
## How worn a part is, and which parts are a system worth naming. One answer
## for the ship bar's rows and the chart table on the bridge (ChartTable), so
## the two never disagree.

enum { FINE, HURT, BROKEN, GONE }

const HURT_AT := 0.6      # under this share of its strength
## Parts that are furniture or structure, not a system worth a chip.
const SKIP := ["hull", "armor", "spikes", "hatch", "extinguisher", "door", "wedge", "nose"]


static func of(s: Node, i: int) -> int:
	return GONE if s.ghost[i] else of_share(s.hp[i] / maxf(s.max_hp[i], 1.0))


static func of_share(share: float) -> int:
	return BROKEN if share <= 0.0 else HURT if share < HURT_AT else FINE


static func plain(type: String) -> bool:
	return Defs.family(type) in SKIP or ShipInterior.is_structure(type) or BayDrones.shelved(type)
