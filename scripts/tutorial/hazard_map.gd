extends RefCounted
## The HAZARDS tour's galaxy: a saved one (GalaxyLib recipe), not a seed, so
## the lesson's stops stay where they are when the generator learns new maps.
## Made from seed 327 (vision's pick). By hand: TOUR (1) keeps only one calm
## nebula, away from its ion storm and its meteor field; TOUR_B (4) has a rock
## belt with three openings, inside the worlds with the radiation belt. RING
## (3) is a young system, its rock ring and dust as they come.
## A new map must pass the drill's own check: every stop finds a way out.

const RECIPE := {
	"v": 1, "title": "Hazard tour", "seed": 327, "home_seed": 327, "teams": 2, "homes": [0, 2],
	"lanes": [[0, 1], [1, 2], [2, 3], [3, 4], [4, 0], [1, 3]],
	"systems": [
		{"name": "Nivasdra", "type": "common", "seed": 375345706, "ly": [-0.99, 6.049], "trader": false},
		{"name": "Tirtirae", "type": "common", "seed": 463, "ly": [-6.424, 2.063], "trader": true,
			"regions": [{"kind": "nebula_emission", "r": 0.55, "w": 0.1, "from": 3.739, "to": 4.639, "gaps": []}]},
		{"name": "Quil", "type": "common", "seed": 754637386, "ly": [-3.338, -4.413], "trader": false},
		{"name": "Vasaevas", "type": "protoplanetary", "seed": 1860759170, "ly": [3.881, -3.813], "trader": false},
		{"name": "Osaeos", "type": "common", "seed": 449, "ly": [6.312, 1.086], "trader": true,
			"regions": [{"kind": "belt", "r": 0.42, "w": 0.05, "from": 0.0, "to": TAU, "gaps": [[0.5, 0.2], [2.6, 0.2], [4.7, 0.2]]}]},
	],
}
