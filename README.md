# Vesper Anchorage

A living deep-space station, built in **Godot 4.7**. Thirty people live and work
aboard. They sleep, eat, drink, fall out, fall in love, borrow money, keep secrets
and occasionally steal from each other. Ships come and go. You are a visitor: you
walk the station in first person, watch, listen and read, and work out what is
going on.

There is no player character in the simulation. Nothing you do changes it yet.

![The Long Walk](renders/long_walk.png)

*The structure is plate metal over simple boxes, lit the way the final art will
be lit. The furniture and the people are still stand-ins.*

## Run it

Open the folder in Godot 4.7 and press **F5**, or:

```bash
godot --path .
```

| Key | Action |
|---|---|
| `W` `A` `S` `D` | Walk |
| `Shift` | Run |
| Mouse | Look |
| `E` | Read whatever you are looking at: a person, a name plate, an object, a clue |
| `Tab` | Journal: what happened while you were away, stories, casebook, ships |
| `Esc` | Close a panel, or free the mouse |

Start a fresh station with `-- --seed 7` (any number) or `-- --new`. Add `-- --low`
to see the look the browser build gets.

## How time works

The station is saved when you leave. Each time you come back it has moved on by
exactly one station day, however long you were really away, and the journal opens
with what happened in between. While you are aboard, an hour passes every 24
seconds. Both numbers are constants: `VISIT_ADVANCE_DAYS` in `sim/sim_world.gd`
and `SECONDS_PER_TICK` in `game/main.gd`.

## What is simulated

- **People.** Each has five needs, five temperament traits, a job and shift, a
  home, money, a goal, a secret, and a directed relationship with everyone they
  have met (affection, trust, familiarity, attraction). They choose what to do
  by scoring every option against how they feel.
- **Background residents and ship visitors.** They keep the same clock and fill
  the rooms, but carry no secrets. Visitors bring news from outside.
- **Talk.** Conversations build or sour relationships. People gossip, confide,
  flirt, get turned down, lend money, and betray confidences. A secret five
  people know is no longer a secret.
- **Storylets.** Authored story fragments in `data/storylets.json` fire when the
  simulation happens to set them up: a loan, a brawl, a gift, a break-up.
- **Mysteries.** Built truth-first. The simulation picks a culprit and motive,
  stages the act at a real time and place, and leaves evidence where it falls:
  a mark at the scene, whoever was awake nearby, the thing itself under a bunk.
  The Security Chief works the case. So can you: clues sit in the rooms as small
  amber markers, and what you overhear goes in your casebook.
- **Homes.** People furnish their own lives. Unpaid notices pile up for someone
  in debt; a gift from an ex gets turned to the wall; a unit is stripped when its
  tenant leaves the station, with one thing left behind.
- **Ships.** Seven factions, each with a design language. Every ship gets a hull
  spec (type, length, engines, pods, modules, colours, wear) and a cargo that
  restocks the shops. Residents sometimes leave on one, and newcomers arrive.
  The Night Post, couriers who are really smugglers, will not dock while a
  Compact patrol cutter is alongside, and slip away early if one comes in.
  Some ships are regulars with a name of their own, like the Opal Chase, and
  keep coming back.
- **The sifter.** Reads back over the event log and names the stories in it:
  feuds, betrayals, unrequited hopes, debt spirals.

![Arrivals Concourse](renders/concourse.png)

## The ships

Ten hull types across seven factions. Eight are block-outs: primitives
arranged to fix the silhouette, proportions, and where engines, windows and
fittings go. The other two, the Night Post courier and the Opal Chase, are
finished models. No two generated ships are the same, because length, engine
count, cargo, fittings and wear are rolled per ship.

![One ship of each hull type](renders/ships.png)

Render this sheet, and one image per hull, with:

```bash
godot --path . res://tools/ship_gallery.tscn -- --out /path/to/folder --seed 1
```

### Finished hulls

One hull has been through the whole pipeline: the Free Traders tramp freighter,
generated in Meshy from the block-out's brief, then reduced on this side from
2.1 million triangles to 42,000 with 2K textures (101 MB down to 5 MB).

![The tramp freighter in four liveries](renders/tramp_liveries.png)

The three other liveries are repaints of the same colour texture, so one mesh
serves every owner and the weathering carries over. The files are in
`assets/ships/tramp_freighter/`. It is not berthed in the game yet; the dock
still draws block-outs.

A second finished hull, the smuggler courier, went through the same steps: a
single-seat dart in graphite and cyan, 437,000 triangles reduced to 24,000. Its
cyan lines are also its emission map, so they give off light. The files are in
`assets/ships/smuggler_courier/`.

