# Realism review

Game revision `4ddfddf` · Original revision `26be944` · 11 December 2026

**7.88/10 average, with 3 of 17 aspects at 8.5 or above.** The current target is 8.5 in every category, including both sound scores. The previous review of `c12d2c6` reported 8.06 and four passing categories. This review includes new angles and independent assessments of the crew and damage sequences. It gives less credit for favorable stills. The change in ratings cannot isolate the effect of the code changes.

## How to read the scores

These are subjective developer ratings from stills, motion and stereo recordings. At 6, the simulation is visible or audible at normal viewing distances. At 8, a favorable shot can pass for live action. At 8.5, that impression should survive ordinary changes in angle, speed and lighting. At 9.5 it should also hold up in an unedited close-up. Sound needs to work in isolation and in a busy battle. The style scores judge how well the original designs and sounds fit a grounded space drama. Exact correspondence to a particular production remains unverified.

| Aspect | /10 | Current result and remaining limits |
| --- | ---: | --- |
| Fleet silhouettes | 8.0 | Scirocco has a raised spine and separate drive housings. The frigate and Morrigan now have tapered side galleries. Broad shoulders and chunky fittings still give the smaller ships a similar profile. |
| Magnetar | 8.0 | The fork, paired shell folds and recessed habitat decks read well in silhouette. Close side views expose overlapping tips and abrupt transitions to the human hardware. |
| Armor depth and surface finish | 7.5 | Recessed galleries and angled vanes cast shadows. The square hatch pattern is less prominent, though the plate grid and sharp corners remain visible. |
| Earth and orbital light | 8.5 | Clouds cast separate shadows. The brightest part of the limb washes out nearby stars while the night sky stays visible. The weather is a static snapshot. |
| Hull lighting and exposure | 7.5 | Reflected blue light reveals structure on the shaded side. Rear views can look flat. A glint on the Magnetar still loses detail in a small area. |
| Main drive and maneuvering jets | 7.5 | Each bell has its own pressure, cooling and core length. A single burn holds up best. Long burns still form rows of nearly parallel blue streaks on the Truman and Donnager. |
| Impacts and venting | 7.5 | The arc tapers at the edges. Folded metal and drifting gas follow a local hit, and vent pressure falls as the room empties. On an intact plate the apparent cavity still comes from a shader. |
| Local damage and joint response | 8.5 | Nearby components and connected joints absorb a local failure. Zero health can leave an intact wreck. The response uses simplified contact volumes and a finite set of joints. |
| Fracture, debris and wreckage | 7.5 | The seam cools to isolated embers. Close views reveal torn partitions, braces and pipes. In a wide shot the damage still collapses into a dense strip and the large pieces stay rigid. |
| Interiors and deck layout | 8.0 | The hatch has a glazed opening into a short passage. Operations shows live attitude and motion. The equipment switches with the compartment. The repeated bay layout is visible down a long corridor. |
| Suits, equipment and helmets | 8.0 | The glove bends around handles and the visor picks up the tester. Some fingers look tubular. The boots look heavy and the visor conceals the face. |
| Crew movement and contact | 7.5 | The lever grip follows the handle. The helper can hold a loose collar against a nearby sleeve. Shoulders show little load during hard work and the gait repeats. |
| Decompression and free drift | 8.0 | Mist, the loose tool and the crew member separate at the breach. The leading knee folds first. Forward exits can retain a view into the room for 225 ms. Side exits still cut abruptly. |
| Camera and focus | 8.0 | The lens follows the hands or helmet through the transition. Centering and changes in focus can call attention to the camera. OpenGL lacks the selective focus used on Forward+. |
| Visual style consistency | 7.5 | Matching suit and hull markings and a 2.1 m access collar give a scale cue. The softer highlights on the suit contrast with large, flat panels on the smallest ships. |
| SFX perspective and dynamics | 8.5 | The stereo mix follows bearing, range, air pressure and loss of hull contact. The external camera uses cinematic sound in vacuum. Cuts can bury quiet contacts. |
| SFX timbre and dramatic style | 8.0 | The fleet mix has distinct launch attacks and a much weaker steady buzz. Hull contacts and the pressure drop sound convincing. A repeated breathing pattern and clusters of similar sounds remain audible. |

Two independent AI reviewers assessed build `5b0c6f4` without the previous scores. The exterior reviewer gave 6.0 for jets and 7.4 for the Magnetar. The other reviewer gave 5.6 for fracture detail and 7.8 for the orbital environment, using selected frames and motion samples. Both judged the sequence more strictly than the project scorecard. The table records my assessment of the updated build after changes to panel highlights, electrical arcs, cooling, starlight, collar preparation and suit motion. These reviews cover selected scenes. No audience or production reference test has taken place.

## Evidence

The eight original menu and battle frames in the local review package were saved before the first graphics changes. Matched views also use a clean rebuild of `26be944650b8d4aa0ddc8c64fa6947875d3cc4aa`, the parent of the first graphics commit. The updated captures use a clean export of the tracked files at `4ddfddf`. The package contains 23 paired views and eight untouched first-session frames. The SHA-256 checksums of those originals and the earlier audio clip were checked after the refresh. No still has been retouched.

