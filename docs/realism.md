# Realism review

Game build `4acd470` · Original `26be944` · 12 December 2026

**8.29/10 average, with 3 of 17 aspects at 8.5 or above.** The target is **8.5 for every aspect**, including both sound scores. Earth, damage response and sound perspective reach it in the developer review. The two independent reviews were more critical, particularly on lighting, hull finish and crew movement.

The previous pass averaged 8.23 with the same three categories at target. The small change in average is within the uncertainty of a subjective review. For more concrete differences, compare the shadow below the Pulsar’s long upper plate, watch the gloves release the tester eight seconds into the breach film and listen for the different footfalls before the crew member starts work.

## How to read the scores

These are subjective developer ratings from stills, motion and stereo recordings. At 6, the simulation is visible or audible at normal viewing distances. At 8, a favorable shot can pass for live action. At 8.5, that impression should survive ordinary changes in angle, speed and lighting. At 9.5 it should also hold up in an unedited close-up. Sound needs to work in isolation and in a busy battle. The style scores judge how well the original designs and sounds fit a grounded space drama. Exact correspondence to a particular production remains unverified.

| Aspect | /10 | Current result and remaining limits |
| --- | ---: | --- |
| Fleet silhouettes | 8.0 | The cruiser’s split drive banks and the Truman’s broad bow are distinct in profile. Several small ships share a boxy outline and similar rear fittings. |
| Magnetar | 8.2 | Overlapping ribs wrap around the jaws. The illuminated channels now follow both flanks. The mottled finish repeats and some rectangular fittings still interrupt the curves. |
| Armor depth and surface finish | 8.3 | Washers, recessed heads and access plates cast individual shadows. Broad panels on capital ships have more uniform wear and sheen than the fittings. |
| Earth and orbital light | 8.5 | The limb, dusk gradient and cloud bands hold together through the roll. Nearby clouds are soft and the weather is static. |
| Hull lighting and exposure | 8.3 | Armor lips cast cleaner shadows and the brighter sun separates angled plates. Exhaust still casts little light onto the stern, and fixed filtering loses some softness at a distance. |
| Main drive and maneuvering jets | 8.2 | The dished liner and fasteners stay visible through the glare. Radiating streaks near the core and parallel strands in the side view still look synthetic. |
| Impacts and venting | 8.3 | The impact lip has dark folds, bright exposed edges and cracks that follow the plate. The gas breaks into visible strips in profile. |
| Local damage and joint response | 8.5 | A local failure can damage neighboring equipment and weaken joints. Zero health leaves surviving joints connected. The structural model uses simplified volumes and fixed joint locations. |
| Fracture, debris and wreckage | 8.3 | Shadows and deeper recesses separate the torn decks from exposed pipes and tanks. In the oblique Donnager shot, overlapping decks still obscure the gap. Large pieces remain rigid. |
| Interiors and deck layout | 8.2 | Hoses, gauges, storage trays and labeled hatches give the technician a work site. Doors, scratches and some cabinets repeat from bay to bay. |
| Suits, equipment and helmets | 8.2 | Individual fingers curl around the tester. The visor picks up the light from the torn hull. Hard edges around the glove joints and helmet tabs remain visible at close range. |
| Crew movement and contact | 8.3 | Boots roll through the step under load. The patient shifts under the helper’s hand. The jack and cassette deploy as the operator reaches. Belt equipment can still switch abruptly between tasks. |
| Decompression and free drift | 8.4 | The fingers open as the tester spins away and the suit stays visible through the breach. The departing figure loses detail in shadow, and some exits still cut directly to the exterior. |
| Camera and focus | 8.2 | The F6 view carries the suit from cabin mist to the torn rim and open space. Repeated frontal approaches during tasks and shallow focus around the couch can make the set feel small. |
| Visual style consistency | 8.1 | The surface finish, markings and work gear share a consistent scale. Alien hulls still combine very regular metal blocks with sweeping organic curves. |
| SFX perspective and dynamics | 8.6 | Machinery moves across the cabin. The breach leaves breathing and pulse close and centered. Some distant impacts compete with tool sounds, and exterior sound remains cinematic. |
| SFX timbre and dramatic style | 8.3 | Six boot takes vary the impacts and the tester clicks follow the strokes. Repeated breath and pulse patterns remain audible. Quiet tasks need more fabric and hand contact. |

