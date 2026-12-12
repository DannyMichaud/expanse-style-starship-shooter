# Realism review

Game revision `360c197` · Original revision `26be944` · 11 December 2026

**8.03/10 average, with 3 of 17 aspects at 8.5 or above.** The target is 8.5 in every category, including both sound scores. The previous review of `4ddfddf` gave 7.88 and three passing categories. This pass improved the scores for surface finish, exhaust, impacts, breakup and crew movement. All five still fall short in close views.

## How to read the scores

These are subjective developer ratings from stills, motion and stereo recordings. At 6, the simulation is visible or audible at normal viewing distances. At 8, a favorable shot can pass for live action. At 8.5, that impression should survive ordinary changes in angle, speed and lighting. At 9.5 it should also hold up in an unedited close-up. Sound needs to work in isolation and in a busy battle. The style scores judge how well the original designs and sounds fit a grounded space drama. Exact correspondence to a particular production remains unverified.

| Aspect | /10 | Current result and remaining limits |
| --- | ---: | --- |
| Fleet silhouettes | 8.0 | The Pulsar’s swept lower rails distinguish its profile. The Morrigan and frigate still read as variants of the same blocky hull from several angles. |
| Magnetar | 8.0 | The side folds curve around the glazed habitat deck. The engine crown blends into the shell more cleanly. Some ribbons still intersect and the mottling repeats. |
| Armor depth and surface finish | 8.0 | Reflections now wrap around exposed plate edges without lighting the triangulation. Grilles and frames cast shadows. Large panels share too much of the same surface texture. |
| Earth and orbital light | 8.5 | Cloud shadows, the illuminated limb and star visibility hold up through the roll. Night terrain has little relief and the weather is static. |
| Hull lighting and exposure | 7.5 | Shading reaches farther into the formation and the edge highlights give the plating relief. Broadside shots still look flat in even light. |
| Main drive and maneuvering jets | 8.0 | The oblique view now has a single bright throat with moving knots behind it. The four exhausts on a capital ship can still read as parallel blue streaks. |
| Impacts and venting | 8.0 | The newest four supported breaches per intact ship expose recessed walls and folded strips. Older strikes, unsupported corners and detached pieces use simulated depth. The folds can look triangular. |
| Local damage and joint response | 8.5 | Nearby components and joints take damage. Zero health can leave a coherent wreck. Only failed joints release groups of sections. Collision volumes and joint locations remain simplified. |
| Fracture, debris and wreckage | 8.0 | A deep diagonal tear exposes buckled partitions, bent lines and crushed vessels. Hot edges cool unevenly. Tanks look faceted at close range and the large pieces remain rigid. |
| Interiors and deck layout | 8.0 | Engineering and operations have different fittings and instruments. Numbered hatches and recovery gear break up the corridor, though the storage pattern repeats every 19.2 m. |
| Suits, equipment and helmets | 8.0 | Narrower boots, finger pads, reflective visors and webbing read well. The rigid segmented cuffs and fingers are conspicuous in the sleeve repair. |
| Crew movement and contact | 8.0 | The jack draws the shoulder down. The chest and carried tester rise with the audible breath. Tool contact is strongest on the jack. The tester can still move in open space. |
| Decompression and free drift | 8.0 | Vapor, debris and the loose tool separate from the crew member. The forward exit keeps the room in view briefly. Side exits cut sooner and limbs settle into a stiff pose. |
| Camera and focus | 8.0 | The observer holds on smaller ships and can cut to recent damage. Close framing sometimes crops the tool and the camera follows the helmet too precisely through the breach. |
| Visual style consistency | 7.5 | The suit hardware, hatch fittings and hull markings convey scale. The softer suit materials and the large flat hull panels still appear to belong to different sets. |
| SFX perspective and dynamics | 8.5 | At the breach, machinery drops away while the pulse and breathing stay close. This follows a crew member’s hearing even in the wide cabin view. Exterior sound in vacuum is cinematic. |
| SFX timbre and dramatic style | 8.0 | Workload, recovery and regulator filtering vary the intake. Tool contact, tearing metal and pressure loss have distinct attacks. Exhalations and tool swishes still repeat. |

Two independent AI reviewers rated selected material without seeing the previous scores. Their assessments below are separate from my 17-category scorecard. The exterior review covered 18 stills from this pass, including intermediate test builds. The crew reviewer used motion samples, task close-ups and the stereo cabin and breach sequence. Neither review covered a complete play session or compared footage directly with production material.

## Evidence

