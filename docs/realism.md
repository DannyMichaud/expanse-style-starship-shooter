# Realism review

Game revision `c12d2c6` · Original revision `26be944` · 11 December 2026

**8.06/10 average, with 4 of 17 aspects at 8.5 or above.** The previous build `6ed7088` averaged 7.79. The target changed from 9.5 to 8.5 after this pass. Under the previous threshold, none of the current ratings would qualify. The average is for comparison only. Every aspect must clear the threshold independently.

## How to read the scores

These are subjective developer ratings from stills, motion and stereo recordings. At 6, the simulation is visible or audible at normal viewing distances. At 8, a favorable shot can pass for live action. At 8.5, that impression should survive ordinary changes in angle, speed and lighting. At 9.5 it should also hold up in an unedited close-up. Sound needs to work in isolation and in a busy battle. The style scores judge how well the original designs and sounds fit a grounded space drama. Exact correspondence to a particular production remains unverified.

| Aspect | /10 | Current result and remaining limits |
| --- | ---: | --- |
| Fleet silhouettes | 7.5 | The capitals read well against Earth. Large rectangular fittings still dominate the outlines of several smaller ships. |
| Magnetar | 8.0 | The bridge now sits between curved shoulders. Reflections follow the swept shell smoothly. The repeating fins and a few boxy top fittings still stand out. |
| Armor depth and surface finish | 8.0 | Folded radiator blades, support collars and rounded conduit cast shadows. The plate grid is less obvious at a distance, but the close surfaces still have regular spacing and sharp corners. |
| Earth and orbital light | 8.5 | Separate cloud shadows give the planet depth. Detail softens near the limb and the weather is a static snapshot. |
| Hull lighting and exposure | 8.0 | Neighboring panels reflect color into recesses on Forward+. Narrow highlights can still clip and some shaded details disappear during a roll. |
| Main drive and maneuvering jets | 8.0 | The hot center cools into uneven, fading strands. Long burns on multi-engine ships still show nearly parallel cones. |
| Impacts and venting | 8.0 | A breach glows inside the scar. Released gas continues drifting as the ship turns. The apparent depth on intact armor still comes from a shader and a side view cannot see through it. |
| Local damage and joint response | 8.5 | Nearby components and connected joints absorb damage. A failed joint interrupts that path. Contact areas and compartment boundaries are approximations. |
| Fracture, debris and wreckage | 8.0 | Flashes and leaks follow the separated section. Detached cabins lose their residual mist over roughly four seconds. Large fragments remain rigid and later collisions can differ between peers. |
| Interiors and deck layout | 8.0 | Reactor and drive sections have pumps and heat exchangers. Other decks carry air equipment in those slots. The bays reuse a common shell and the hatches remain scenery. |
| Suits, equipment and helmets | 8.0 | The gloves operate different tools and the visor picks up the tester. The closed visor hides the face, the cabin reflection is baked and the fingers look mechanical. |
| Crew movement and contact | 8.0 | Six actions use distinct hand positions and timing. The elbows can look stiff and the triage view does not show the patient. |
| Decompression and free drift | 8.0 | Wiring flexes, the suit passes through the breach and emergency light falls away as it drifts. The background changes abruptly at the camera handoff. |
| Camera and focus | 8.5 | The tracking lens follows the visor or hands on Forward+. The fleet observer still favors a few large ships. |
| Visual style consistency | 7.5 | Material response is more consistent across viewing distances. The fittings and apparent scale still vary between ship classes and between cabin and hull. |
| SFX perspective and dynamics | 8.5 | The stereo mix follows distance, wall clearance, pressure and loss of hull contact. The exterior carries cinematic sound in vacuum. Rapid cuts can hide quiet contacts. |
| SFX timbre and dramatic style | 8.0 | Recorded machinery responds to hull size and thrust. Two distinct strokes track the ratchet. In the fleet recording, a high sweep repeats and several impacts sound almost identical. |

An independent AI review of selected frames gave the Magnetar, suits and ejection 8.0, and conventional hull details and jets 7.5. It identified a grid on the Donnager and similar ends on several exhaust plumes. The final shader changes reduced both effects. The ratings above include those changes and the final engineering and emergency lighting work. Neither review was a blind audience test.

