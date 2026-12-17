# Flip & Burn — Battle Above Earth

An Expanse-inspired fleet combat prototype in Godot 4.7. Pick a ship and join a set-piece battle in high Earth orbit. On one side is the MCRN fleet, the Donnager with two Morrigans and two Corvette-class frigates. On the other is the UNN home fleet, the Truman-class Agatha King with four Munroes. Every other ship is AI-controlled and follows fleet doctrine.

The [realism review](docs/realism.md) tracks the current visual and sound targets, known limitations and test conditions.

## Running

```sh
./run.sh            # or: godot --path .
```

`run.sh` imports the project on a fresh checkout or when an existing checkout is missing the Earth textures in Godot's cache. Set `GODOT=/path/to/godot` if the binary is not on `PATH`.

### Optional fleet acceleration

The default build runs all collision checks in GDScript. On x86-64 Linux with single-precision Godot 4.7 and a C++17 compiler, run the following from the project root to speed up the fleet collision scan and build torn hull meshes on background threads.

```sh
./tools/build_broadphase.sh
godot --headless -s tools/check_fleet_scan.gd -- --require-native
godot --headless -s tools/check_fracture_surfaces.gd
FLIP_NO_NATIVE=1 godot --headless -s tools/check_fleet_scan.gd
```

The editor and `./run.sh` use the local build in `.godot/broadphase/` automatically. Rebuild it after changes to the extension or Godot. Set `FLIP_NO_NATIVE=1` for the script path. To build the accelerated game with export templates installed, run `./tools/build_release.sh linux-native`. Keep the `broadphase/` folder beside the executable in `dist/linux-native/`. The standalone `linux`, `windows` and `web` exports retain the script path.

### Building the browser game

The stock export uses the installed Godot Web template. Run `./tools/build_release.sh web` with the matching export templates installed. For the Slopporium build, use the single-threaded WebAssembly template below. It links the Linux build’s fleet, fracture and bevel routines into the engine. Its triangle mesh patch reuses the original faces when a hull splits. The unmodified Web template falls back to rebuilding the collision tree from the surviving sections. A static HTTPS host can serve it without cross-origin isolation headers.

Use the Godot 4.7.2 stable Linux editor and a matching clean Godot source tree. The template build also needs SCons, Emscripten, Python 3, tar and GNU patch. These commands were tested with SCons 4.10 and Emscripten 4.0.12. Run the last check with Node.js.

```sh
JOBS=4 ./tools/build_web_template.sh /path/to/godot-4.7.2-stable
./tools/build_release.sh web-native
node tools/check_web_playback.cjs
```

The first command builds in a temporary directory and saves the template in `dist/templates/`. Repeat it after changing the native module, engine patches or toolchain. The export selects the template only for this invocation, bakes hulls, suits, rooms and sound effects, then patches the pinned HTML loader and audio worklet. Both export targets write to `dist/web/`. Start with a clean checkout. An existing `web_cache/` is refreshed and retained for inspection.

Use `./serve-web.sh` for a local check. Launch a sortie, move, enter F6, switch people with the arrow keys, zoom and return. Verify sound after the first click and try the large battle. The Node check covers startup failures, sample order, buffer growth and recovery. A browser with WebGL 2 and hardware acceleration is needed to check rendering and frame timing. See `sync-site.sh` for the separate website sync and changelog steps.

## What's simulated