![The smuggler courier, lit and in the dark](renders/smuggler_courier.png)

This one is in the game. It is the `courier` hull of the Night Post faction:
`ShipBuilder.MODELS` maps a hull type to its finished model, and the builder
scales the model to the ship's length in place of a block-out. A tired ship's
lines glow dimmer. At 16 to 22 metres a courier would be a speck out at the
main berths, so craft under 30 metres take a pad close under the concourse
window instead (`bays.pads` in `data/layout.json`), at full size.

![A Night Post courier on the pad outside the concourse](renders/courier_at_dock.png)

To see a faction's ship from the concourse without waiting for one:

```bash
godot --path . -- --seed 1 --shots /path/to/folder --dock nightpost
```

### Named ships

The Opal Chase is one particular ship, not a type: an old gunship turned armed
trader, 110 metres, flying with the Free Traders. Her model was supplied
finished and reduced here from 2.9 million triangles to 42,000; the red cores
of her engines are her emission map.

![The Opal Chase](renders/opal_chase.png)

She is listed under `regulars` in `data/ships.json`, which fixes her name,
hull, length and colours. A regular calls, stays a day or so, leaves, and is
due back a few days later (`away_days`), so there is only ever one of her and
the station comes to know her: from her second call on, the journal says she
is back. Her crew and cargo are rolled fresh each visit. Add another entry to
give the station another familiar ship.

![The Opal Chase alongside, from the concourse](renders/opal_chase_at_dock.png)

Ships at the main berths lie rolled a few degrees towards the window
(`bays.bank` in `data/layout.json`), so the concourse sees some deck and not
only a flank. To put her alongside without waiting, name her:

```bash
godot --path . -- --seed 2 --shots /path/to/folder --dock opal_chase
```

To do the same for another Meshy model:

```bash
npx @gltf-transform/cli weld raw.glb welded.glb
```

```bash
npm install --prefix tools/art/node
```

```bash
node tools/art/node/reduce.mjs welded.glb reduced.glb --tris 40000
```

```bash
python3 tools/art/pack_glb.py reduced.glb assets/ships/NAME/NAME.glb
```

`reduce.mjs` weighs each vertex's normal as well as its position when it
collapses edges. Plain simplification at these counts loses the bevels and
smears highlights across flat panels; this keeps hard edges hard. The models
in the game sit at 14,000 triangles for a person, 24,000 for the courier,
27,000 for a pier segment and 42,000 for each large ship.

`pack_glb.py` writes the textures as files beside the model, which then only
names them. Godot unpacks textures embedded in a GLB into files next to it, so
a model that carries its own is stored twice. For a GLB that already has them
inside:

```bash
python3 tools/art/split_textures.py assets/ships/NAME/NAME.glb
```

For a model with painted light lines, make an emission map from them and pack
it in (`--hue` picks the paint colour, `--glow` how strongly it shines):

```bash
python3 tools/art/emission.py colour.png emission.png --hue 182
```

```bash
python3 tools/art/pack_glb.py reduced.glb assets/ships/NAME/NAME.glb --emission emission.png --glow 3.5
```

```bash
python3 tools/art/livery.py colour.png assets/ships/NAME
```

`livery.py` is tuned to the freighter's three paint colours; another model
needs its own hue bands. Look at any model, with or without a livery, with:

```bash
godot --path . --script res://tools/model_shots.gd -- MODEL.glb OUT_DIR [LIVERY.jpg] [--night]
```

## Run it without graphics

The simulation has no dependency on the scene tree, so it runs headless. Import
once so Godot knows the class names:

```bash
godot --headless --path . --import
```

Print ten days of station life:

```bash
godot --headless --path . --script res://tools/run_sim.gd -- --days 10 --seed 1
```

Follow one person (bio, secret, relationships, diary, quarters):

```bash
godot --headless --path . --script res://tools/run_sim.gd -- --days 10 --seed 1 --who Zofia
```

Print the cast and stop:

```bash
godot --headless --path . --script res://tools/run_sim.gd -- --seed 1 --cast
```

Run the tests (determinism, exact save and load, thirty days of invariants, the
visit model, storylet syntax):

```bash
godot --headless --path . --script res://tests/run_tests.gd
```

## Layout

