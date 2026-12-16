# HUD voice: how every player line is written

Owned by the clarity thread. Anyone adding a key line, prompt, label or notice follows these rules and adds the line here.

## The five rules
1. **Key row:** a key cap, then a short verb phrase: `[W S] speed`. Several keys share one row, spaced apart. Everything inside a cap is in capitals (`SPACE`, `HOLD SHIFT`, `HOLD R`, `MOUSE`).
2. **Prompt or label:** `THING: hold KEY to verb`.
3. **World or hazard label:** `NAME · effect in 3-4 plain words`.
4. **Key that does nothing right now:** greyed, with the reason: `[SPACE] no jump: reason`.
5. **Notice:** sentences: `TITLE: what happens. What to do`.

Words: the pilot room is COCKPIT, BRIDGE or COMMAND DECK (Clarity.brain_word); "pilot" is only the person. A ship's energy source is the REACTOR, or the CORE on shuttles (SupplyBars.source_name).

## Cockpit, flying (pilot_hud)
- `[MOUSE] drag to turn  [W S] speed  [A D] turn  [Q E] up / down  [RMB] lock on`
- Locked on: `[A D  Q E] fly around it  [W S] closer / farther  [R] nose  [RMB] let go`
- Travel row (one line, just under your ship):
  - `[HOLD SHIFT] cruise (fast travel)` / `CRUISING`
  - In a fight: `[HOLD SHIFT] boost (no cruise in a fight)` / `BOOSTING` / grey `no boost: reason`
  - At a gate: `[SPACE] jump to X`
  - Away from a gate: `[HOLD SPACE] emergency jump to X (25 s, can be stopped)`
  - Grey: `[SPACE] no jump: reason`
  - Flight School: grey `[SPACE] jumps between systems, at a jump gate`
- Seat line (text form, top left): `Ship  PILOT  F leave seat  Tab info  F1 help`
- First gate notice: `JUMP GATE: tap SPACE to jump to X. It charges a few seconds; tap again to cancel`

## Gun seat (gun_sight, volley_bar)
- Until the first shot: `[MOUSE] aim  [CLICK] fire  [HOLD RMB] zoom`
- `T: lock the nearest enemy (shows where to lead)`
- Seat line: `Ship  GUNNER 1  F leave seat  Z window (or Z gun view)  Tab info  F1 help`
- Sight: `OUT OF ARC   PILOT: TURN LEFT`, `BLOCKED BY OUR HULL   PILOT: NOSE UP`, `2 OF 3 GUNS BEAR`, `GUNS BROKEN`
- Volley title: `VOLLEY READY - CLICK TO FIRE` / `CHARGING 82%` / `HOLDING FIRE`