The eight original menu and battle frames in the local review package were saved before the first graphics changes. Matched views also use a clean rebuild of `26be944650b8d4aa0ddc8c64fa6947875d3cc4aa`, the parent of the first graphics commit. The updated captures use a clean export of the tracked files at `360c197`. The package contains 24 paired views and eight untouched first-session frames. The SHA-256 checksums of those originals and the earlier audio clip were checked after the refresh. No still has been retouched.

- The ship views use Godot 4.7.2 Forward+, 1600 × 900, 60 fixed frames per second, seed 3, hidden HUD and the same ship-relative camera on both builds. The orbit uses a 35° field of view. The damage views use 34° and a scripted hit at frame 48. The contact point moves with the revised hull. The separation sequence forces one joint to fail at frame 100. The diagnostic core view hides the detached piece. Two additional 1280 × 720 inspection views on the corvette force one joint at frame 44 to expose the torn rooms.
- The menu uses the game’s 1920 × 1080 preview. The 50v50 comparison shows frame 97 from each automatic observer. Both versions start with the same seed and fleets. The observer selects its own angle. The 46-second movie records the automated camera and game mix with the HUD hidden.
- F6 did not exist in the original build. Its 30 fps movie stages the viewpoint, a crew task and a breach eight seconds in. The simulation drives the release and drift. Seven inspection stills use a separate camera to show the fittings. The 30-second task recording stages six jobs on the same deck to compare the hand poses and contact sounds. The helper holds a loose collar at the second suit’s sleeve for sizing. The recording does not show the collar attached.
- The stereo comparison follows the same timing for thrust, two hits, a leak and a break. At 2.6 seconds the revised clip switches to the inside of the suit. The separate mixer recording exercises three impact locations, a footfall, the tester, pressure loss, suit isolation, separation, both ratchet strokes, the roller and a slate tap. In the sustained effect, correlation at a 20 ms lag dropped from 0.786 to 0.018 in an isolated test. This measures the old periodic buzz, independent of perceived sound quality.

The sound combines synthesis with [recorded hull contacts, tools and machinery](../assets/hull/README.md) and [mask breathing](../assets/suit/README.md). [Orbital imagery credits](../README.md) cover the desktop and Web maps. Contains modified EUMETSAT data.

### Independent viewing notes

| Exterior stills | /10 | Crew and sound | /10 |
| --- | ---: | --- | ---: |
| Fleet silhouettes | 7.6 | Interior | 6.7 |
| Magnetar | 7.2 | Suits | 6.5 |
| Armor depth | 6.8 | Movement | 6.1 |
| Armor surface | 6.0 | Ejection | 7.3 |
| Earth | 8.1 | Camera | 7.1 |
| Lighting | 6.8 | SFX perspective | 8.0 |
| Main exhaust | 6.7 | SFX timbre | 6.8 |
| Impacts | 6.4 | | |
| Fracture | 6.8 | | |
| Wreckage | 6.1 | | |

The exterior reviewer singled out repeating mottled paint, abrupt joins between the shell folds, faceted tanks and similar exhaust streaks. The crew reviewer found the shoulders unusually level in motion and the hands too rigid in the sleeve close-up. The audible drop in cabin noise at ejection scored best in that review. Both assessments were stricter than mine.

## Checks

The hull suite covers 20 classes. It checks local damage to modules and joints, transmission across connected sections, ejection and the survival of intact joints at zero health. A queued failure that separates with a compartment can produce one visual flash on that piece. It cannot damage the remaining ship or trigger another break.

