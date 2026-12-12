# Realism review

Game build `41c90b5` · Original `26be944` · 12 December 2026

**8.36/10 average, with 4 of 17 aspects at 8.5 or above.** The target is **8.5 for every aspect**, including both sound scores. Earth, local damage, free drift and sound perspective reach it in the developer review. The independent reviewers scored the same material lower. Large hull panels, uniform lighting and the sense of weight in crew movements stand out as weaknesses.

The preceding review averaged 8.29 with three categories at target. A change this small is within the uncertainty of a subjective review. The most visible differences are the curves along the Magnetar’s lower jaw, the spill of light around each drive and the sun crossing the suit as the camera follows the crew member through the breach. Listen for the glove sliding against the controls, followed by a switch to breathing and pulse at eight seconds.

## How to read the scores

These are subjective developer ratings from stills, motion and stereo recordings. At 6, the simulation is visible or audible at normal viewing distances. At 8, a favorable shot can pass for live action. At 8.5, that impression should survive ordinary changes in angle, speed and lighting. At 9.5 it should also hold up in an unedited close-up. Sound needs to work in isolation and in a busy battle. The style scores judge how well the original designs and sounds fit a grounded space drama. Exact correspondence to a particular production remains unverified.

| Aspect | /10 | Current result and remaining limits |
| --- | ---: | --- |
| Fleet silhouettes | 8.2 | The Morrigan’s fluted stern and the open rails of the heavy frigate give each a distinct profile. Repeated fittings still make differently sized ships look similar. |
| Magnetar | 8.3 | Arches wrap around the jaw and the side galleries curl along the hull. Some ridges end abruptly. The drive bells still look conventional. |
| Armor depth and surface finish | 8.4 | Panel lips, recessed heads and fasteners cast shadows. The relief follows changes in the surface angle. Wide panels and gray fittings show too little variation at capital ship scale. |
| Earth and orbital light | 8.5 | The cloud bands, limb and dusk gradient stay coherent during the roll. Nearby clouds look soft and the weather is static. |
| Hull lighting and exposure | 8.4 | Each bell lights the nearby stern as thrust changes. The fill light still flattens some of the larger faces. |
| Main drive and maneuvering jets | 8.3 | A bright core stays visible inside the blue plume from several angles. The rims look sharp and neighboring trails share a cloudy pattern. |
| Impacts and venting | 8.4 | Deep folds and exposed edges catch the light around a strike. Escaping gas loses much of its striped appearance but can still resemble rolling smoke. |
| Local damage and joint response | 8.5 | A local failure can damage nearby equipment and weaken joints. Surviving joints hold at zero health. The structural model uses simplified volumes and fixed joints. |
| Fracture, debris and wreckage | 8.3 | Recesses reveal deck edges, pipes and tanks. Viewed at an angle the decks overlap in a narrow band. Some scraps look paper thin and large pieces remain rigid. |
| Interiors and deck layout | 8.3 | Engineering has a strapped pressure vessel and lighting distinct from the flight deck. Hatch frames and cabinets still recur in the same arrangement. |
| Suits, equipment and helmets | 8.3 | Gloves, boot cleats and fabric seams hold up in the work shots. The reflective helmets hide every face and look very similar across the crew. |
| Crew movement and contact | 8.3 | Crew draw and stow the slate. Head turns and gloved fingers follow the work. Some reaches still lack weight and the sleeve patch appears abruptly. |
| Decompression and free drift | 8.5 | The tester spins away and the suit remains legible as the camera swings into sunlight. Some exits still cut directly to the exterior. |
| Camera and focus | 8.3 | The seated view keeps the visor and both grips in focus. Centered approaches and repeated camera pulls give several tasks a staged look. |
| Visual style consistency | 8.2 | Work gear and surface finishes distinguish the decks. The Magnetar’s organic curves still meet angular hardware, and some markings are hard to read along the hull. |
| SFX perspective and dynamics | 8.6 | Cabin sounds drop away at the breach. Breathing and pulse stay close and centered. Some impacts obscure the quieter tool sounds and exterior sound remains cinematic. |
| SFX timbre and dramatic style | 8.4 | Glove drags vary with contact and pulse pairs have different timing. A longer listen still reveals repeated breathing and mechanical sounds. |

Two independent AI reviewers assessed selected captures without seeing the previous ratings. Neither saw a full play session or compared the recordings with production footage.