## On foot (walk_hud, crew_overlay, interior)
- `[F] fly the ship (COCKPIT)`, `[F] MAN the GUNNER 1 station`, `[E] open this door`
- At a ladder: `[SPACE] up to DECK 3   [C] down to DECK 1` (only the ways that exist). 3D marks: `LADDER UP: SPACE`, `HATCH DOWN: C`.
- Deck peek: hold G for the deck below, hold H for the deck above. The peek card reads `DECK 3 of 3 (above you)`, and the in-world label reads `DECK 3: ... above`.
- Deck stack (left, under the ship card): `DECKS` list, `DECK 2  YOU`, trouble icon per deck.
- Tab on foot: room names and part health on the ship card; the help line: `WASD walk  Mouse look  F man a station  E use / pick up  Hold R fix  SPACE/C ladder up/down  Hold G/H deck below/above ...`
- Room marks: `FIRE: hold R`, `BROKEN: hold R`, `TAKE A BATTERY: hold E`
- Part labels: `BROKEN: hold R to repair`, `BREAKING UP: hold R before it goes`
- Breach label: `HULL BREACH: hold R  43%`; progress `Hold R: SEAL THE HULL BREACH (43% done)`
- Carry hint: `CARRYING 2 BATTERIES: the THRUSTER needs one. Step closer and hold E`
- Lockdown door: `LOCKDOWN · your crew pass, boarders must break it` then `[E] open this door`
- Enemy ship (panel title `ENEMY SHIP  name` on a dark plate, band and title in that team's colour, or its glow colour when the hull colour is dark, e.g. pirates): at a closed door only `Hold R: BREAK THIS DOOR` (R breaks the door before sabotaging); otherwise `Hold R: sabotage the X (80%)`
- Capture at an enemy cockpit: `[F] take this ship (COCKPIT)`, `ENEMY CREW ABOARD: kill them, then take the COCKPIT`, `ENEMY DRONES ABOARD: shoot them, then take the COCKPIT`, `TAKING THE SHIP: stay at the COCKPIT` with a TAKING THE SHIP hold bar
- Capture plates (capture_hud): taker `TAKING THE SHIP: name` / `Stay at the COCKPIT. An owner coming back aboard stops it`; owners `ENEMY TAKING YOUR NAME: RED team` / `Get aboard and kill them, or it is theirs. 70 m away`; world mark `BEING TAKEN · N s`
- Capture notices: `TAKE STOPPED: you left the COCKPIT. Go back and press F`, `TAKE STOPPED: an owner came back aboard. Kill them, then press F again`; owners `TAKE STOPPED: your crew is back aboard your name. Hold the COCKPIT`, `TAKE STOPPED: the enemy left your name's COCKPIT. It is still yours`; alarm when it starts: `ALARM: an enemy is in your name's COCKPIT. It is theirs in N s unless you get aboard` (N and every capture time come from Defs.CAPTURE_HOLD, never typed)
- `You are boarding: sabotage (hold R), shoot crew (click). There is no way back.`
- Own health over your avatar (crew_overlay): a bar in the health ramp, shown when hurt or aboard an enemy ship. The default view has no number: `HEALTH`, `LOW HEALTH` (below 35 %, pulsing frame), `BURNING`, `NO AIR`. On Tab the number is added: `HEALTH 76%`, `LOW HEALTH 30%`
- Low health notice (once per life, below 35 %): boarding `LOW HEALTH 30%: get behind a wall or a closed door`; own ship `LOW HEALTH 30%: get out of the fire` / `LOW HEALTH 30%: get to a room with air` / `LOW HEALTH 30%: stand in the MEDBAY to heal`; fallback only when no cause is known: `LOW HEALTH 30%: get away from the danger`
- Drones: `DRONES ARE SHOOTING YOU: they sit at the stations. Click to shoot them, 2 hits each` (once per boarding). Hand shots stop at walls, closed doors and decks

## Stations and alerts
- Your station broken (volley bar and notice): `YOUR STATION IS BROKEN: stand up (F), walk to it, hold R (or man another seat)`
- Someone else's: `GUN 1 BROKEN: Anna's station`
- Beam array: `BEAM ARRAY OVERHEATED: hold R at an array part to vent`
- Supply: `EMPTY: Cockpit`, `Fetch a battery at the CORE (3 ready)`, `THRUSTERS EMPTY: the ship can't steer. Fetch a battery at the CORE (3 ready)`
- Battery return: `2 batteries back in the core`

## Space (body_warn, phenomena labels, galaxy)
- Body line: `ROCKY WORLD · Corlo b · surface 2.1 km`, at danger `... TURN AWAY`
- Prominence: `SOLAR PROMINENCE · burns ships inside`, inside it `SOLAR PROMINENCE · YOU ARE IN IT`
- World labels: `STAR · burns close, kills on touch`, `HEAT BAND · burns you, can be harvested`, `METEOR FIELD · light ships die here`, `GLOWING NEBULA · you see only 600 m`, `ION STORM · switches parts off` (full list in phenomena_art.gd)
- Maps: names in capitals (`HEAT`, `METEOR FIELD`, `DUST CLOUD`, `PIRATE NEST`, `MERCHANT`), your place marked with the YOU ring and chip, tooltip `Name · Type` then `HOSTILITY 2 · AVERAGE  tl;dr`

## Seat tags
- Who sits at a station (volley strip, ship card): the player's name, `YOU`, `DRONE` for bot crew (they have killable bodies), `empty`, or `BROKEN`.