- The ship views use Godot 4.7.2 Forward+, 1600 × 900, 60 fixed frames per second, seed 3, hidden HUD and the same ship-relative camera on both builds. The orbit uses a 35° field of view. The damage views use 34° and a scripted hit at frame 48. The contact point moves with the revised hull. The separation sequence forces one joint to fail at frame 100. The diagnostic core view hides the detached piece. Two additional 1280 × 720 inspection views on the corvette force one joint at frame 44 to expose the torn rooms.
- The menu uses the game’s 1920 × 1080 preview. The 50v50 comparison shows frame 97 from each automatic observer. Both versions start with the same seed and fleets. The observer selects its own angle. The 46-second movie records the automated camera and game mix with the HUD hidden.
- F6 did not exist in the original build. Its 30 fps movie stages the viewpoint, a crew task and a breach eight seconds in. The simulation drives the release and drift. Seven inspection stills use a separate camera to show the fittings. The 30-second task recording stages six jobs on the same deck to compare the hand poses and contact sounds. The helper holds a loose collar at the second suit’s sleeve for sizing. The recording does not show the collar attached.
- The stereo comparison follows the same timing for thrust, two hits, a leak and a break. At 2.6 seconds the revised clip switches to the inside of the suit. The separate mixer recording exercises three impact locations, a footfall, the tester, pressure loss, suit isolation, separation, both ratchet strokes, the roller and a slate tap. In the sustained effect, correlation at a 20 ms lag dropped from 0.786 to 0.018 in an isolated test. This measures the old periodic buzz, independent of perceived sound quality.

The sound combines synthesis with [recorded hull contacts, tools and machinery](../assets/hull/README.md) and [mask breathing](../assets/suit/README.md). [Orbital imagery credits](../README.md) cover the desktop and Web maps. Contains modified EUMETSAT data.

## Checks

The hull suite covers 20 classes. It checks local damage to modules and joints, transmission across connected sections, ejection and the survival of intact joints at zero health. A queued failure that separates with a compartment can produce one visual flash on that piece. It cannot damage the remaining ship or trigger another break.

- In a 70-second headless 50v50 run, the simulation recorded 239 hits on wreckage. This count varies between battles. A local host and client agreed on the surviving sections, one separated group, 11 remaining crew and one person overboard. Both reported the same section mask (119) and the same initial velocity for the piece. The earlier mixed-version and late-join tests passed.
- Across 17 conventional hulls the mesh count changed from 453,981 to 458,448 triangles. The Magnetar rose from 128,676 to 147,898 triangles with eight surfaces. It kept the same 10,192 collision triangles and structural layout. The smaller ships’ final gallery and collar revision saved 1,679 triangles across three hulls. Checks found no change to their armor or component placement.
- In isolated tests, 116 sampled ship and fragment states and the next random draw matched after the arc and cooling changes. A separate test checked the collar grip and planted boots over 5,400 frames at 24 placements, with both hands engaged for part of each cycle. These measurements check alignment and simulation continuity. They cannot establish how much force a movement appears to carry.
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
| `4ddfddf` | 40.0 ms | 70.9 ms | 97.4 ms |

These are individual runs on a shared workstation. A separate live demo remained open during the latest runs. The full-size median rose from 31.1 to 40.0 ms. Workstation load varied, and the measurements do not isolate the cost of the added geometry. The recordings use a fixed simulation step, so smooth playback can hide frame time spikes.

The two measurements below ran consecutively with no other capture jobs. Both rendered at 1600 × 900 and saved 12 full-size screenshots. Frames 97, 186 and 280 matched byte for byte. The battles diverged later. The smaller window is a diagnostic for virtual display overhead. It does not represent normal play or change the game's settings.

| Window on Xvfb | Median frame | 95th percentile | 99th percentile | Median viewport GPU time |
| --- | ---: | ---: | ---: | ---: |
| 1600 × 900 | 39.98 ms | 70.85 ms | 97.41 ms | 3.81 ms |
| 400 × 225 | 32.28 ms | 83.93 ms | 136.61 ms | 3.38 ms |

The common cabin shell and the swappable equipment use separate surfaces. The equipment mesh is shared and built on first use. The new cable run between cabinets adds 3,096 triangles to the active deck with no new draw calls. A separate moving cable rig is only allocated during a visible launch. In an isolated test the 35 joints moved the loose ends by up to 7.6 cm while the anchored loop stayed fixed at both clamps.

An earlier single Donnager sample took about 230 ms on a desktop worker for a large fracture. Retaining its merged mesh avoids rebuilding those arrays on the main thread. Three isolated runs measured 15–17 microseconds to retrieve the two prepared meshes. First-time mesh uploads can still consume a frame. Preparing the retained section early also uses extra memory for damage that may never sever a joint. In three development samples combining the build and merge of both sides of a split, the corvette went from about 426 to 431 ms and the Donnager from 1,223 to 1,263 ms. These totals cover a different amount of work from the single fracture test.

Run from the project root after importing the project. Movie capture, the crew camera and the benchmark need a display.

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