- **Newtonian flight.** There is no drag or speed limit. Ships rotate with a limited angular rate and brake by flipping and burning. The Epstein drive plume scales with throttle.
- **Crew and g-forces.** Crew sit at stations: captain, pilot, tactical, engineers and damage control. Sustained high g raises stress, which leads to blackout and then injury. Juice raises g tolerance but builds toxicity. When crew are wounded or killed, others take over their stations after a delay.
- **Component damage.** Railgun slugs, PDC rounds and torpedo blasts go through armor, where incidence angle matters. They then pass through modules and crew, with spall.
- **No hull hit points.** Ships fight on as long as their components and crew do. Damaged drives, reactors, thrusters, sensors, magazines and weapons degrade the ship. Engineers repair modules in the field, but only partly and some far better than others: PDCs and thrusters come back quickly, reactors and drives only to half output, and magazines not at all. Each further loss halves what can be recovered, and a module shot to pieces is wrecked for good.
- **Structural integrity.** Hull structure is tracked apart from component function: a slug through a drive nacelle can wreck the drive without tearing the nacelle loose. Ships are built from sections (bow, midbody, engineering, drive pods, sponsons) held together at joints whose strength comes from how broad the contact between the two is and how heavily the class is built. Torpedo blasts wrench joints hardest; enough railgun or PDC fire through one also breaks it, though no single slug cuts a ship in two. When a joint fails, everything cut off from the reactor tears away as wreckage, along with its modules, crew, guns, tubes and drive nozzles. What is left fights on with what it still has: a Leonidas can lose a drive nacelle to a pair of torpedoes, while a Donnager's pods, built deep into its hub, take dozens. Damage control can brace a weakened joint, but only slowly and never back to full strength. Sections still joined together tumble as a single piece. A reactor breach or magazine cook-off wrecks nearby equipment and stresses the joints around the failed compartment. Damage falls off with distance and a partly spent magazine does less harm. A destroyed ship powers down and drifts with every section its surviving joints still hold.
- **Disabled and destroyed ships.** A ship is put out of action when its crew is down, its reactor is lost with no way to restart it, or no weapon it has works or could be repaired. It is destroyed outright only when its reactor loses containment or a torpedo magazine cooks off with a big enough load.
- **Weapons:**
  - Keel-mounted and turreted railguns.
  - PDCs that engage torpedoes first and ships second. Against a hull, a ship's mounts rake one weak point together: the most valuable component or crew they can still punch through to (magazines first, then weapons, drive and CIC). They move on once it is knocked out.
  - Torpedoes with 40 g drives, terminal jinking and proximity fuses.
  - ECM: a ship's jamming can break an incoming torpedo's lock, leaving it coasting for a few seconds before it reacquires. Strength depends on the class, the sensor array, the tactical station and reactor power. Seekers burn through inside 1.5 km.
- **Fleet AI** runs at two levels:
  - The fleet commander picks a focus-fire target and runs approach/engage phases. Escorts screen the flagship, strike craft make flanking runs and crippled ships withdraw.
  - It plans time-on-target torpedo salvos sized to saturate the target's PDCs. Once its magazines run dry it closes to knife-fight range, and once both fleets are dry it closes inside PDC range so the point-defense guns rake the enemy hull as well.
  - Each ship flies its order with a flip-and-burn autopilot and runs its own gunnery.
- **War Thunder-style readouts.** Hit reports, a damage schematic of the target with its structural joints, an x-ray view (Tab) and crew status.

## Inspecting ships

In the ship selection menu, drag to orbit, scroll to zoom and double-click to reset. Press **C** or click **Cutaway** to inspect a longitudinal section. Drag to pan, scroll to zoom and hover over an exposed module for its name, section and dimensions. Press **C** again to return to the exterior.

The cutaway uses the same hull, machinery and crew station locations as combat. Decks are stacked along the thrust axis. In battle, **Tab** shows crew movement, section pressure and the breach each repair team is heading toward.

Press **F6** in combat to follow a crew member on the current ship. Use **← / →** to change people, the wheel to zoom from the whole ship down to the helmet, and the mouse to orbit. **F6** returns to the exterior. The battle continues while you watch. In multiplayer the crew camera follows your own ship.

The cutaway brings the occupied aisle forward to the open face so people remain visible. Station crews work from crash couches. Unrestrained crew use lift shafts and connecting sections to reach damaged systems. A large opening in a pressurized deck can sweep people nearby into space. Suits retain their oxygen and damage state as they drift. The camera can follow them for up to two minutes.

## Controls