## Evidence

The eight original menu and battle frames in the local review package were saved before the first graphics changes. Matched views also use a clean rebuild of `26be944650b8d4aa0ddc8c64fa6947875d3cc4aa`, the parent of the first graphics commit. The new captures use a clean export. All 365 tracked files matched `41c90b5` after integration. The crew recordings preceded final exterior adjustments to movable fittings and the Morrigan’s trim. The fleet movie and timings use the integrated build. The package contains 24 paired views and eight untouched first-session frames. The SHA-256 checksums of those originals and the earlier audio clip were checked after the refresh. No still has been retouched.

- The ship views use Godot 4.7.2 Forward+, 1600 × 900, 60 fixed frames per second, seed 3, hidden HUD and the same ship-relative camera on both builds. The orbit uses a 35° field of view. The damage views use 34° and a scripted hit at frame 48. The contact point moves with the revised hull. The separation sequence forces one joint to fail at frame 100. The diagnostic core view hides the detached piece. Two additional 1280 × 720 inspection views on the corvette force one joint at frame 44 to expose the torn rooms.
- The menu uses the game’s 1920 × 1080 preview. The 50v50 comparison shows frame 97 from each automatic observer. Both versions start with the same seed and fleets. The observer selects its own angle. The 46-second movie records the automated camera and game mix with the HUD hidden.
- F6 did not exist in the original build. Its 30 fps movie stages the viewpoint, a crew task and a breach eight seconds in. The tester moves a 25 mm piston and the dial follows that stroke. The dial is a visual cue, independent of simulated pressure. The simulation drives the release and drift. Seven inspection stills use a separate camera to show the fittings. The 30-second task recording stages six jobs on the same deck to compare the hand poses and contact sounds. The helper holds a loose collar at the second suit’s sleeve for sizing. The recording does not show the collar attached.
- The stereo comparison follows the same timing for thrust, two hits, a leak and a break. At 2.6 seconds the revised clip switches to the inside of the suit. The separate mixer recording exercises three impact locations, a footfall, the tester, pressure loss, suit isolation, separation, both ratchet strokes, the roller and a slate tap. In the sustained effect, correlation at a 20 ms lag dropped from 0.786 to 0.018 in an isolated test. This measures the old periodic buzz, independent of perceived sound quality.

The sound combines synthesis with [recorded hull contacts, tools and machinery](../assets/hull/README.md) and [mask breathing](../assets/suit/README.md). [Orbital imagery credits](../README.md) cover the desktop and Web maps. Contains modified EUMETSAT data.

### Independent viewing notes

The exterior reviewer examined 17 stills. Two small ship views preceded final trim adjustments. The crew reviewer examined the breach sequence, cabin details and six staged tasks. The provisional sound perspective rating uses levels and stereo separation only. The reviewer measured a drop of about 26 dB at the breach and a centered pulse. The developer sound scores also use playback. Earth and sound timbre did not receive new independent scores.

| Exterior stills | /10 | Crew and sound | /10 |
| --- | ---: | --- | ---: |
| Fleet silhouettes | 7.2 | Interiors | 7.6 |
| Magnetar | 6.9 | Suits | 7.8 |
| Armor depth | 6.8 | Movement | 6.8 |
| Armor surface | 6.2 | Ejection | 7.8 |
| Lighting | 6.5 | Camera | 7.2 |
| Main exhaust | 6.8 | SFX perspective, provisional | 8.0 |
| Impacts and venting | 7.5 | | |
| Fracture | 7.0 | | |
| Wreckage | 6.6 | | |

The exterior reviewer identified the same size of fittings across several hulls, broad blank panels and bright arcs that can appear detached from the Magnetar. The crew reviewer found the workspaces convincing but noted stiff arms and repeated blocking. The raw recording lost the figure and sound when the capture script shut down the view. The distributed movie ends at 11.43 seconds, before that shutdown.

## Checks

The hull suite covers 20 classes. It checks local damage to modules and joints, transmission across connected sections, ejection and the survival of intact joints at zero health. A queued failure that separates with a compartment can produce one visual flash on that piece. It cannot damage the remaining ship or trigger another break.