Two independent AI reviewers assessed selected captures without seeing earlier ratings. Neither saw an entire play session or compared the recordings with production footage.

## Evidence

The eight original menu and battle frames in the local review package were saved before the first graphics changes. Matched views also use a clean rebuild of `26be944650b8d4aa0ddc8c64fa6947875d3cc4aa`, the parent of the first graphics commit. The new captures use a clean export. All 365 tracked files matched `4acd470` at the end of the pass. Exterior stills were recorded separately from the final finger and equipment changes, which affect the close crew view. The package contains 24 paired views and eight untouched first-session frames. The SHA-256 checksums of those originals and the earlier audio clip were checked after the refresh. No still has been retouched.

- The ship views use Godot 4.7.2 Forward+, 1600 × 900, 60 fixed frames per second, seed 3, hidden HUD and the same ship-relative camera on both builds. The orbit uses a 35° field of view. The damage views use 34° and a scripted hit at frame 48. The contact point moves with the revised hull. The separation sequence forces one joint to fail at frame 100. The diagnostic core view hides the detached piece. Two additional 1280 × 720 inspection views on the corvette force one joint at frame 44 to expose the torn rooms.
- The menu uses the game’s 1920 × 1080 preview. The 50v50 comparison shows frame 97 from each automatic observer. Both versions start with the same seed and fleets. The observer selects its own angle. The 46-second movie records the automated camera and game mix with the HUD hidden.
- F6 did not exist in the original build. Its 30 fps movie stages the viewpoint, a crew task and a breach eight seconds in. The tester moves a 25 mm piston and the dial follows that stroke. The dial is a visual cue, independent of simulated pressure. The simulation drives the release and drift. Seven inspection stills use a separate camera to show the fittings. The 30-second task recording stages six jobs on the same deck to compare the hand poses and contact sounds. The helper holds a loose collar at the second suit’s sleeve for sizing. The recording does not show the collar attached.
- The stereo comparison follows the same timing for thrust, two hits, a leak and a break. At 2.6 seconds the revised clip switches to the inside of the suit. The separate mixer recording exercises three impact locations, a footfall, the tester, pressure loss, suit isolation, separation, both ratchet strokes, the roller and a slate tap. In the sustained effect, correlation at a 20 ms lag dropped from 0.786 to 0.018 in an isolated test. This measures the old periodic buzz, independent of perceived sound quality.

The sound combines synthesis with [recorded hull contacts, tools and machinery](../assets/hull/README.md) and [mask breathing](../assets/suit/README.md). [Orbital imagery credits](../README.md) cover the desktop and Web maps. Contains modified EUMETSAT data.

### Independent viewing notes

The exterior reviewer examined 20 stills. The crew reviewer examined the breach film, six staged tasks and three cabin stills, listened in mono and checked the stereo difference. These ratings apply to the first captures of this pass, before the final shadow, hand-release and equipment changes. The exterior reviewer scored depth and surface separately. The developer scorecard combines them.

| Exterior stills | /10 | Crew and sound | /10 |
| --- | ---: | --- | ---: |
| Fleet silhouettes | 7.4 | Interiors | 6.9 |
| Magnetar | 6.8 | Suits | 7.4 |
| Armor depth | 7.3 | Movement | 6.6 |
| Armor surface | 6.4 | Ejection | 8.1 |
| Earth | 8.0 | Camera | 7.4 |
| Lighting | 5.9 | SFX perspective | 8.1 |
| Main exhaust | 6.6 | SFX timbre | 7.1 |
| Impacts | 7.1 | | |
| Fracture | 6.2 | | |
| Wreckage | 6.9 | | |

