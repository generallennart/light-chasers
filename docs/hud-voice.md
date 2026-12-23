# HUD voice: how every player line is written

Owned by the clarity thread. Anyone adding a key line, prompt, label or notice follows these rules and adds the line here.

`tools/voice_check.py` fails when a line below has no matching words in the code: change both together.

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
  - Hold line on the locked row (CombatShip.hold_yields): `HOLDING 640 m, LETS IT CLOSE IN` (no distance set, or beyond your reach: a closing enemy may come nearer) / `HOLDING 640 m, BACKS OFF IF IT CLOSES` (you set it with W/S inside your reach: the ship keeps it) / `HOLDING 640 m, IT CANNOT MOVE` (a station, or a ship with no working thruster: PilotHud.hold_words)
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
- Volley title: `VOLLEY READY - CLICK TO FIRE` / `GUNS READY - CLICK FIRES AHEAD` (pilot, enemy near, no lock) / `GUNS READY` (nothing to shoot) / `CHARGING 82%` (+ `FIRES WHEN CHARGED` while the fire button is held)
- Target window, while the target is still under its loading cover (`ship.loading_in`): `LOADING IN: takes no damage, can't fire yet` in the window's plain text colour, under the title (lock window) or under the picture (gun seat window). Shown only while true, dropped the same frame it clears.
- Nothing to shoot at (no target, no fight, no other team's ship in fight range): the title is `GUNS READY`, never a call to click.
- A line that is not true right now is not shown (vision, QA r10): seat notices vanish when you stand up, a notice from before your death is cleared, `PILOT LOCKED ON` needs a pilot in the seat.
- An unmanned pilot seat is `NO PILOT`, every other station without power to run is `NO CREW` (a pilot flies, a gun has a gunner); `EMPTY` is only ever a supply that ran out.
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
- A fire or breach within 6 m on your deck but not yet in reach outranks a part repair in the R row: `Hold R: SEAL THE HULL BREACH (step to it first)` / `Hold R: PUT OUT THE FIRE (step to it first)` (QA r15). While R is held the row names what R really does.
- Carry hint: `CARRYING 2 BATTERIES: the THRUSTER needs one. Step closer and hold E`
- Lockdown door: `LOCKDOWN · your crew pass, boarders must break it` then `[E] open this door`
- Standing on your own hatch: `[E] step outside (airlock, no air lost)` replaces the door line (E takes you out there, not through the door).
- Enemy ship: `Hold R: BREAK THIS DOOR`, `You are boarding: sabotage (hold R), shoot crew (click). There is no way back.`

## Stations and alerts
- Your station broken (volley bar and notice): `YOUR STATION IS BROKEN: stand up (F), walk to it, hold R (or man another seat)`
- Someone else's: `GUN 1 BROKEN: Anna's station`
- Lost with it: what you can do next, once, in the same line, oxygen first (vision, 23 Dec): `O2 GENERATOR LOST: air runs out, suit up or rebuild` / `O2 GENERATOR BROKEN: air runs out, go there and hold R`; `JUMP DRIVE LOST: you cannot jump` / `JUMP DRIVE BROKEN: you cannot jump, go there and hold R`. Only when no other one aboard still works.
- Beam array: `BEAM ARRAY OVERHEATED: hold R at the array to cool it`
- Supply: `EMPTY: Cockpit`, `Fetch a battery at the POWER CORE (3 ready)`, `THRUSTERS EMPTY: the ship can't steer. Fetch a battery at the POWER CORE (3 ready)`
- Battery return: `2 batteries back in the core`

## Space (body_warn, phenomena labels, galaxy)
- Body line: `ROCKY WORLD · Corlo b · surface 2.1 km`, at danger `... TURN AWAY`
- Prominence: `SOLAR PROMINENCE · burns ships inside`, inside it `SOLAR PROMINENCE · YOU ARE IN IT`
- World labels: `STAR · burns close, kills on touch`, `HEAT BAND · burns you, can be harvested`, `METEOR FIELD · light ships die here`, `GLOWING NEBULA · hides ships past 600 m`, `ION STORM · switches parts off`, `ASTEROID BELT · mining fields, crowded flying`, a broken belt (arcs and shards) `SHATTERED BELT · dense ferrite, tight lanes` (hangs over the band where you look, on an arc, with a leader) (full list in phenomena_art.gd and galaxy.gd). At most three hazard lines show at once, the nearest; the rest join as you come closer. The feature a system is named after (the shattered belt) always keeps one of the three. Hazard plates never sit on a star's disc
- Label rank (vision): hazard labels (`NAME · effect`) outrank plain names and never drop for a smaller window or a crowding mark; they step aside with a leader to their spot. Names yield. Far-system sky names yield to everything in the system. The Core / goal mark wins its spot over all world labels.
- Where you are (one plate, top centre, body_warn._draw_fog): `GLOWING NEBULA · you see only 600 m`, `DARK NEBULA · you see only 300 m`, `TANGLED SPACE · you see only 600 m`, `METEOR FIELD · rocks hit you, shields and point defence stop them`. Inside a region cloud the plate repeats the cloud's world label, plus its number when it has one: `ION NEBULA · drains shields`, `DUST CLOUD · slows you, grit hurts above 40 m/s` (Phenomena.GRIT_SPEED), `ION STORM · switches parts off`, `RADIATION · cover your crew with shields` (from your own ship; from the view when you have none). The plate has its own form: the white YOU chip (as on the maps) and solid warm-white rules; a name on the plate hides its world labels while you are in it. Ship names: nearest first, never over another ship's bracket or name; with no free spot the bracket stands alone. World-label leaders and dots keep off ship marks (a tick on the label's edge points instead). A ship lost in murk fades with `LOST IN THE NEBULA` on a plate (`LOST IN THE DUST` in a Wolf-Rayet shell, `LOST IN THE SOOT`, `LOST IN TANGLED SPACE`: Clarity.lost_where). Off-screen arrows name the ship: `Lancer 300 m`, `TARGET Lancer 300 m`.
- System edge (past Galaxy.EDGE_WARN): plate line `LEAVING ZANDRA · nothing out here, turn back to its star`; a ring on the star, or an edge arrow when it is off screen, labelled `STAR · the way back`; outward cruise refused shows greyed `HOLD SHIFT  no cruise: leaving ZANDRA, turn back to its star` (lit for 1.5 s when pressed). The LEAVING note never joins the CRUISE OFF status line.
- Plane limit (past Galaxy.PLANE_H system radii above or below the plane; Tangled space has none): plate line `LEAVING THE PLANE · nothing up here, turn back down` (below: `nothing down here, turn back up`); notice `LEAVING THE PLANE: nothing up here. Turn back down`; ring or edge arrow `PLANE · the way back` aimed at the plane one height ahead (a 45 degree dive); greyed `HOLD SHIFT  no cruise: leaving the plane, turn back down`. From 3/4 of the limit the plate shows the height against it: `PLANE LIMIT · 7.2 of 9.5 km above`, and the Tab heading line adds `of 9500 m`. The rim wins only when it is the nearer limit (Galaxy.edge_at).
- Star heat on the ship bar's SHIELDS row (line 2, the row's own short form, the row never grows): `SUN 55% HOLDING` (amber), `SUN 25% FAILING` (orange, pulsing), `SUN 40% LAST CHARGE` when the shield store is empty (takes the place of EMPTY). Fire, breach or a broken generator outrank it. The pointing plate gives the whole sentence below.
- Star heat, whole sentence (pointing plate; the old SUPPLY panel title line): `SUN HEAT: arc at 55 %, holding` (amber) while the arc holds, `SUN HEAT: arc at 25 %, failing` (orange, pulsing) when losing or under 30 %, `SUN HEAT: arc at 40 %, last charge` when the shield store is empty (the percentage is the arc, never the battery gauge below it) (SHIELDS then leaves the EMPTY line). Inside a star's heat band the where-you-are plate says `STAR HEAT · hull burns, facing shields hold it`. While holding heat the travel row keeps off the heated arc. Label leaders and dots never cross HUD text: a dot under the HUD is dropped with its leader.
- Sweeping beams (vision 23 Dec; scripts/clarity/sweep_warn.gd): the way-back arrow leads the short way out of the path, and only says the direction: `AWAY FROM THE JET`, `ABOVE THE BEAM` / `BELOW THE BEAM`. The one clock is on the plate beside the hazard's name, as when it arrives: `JET · here in 12 s · destroys any ship it touches`, `PULSAR BEAM · here in 9 s · strips all shields`, `here now` in the last half second. It starts when this ship needs it to get out (15 s at least, 45 s for the slowest preset; the pulsar 20 s at most, and only while you have shields to lose). One arrow at a time, by what it costs you: JET kills, then burns, then slows (CLEAR WAY).
- What acts on you anywhere in a system and has no region: plate `RADIATION · cover your crew with shields` (colliding-wind binary), `RADIATION · drains shields` (near a hot star), `WHITE HOLE · pushes you outward`.
- CLEAR WAY (vision 23 Dec; scripts/clarity/clear_way.gd): when dust stops the cruise, or a rock ring, burning disc or the wind holds it to a crawl for 3 s, one warm arrow (way-back look) points to the next corner of the way round. Plate: `CLEAR WAY · around the dust` (soot: `around the soot`); while you are inside, or no goal lies ahead: `CLEAR WAY · out of the dust` / `the soot` / `the rock ring` / `the burning disc` / `the stellar wind`. The plate names the same region as the reason line. It stays up from corner to corner and goes once the goal lies straight ahead or you fly another way for 6 s. Never on foot, in a fight or on the galaxy map. On the system map: a warm dashed line with arrowheads.
  - Reasons: SHIFT entry `cruise stopped: dust ahead, follow CLEAR WAY` (narrow: `stopped: follow CLEAR WAY`); with the row hidden `CRUISE STOPPED: dust ahead. Clear way: follow the arrow`; crawling, on the status line `CRUISE SLOWED: rock ring. Clear way: follow the arrow`. A carbon star's dust is `soot` in all of them.
- Travel row: keys always in the same order (SHIFT, then SPACE) and the row keeps its place when words change: a long reason shortens (no brackets) or wraps onto two lines under its own key. The cruise state is said once, on the SHIFT entry (`CRUISING`, `cruise starting, keep holding`, `cruise off, slowing down`), never again in the status line. The status line plate never sits on your own ship: it moves under or above the travel row, or above the ship.
- The standout system (galaxy_gen s.cool, at least one per 3+ systems): galaxy map line `SOMETHING UNUSUAL` (yellow, under its tl;dr) until your team has been there; then the scouting notice names it: `Discovered Vasni: Yellow dwarf · unusual: rogue planet` (when the type itself is the standout, its name says it: `Discovered Lony: Colliding-wind binary`). Never named before you go.
- System map of a system your team has not visited: the star, its heat, worlds, the big regions (clouds) and gates only; fields, nests, traders, the Outpost and small or unusual things wait. Footer line (between `rings N km apart` and `M: galaxy map`): `NOT SCOUTED: visit or scan for ore, nests, traders, finds`. Map words never sit on a star disc. A gate's name (> and the system it leads to) takes its place by its ring first; every other name steps round gates, small meteor fields, the YOU mark, a beam's line and names, and none leaves the map.
- System card (maps): from afar every unvisited system reads the same: name, type, size, hostility, `Minerals: tends to hold X`, `Traders: not scouted` (shown once your home's help scouted it), `Pirates: not scouted`, hazards. After a visit: amounts, `Traders: none here (your home)` / `(enemy home)`, `Pirates: raids possible (your home)` / `(enemy home)`; `rough home: ...` only on your own home. Home squares on the galaxy map only where your team has been. `Hold CTRL for details` (Shift is cruise).
- Maps: names in capitals (`HEAT`, `METEOR FIELD`, `DUST CLOUD`, `PIRATE NEST`, `MERCHANT`), your place marked with the YOU ring and chip, tooltip `Name · Type` then `HOSTILITY 2 · AVERAGE  tl;dr`

## Dominant regions (one line per kind; specs/dominant-regions-per-type.md)
Each region kind has ONE world label (outside it, `NAME · effect`), the SAME words on the where-you-are plate while you are in it (plus its number when the effect has one, numbers read from the code constant, never typed), and ONE map legend word (the NAME part, capitals). A kind's name never changes between label, plate, map and system card. `{N}` = the constant named in brackets; a row marked "not built" has no label in the game yet; it is checked against the code before vision sees the pattern.

| Kind | World label = plate line | Map word | Number from |
|---|---|---|---|
| emission | `GLOWING NEBULA · hides ships past {N} m` (plate: `GLOWING NEBULA · you see only {N} m`) | GLOWING NEBULA | Phenomena.EMISSION_SIGHT |
| dark | `DARK NEBULA · hides ships past {N} m` (plate: `DARK NEBULA · you see only {N} m`) | DARK NEBULA | Phenomena.DARK_SIGHT |
| soot (carbon star's dust) | `SOOT CLOUD · slows you, hides ships past {N} m` (plate: `SOOT CLOUD · you see only {N} m` + `SOOT CLOUD · slows you, grit hurts above 40 m/s`) | SOOT CLOUD | Phenomena.SOOT_SIGHT |
| dust | `DUST CLOUD · slows you, grit hurts` (plate: `... grit hurts above {N} m/s`) | DUST CLOUD | Phenomena.GRIT_SPEED |
| wind shell (Wolf-Rayet dust shell) | `STELLAR WIND · pushes you outward, slows you`; plate inside: `STELLAR WIND · pushes you outward, you see only 600 m` (one line for push + sight wall); on your ship while it pushes: three chevrons pointing the push way + `WIND` plate (end-on: `WIND · pushing you out` under the hull) | STELLAR WIND | Phenomena.in_shell_wind, WIND_SIGHT (no push number shown: m/s² reads as jargon) |
| protoplanetary disc | `DUST DISC · slows you, rocks hit` | DUST DISC | not built |
| ion (nova shell, ablation tail) | `ION NEBULA · drains shields` (the ablation tail reads the same) | ION NEBULA | 20 shield HP/s (phenomena _feature_tick) |
| heat band / envelope | `HEAT BAND · burns you, can be harvested`; plate: `STAR HEAT · hull burns, facing shields hold it` | HEAT BAND | star heat radius |
| radiation zone | `RADIATION · cover your crew with shields` | RADIATION | - |
| solid belt | `ASTEROID BELT · mining fields, crowded flying` | ASTEROID BELT | - |
| shards | `SHATTERED BELT · dense ferrite, tight lanes` | SHATTERED BELT | - |
| disc rock ring (protoplanetary outer ring, disc_ring) | `ROCK RING · boulders, cruise crawls, gaps are faster` | ROCK RING | PhenomenaArt.belt_line (one source for label + map; true as built: cruise x BeltField.RING_CRUISE inside, nobody hurt, so never "solid") |
| feeding hole burning disc (burn_ring, disc_ring + burn) | `BURNING DISC · burns you, cruise crawls, streams are clear`; plate inside the same (Phenomena.burn_ring_at) | BURNING DISC | PhenomenaArt.belt_line |
| blue giant radiation zone (Gen.giant_zone, Phenomena.giant_rad_at) | `RADIATION ZONE · drains shields, then hurts crew` on the zone edge where you look; plate inside the same | RADIATION ZONE | PhenomenaArt.RAD_ZONE_LINE / RAD_ZONE_NAME |
| binary centre swept ring (system map only) | map: `SUNS SWING HERE`; two black holes: `THE HOLES TURN · safe side moves` | - | GalaxyHud.binary_word |
| pulsar beam | `PULSAR BEAM · strips all shields`; plate while it comes for you: `PULSAR BEAM · here in 9 s · strips all shields` | PULSAR BEAM (whole disc pale, the beam now, an arc for its next 10 s) | SweepWarn.PULSAR_LINE |
| ion storm | `ION STORM · switches parts off` | ION STORM | - |
| strangelet haze | `STRANGELETS · convert unshielded parts` | STRANGELETS | - |
| ejecta fan (white hole) | `EJECTA · pushes you out, boulders` | EJECTA | not built |
| eaten-world streams | `DEBRIS STREAM · boulders, pulls inward` | DEBRIS STREAM | not built |
| jets (microquasar) | `JET · destroys any ship it touches`; plate: `JET · here in 12 s · destroys any ship it touches` while it comes for you, `JET · burns shields off, get away from the beam` in its hot sheath or end lobe | JET (the wedge it sweeps, dashed edge; the beam now; arrowheads its way round) | SweepWarn.JET_LINE |
- The yellow-star lane names its own kind (one of the above), never a generic "cloud".
- Moving regions: the map draws a pale outline of their full reach (or an arrow along the sweep) with the same word; the word never moves with the sweep.
- Differences that must read (vision): DUST CLOUD (grit at speed), SOOT CLOUD (blind), STELLAR WIND (push), DUST DISC (rocks). Same verb means the same rule everywhere: "slows you" = thrust cut, "drains shields" = steady shield loss, "switches parts off" = parts stop until repaired or the field passes.

## Ship bar (ship_bar, bottom left, only the ship you are aboard)
- Headers: `CREW ABOARD`, then the ship's name (`ENEMY SHIP  NAME` in the enemy colour when boarding). Air once, on the systems line: `AIR 43%`.
- Crew chip: name, then `ROOM` or `ROOM · job`. Tags: `YOU`, initials, `BOARDER` (dashed frame). Bots: small chips `BOT  GUN 1`, more than four fold to `BOTS  5 at their stations`.
- System row: line 1 is the name alone and never changes (`THRUSTERS`), with the station tag: `YOU`, initials, `BOT`, `NO ONE`. Line 2 leads with the trouble word, always one of: `FIRE`, `BREACH`, `BROKEN` (`1 of 6 BROKEN`, parts a hand can fix), `LOST` (`2 of 6 LOST`, parts that broke off; BROKEN leads when both apply), `NO MISSILES` / `NO SHELLS` / `NO BATTERY` (what is empty, by name, `1 of 6 NO BATTERY` when only some stores are out; never a bare EMPTY), `LOW`, `NO CREW`, `NO PILOT`, `OFF 4 s · EMP` / `1 of 2 OFF 4 s` (switched off by a hit: the seconds left, then the cause, on your own ship only), `HACKED` (`1 of 2 HACKED`); then health pips and the battery or ammunition blocks. `NO ...` and `LOW` are only ever about supply.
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
- Hit notes and the volley line: `-90 REACTOR`, `LASER S BROKEN`, `LASER S LOST`. Called part: `TARGET PART BROKEN: click another` / `... LOST: ...`.
- Room arrows: a fire or hull breach arrow points at the burning tile or the hole itself; none while you stand on it (your HOLD R row says it). An arrow is drawn only with its words.
- Death view: `YOUR SHIP WAS DESTROYED` while the camera holds on your ship's breakup (3 s, game time), then `KILLCAM   (click: skip)` with REPLAY, then `WATCHING  Ally  (Q / E: other ally)`.
- QA r13 (vision's rulings): loudest first on a bar row: FIRE / BREACH (whole row filled), then LOST (heavy frame, black icon cell, the icon under a white X; never a wrench, no hand can fix it), then BROKEN, then NO x / LOW x. A lost station carries no BOT tag; its bot's chip reads `BOT  NO STATION`.
- Weapon bar: a gun with nothing loaded is never called ready. Its tile goes dark with `CHEAP ROCKETS  NO MISSILES` (or `NO SHELLS`, `NO BATTERY`) and the head line speaks only for the guns that can fire. With nothing loaded at the whole seat the head says `NO MISSILES: carry missiles from a storage room`, `NO BATTERY: fetch a battery at the REACTOR`, or `NOTHING LOADED AT THIS SEAT` when kinds are mixed. `CHARGING` stops at 99 %; at 100 it reads READY.
- Every pilot key row and the on-foot title plate are HUD blocks: the big notice line starts beside the title plate, never under it.

## Builder (ship_builder, Build School)
- Who fires a gun: picking P says `New weapons go to: PILOT. Big ships want gunner seats.` (one status line); the P button's tooltip says it in full: `Pilot guns scatter more the bigger the ship. Big ships want gunner seats.` Gunner seats say `New weapons go to: GUNNER 1.`
- The status line under the grid is one line, never a line about a ship that is not there: a lesson's opening line replaces the builder's "new ship" line.
- Door mode is `Doors (D)` everywhere (button, status, grid legend `DOORS (D): ...`).
- Grid marks (standing tag rules): badges never stack, they step outward from the midline; a tag sits on its badge's side (midline badges: away from the nearest badge), nearer its own badge than any other, off the hull first, and only when no such spot exists it moves with a leader that stays clear of every other badge. Tags keep off FRONT, room and door symbols and the key legend; in a lesson the step's tag is placed first.
- Identical faults merge into one list line, `TAG x2`, whose marks cover both parts.
- Builder text: the status line only reports what just happened (placed, removed, why not) and lesson lines; picking a part leaves it empty (IN YOUR HAND says what the part is). The cursor card gives the verdict for the spot and names what is there, without its description; on auto skin it adds `Grey skin wraps the ship by itself: build over it freely.` No cut inside brackets, no doubled part name, nothing ending on an open bracket or comma.
- CHECKS: while any must-fix line is open, advice folds to one `N tips  (click to open)` line; with nothing to fix, tips show in full.
- QA r14 (vision's rulings): the weapon bar never says ready for a locked target beyond every gun's reach: `OUT OF RANGE: 996 m, reach 720 m` (distance from Clarity.range_to, reach = the longest gun that can fire, Defs.part_reach). Spacewalk: with no hatch of yours near, the pointer reads `YOUR SHIP  614 m` (`2.6 km` from 2 km on) at any distance; near a hatch it is `YOUR HATCH  4 m`. Death lines name the side first: `WATCHING ally: Shuttle Mosquito`, `killed by pirate Shuttle Mosquito`, `killed by RED Corvette Ranger`. The big notice steps below the Tab info lines (clock, heading, Core), which are one HUD block; no world label is drawn over a notice, even on the frame it appears.
- Skirmish / Test Lab escape hop reads `SPACE  jump clear of the fight (2 km)` (vision r14: it says what the key is for; "2 km away" did not).
- Smallest layout is 1280x720 (vision 19 Dec, provisional): every screen is checked there. The window cannot be made smaller (Net._fit_ui sets the minimum when the display allows it), and a picture that is smaller anyway (tiny display, forced size) shows the 1280x720 layout scaled down as a whole. Do not squeeze panels for smaller sizes.
- Cursor card verdicts (builder-truth): the card says what the click really does. "CLICK: place X", "CLICK: swap X for Y" (warn colour, same kind only; corridor and armour count as one kind), "X is already here", or the refusal "X is in the way (right-click removes it)". Mirror copies: "Mirror copy left out (X is in the way)" / "Mirror copy swaps too." Thrusters add "Pushes the ship forward" ("Auto picked: ..." on Auto). Exhaust faults lead with the tag: "EXHAUST BLOCKED: ..." / "IN AN EXHAUST: ...".
- BOXED IN (builder-run2): armour the player placed is a bolted plate on the grid ("bolted plate: armour you placed" in KEY), auto skin a grey hatched tile. Its line: "X is behind armour you placed: crew can't get through armour. Fix opens a corridor through it." Behind auto skin that could not open: "X is behind the grey auto skin, which could not open a way: ...". Twin lines merge to "BOXED IN x2" with one Fix that mends both.
- Doors mode (builder-run3): the cursor card never speaks building. Verdict lines: "CLICK: door here" / "CLICK: ladder hatch up here" + "Joins A and B. Costs 4 Ferrite + 1 Lumen."; "Door here: RIGHT-CLICK removes it"; refused "No door here" + "Armour lies across this Medbay wall. Doors join two rooms or corridors." / "No room on either side: ..." / "Machinery stands against this wall: no room for a door." / "No door needed: Same room, or two corridors: crew already walk through." A refused click repeats the verdict in the status line; a done one says "Added a door. Mirror copy too."
- Builder tips (builder-run3): "NO PILOT GUN: No gun is the pilot's: bots or crewmates fire these. LMB fires only pilot guns."; "SLOW: 6 m/s. One thruster for a ship this size: add thrusters at the back." (threshold Defs.SLOW_TIP_SPEED).
- Edge offer: "SHIP PAST THE EDGE     click or HOME: fit the view" (the grid never refits by itself while building).
- Side view fold: "SIDE VIEW   one deck so far  ·  E: build on the deck above  ·  click to open" while the ship has one deck; opens on a click, a deck visit or a part on a 2nd deck, folds again only on New/Load.
- A first test flight (vision 19 Dec): while the fire button is held the weapon bar reads `CHARGING 53%    FIRES WHEN CHARGED` (short: `WILL FIRE`), then `FIRING`; never `HOLDING FIRE` (it read as not firing). Heads that say why nothing fires (OUT OF RANGE, NO x, LOST) get nothing added. Skirmish / Test Lab: a ship that cannot jump shows no SPACE line; pressing SPACE shows `SPACE  no jump: no working jump drive` for 4 s. Locked on: the bottom row keeps its five keys in place (`MOUSE  W S  A D  Q E  RMB`), the changed words in yellow (`closer / farther`, `around it`, `over / under`, `let go`); one state line above, `LOCKED ON: HOLDING 729 m, BACKS OFF IF IT CLOSES`; `H  SIDE` and `R  nose to it` show on Tab and in F1 help.
- Placement (vision 19 Dec): the pilot's bottom key row is centred on the free width right of the ship bar, never under it. The travel row (SHIFT / SPACE) is placed first; the helm status line then takes a free place clear of the row, your hull, the TARGET name line and its bracket (Clarity.status_block, under_hud_row).
- A seat without guns has no weapon bar; its action line (`HOLD K: detonate 3 charges`) sits where the bar is on other ships, bottom centre just above the key rows (vision 19 Dec: the eye goes to the same place on every ship).
- `LAST VOLLEY  4/6 HIT`: one volley, one line (vision 19 Dec). Misses are reported a full flight after firing; they join the line their volley's hits opened and the count updates in place. A line of late misses alone (`0/2 HIT` after `4/4 HIT`) never appears.
- QA r15: a compass letter (N E S W) is never drawn over HUD words; it is dropped, never moved (Galaxy._draw_flat_labels; every key row is a HUD block, the gun sight's too). Core: the state has one place (the chip under the globe); news and the new goal share the one notice line, one after the other (`CORE: BLUE Core is loose: ...`, then `RETAKE YOUR CORE: it is loose in Corlo`). Death lines sit top left at full size in every view; `YOUR SHIP WAS DESTROYED` + the respawn line during the breakup hold, which only happens when you were aboard. Goal words (`CORE 420 m`) step off panels.
- Pilot presses the fire button on a ship whose guns are all gunner guns: `NO PILOT GUN: bots or crewmates fire these guns` (the builder's CHECKS tip uses the same words).
- Core news: `CORE: BLUE Core knocked loose (its carrier was destroyed)`; in the drill `(practice)`. One colon, the reason in brackets.
- An off-screen goal's arrow and its words (`CORE  420 m`) are one piece: they keep the panel margin together, never split by a panel.

## Your own ships in a match (builder-run4, vision 19 Dec)
- Save line: `Saved Hornet. Fly it from SKIRMISH, or print it at a shipyard (Y) in a galaxy match.` A copy is mentioned only when one was really made: `Saved as Ranger mk2 (presets never change). Fly it from SKIRMISH or a galaxy shipyard (Y).` The Save line may take two status lines (the status line otherwise keeps to one).
- Ship picker: `YOUR SHIPS` first (last saved preselected), then `PRESETS`. With a network game found, the host's options (enemy ship, bots, fleets, other side, friendly fire) hide and a yellow note under the picker says what will really happen: `Network game found: SKIRMISH joins it. You crew your team's ship. Hornet is offered to the host, who may pick it for you.` / `... You bring Hornet: it joins your team's fleet and you fly it.` / preset: `... You crew your team's ship (the host picks the ships). Tick Bring my own ship to fly Ranger.` A galaxy host: `Galaxy match found: SKIRMISH joins it. Your own ships print at its shipyard (Y).` (picker and bring box hidden).
- Skirmish offer: player `You offered Hornet. You crew the team's ship until the host picks it.`; host `Dana offers Hornet for their team. Esc menu: Use Hornet.`; host menu button `Use Hornet: Dana flies it for their team`. Opt-in box: `Bring my own ship (network game)`.
- A host never drops a ship silently. Refusals: `The yard can't print this ship. NO COCKPIT: ...` (the builder's own STOP line) / `The yard can't print Hornet: the host does not have that ship.`
- Yard: opens on Your designs with the last saved ship. Galaxy detail line `+ Jump drive S fitted by the yard, free: it can leave the system.` After printing: `Hornet printed at your base: you fly it now.` or `Hornet printed at your base. Board it: Y, then Join Hornet as PILOT.`
- Lasting yard places: docked line `DOCKED: unloading, rearming, repairing.  Y: shipyard`, F1 row `Y  SHIPYARD: print your saved ships, join a ship`. Once per player in a galaxy match with own ships: `Your saved ships print at the shipyard: Y (also in F1).`
- Core carry goals are written for the reader (vision 19 Dec): your ship carries your Core `CARRY YOUR CORE home to your Outpost`; your ship carries an enemy's `CARRY THE RED CORE to your Outpost` (both: the mark is `YOUR OUTPOST`, never on yourself); a teammate carries `ESCORT YOUR CORE home (carried by X)` / `ESCORT THE RED CORE to your Outpost (carried by X)` (mark on the carrier); an enemy carries yours `STOP THE THIEF: RED carries your Core`. Marks name the Core (`YOUR CORE 4.0 km`, `RED CORE 4.0 km`) and take the colour of the thing they sit on (your Outpost and teammates: your team colour; a thief or enemy vault: theirs; a loose Core: its own); colour never carries the meaning alone.
- QA r16: the first seat of a match greets you with `YOU ARE: PILOT of Shuttle Dart`; `BACK IN THE FIGHT: PILOT of X` only after a death. The team's print line (`Printing Carrier  58%  about 16 s of work left, 19 parts to go`) sits on a plate with the team stripe, like the Core chip. `LAST VOLLEY` wraps between items only; a name is never cut in two.
- Doors mode (QA r16): every wall that takes a door is lit as a yellow bar (ladder-hatch cells as a yellow ladder), the rest of the deck dimmed. One status line on opening and on each deck: `DOORS: 21 walls lit yellow take a door, 3 cells a ladder hatch. Right-click removes.` / `DOORS: none on this deck. Deck 1 has 4: Deck up (E).` / `DOORS: none needed: every room already opens into the next.` / `DOORS: none fit: no two rooms or corridors touch. Join them with corridor.`
- QA r17: every death head names the cause on record: "YOUR SHIP WAS DESTROYED: sandblasted by dust at 412 m/s", "...: killed by pirate Dart", "YOU DIED: ...   Ranger flies on". The KILLCAM line no longer repeats it. No INCOMING line once you are dead. INCOMING keeps its place; beside a target window (or HOST NOT RESPONDING) it goes to two lines ("INCOMING   0.3 s" / what is coming), and only then steps below.
- QA r18: a greyed SHIFT reason on the travel row stays on one line at 1280x720: `no boost while jump charges`, `no boost while cruising`, `no boost while docked` (never "no boost: not while ...").
- Crew deaths (23 Dec): the head is `YOU DIED: <cause>  ·  your Corvette Ranger flies on`. Causes: `ran out of air`, `shot by RED Dana`, `burned in a fire`, `suit air ran out`, `hit outside the ship`, `your room was hit`, `killed by the RADIATION ZONE`, `your boarding pod was shot down / hit a rock / hit a shield / missed and was lost`. No record: only `YOU DIED`, never a guess. The centre notice steps below HOST NOT RESPONDING.
- QA r18b (23 Dec): a CREW VOLLEYS bar whose guns can't fire is empty and says why in the ship bar's words (`GUN 1  NO SHELLS`, `NO MISSILES`, `NO BATTERY`, `LOST`, `BROKEN`), never full. The side line and `FIRING AT YOU` sit on plates that names keep off. A failed tractor try is told only to the person at that gun, never for a bot. `FIRING AT YOU` stands beside its ship and off the aiming circle whenever there is room. A ship on screen wears its own `FIRING AT YOU`; off screen its edge arrow says it: `FIRING AT YOU:  Ranger 801 m`; behind the target window the arrow stands beside it and points in; two ships of one name in a team wear numbers on all their marks (`Ranger 1`, `Ranger 2`); the side line names only attackers with no room for a plate: `FIRING AT YOU, out of view: Ranger left, 2x Dart behind`, with `ALSO` in front when another attacker has a mark. In murk: the name without the side.

## Builder extra tools, paint, codes, unsaved work (builder-run5, vision 23 Dec)
- More tools: three named groups, VIEW / PLAN / HELPERS, the rare ones behind `More` (`More  (1 on)` when a hidden one is on). A toggle says its state on itself: `Skin (K): ON`. Every switch writes one status line with its key: `Skin off (K): the grey armour stays, new parts get none. K turns it back on.` / `Ghost on (G): new parts are only planned, crew build them later (R).` / `Auto doors on (O): added 2 doors.`
- Ghosts are a plan, never a part: no skin round them, no check counts them, the grid shows a dashed box with `GHOST`, the sheet lists `Planned (ghosts, not built): 2 laser S`. Placing one: `Planned Laser S and its mirror copy as a ghost: your crew builds it in the field (R).` The only cockpit or reactor a ghost: `ONLY A GHOST`.
- PAINT sits right under the 3D picture, which never scrolls away. A click closes the hull in the picture until the mouse is back on the grid and says `Paint: dark, stripes. Hull and armour change, your team colour stays.`
- Codes: `Code of Ranger copied: a friend gets it with Paste code.` No character counts, no `LC1:`. A bad paste says which of three it is: `That is not a ship code. ...` / `This ship code is cut short: its end is missing. ...` / `This ship is from a newer version of the game. ...`
- Unsaved work: New, Load, Paste, Menu and the lessons ask once, only when the ship changed since its last save: `Ranger has changes you did not save.` Save / Discard / Cancel.
- Questions in the builder (AskBox): our panel, centred, the builder dimmed. The safe answer comes first, is marked and takes Enter (`Save  (Enter)`, `Cancel  (Esc)`, `Discard`; `Show me  (Enter)`, `Fly anyway`). Nothing but a click on it ever discards.
- CHECKS, a ship with cannons or rockets from corvette up with no storage room a dock may fill: `NO SPARE ROUNDS: Cannons and rockets have only the rounds inside them. Add a second storage room: docks fill one with spare rounds, one stays free for cargo.` Advice, never must-fix. Shuttles and bases never get it.
- Audit (23 Dec): the part the pilot calls is `TARGET PART: CANNON S` everywhere (gun window, under the bracket, Tab plan; lost: `TARGET PART LOST: click another`), never "declared tile" or "aiming at". Titles read `TARGET  Corvette Ranger   668 m`, no colon. Number, space, unit: `668 m`, `26 s` (crew test scans every string). On a spacewalk your ship is `YOUR SHIP 13 m`. Only the fire prompt has the amber plate and the fire symbol, and its arrival never moves another prompt.
- Ion, EMP and stun EMP (vision, 23 Dec): one word, `OFF`, always with the seconds; what is off are SYSTEMS, never rooms. Ship bar: `OFF 4 s · EMP`, only some of a row: `1 of 8 OFF 3 s` (the plate names the cause). Gun bar, the tile and one line, no more: tile `CANNON M  OFF 4 s`, over it `OFF BY EMP, back by itself`, never CHARGING. While your own guns still work, the line under the bar says what else is off: `OFF 4 s: 7 systems, back by themselves`. The target window says each thing once, live: `SHIELD OFF 3 s   5 SYSTEMS OFF 4 s   CREW STUNNED 3 s`, one alone by its name (`CANNON M OFF 4 s`); a hollow square with the off sign stands on each part, the first three with name and seconds (`CANNON M 4 s`); names never touch a sign. In the big view the sign alone, far away once beside the bracket. A stunned seat reads `STUNNED 3 s` (no colon) and its key row greys.
- Bombs and bomb ward (vision, 23 Dec): the ward is a small icon in your ship bar; a full line under it = it stops the next bomb, a dim icon over a line that fills = coming back. Plate: `READY: stops a fire or breach bomb`, `1 of 2 READY, the next one back in 8 s: stops a fire or breach bomb`, `BACK IN 8 s`. When it stops one both sides read `BOMB STOPPED` in the frame of its clap. `INCOMING  1 Fire bomb   3.2 s`. Out of bombs: `NO BOMBS`, like `NO SHELLS`.

## What an effect weapon did (clarity, 23 Dec; scripts/clarity/hit_words.gd)

On a small plate beside the bracket of the ship that was hit, never on its hull: one row each, at most three, gone after 2.4 s. NAME · effect: `ION · THRUSTER OFF`, `ION · SHIELD NOT CHARGING`, `EMP · SYSTEMS OFF`, `EMP · SHIELD OFF`, `CREW STUNNED`, `HACKED · CANNON`, `FIRE`, `HULL BREACH`, `NOTHING THERE TO SWITCH OFF`, `BOMB STOPPED`. What an EMP switches off is always called SYSTEMS (never rooms), one alone goes by its name. How long it lasts stands in the target window (HUD), not here.
- Stunned on foot: `STUNNED 3 s` over the head of everyone frozen on your deck; the key rows give way to one line, `STUNNED 3 s: you can't move or act`.
- Beam array (vision, 23 Dec): its tile fills with HEAT, amber with ten ticks. Over it `CLICK: BEAM ON`, `BEAM ON   SHUTS DOWN IN 6 s`, `CLICK: BEAM ON (8 s left in it)`, `OVERHEATED: HOLD R at the array` (it never cools by itself). Ship bar row `OVERHEATED`; at the array `OVERHEATED: hold R`. The enemy's window: `BEAM ARRAY OVERHEATED`, no seconds before that (its glow tells).
- Halberd: before the click `READY   SHIELD HALVES IT` (one layer) or `READY   SHIELD STOPS IT` (two or more; it still fires and strips one), and a line over the target where it cuts, dashed when stopped. After it, at the target: `HALBERD · STOPPED BY THE SHIELD`, `HALBERD · HALVED BY THE SHIELD`.
- Hacked (vision, 23 Dec): it does NOT come back for good by itself. Ship bar row `1 of 2 HACKED 4 s`, between two pulses `PROBE: hold R`; at the gun `HACKED: hold R at the probe`; on foot over the part `ENEMY PROBE: hold R`; when it is off, both sides read `PROBE TORN OFF`. Target window `THRUSTER HACKED 4 s`, `3 SYSTEMS HACKED 4 s`; its sign on the part has a dashed frame. The hacker's launcher tile after landing: `CLICK: HACK THRUSTER`, `HACKING THRUSTER 4 s`, `PROBE ON THRUSTER` while it recharges; in a narrow tile `CLICK: HACK`, `HACKING 4 s`, `PROBE IS ON`.
- Charges (vision, 23 Dec): `HOLD K: detonate 3 charges`; while K is held the weapon bar's place fills in amber with ten ticks, `DETONATING   let go to stop`, in it `3 CHARGES   2 CREW IN THE BLAST` (your own crew within 4 m). On foot within 8 m, boarders too: `CHARGE GOING OFF: RUN` large in amber at the centre, at the height of INCOMING, and an amber ring on the floor at the true 4 m. Nobody outside gets a word.
- Ram spike (vision, 23 Dec), an enemy ahead within 200 m: `RAM  5 m/s   TOO SLOW, 8 m/s hurts`, then `RAM  14 m/s   HITS` or `MISSES` (the spike's own path), over it a bar with a notch at 8. The other side: `INCOMING  RAM  Corvette Tug   2.1 s`, within 4 s of the blow, in place of the shots.

## Respawn stations in the builder (respawn-builder, vision 23 Dec)
- One term for a ship without a medbay, everywhere: `CLONE COCKPIT`. Never "clone bay" (that part is gone) or "the cockpit becomes a clone bay".
- CHECKS, ships bigger than a shuttle: `NO MEDBAY: Crew come back at a CLONE COCKPIT: 1 min each in a fight, no healing, and it drains the cockpit. Fix adds a Medbay S at the marked spot.` A base: `NO MEDBAY: Nobody can come back at this base.` Shuttles get no mark. A ghost medbay does not count.
- Stats line on every ship: `Respawn: medbay, 30 s each in a fight` / `Respawn: CLONE COCKPIT, 1 min each in a fight` / `Respawn: none, no medbay`.
- An old ship opens with one status line: `Clone bays are gone: Hornet has a Medbay S in its place.` / `Clone bays are gone: Hornet has corridor in its place.`
- Fix: `Added a Medbay S: your crew come back here, and it heals them.` Tiles: `crew wake, heals` (Medbay S), `crew wake, heals 2x` (Medbay).
- Repeated parts are counted, number first: `PILOT: 4 cheap lasers`, `2 laser S, cannon M` (size letter capital, no plural).

## Reading a ship in the builder (builder-run6, vision 23 Dec)
- Pointing at a room names it first, calmly, white: `Medbay S` / `Crew wake, heals.` / `Right-click removes it.` Orange (`X  Medbay S is in the way (right-click removes it)`) only after a click there was refused.
- Loading a ship empties the hand: `IN YOUR HAND: Nothing. Pick a part above to build. Point at a room to read what it is.` A click then says `Your hand is empty: pick a part on the left.`
- Tips order: with a Fix, with a place on the grid, general. Folded, tips with a Fix still show: `7 more tips (click to open)`. First click: three, then `5 more tips`; second click: all. The count is always what is hidden. Must-fix past eight: `... and 3 more to fix`.
- One part, one name: CHECKS, cards and status use the tile's name (`DesignLib.PART_NAMES`): `Cockpit`, `Power core`, `The gunner's Laser S is buried`. A guard runs every preset and every part.
- A mark on screen blinks in place; the grid moves only for a spot outside the picture, by as little as it takes. What a Fix added blinks twice.
- Mirror keeps copying medbays and O2 generators; the first time per ship: `One medbay is enough: right-click the second to save its cost.` / `One O2 generator is enough: ...`

## Weapons by what they do (builder-disrupt, vision 23 Dec)
- Tabs: `Weapons` = lasers, cannons, rockets under the headings `LASERS` / `CANNONS` / `ROCKETS`; `Disrupt` = ion, EMP, stun EMP, bombs, hook, tractor. What is out of sight is named: `MORE BELOW (6): cannons, rockets  scroll`.
- A gun's card says what it does to them first, damage after in grey: `Punches through 2 parts, blast 1.5 cells, strong on shields.` / `Strips a shield, or switches a part off for 5 s. Barely scratches the hull.` / `Drops a shield, or switches off all within 1.5 cells for 4 s. No damage.` Numbers come from Defs, never typed.
- Bombs: `A sure fire in the room it hits. Shields don't stop it.` Ward tile: `stops bombs`.
- Power is written one way everywhere: `9 per min` (card `power 9 per min`).
- Marks that would touch line up side by side above their cells, each with a line and a dot to its own spot.
- CHECKS: `TOO LITTLE DAMAGE: Your guns switch things off but hardly break anything. Add a laser, cannon or rocket.` Nobody is told to defend against a weapon they have not met.

## Designing over a running match (match-builder, vision 23 Dec)
- The yard: `DESIGN A SHIP` (your last draft) and `CHANGE THIS SHIP`. Both grey with the reason under them while your ship is in trouble: `Not now: Shuttle Dart is under attack.` / `Not outside: get back into a ship first.`
- The strip on top always says where your ship is, name first: `DART is docked at your base` / `DART holds still 3.2 km from base while you design` / `DART: Dana flies it, 3.2 km from base`. On its right the way back: `BACK TO DART  (F10)`.
- Trouble turns the strip red, with an octagon: `DART IS UNDER ATTACK: back in 5 s` and `Keep designing`. Nothing clicked = you are back in your seat, with `DART IS UNDER ATTACK   (your draft is saved: Y, DESIGN A SHIP)`. The word is set when the count starts and stays to its end; `IS UNDER ATTACK` as soon as shots are meant for you, not only when one lands. The words: is under attack, is in a fight, is boarded, is on fire, is taking damage.
- `YOUR BASE IS UNDER ATTACK` is red too, without a count: you decide. Dead: the match's own death line and its wait.
- Match news (Core, TEAM OUT, prints, refusals) stand beside it in yellow, one after the other.
- TEST FLIGHT is `PRINT  (T)` here, with the yard's own price and words before it. `Print anyway` where the menu's builder says `Fly anyway`.
- `designing` in CREW ABOARD while someone aboard does. Yard tab `Team designs`: `CORVETTE BY DANA`.

## Beam array, Halberd, charges and ram in the builder (wave2-builder, vision 23 Dec)
- One name for where the beam leaves, everywhere a player reads: `Beam muzzle`. Never "aperture" (that is the part's key in the code).
- The array is one thing. Over its tiles: `SOURCE`, `PRISM`, `MUZZLE` joined by light, `Side by side,` / `with one muzzle.` The fourth tile is the `Ready-made array`: five normal parts.
- At the array: `BEAM ARRAY` / `100 damage/s` / `Overheats after 10 s`. With a piece in the hand, what the click changes: `75 → 100 damage/s` / `Overheats after 20 → 10 s`. If it changes nothing: `This prism adds nothing: no more prisms than emitters.` / `Not joined: put it beside another piece of the array.` / `Can't fire yet: put an emitter beside it.` / `It needs a Beam muzzle to fire.`
- Tips: `NO MUZZLE`, `NO SOURCE` (both with a Fix), `NOT JOINED`, `PRISM ADDS NOTHING`, `ONE BEAM`, `BLAST BESIDE` (array or charge: `If this array blows up while hot, it takes the cockpit with it.`), `RAM BEHIND`.
- A charge shows its true reach on the grid, in the hand or pointed at: `BLAST  4 m`.

## DISRUPT at a glance (Learn sheet, listed once its parts are)
- Six cards, title = the part's name with its tile. First what it does, then one green line: `STOPS IT: point defence shoots it down.` / `STOPS THEM: point defence, or a Bomb ward.` / `NEEDS: a working reactor.`
- Seconds are the game's own (systems test checks them). A switched-off part is `dark, with a white edge`.

## BEAM ARRAY at a glance (Learn sheet, listed once all three parts are)
- Four cards: `THREE KINDS OF PIECES`, `SIDE BY SIDE, OR IT DOES NOTHING`, `MORE PRISMS: STRONGER, BUT HOTTER`, `WHAT BLOWS IT UP`. Its numbers are the game's own (systems test).
- The Halberd's one line, on its builder card and under the sheet: `One stroke takes at most 40 % of a room.`

## Range line in the builder (vision 23 Dec: for every weapon in the hand or pointed at)
- A bar under the grid, `Laser lance L  760 m`, with the ship's other guns as marks and `most fights` over 150 to 200 m, pale, never yellow.
- `Pilot guns: 6 volleys per battery` is a line in the ship's numbers, never a tip: it is a rule of the game. A good ship shows no yellow at all.