## Evidence

The eight original menu and battle frames in the local review package were saved before the first graphics changes. Matched views also use a clean rebuild of `26be944650b8d4aa0ddc8c64fa6947875d3cc4aa`, the parent of the first graphics commit. The updated captures use a clean export of the tracked files at `c12d2c6`. The package contains 18 paired views and eight untouched first-session frames. The SHA-256 checksums of those originals and the earlier audio clip were checked after the refresh. No still has been retouched.

- The ship views use Godot 4.7.2 Forward+, 1600 × 900, 60 fixed frames per second, seed 3, hidden HUD and the same ship-relative camera on both builds. The orbit uses a 35° field of view. The damage views use 34° and a scripted hit at frame 48. The contact point moves with the revised hull. The separation sequence forces one joint to fail at frame 100. The diagnostic core view hides the detached piece.
- The menu uses the game’s 1920 × 1080 preview. The 50v50 comparison shows frame 97 from each automatic observer. Both versions start with the same seed and fleets. The observer selects its own angle. The 46-second movie records the automated camera and game mix with the HUD hidden.
- F6 did not exist in the original build. Its 30 fps movie stages the viewpoint, a crew task and a breach eight seconds in. The simulation drives the release and drift. Five inspection stills use a separate camera to show the fittings. The 30-second task recording stages six jobs on the same deck to compare the hand poses and contact sounds.
- The stereo comparison follows the same timing for thrust, two hits, a leak and a break. At 2.6 seconds the revised clip switches to the inside of the suit. The separate mixer recording exercises three impact locations, a footfall, the tester, pressure loss, suit isolation, separation, both ratchet strokes, the roller and a slate tap.

The sound combines synthesis with [recorded hull contacts, tools and machinery](../assets/hull/README.md) and [mask breathing](../assets/suit/README.md). [Orbital imagery credits](../README.md) cover the desktop and Web maps. Contains modified EUMETSAT data.

## Checks

The hull suite covers 20 classes. It checks local damage to modules and joints, transmission across connected sections, ejection and the survival of intact joints at zero health. A queued failure that separates with a compartment can produce one visual flash on that piece. It cannot damage the remaining ship or trigger another break.

- In a 70-second headless 50v50 run, the simulation recorded 1,212 hits on wreckage. This count varies between battles. A local host and client agreed on the surviving sections, one separated group, 11 remaining crew and one person overboard. The earlier mixed-version and late-join tests passed.
- Matched geometry tests across 17 conventional hulls counted 453,981 triangles, down from 470,618. The Magnetar rose from 121,793 to 128,676 with 8 surfaces and 10,192 collision triangles. The hull changes preserved armor, contact boxes and structural assignments.
- The vent test filled the pool with 48 openings and 1,344 packets. It checked pressure loss, continued drift after sealing, transfer to the separated section, eventual decay and reset. The equipment test switched from a flight deck to a reactor section and back.
- In an earlier test, sending the release pose and time reduced the host/client fragment position difference from 78.16 m to 2.1 mm at 3.9 seconds in a free drift test. A run with 130 ms delay, 41 ms jitter and 4% packet loss measured 1.2 mm. These are individual samples. Visible flashes can still differ by a physics tick and later collision impulses are not replicated.
- Projection tests cover 2,880 combinations of class, roll and viewing geometry. In two 50v50 camera runs the projected hull bounds exceeded the frame in 854 of 2,031 samples before the camera change and 0 of 2,013 after it. Median occupancy after the change was 78.5% of the limiting screen dimension. These measurements exclude wide shots and destruction holds. The subjects differed between runs.
- Forward+ and OpenGL both rendered the crew and separation sequences. A camera stress test closed F6 17 times per renderer and cycled through five crew members without orphan nodes. A separate regression test closes the view during the lit handoff and waits five frames for cleanup on each renderer. It caught a renderer crash in development. The view now hides both lights before removing their mask from the departing suit. The 225-frame stereo mixer test checked sample format, peaks, routing, distinct takes, compartment reflections and isolation after ejection.