- In a 70-second headless 50v50 run, the simulation recorded 440 hits on wreckage. This count varies between battles. A local host and client agreed on the surviving sections, one separated group, 11 remaining crew and one person overboard. Both reported the same section mask (119) and the same initial velocity for the piece. The earlier mixed-version and late-join tests passed.
- The 17 conventional hulls still total 458,448 triangles. The Magnetar went from 147,898 to 147,140 visual triangles, with eight surfaces. Its 10,192 collision triangles and structural layout matched. The Pulsar gained 112 decorative pieces assigned to the bow. Its armor, collision boxes, bounds and joint data matched. A 126-mask sweep on the new fracture geometry found no nonfinite vertices.
- The hull test checks that both sides of a convex edge receive highlights and the diagonal splitting a flat panel does not. New director checks cover close holds, switching between two ships, reset and manual follow during a nearby loss. A separate 46-second camera test caught and eliminated a seven-frame cut between groups. A fresh destruction event can still interrupt a hold.
- The breach test checks the four most recent supported openings, replacement of old marks, immediate transfer to a fragment and cleanup. The visual openings do not change the collision mesh. An isolated 200-mark stress test averaged 23 microseconds per mark after warmup.
- The crew checks sampled 11,088 frames with both gloves engaged and another 21,580 frames moving between walking and working. Grip and link errors stayed below 0.001 mm. These measurements test alignment. They cannot establish how much effort a movement appears to take.
- The vent test filled the pool with 48 openings and 1,344 packets. It checked pressure loss, continued drift after sealing, transfer to the separated section, eventual decay and reset. The equipment test switched from a flight deck to a reactor section and back.
- In an earlier test, sending the release pose and time reduced the host/client fragment position difference from 78.16 m to 2.1 mm at 3.9 seconds in a free drift test. A run with 130 ms delay, 41 ms jitter and 4% packet loss measured 1.2 mm. These are individual samples. Visible flashes can still differ by a physics tick and later collision impulses are not replicated.
- Projection tests cover 2,880 combinations of class, roll and viewing geometry. In two earlier 50v50 camera runs the projected hull bounds exceeded the frame in 854 of 2,031 samples before the camera change and 0 of 2,013 after it. Median occupancy after the change was 78.5% of the limiting screen dimension. These measurements exclude wide shots and destruction holds. The subjects differed between runs.
- Forward+ and OpenGL both rendered the crew and separation sequences. A camera stress test closed F6 17 times per renderer and cycled through five crew members without orphan nodes. A separate regression test closes the view during the lit handoff and waits five frames for cleanup on each renderer. It caught a renderer crash in development. The view now hides both lights before removing their mask from the departing suit. The 225-frame stereo mixer test checked sample format, peaks, routing, distinct takes, compartment reflections, chest expansion on intake, relaxation on exhale and isolation after ejection.

The first clean editor import aborted on exit after reporting completion. An immediate repeat and a second fresh import with separate user and cache directories succeeded. All 46 imported files matched byte for byte.

### Frame timing

The timing runs used a GeForce RTX 4080 under Xvfb, Forward+ at 1600 × 900, two Magnetars and a 50v50 battle. Each run measures 1,458 frame intervals after 90 warmup frames. The spectator HUD and occasional screenshot readbacks are included.

| Build | Median | 95th percentile | 99th percentile |
| --- | ---: | ---: | ---: |
| Earlier review `531bfcb` | 24.4 ms | 29.5 ms | 38.9 ms |
| `c31c179` | 31.2 ms | 53.0 ms | 77.9 ms |
| `6ed7088` | 34.7 ms | 60.9 ms | 100.9 ms |
| `c12d2c6` | 31.1 ms | 38.2 ms | 52.4 ms |
| `4ddfddf` | 40.0 ms | 70.9 ms | 97.4 ms |
| `360c197` | 27.2 ms | 32.6 ms | 42.8 ms |

These are individual runs on a shared workstation with live demos open. The latest median fell from 40.0 to 27.2 ms. Workstation load varied, so the timing difference cannot be attributed to the renderer changes alone. Fixed-step recordings hide frame time spikes.

The two measurements below ran consecutively with no other capture jobs. Both rendered at 1600 × 900 and saved 12 full-size screenshots. Frames 97, 186 and 280 matched byte for byte. The battles diverged later. The smaller window is a diagnostic for virtual display overhead. It does not represent normal play or change the game's settings.

| Window on Xvfb | Median frame | 95th percentile | 99th percentile | Median viewport GPU time |
| --- | ---: | ---: | ---: | ---: |
| 1600 × 900 | 27.24 ms | 32.63 ms | 42.83 ms | 2.02 ms |
| 400 × 225 | 8.80 ms | 12.16 ms | 18.86 ms | 1.32 ms |

The common room and active storage use 49,666 triangles, down from 55,170, with one additional static mesh. Including the equipment, the engineering view saves 4,064 triangles. The aisle clearance is unchanged. A mechanical dial on the rack is decorative.

An isolated test built and merged both sides of a break. Median CPU time for the Donnager went from 1.52 to 1.29 seconds and the corvette from 520 to 423 ms. The Donnager’s more detailed aft section alone took 76 ms longer. These measurements include geometry preparation on workers. First-time uploads can still stall a frame.

Run from the project root after importing the project. Movie capture, the visual tests and the benchmark need a display. The breach regression was added after the recorded game build.

```sh
godot --headless --fixed-fps 60 -s tools/check_hulls.gd -- --autotest --seed=3 --ship=corvette
godot --headless --fixed-fps 60 -s tools/check_sfx.gd -- --autotest --seed=3 --ship=corvette
godot --audio-driver Dummy --fixed-fps 60 -s tools/check_breach_view.gd -- --autotest --seed=3 --ship=corvette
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