| Key | Action |
| --- | --- |
| Mouse | Aim (the ship rotates to follow) |
| W / S | Main drive burn / flip-and-burn to kill relative velocity |
| A D R F | RCS translate |
| Q / E | Roll |
| 1–4 / Shift / Ctrl | Choose a g-limit preset / raise the limit / lower it |
| 5 / N | Toggle cruise / toggle evasive movement |
| X | Cancel cruise and evasive movement and select the 1 g preset. Release W to stop a manual burn. |
| LMB / RMB | Fire railgun, plus PDCs in Manual mode / zoom |
| Space / G / K | Launch one torpedo / launch the selected salvo / change salvo size |
| T / Y / MMB | Cycle target / nearest enemy / target under crosshair |
| V | Cycle Net, Free Fire, Defense and Manual modes |
| J / B | Toggle Juice / brace the crew |
| F4 | Open the multiplayer command roster |
| F6 / ← / → | Crew camera / previous crew member / next crew member |
| F7 | Toggle the HUD while observing. Pause, crew, help and tactical views remain available. |
| Tab / M / C | X-ray / tactical map / free look |
| P / O | Fleet autopilot / observer camera |
| F1 / Esc / F11 | Help / release the pointer or pause / fullscreen |

In a crowded battle, the radar can switch between 12, 24, 36 and 60 km. The caption shows the current radius. Colored ticks on the rim indicate the direction of ships beyond the displayed range. In pilot view with more than 20 ships, the HUD tries to label your target first. It then alternates between nearby contacts from each fleet where there is room.

Press **M** to open the tactical map. The side panels list allied orders and visible contacts. Each shows up to ten ships, starting with the viewed ship or selected target. The numbers above each list show how many ships are displayed. The central plot still shows all detected ships.

Settings in the main and pause menus control volume, mouse sensitivity, invert-Y and fullscreen. The game saves preferences to `user://settings.cfg`. On the Web, choose fullscreen again each session. Automated tests ignore saved preferences.

## Automated testing

After importing the project, check HUD message wrapping, alert priorities and radar range changes. Run the same command without `--headless` to check clickable controls and hit areas.

```sh
godot --headless --fixed-fps 60 -s tools/check_hud.gd -- --autotest --seed=3 --ship=corvette --seconds=7
```

Check fleet geometry, cutaways, impact resolution and joint failures with

```sh
godot --headless --fixed-fps 60 -s tools/check_hulls.gd -- --autotest --seed=3 --ship=corvette
```

Check the first visible frame of a breakup, staggered mesh uploads and successive breaks on a moving Corvette. This test needs a renderer. Repeat it with `--fixed-fps 120` to cover frames between physics ticks.

```sh
godot --audio-driver Dummy --fixed-fps 60 -s tools/check_breakup_view.gd -- --autotest --seed=3 --player-manual --ship=corvette
```

Run a headless battle with the AI flying the player ship using

```sh
godot --headless --path . --fixed-fps 60 -- --autotest --ship=donnager --seconds=900
```

Options after `--`:

| Option | Effect |
| --- | --- |
| `--ship=<id>` | Player ship. Examples include `corvette`, `morrigan`, `donnager`, `munroe`, `truman` and `magnetar`. |
| `--seconds=N` | Game time to run. |
| `--bench-fleet` | With `--autotest`, report wall-clock FPS, slow frames and GPU timing after 90 warmup frames. |
| `--bench-frames=<path.csv>` | With `--bench-fleet`, write simulation time, frame intervals and GPU times after the run. |
| `--player-manual` | Uses a scripted input sequence instead of the AI. |
| `--shots=<dir> --shot-times=a,b,c` | Saves screenshots at those times. Needs a display. |
| `--shot-views=xray,tactical,help,pause,settings,side,side_r` | Also captures each of these at every shot time: the HUD overlays, the pause and settings menus, and `side` / `side_r`, three-quarter camera orbits onto either flank. With `--menu-shot`, `controls` and `settings` open those menu panels and `cutaway` captures the ship interior. |
| `--fuzz` | Injects random player input (every action, plus mouse motion and pauses) as a robustness test. |
| `--seed=N` | Seeds the RNG. With `--fixed-fps 60`, headless runs are reproducible, which makes A/B checks possible. Runs with a display draw effects from the same RNG, so they diverge from headless runs on the same seed. |
| `--kill-player=T` | Destroys the player's ship at time T, to check the spectator camera and end-of-battle flow. |
| `--restarts=N` | Runs N more battles back to back, going through the menu each time. Checks scene teardown and reload. |
| `--menu-shot` | Run with `--shots=<dir>` to capture the main menu. Omit `--autotest`, which starts a battle immediately. |
| `--observer --cinematic` | Follow the battle automatically with the HUD hidden. Press F7 to bring it back. |