- In a 70-second headless 50v50 run, the simulation recorded 435 hits on wreckage. This count varies between battles. A local host and client agreed on the surviving sections, one separated group, 11 remaining crew and one person overboard. Both reported the same section mask (119) and the same initial velocity for the piece to the precision logged. The earlier mixed-version and late-join tests passed.
- The 17 conventional hulls total 493,661 triangles, up from 489,756. The Morrigan has 18,886 and the heavy frigate has 14,652. The Magnetar grew from 166,264 to 179,380 visual triangles with eight surfaces and the same 10,192 collision triangles. A geometry sweep checked 158,680 triangles in its curved shell for invalid or reversed faces. The 20 classes retained their structural layouts, armor and collision geometry.
- The drive test exercises four bells at high and low thrust, idle and return from distance. Each bell’s share of light follows its opening area. The renderer selects complete groups within a ten-light budget. The shader samples five depths through a jet. An eight-frame side view of the escaping gas showed less alignment of image gradients along one axis, with the median falling from 0.486 to 0.309.

- The Magnetar flank test sampled both light channels at 316 one-meter intervals from four directions per side. Occluded samples fell from 1,138 of 2,528 to zero. The test ignores intersections within 24 cm of the centerline. It cannot rule out broken highlights from other angles.
- The Pulsar shadow test sampled 500 columns of the same upper plate at 1600 × 900. With both variants using the revised lighting and high filter quality, the standard deviation from a fitted line fell from 0.77 to 0.31 pixels after switching from contact hardening to fixed filtering. A green-channel threshold of 32 out of 255 was used. Thresholds of 28 and 36 gave the same direction of improvement.
- A development sweep checked 1,920,388 triangles across 152 joint sides. It found no nonfinite vertices or reversed faces and flagged 1,554 very small or degenerate triangles. It preceded the final adjustment to interior shading.
- The boot and collar tests cover 30, 60 and 120 Hz at two loads for walking and both sides for patient contact. Maximum support-foot drift was 0.005 mm. The largest collar contact error was 0.642 mm. A separate mirrored check of the glove against a switch reduced maximum penetration from about 6 to 0.13 mm.
- At 33 ms after the staged release, the largest wrist-to-handle error fell from 72.5 to 4.6 mm. At 67 ms the fingers were extended and the nearest grip center was 63.3 mm away. Both ends of the tester stroke were sampled. A separate check moves the operator sideways while the jack and cassette retract and checks that the mounts stay within 1 mm of their deck positions.
- The mixer checks boot takes, pulse after pressure loss, glove contact and tool timing. The four pulse pairs measured 221, 195, 239 and 202 ms between peaks, replacing a fixed 218 ms. The three glove drags reached half their energy after 74, 115 and 153 ms. A held contact triggers one drag.
- At frame 279 of the staged breach sequence the isolated suit covered 28,440 pixels, up from 18,174. Median brightness in those pixels rose from 16 to 104 on an 8-bit scale. This comparison uses pixels with alpha above 240 and includes the change in camera angle. It measures visibility at one instant.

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
| `41c90b5` | 31.4 ms | 36.8 ms | 44.6 ms |

The previous build’s two runs illustrate how much timing can vary with system load. The latest full-window median corresponds to about 32 frames per second. The total includes simulation, draw submission, presentation, scheduling and readbacks. Fixed-step recordings hide stalls.

Both runs below use `41c90b5`, render the same 1600 × 900 viewport and save 12 full-size screenshots. The smaller window tests virtual display overhead. Frames 97, 186 and 280 matched byte for byte between runs. The small window result does not predict native full-screen performance.

| Window on Xvfb | Median frame | 95th percentile | 99th percentile | Median viewport GPU time |
| --- | ---: | ---: | ---: | ---: |
| 1600 × 900 | 31.40 ms | 36.81 ms | 44.60 ms | 3.68 ms |
| 400 × 225 | 8.44 ms | 17.45 ms | 25.54 ms | 1.66 ms |

The new audio uses 195,804 more bytes of cached mono PCM and took about 28 ms longer to prepare. The standing suit went from 222,244 to 216,804 triangles. A cabin with a locker and machinery grew from 66,820 to 70,388 triangles. Its first build took 72.4 ms, up from 68.2 ms. The relief map adds 5.33 MiB. In separate tests on a shared GPU, the 95th percentile rose from 1.01 to 2.07 ms for the lit cabin and from 3.34 to 3.43 ms for the vent sequence. These are individual scene measurements.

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