| Path | What it is |
|---|---|
| `sim/` | The simulation. Plain classes, no nodes. Seeded and deterministic. |
| `sim/systems/` | One file per system: needs, actions, social, economy, ships, homes, storylets, mystery, sifter |
| `data/station.json` | Places, opening hours, stock, and the forty jobs |
| `data/people.json` | Species, names, goals, secrets, possessions, rumours |
| `data/ships.json` | Factions, ship classes, name parts, cargo |
| `data/storylets.json` | Story fragments: who, when, what changes, what to say |
| `data/text.json` | Lines for the log, diaries and room descriptions |
| `data/layout.json` | The floor plan, in metres |
| `narration/` | Turns events into words. Offline templates, plus an optional online rewriter |
| `game/` | The 3D layer: station geometry, avatars, first-person visitor, HUD, ship hulls |
| `tools/run_sim.gd` | Headless runner |
| `tools/ship_gallery.tscn` | Renders one ship of every hull type |
| `tools/model_shots.gd` | Renders any GLB from four angles, optionally in a livery |
| `tools/people_shots.gd` | Renders the base worker as each species in each gait |
| `assets/people/` | The rigged base worker and its clips |
| `tools/art/` | Mesh reduction, texture and livery scripts for finished models, and the station's metal textures |
| `assets/ships/` | Finished ship models |
| `assets/station/` | The station's metal textures and the docking pier |
| `tests/run_tests.gd` | Headless tests |

The rule that holds it together: **the simulation decides what is true, and
everything else only shows it.** `game/` reads simulation state and never writes
it, apart from recording what the visitor has discovered.

## Two looks

`game/quality.gd` builds the environment for one of two tiers.

- **High** (desktop, Forward+): volumetric fog, screen-space reflections on the
  floors, ambient occlusion, a light every nine metres.
- **Low** (browser, Compatibility renderer): the same neon and bloom with depth
  fog, fewer lights, and no reflections.

`project.godot` already selects the Compatibility renderer for web exports. A web
export has not been built or tested yet.

## Online narration

Off by default; the game is complete without it. When on, a language model
rewrites the headline lines with more voice. It is given only facts the
simulation has already decided and told to add none, and every call falls back to
the offline line on failure. To enable it on desktop, create `narration.cfg` in
the game's user data folder:

```ini
[online]
enabled=true
```

and set `ANTHROPIC_API_KEY` in the environment. Requests go to the Claude
Messages API (`claude-opus-5-5`, low effort, with server-side fallbacks enabled).
A browser build must not hold a key: set `endpoint` in the same file to a server
of your own that adds the key and forwards the request.

## The people

![The base worker as each species, standing, walking and running](renders/people.png)

One rigged model, recoloured and resized per person. Render this sheet with:

```bash
godot --path . --script res://tools/people_shots.gd -- /path/to/folder
```

## The station outside

The berths hang off a docking pier that runs out overhead from above the
concourse window: a box-girder boom with pipe runs down its flanks and tanks
slung beneath, generated in Meshy as one 72 metre segment and laid end to end.
A mast drops from it to the lowest berth, and floodlights along it light
whatever is moored below. Its place, length and masts are the `pier` entry in
`data/layout.json`; the model is `assets/station/docking_pier/`.

![One segment of the docking pier](renders/docking_pier.png)

## Where the art goes

- **Rooms.** `game/station_builder.gd` builds every wall, counter and bunk from
  `data/layout.json`. Walls, floors, ceilings, ribs, beams and door frames are
  clad in tiling plate-metal textures, generated by
  `python3 tools/art/metal_textures.py` into `assets/station/materials/` and laid
  on by world position, so they line up across any box. Counters, bunks and
  crates are still plain boxes: replace those with models; the lights, signs
  and collision stay.
- **People.** Everyone is the same rigged base worker for now
  (`assets/people/worker/`, rigged in Meshy, which also supplied the walk and
  run clips). `game/person_model.gd` resizes it by species, plays the gait that
  matches how fast the person is moving, and builds the standing pose from the
  walk. `game/shaders/person.gdshader` recolours it: the suit's pale panels take
  a colour of the person's own, and the skin takes their tone or their species'
  colour. More bodies and faces go in as further models on the same skeleton.
  Sitting, drinking, talking and being led away have no animation yet: people
  stand where the simulation puts them.
- **Ships.** `game/ship_builder.gd` assembles a block-out hull from each
  ship's spec, with one function per hull type. The block-out, the spec and the
  faction's `style` line in `data/ships.json` together are the brief for a
  Meshy model of that hull type. Once a hull has its model, add it to
  `ShipBuilder.MODELS` and the block-out is no longer drawn.
- **Objects.** Every possession in a home is a simulation item with a `kind` and
  a `name`. Map kinds to models and they appear where the story put them.
