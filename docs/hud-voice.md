# HUD voice: how every player line is written

Owned by the clarity thread. Anyone adding a key line, prompt, label or notice follows these rules and adds the line here.

## The five rules
1. **Key row:** a key cap, then a short verb phrase: `[W S] speed`. Several keys share one row, spaced apart. Everything inside a cap is in capitals (`SPACE`, `HOLD SHIFT`, `HOLD R`, `MOUSE`).
2. **Prompt or label:** `THING: hold KEY to verb`.
3. **World or hazard label:** `NAME · effect in 3-4 plain words`.
4. **Key that does nothing right now:** greyed, with the reason: `[SPACE] no jump: reason`.
5. **Notice:** sentences: `TITLE: what happens. What to do`.

Words: the pilot room is COCKPIT, BRIDGE or COMMAND DECK (Clarity.brain_word); "pilot" is only the person. A ship's energy source is the REACTOR, or the POWER CORE on shuttles (SupplyBars.source_name).

## Cockpit, flying (pilot_hud)
- `[MOUSE] drag to turn  [W S] speed  [A D] turn  [Q E] up / down  [RMB] lock on`
- Locked on: `[A D  Q E] fly around it  [W S] closer / farther  [R] nose  [RMB] let go`
- Travel row (one line, just under your ship):
  - `[HOLD SHIFT] cruise (fast travel)` / `CRUISING`
  - In a fight: `[HOLD SHIFT] boost (no cruise in a fight)` / `BOOSTING` / grey `no boost: reason`
  - At a gate: `[SPACE] jump to X`
  - Into a lone black hole: `[SPACE] jump to X: LONE BLACK HOLE, certain death` in orange; its gate mark reads `JUMP > X · LONE BLACK HOLE, NO WAY OUT` (red-orange)
  - Away from a gate: `[HOLD SPACE] emergency jump to X (25 s, can be stopped)`
  - Grey: `[SPACE] no jump: reason`
  - Flight School: grey `[SPACE] jump at a gate` (one line, never wrapped)
- Seat line (text form, top left): `Ship  PILOT  F leave seat  Tab info  F1 help`
- First gate notice: `JUMP GATE: tap SPACE to jump to X. It charges a few seconds; tap again to cancel`