The automated run prints the battle log, then a status line every 10 s: fleet state, object counts and per-stage physics tick timings. Per-ship stats come at the end. A 30-minute watchdog stops runs that hang.

## Measuring 100v100

See the [4K fleet measurements, browser checks and visual review](docs/performance.md) for results and limitations.

Run a 72-second battle through the close pass, with the director camera and HUD.

```sh
./run.sh --disable-vsync --fixed-fps 60 --resolution 3840x2160 -- --autotest --bench-fleet --observer --squadrons=20 --factions=OUTER,SOL --templates=0,0 --seed=3 --seconds=72
```

For a release measurement, replace `./run.sh` with the exported game. Check the first `FLEET` line for 200 ships, 3840×2160 actual output and 1.0 render scale. The window manager may choose a smaller size. Each numbered line covers a ten-second interval starting at that simulation time, shortened at the beginning and end of the run. Durations are in milliseconds. `over_budget` is the percentage of intervals longer than 1/60 second. FPS uses frames divided by elapsed wall time. The fixed step makes each frame simulate one tick even if the machine falls behind. Omit `--fixed-fps 60` to check real-time pacing. Record screenshots separately since they stall rendering.

Add `--bench-frames=run.csv` after `--` to save timings. To compare the close pass over the same 40 seconds of two runs, use

```sh
python3 tools/report_fleet.py before.csv after.csv --start 30 --end 70 --bucket 10
```

Intervals include the start time and exclude the end time. Use `--pool` to combine repeated runs of the same build and settings.

Append `--slowest 1 --slowest 10` to find the lowest one- and ten-second FPS in each capture. These windows use wall time and can straddle bucket boundaries. The offset starts at the beginning of the selected sample. The tool counts frames that finish inside each complete window, including the right boundary. It never joins two captures to form a window.

## Fleet demo

To watch 50 ships on each side with sound, run

```sh
./run.sh -- --battle --observer --cinematic --squadrons=10 --factions=OUTER,SOL --templates=0,0
```

## Earth imagery

The orbital renderer uses NASA Earth Observatory's [Blue Marble Next Generation, August 2004, with topography](https://science.nasa.gov/earth/earth-observatory/blue-marble-next-generation/base-topography/) for land and ocean. The global cloud composite and nighttime lights come from [The Blue Marble (2002)](https://science.nasa.gov/earth/earth-observatory/the-blue-marble-true-color-global-imagery-at-1km-resolution/). Imagery by Reto Stöckli and Robert Simmon, NASA Goddard Space Flight Center, with MODIS, USGS and Defense Meteorological Satellite Program data. The game renders atmospheric scattering, cloud shadows and ocean reflections over these historical composites.

On desktop, two cloud layers use an 8192 × 4096 snapshot from [Matt Eason’s Live Cloud Maps](https://github.com/matteason/live-cloud-maps), downloaded on 11 December 2026. **Contains modified EUMETSAT data.** The renderer blends into NASA’s global cloud composite near the poles. The Web version uses the smaller NASA map throughout. All maps ship with the game and require no live network connection.

The helmet mix uses [recorded mask breathing by xTokioBeatlex](https://freesound.org/people/xTokioBeatlex/sounds/571004/) under CC0. [Editing notes](assets/suit/README.md) describe the four takes.