The exterior reviewer flagged a serrated shadow and a bright mass across the Donnager fracture. The new filter smooths the shadow. The separated hull now casts shadows on the exposed decks, and the recessed rooms lose light faster with depth. The oblique view still compresses the space between the pieces. The close-up confirms separation. The crew reviewer spotted the fingers holding a grip after the tester left the hands and two work stations appearing in one frame. The updated release and moving equipment are visible at 8 seconds in the breach film and around 11 and 16 seconds in the task film.

## Checks

The hull suite covers 20 classes. It checks local damage to modules and joints, transmission across connected sections, ejection and the survival of intact joints at zero health. A queued failure that separates with a compartment can produce one visual flash on that piece. It cannot damage the remaining ship or trigger another break.

- In a 70-second headless 50v50 run, the simulation recorded 848 hits on wreckage. This count varies between battles. A local host and client agreed on the surviving sections, one separated group, 11 remaining crew and one person overboard. Both reported the same section mask (119) and the same initial velocity for the piece to the precision logged. The earlier mixed-version and late-join tests passed.
- The 17 conventional hulls total 489,756 triangles, up from 464,880. The corvette grew from 29,762 to 29,834. The Magnetar grew from 147,140 to 166,264 visual triangles, with eight surfaces and the same 10,192 collision triangles. The comparison across 20 classes found matching structural layouts, armor and collision geometry. Hull tests also check drive liner winding and clearance.
- The Magnetar flank test sampled both light channels at 316 one-meter intervals from four directions per side. Occluded samples fell from 1,138 of 2,528 to zero. The test ignores intersections within 24 cm of the centerline. It cannot rule out broken highlights from other angles.
- The Pulsar shadow test sampled 500 columns of the same upper plate at 1600 × 900. With both variants using the revised lighting and high filter quality, the standard deviation from a fitted line fell from 0.77 to 0.31 pixels after switching from contact hardening to fixed filtering. A green-channel threshold of 32 out of 255 was used. Thresholds of 28 and 36 gave the same direction of improvement.
- A development sweep checked 1,920,388 triangles across 152 joint sides. It found no nonfinite vertices or reversed faces and flagged 1,554 very small or degenerate triangles. It preceded the final adjustment to interior shading.
- The boot and collar tests cover 30, 60 and 120 Hz at two loads for walking and both sides for patient contact. Maximum support-foot drift was 0.005 mm. The largest collar contact error was 0.35 mm. A separate mirrored check of the glove against a switch reduced maximum penetration from about 6 to 0.13 mm.
- At 33 ms after the staged release, the largest wrist-to-handle error fell from 72.5 to 4.6 mm. At 67 ms the fingers were extended and the nearest grip center was 63.3 mm away. Both ends of the tester stroke were sampled. A separate check moves the operator sideways while the jack and cassette retract and checks that the mounts stay within 1 mm of their deck positions.
- The mixer exercises six boot takes, changing pulse after pressure loss and different travel times for the roller and tester. The boot takes reached half their total energy after 11–99 ms, compared with 28–29 ms previously. The pulse still uses one source recording.