## Gun seat (gun_sight, volley_bar)
- Until the first shot: `[MOUSE] aim  [CLICK] fire  [HOLD RMB] zoom`
- `T: lock the nearest enemy (shows where to lead)`
- Seat line: `Ship  GUNNER 1  F leave seat  Z window (or Z gun view)  Tab info  F1 help`
- Sight: `OUT OF ARC   PILOT: TURN LEFT`, `BLOCKED BY OUR HULL   PILOT: NOSE UP`, `2 OF 3 GUNS BEAR`, `GUNS BROKEN`
- Volley title: `VOLLEY READY - CLICK TO FIRE` / `GUNS READY - CLICK FIRES AHEAD` (pilot, enemy near, no lock) / `GUNS READY` (nothing to shoot) / `CHARGING 82%` / `HOLDING FIRE`
- Target window, while the target is still under its loading cover (`ship.loading_in`): `LOADING IN: takes no damage, can't fire yet` in the window's plain text colour, under the title (lock window) or under the picture (gun seat window). Shown only while true, dropped the same frame it clears.
- Nothing to shoot at (no target, no fight, no other team's ship in fight range): the title is `GUNS READY`, never a call to click.
- A line that is not true right now is not shown (vision, QA r10): seat notices vanish when you stand up, a notice from before your death is cleared, `PILOT LOCKED ON` needs a pilot in the seat.
- An unmanned pilot seat is `NO PILOT`; `EMPTY` is only ever a supply that ran out.
- Jump charge: `JUMP CHARGING 37%  ·  38 s left`, the reason on its own second line.
- Seated with fire, breach or a broken system aboard: the ship bar's foot line says `F: stand up and fix` (no chip row repeats the rows).

## On foot (walk_hud, crew_overlay, interior)
- `[F] fly the ship (COCKPIT)`, `[F] MAN the GUNNER 1 station`, `[E] open this door`
- At a ladder: `[SPACE] up to DECK 3   [C] down to DECK 1` (only the ways that exist). 3D marks: `LADDER UP: SPACE`, `HATCH DOWN: C`.
- Deck peek: hold G for the deck below, hold H for the deck above. The peek card reads `DECK 3 of 3 (above you)`, and the in-world label reads `DECK 3: ... above`.
- Deck stack (left, under the ship card): `DECKS` list, `DECK 2  YOU`, trouble icon per deck.
- Tab on foot: room names and part health on the ship card; the help line: `WASD walk  Mouse look  F man a station  E use / pick up  Hold R fix  SPACE/C ladder up/down  Hold G/H deck below/above ...`
- Room marks: `FIRE: hold R`, `BROKEN: hold R`, `TAKE A BATTERY: hold E`
- Fire can jump through an open door (crew lift 1, wording clarity): `FIRE CAN SPREAD: close this door` on a plate over the doorway, one per door, only while the spread rule allows it; it reads with the `[E] close this door` row.
- Destroyed parts (vision rebuild ruling, 18 Dec; one word LOST everywhere, DESTROYED only for whole ships): full line `LOST: hold R to rebuild after the fight (costs parts), or dock at your base`; short `LOST: rebuild after the fight` + countdown `(calm in 12 s)`; cannot pay `LOST: not enough parts to rebuild`. On foot: `COCKPIT LOST: rebuild after the fight (calm in 12 s)`, then `COCKPIT LOST: hold R to rebuild (costs parts)`; room mark `LOST: hold R`.
- Part labels: `BROKEN: hold R to repair`, `BREAKING UP: hold R before it goes`
- Breach label: `HULL BREACH: hold R  43%`; progress `Hold R: SEAL THE HULL BREACH (43% done)`
- Carry hint: `CARRYING 2 BATTERIES: the THRUSTER needs one. Step closer and hold E`
- Lockdown door: `LOCKDOWN · your crew pass, boarders must break it` then `[E] open this door`
- Enemy ship: `Hold R: BREAK THIS DOOR`, `You are boarding: sabotage (hold R), shoot crew (click). There is no way back.`

## Stations and alerts
- Your station broken (volley bar and notice): `YOUR STATION IS BROKEN: stand up (F), walk to it, hold R (or man another seat)`
- Someone else's: `GUN 1 BROKEN: Anna's station`
- Beam array: `BEAM ARRAY OVERHEATED: hold R at an array part to vent`
- Supply: `EMPTY: Cockpit`, `Fetch a battery at the POWER CORE (3 ready)`, `THRUSTERS EMPTY: the ship can't steer. Fetch a battery at the POWER CORE (3 ready)`
- Battery return: `2 batteries back in the core`

## Space (body_warn, phenomena labels, galaxy)
- Body line: `ROCKY WORLD · Corlo b · surface 2.1 km`, at danger `... TURN AWAY`
- Prominence: `SOLAR PROMINENCE · burns ships inside`, inside it `SOLAR PROMINENCE · YOU ARE IN IT`
- World labels: `STAR · burns close, kills on touch`, `HEAT BAND · burns you, can be harvested`, `METEOR FIELD · light ships die here`, `GLOWING NEBULA · hides ships past 600 m`, `ION STORM · switches parts off`, `ASTEROID BELT · mining fields, crowded flying`, a broken belt (arcs and shards) `SHATTERED BELT · dense ferrite, tight lanes` (hangs over the band where you look, on an arc, with a leader) (full list in phenomena_art.gd and galaxy.gd). At most three hazard lines show at once, the nearest; the rest join as you come closer. The feature a system is named after (the shattered belt) always keeps one of the three. Hazard plates never sit on a star's disc
- Label rank (vision): hazard labels (`NAME · effect`) outrank plain names and never drop for a smaller window or a crowding mark; they step aside with a leader to their spot. Names yield. Far-system sky names yield to everything in the system. The Core / goal mark wins its spot over all world labels.
- Where you are (one plate, top centre, body_warn._draw_fog): `GLOWING NEBULA · you see only 600 m`, `DARK NEBULA · you see only 300 m`, `TANGLED SPACE · you see only 600 m`, `METEOR FIELD · rocks hit you, shields and point defence stop them`. Inside a region cloud the plate repeats the cloud's world label, plus its number when it has one: `ION NEBULA · drains shields`, `DUST CLOUD · slows you, grit hurts above 40 m/s` (Phenomena.GRIT_SPEED), `ION STORM · switches parts off`, `RADIATION · cover your crew with shields` (from your own ship; from the view when you have none). The plate has its own form: the white YOU chip (as on the maps) and solid warm-white rules; a name on the plate hides its world labels while you are in it. Ship names: nearest first, never over another ship's bracket or name; with no free spot the bracket stands alone. World-label leaders and dots keep off ship marks (a tick on the label's edge points instead). A ship lost in murk fades with `LOST IN THE NEBULA` on a plate. Off-screen arrows name the ship: `Lancer 300 m`, `TARGET Lancer 300 m`.
- System edge (past Galaxy.EDGE_WARN): plate line `LEAVING ZANDRA · nothing out here, turn back to its star`; a ring on the star, or an edge arrow when it is off screen, labelled `STAR · the way back`; outward cruise refused shows greyed `HOLD SHIFT  no cruise: leaving ZANDRA, turn back to its star` (lit for 1.5 s when pressed). The LEAVING note never joins the CRUISE OFF status line.
- Plane limit (past Galaxy.PLANE_H system radii above or below the plane; Tangled space has none): plate line `LEAVING THE PLANE · nothing up here, turn back down` (below: `nothing down here, turn back up`); notice `LEAVING THE PLANE: nothing up here. Turn back down`; ring or edge arrow `PLANE · the way back` aimed at the plane one height ahead (a 45 degree dive); greyed `HOLD SHIFT  no cruise: leaving the plane, turn back down`. From 3/4 of the limit the plate shows the height against it: `PLANE LIMIT · 7.2 of 9.5 km above`, and the Tab heading line adds `of 9500 m`. The rim wins only when it is the nearer limit (Galaxy.edge_at).
- Star heat on the ship bar's SHIELDS row (line 2, the row's own short form, the row never grows): `SUN 55% HOLDING` (amber), `SUN 25% FAILING` (orange, pulsing), `SUN 40% LAST CHARGE` when the shield store is empty (takes the place of EMPTY). Fire, breach or a broken generator outrank it. The pointing plate gives the whole sentence below.
- Star heat, whole sentence (pointing plate; the old SUPPLY panel title line): `SUN HEAT: arc at 55 %, holding` (amber) while the arc holds, `SUN HEAT: arc at 25 %, failing` (orange, pulsing) when losing or under 30 %, `SUN HEAT: arc at 40 %, last charge` when the shield store is empty (the percentage is the arc, never the battery gauge below it) (SHIELDS then leaves the EMPTY line). Inside a star's heat band the where-you-are plate says `STAR HEAT · hull burns, facing shields hold it`. While holding heat the travel row keeps off the heated arc. Label leaders and dots never cross HUD text: a dot under the HUD is dropped with its leader.
- Travel row: keys always in the same order (SHIFT, then SPACE) and the row keeps its place when words change: a long reason shortens (no brackets) or wraps onto two lines under its own key. The cruise state is said once, on the SHIFT entry (`CRUISING`, `cruise starting, keep holding`, `cruise off, slowing down`), never again in the status line. The status line plate never sits on your own ship: it moves under or above the travel row, or above the ship.
- The standout system (galaxy_gen s.cool, at least one per 3+ systems): galaxy map line `SOMETHING UNUSUAL` (yellow, under its tl;dr) until your team has been there; then the scouting notice names it: `Discovered Vasni: Yellow dwarf · unusual: rogue planet` (when the type itself is the standout, its name says it: `Discovered Lony: Colliding-wind binary`). Never named before you go.
- System map of a system your team has not visited: the star, its heat, worlds, the big regions (clouds) and gates only; fields, nests, traders, the Outpost and small or unusual things wait. Footer line (between `rings N km apart` and `M: galaxy map`): `NOT SCOUTED: visit or scan for ore, nests, traders, finds`. Map words never sit on a star disc.
- System card (maps): from afar every unvisited system reads the same: name, type, size, hostility, `Minerals: tends to hold X`, `Traders: not scouted` (shown once your home's help scouted it), `Pirates: not scouted`, hazards. After a visit: amounts, `Traders: none here (your home)` / `(enemy home)`, `Pirates: raids possible (your home)` / `(enemy home)`; `rough home: ...` only on your own home. Home squares on the galaxy map only where your team has been. `Hold CTRL for details` (Shift is cruise).
- Maps: names in capitals (`HEAT`, `METEOR FIELD`, `DUST CLOUD`, `PIRATE NEST`, `MERCHANT`), your place marked with the YOU ring and chip, tooltip `Name · Type` then `HOSTILITY 2 · AVERAGE  tl;dr`

## Dominant regions (one line per kind; specs/dominant-regions-per-type.md)
Each region kind has ONE world label (outside it, `NAME · effect`), the SAME words on the where-you-are plate while you are in it (plus its number when the effect has one, numbers read from the code constant, never typed), and ONE map legend word (the NAME part, capitals). A kind's name never changes between label, plate, map and system card. `{N}` = the constant named in brackets; a line whose effect is not built yet waits for it and is checked against the code before vision sees the pattern.

| Kind | World label = plate line | Map word | Number from |
|---|---|---|---|
| emission | `GLOWING NEBULA · hides ships past {N} m` (plate: `GLOWING NEBULA · you see only {N} m`) | GLOWING NEBULA | Phenomena.EMISSION_SIGHT |
| dark | `DARK NEBULA · hides ships past {N} m` (plate: `DARK NEBULA · you see only {N} m`) | DARK NEBULA | Phenomena.DARK_SIGHT |
| soot (carbon star's dust) | `SOOT CLOUD · slows you, hides ships past {N} m` (plate: `SOOT CLOUD · you see only {N} m` + `SOOT CLOUD · slows you, grit hurts above 40 m/s`) | SOOT CLOUD | Phenomena.SOOT_SIGHT |
| dust | `DUST CLOUD · slows you, grit hurts` (plate: `... grit hurts above {N} m/s`) | DUST CLOUD | Phenomena.GRIT_SPEED |
| wind shell (Wolf-Rayet) | `STELLAR WIND · pushes you outward` | STELLAR WIND | push strength (variety) |
| protoplanetary disc | `DUST DISC · slows you, rocks hit` | DUST DISC | - |
| ion (nova shell, ablation tail) | `ION NEBULA · drains shields` / `ION TAIL · drains shields` | ION NEBULA / ION TAIL | 20 shield HP/s (phenomena _feature_tick) |
| heat band / envelope | `HEAT BAND · burns you, can be harvested` (Cepheid: `HEAT BAND · grows and shrinks`); plate: `STAR HEAT · hull burns, facing shields hold it` | HEAT BAND | star heat radius |
| radiation zone | `RADIATION · cover your crew with shields` | RADIATION | - |
| pull zone | `PULL ZONE · drags you in, no jumps` | PULL ZONE | - |
| solid belt | `ASTEROID BELT · mining fields, crowded flying` | ASTEROID BELT | - |
| debris ring | `DEBRIS RING · boulders, crowded flying` | DEBRIS RING | - |
| shards | `SHATTERED BELT · dense ferrite, tight lanes` | SHATTERED BELT | - |
| pulsar beams | `PULSAR BEAM · sweeps round, hits hard` | PULSAR BEAM | - |
| flare reach | `FLARE REACH · flares hit shields` | FLARE REACH | - |
| magnetar field | `MAGNETAR FIELD · switches parts off` | MAGNETAR FIELD | - |
| ion storm | `ION STORM · switches parts off` | ION STORM | - |
| strangelet haze | `STRANGELETS · convert unshielded parts` | STRANGELETS | - |
| ejecta fan (white hole) | `EJECTA · pushes you out, boulders` | EJECTA | - |
| eaten-world streams | `DEBRIS STREAM · boulders, pulls inward` | DEBRIS STREAM | - |
| jet lobes | `JET · burns, keep out of its line` | JET | - |
- The yellow-star lane names its own kind (one of the above), never a generic "cloud".
- Moving regions: the map draws a pale outline of their full reach (or an arrow along the sweep) with the same word; the word never moves with the sweep.
- Differences that must read (vision): DUST CLOUD (grit at speed), SOOT CLOUD (blind), STELLAR WIND (push), DUST DISC (rocks). Same verb means the same rule everywhere: "slows you" = thrust cut, "drains shields" = steady shield loss, "switches parts off" = parts stop until repaired or the field passes.

## Ship bar (ship_bar, bottom left, only the ship you are aboard)
- Headers: `CREW ABOARD`, then the ship's name (`ENEMY SHIP  NAME` in the enemy colour when boarding). Air once, on the systems line: `AIR 43%`.
- Crew chip: name, then `ROOM` or `ROOM · job`. Tags: `YOU`, initials, `BOARDER` (dashed frame). Bots: small chips `BOT  GUN 1`, more than four fold to `BOTS  5 at their stations`.
- System row: line 1 is the name alone and never changes (`THRUSTERS`), with the station tag: `YOU`, initials, `BOT`, `NO ONE`. Line 2 leads with the trouble word, always one of: `FIRE`, `BREACH`, `BROKEN` (`BROKEN 1/6`, parts a hand can fix), `LOST` (`LOST 2/6`, parts that broke off; BROKEN leads when both apply), `NO MISSILES` / `NO SHELLS` / `NO BATTERY` (what is empty, by name, `NO BATTERY 1/6` when only some stores are out; never a bare EMPTY), `LOW`, `NO CREW`, `NO PILOT`, `ION HIT`, `HACKED`; then health pips and the battery or ammunition blocks. `NO ...` and `LOW` are only ever about supply.
- Under the rows while a supply is low: `Fetch a battery at the REACTOR  (4 ready)`.
- Key caps on the bar's top line, always these and in this order (the seat line is gone; the bar's chips and rows say ship, seat and room): `F leave seat`, `Z window` / `Z gun view` (gunners), `L doors` (control room), `HOLD TAB point`, `F1 help`. On foot only the last two.
- Plate when pointing: title, then plain lines: `You are at this station`, `NO ONE here: walk to it, F to man it`, `FIRE: go there, hold R`, `2 of 4 BROKEN: go there, hold R`, `Switched off: not enough crew aboard (Command Points)`, `Batteries: 3 of 6 shots`, `NO BATTERY: fetch a battery at the REACTOR`, `NO MISSILES: carry missiles from a storage room`, `NO BATTERY in 1 of 6 (15 shots left): fetch a battery at the REACTOR`, `LOST: hold R to rebuild after the fight (costs parts), or dock at your base` (vision's one rebuild line; `LOST: rebuild after the fight (calm in 12 s)` while the fight still counts, `LOST: not enough parts to rebuild` when Economy.can_rebuild says no), `Its bot has no station until it is rebuilt` on a lost station (never "a bot is at this station"), `Health 40%: the MEDBAY heals`.
- Volley bar seat strip: seat names only, the same at every size: `PILOT  GUN 1  GUN 2  CONTROL`.
- World labels on a crowded arrival: one label per kind of hazard in view, the nearest; a label whose dot and leader are hidden by the HUD carries a small tick toward its thing.
- The pilot's own guns are a fixed row of the ship bar (`PILOT GUNS`), like every manned gun.
- Volley bar seat strip title: `CREW VOLLEYS`. It lists only seats with guns and shows only while another gun seat is manned (bots count).
- Gun sight when the aim leaves the arc: `OUT OF ARC: AIM RIGHT   or the pilot turns left` (the arrow and the first words always agree: both say where YOU move the aim).
- Trouble arrows on foot (no chip row; at most three, nearest first, fire before breach before broken): `FIRE: hold R`, `HULL BREACH: hold R`, `BROKEN: hold R` at the spot; on another deck `FIRE: deck 3, up` with the arrow on the ladder that leads there. An arrow that would lie under a panel or a key row steps inward or sideways and keeps its true direction.
- Target window: about half its area while you fight, full on Tab (as big as fits beside the target), never over the target itself: it drops to the lower right instead.
- Ship card: only on Tab or while pointing at the bar, seated and on foot. Where the bar leaves no room under the globe (big ships, small windows) it stands beside the globe.
- Tab on foot: rooms near you by name and state, flat, one line each at one size: `BRIDGE  ·  BROKEN: hold R to repair`, `REACTOR  ·  40%`, `LADDER UP: SPACE`. They yield to panels, prompts and each other and are never cut by the screen edge. No world-size words inside ships.
- In-world gauges yield to panels and notices; the target name and the tile name step to a free place (never across the crosshair, the Tab health bar or the volley title). The target window keeps a clear gap to the target's bracket: where the full Tab window would not fit beside it, it stays small.
- A shuttle's energy source is the `POWER CORE` everywhere (bar row, foot line, arrows, lessons, builder part name). `CORE` alone always means the team's Core. Bigger ships say `REACTOR`.
- Spacewalk: top lines `OUTSIDE   suit air 84 s   ·   any shot close by kills` (under 20 s: `GET BACK IN!`), a SUIT AIR bar under them, and your nearest own hatch marked in the world in pale blue: `YOUR HATCH  30 m`, off screen an arrow with `YOUR HATCH  30 m  ·  behind you`. In reach the mark goes and the USE line says `E: go in (hatch of Frigate Vanguard)`.
- Hook and tractor lines are drawn only in the OUTSIDE window while you walk inside either ship they join.
- Colour, one meaning each: your target (bracket, TARGET name, target window frame, declared-tile square, globe lock ring) is warm white `fffbe8` with a dark edge (`Clarity.TARGET`), in every match. Yellow on screen is only team YELLOW on hulls and the health ramp's "damaged". The ship card's `YOUR SHIP` title is in your team's glow.
- System map: range rings step 5 / 10 / 25 / 50 km so there are never more than about twelve; labels take the first free place beside their thing.

## Ship bar urgency (QA round 11, vision)

Trouble on a ship bar row reads by fill and shape, never by hue alone, so it holds in grey:

- FIRE and BREACH: the whole row is filled, thick solid frame, white word.
- BROKEN: thick solid frame and a filled icon cell; the row stays dark.
- EMPTY, NO CREW, NO PILOT, sun heat: a thin dashed frame, no fill.
- LOW and GONE: no frame.

A new trouble (a new word, or one more part broken under the same word) gives its row one soft pulse: a pale ring that opens and fades in 1.4 s, once. It never repeats while the trouble stands.

A number is said once: while R is held the bar over your head shows the percent and the prompt drops its own. A dialog in the middle of the screen (drill done, lesson menu) hides key rows and prompts (`Clarity.dialog_up()`).

- The chip and its pointing plate always say the same word for the same trouble (QA r12: chip EMPTY beside a plate reading "4 of 6 shots"). The plate is drawn above every panel on a solid ground and steps up beside the bar to the first spot free of other panels; it is never cut and never under the weapon bar.
- YOUR SHIP plan: always in the left column. It stands on the ship bar when the column has room; seated on a ship whose bar leaves none, it takes the globe's place while Tab or pointing is held and the globe returns on release. It never stands out in the view over the fight.
- Weapon bar: a gun at zero health reads `LASER S BROKEN` (a hand can fix it) or `LASER S LOST` (it broke off); head `ALL GUNS AT THIS SEAT BROKEN` / `... LOST`. DESTROYED is only ever a whole ship.
- `LOW` on a row carries its noun like the empty word: `LOW MISSILES`, `LOW SHELLS`, `LOW BATTERY`. The pointing plate's spot, in order: never cut and never under a panel; never over the target's bracket or its TARGET line; then, if possible, not over your own ship (when both cannot be had it covers your own ship, not the target). The TARGET line keeps to the bracket's far side from your own ship and is never drawn across it: above or below the bracket first, then beside it.
## Parts and deaths (one word, one meaning)
- A part at zero health is `BROKEN` (crew fix it by hand); a part blown off is `LOST`; `DESTROYED` is only ever a whole ship (`YOUR SHIP WAS DESTROYED`, `TARGET DESTROYED`).
- Hit notes and the volley line: `-90 REACTOR`, `LASER S BROKEN`, `LASER S LOST`. Declared tile: `Declared tile BROKEN: click another` / `... LOST: ...`.
- Room arrows: a fire or hull breach arrow points at the burning tile or the hole itself; none while you stand on it (your HOLD R row says it). An arrow is drawn only with its words.
- Death view: `YOUR SHIP WAS DESTROYED` while the camera holds on your ship's breakup (3 s, game time), then `KILLCAM  killed by X  (click: skip)` with REPLAY, then `WATCHING  Ally  (Q / E: other ally)`.