### Frame timing

The timing runs used a GeForce RTX 4080 under Xvfb, Forward+ at 1600 × 900, two Magnetars and a 50v50 battle. Each run measures 1,458 frame intervals after 90 warmup frames. The spectator HUD and occasional screenshot readbacks are included.

| Build | Median | 95th percentile | 99th percentile |
| --- | ---: | ---: | ---: |
| Earlier review `531bfcb` | 24.4 ms | 29.5 ms | 38.9 ms |
| `c31c179` | 31.2 ms | 53.0 ms | 77.9 ms |
| `6ed7088` | 34.7 ms | 60.9 ms | 100.9 ms |
| `c12d2c6` | 31.1 ms | 38.2 ms | 52.4 ms |

These are individual runs on a shared workstation. A separate live demo remained open during the latest run. The new measurement has lower frame times than `6ed7088` and higher ones than `531bfcb`. Workstation load varied. The recordings use a fixed simulation step, so smooth playback can hide frame time spikes.

The two measurements below ran consecutively with no other capture jobs. Both rendered at 1600 × 900 and saved 12 full-size screenshots. Frames 97, 186 and 280 matched byte for byte. The battles diverged later. The smaller window is a diagnostic for virtual display overhead. It does not represent normal play or change the game's settings.

| Window on Xvfb | Median frame | 95th percentile | 99th percentile | Median viewport GPU time |
| --- | ---: | ---: | ---: | ---: |
| 1600 × 900 | 31.06 ms | 38.19 ms | 52.43 ms | 2.46 ms |
| 400 × 225 | 12.31 ms | 17.53 ms | 26.81 ms | 1.88 ms |

The common cabin shell and the swappable equipment use separate surfaces. The equipment mesh is shared and built on first use. The cable rig is only allocated during a visible launch. In an isolated test the 35 joints moved the loose ends by up to 7.6 cm while the anchored loop stayed fixed at both clamps.

Building a large fracture takes about 230 ms on a desktop worker in a single Donnager sample. Retaining its merged mesh avoids rebuilding those arrays on the main thread. Three isolated runs measured 15–17 microseconds to retrieve the two prepared meshes. First-time mesh uploads can still consume a frame. Preparing the retained section early also uses extra memory for damage that may never sever a joint.

Run from the project root after importing the project. The F6 exit test and the vent checks were added after the game revision. Movie capture, the crew camera and the benchmark need a display.

```sh
godot --headless --fixed-fps 60 -s tools/check_hulls.gd -- --autotest --seed=3 --ship=corvette
godot --headless --fixed-fps 60 -s tools/check_sfx.gd -- --autotest --seed=3 --ship=corvette
godot --audio-driver Dummy --fixed-fps 30 -s tools/check_crew_view.gd -- --autotest --seed=3 --ship=corvette
godot --rendering-method gl_compatibility --audio-driver Dummy --fixed-fps 30 -s tools/check_crew_view.gd -- --autotest --seed=3 --ship=corvette
godot --fixed-fps 30 --write-movie /tmp/sfx.avi -s tools/check_sfx.gd -- --autotest --seed=3 --ship=corvette --seconds=10
godot --headless --fixed-fps 60 -- --autotest --observer --squadrons=10 --factions=OUTER,SOL --templates=0,0 --seed=3 --seconds=70
```

To reproduce the fleet measurement, choose a fresh output directory for each run. Omitting `--bench-dir` skips all screenshot readbacks.

```sh
godot --disable-vsync --audio-driver Dummy --fixed-fps 60 --resolution 1600x900 -s tools/bench_fleet.gd -- --autotest --observer --squadrons=10 --factions=OUTER,SOL --templates=0,0 --seed=3 --seconds=28 --bench-dir=/tmp/fleet-native
godot --disable-vsync --audio-driver Dummy --fixed-fps 60 --resolution 400x225 -s tools/bench_fleet.gd -- --autotest --observer --squadrons=10 --factions=OUTER,SOL --templates=0,0 --seed=3 --seconds=28 --bench-fixed-viewport --bench-dir=/tmp/fleet-present
```
