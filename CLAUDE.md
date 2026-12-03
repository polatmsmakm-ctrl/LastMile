# LAST MILE — project notes

Co-op survival horror (1–4 players) for iPhone/iPad. Four friends, a car that dies on a forest road
at 2:17 AM, a tall pale creature (THE WANDERER), and one way out. Owner: Rashid (Arabic UI,
installs the IPA with Sideloadly).

## Stack
- **Godot 4.5, Forward+ (Metal on iOS)**, everything built in GDScript at runtime; `scenes/main.tscn`
  only attaches `scripts/main.gd`. Same pipeline as NightFall3D.
- **CI**: `.github/workflows/build-ipa.yml` — job `test` (Linux: compile check, headless game tests,
  relay server test) then job `build` (macOS: export Xcode project, unsigned archive, `LastMile.ipa`
  to the `latest` release and a numbered `build-N` release).
- **Server**: `server/` (Node + ws) on Render (`render.yaml`, service `lastmile-server`). It only relays:
  presence, private rooms, invites, ready, start, host<->clients messages, voice. The host phone is the
  authority of a session (like an Unreal listen server).
- Assets: the owner's characters/anims/props/sounds copied from NightFall3D + procedural sounds from
  `tools/synth_sfx.py` (any `assets/sfx/<name>.ogg` can be replaced by a real recording, same name).

## Files
- `scripts/world.gd` (`World`) — the map from a seed: road (`road_x(z)` curve), terrain with holes for
  the tunnel ramps, house, gas station, tunnel + control room, barrier, roadside, forest (MultiMesh
  chunks + trunk colliders), undergrowth, bounds, and the creature's AStar3D graph (`path()`,
  `graph_doors`: locked doors close their node). Interactables, doors, hides, item spots, notes.
- `scripts/match.gd` (`Match`) — the rules. Host: `request()` validates every player action,
  `host_tick()` runs bleeding/grabs/story/phase/endings and sends `snap` (10 Hz) and `full` (1 Hz).
  Everyone: `apply_event()`, `apply_fast()`, `apply_full()`. Repair parts are randomized (`req`),
  the breaker puzzle too (`solution`, clue board in the maintenance room).
- `scripts/creature.gd` (`Creature`) — body built on the Mixamo skeleton (stretched bones + a generated
  pale skinned mesh, `WandererPose` modifier), states: dormant, observing, stalking, investigating,
  hunting, attacking, searching, retreating, disappearing, circling (the car), dragging. Brain only on
  the authority; others get `row()`.
- `scripts/game.gd` (`Game`) — one session: builds everything, touch -> actions, focus/hold actions
  (`_candidates`), events -> sounds/HUD, cinematics, endings, journal/notes/pause, network routing,
  host migration.
- `scripts/player.gd` (first person), `avatar.gd` (other players), `car.gd`, `hud.gd` (multi-touch),
  `menu.gd`, `net.gd` (autoload Net), `voice.gd` (autoload Voice: Godot mic, μ-law, proximity 3D +
  walkie on the Radio bus, consent-only voice mimicry), `sfx.gd` (autoload Sfx, buses),
  `items.gd`, `mats.gd`, `door.gd`, `rig.gd`, `ui.gd`, `g.gd` (autoload G, settings/backup).

## Endings
escape (all in the car, radio fixed) · lost (someone missing) · loop (radio never fixed) ·
secret (all 3 evidence: photos, tape, ranger badge) · fail (team wiped).

## Tests (headless, also in CI)
```
godot --headless --path . --import
godot --headless --path . res://tools/t_world.tscn   # map + graph
godot --headless --path . res://tools/t_flow.tscn    # a whole run, every system (NF_SEED=n)
godot --headless --path . res://tools/t_ai.tscn      # the creature over 200 s with two players
cd server && npm install && node test.js             # rooms, invites, relay, migration, rejoin
NF_SHOTS=/tmp/shots LIBGL_ALWAYS_SOFTWARE=1 xvfb-run -a godot --rendering-driver opengl3 \
  --rendering-method gl_compatibility --path . res://tools/t_shot.tscn   # screenshots (approximate look)
```