- Each intact hull uses a visibility map computed from six views of its geometry. The maps total about 9.6 MiB. They darken recesses without adding geometry. After separation the renderer drops this shading so missing sections cannot continue to shade the ship. Desktop rendering now uses 4× MSAA. Web and mobile retain 2×. Rebuild maps after changing the hulls with `godot -s tools/bake_hull_visibility.gd` on a machine with a Vulkan rendering device. For one class, append `-- corvette`.
- The hull suite verifies each map and the shading of exposed edges. It checks that both sides of a convex edge receive highlights and the diagonal splitting a flat panel does not. Director checks cover close holds, switching between two ships, reset and manual follow during a nearby loss. A separate 46-second camera test caught and eliminated a seven-frame cut between groups. A fresh destruction event can still interrupt a hold.
- The breach test checks the four most recent supported openings, replacement of old marks, immediate transfer to a fragment and cleanup. The visual openings do not change the collision mesh. An isolated 200-mark stress test averaged 23 microseconds per mark after warmup.
- Before the new grip release, a development sweep sampled 26,442 frames at 24, 30, 60 and 144 Hz. The glove grips and connections to the tester stayed within 0.001 mm. A separate sweep covered 42,000 poses across eight spin vectors and 7,224 transition samples. The initial 410 ms of the pose matched the prior release. These measurements check alignment. They do not measure perceived effort.
- The torn cabin wall grew from 4,066 to 8,090 triangles. It uses one surface shared between openings. The median CPU cost to build it the first time rose from 3.63 to 6.84 ms. The F6 regression checks that the deck camera stays live with a matched field of view and a detailed suit during the transition, then closes the view while its lights are active.
- The vent test filled the pool with 48 openings and 1,344 packets. It checked pressure loss, continued drift after sealing, transfer to the separated section, eventual decay and reset. The equipment test switched from a flight deck to a reactor section and back.
- In an earlier test, sending the release pose and time reduced the host/client fragment position difference from 78.16 m to 2.1 mm at 3.9 seconds in a free drift test. A run with 130 ms delay, 41 ms jitter and 4% packet loss measured 1.2 mm. These are individual samples. Visible flashes can still differ by a physics tick and later collision impulses are not replicated.
- Projection tests cover 2,880 combinations of class, roll and viewing geometry. In two earlier 50v50 camera runs the projected hull bounds exceeded the frame in 854 of 2,031 samples before the camera change and 0 of 2,013 after it. Median occupancy after the change was 78.5% of the limiting screen dimension. These measurements exclude wide shots and destruction holds. The subjects differed between runs.
- Forward+ and OpenGL both rendered the crew and separation sequences. A camera stress test closed F6 17 times per renderer and cycled through five crew members without orphan nodes. A separate regression test closes the view during the lit handoff and waits five frames for cleanup on each renderer. It caught a renderer crash in development. The view now hides both lights before removing their mask from the departing suit. The 225-frame stereo mixer test checked sample format, peaks, routing, distinct takes, compartment reflections, chest expansion on intake, relaxation on exhale and isolation after ejection.

The clean editor import and both renderer checks passed. The tests used a separate export so local work in progress on the HUD and controls did not enter the captures.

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
| `105ffd2` | 26.9 ms | 47.7 ms | 74.3 ms |
| `0cb52b0` | 31.9 ms | 58.7 ms | 84.0 ms |
| `4acd470` | 56.3 ms | 124.8 ms | 187.5 ms |
| `4acd470` repeat | 29.4 ms | 34.1 ms | 42.1 ms |

The same build produced very different frame times. The first run began with a one-minute system load average of 26.49 on 16 logical CPUs. The repeat began at 15.94. The first run’s median viewport GPU time was 3.88 ms. The total includes simulation, draw submission, presentation, scheduling and readbacks. Changes in scene timing and other work on this computer make it difficult to attribute the difference to any one factor. The fixed-step films hide stalls.

All three runs rendered at 1600 × 900 and saved 12 full-size screenshots. The smaller window tests virtual display overhead. Frames 97 and 186 of the first two runs matched byte for byte. At frame 280, 11,171 of 1,440,000 pixels differed. The scenarios can diverge even with the same seed.

| Window on Xvfb | Median frame | 95th percentile | 99th percentile | Median viewport GPU time |
| --- | ---: | ---: | ---: | ---: |
| 1600 × 900 | 56.26 ms | 124.75 ms | 187.46 ms | 3.88 ms |
| 400 × 225 | 13.26 ms | 20.50 ms | 30.01 ms | 2.27 ms |
| 1600 × 900 repeat | 29.41 ms | 34.06 ms | 42.11 ms | 3.67 ms |

The new boot and tool recordings added 67,914 bytes of cached mono PCM. In five isolated trials, median preloading time changed from 577 to 601 ms. A cabin section including one locker grew from 49,666 to 54,910 triangles. The first build went from 62.2 to 66.3 ms in a separate test.

A development test generated both sides of a single joint failure. The median CPU cost changed from 319 to 328 ms on the corvette and from 836 to 847 ms on the Donnager. These measurements preceded the final interior shading change. Generation runs on worker threads and a first upload can still stall a frame.

Run these checks from the project root after importing the project. Movie capture, the visual tests and the benchmark need a display.

```sh
godot --headless -s tools/check_crew_contact.gd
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
