# Realism review

Game build `2f1ac0e` · Original `26be944` · 12 December 2026

**7.19/10 in my live-action review.** Local damage and joint response is the only one of 17 aspects I rate at least 8.5. None reaches 9.5. The independent reviewers put the exterior stills at **4.6/10** and the crew footage at **6.0/10**. They saw different subsets and did not assess the underlying damage simulation.

My previous 8.36 average was too generous. I gave too much credit to isolated favorable views and to measurements such as hand alignment. This time I gave equal attention to ordinary, unflattering shots. The Truman in direct sunlight, the Magnetar in profile and the repeated crew gestures make the gap clear. The new scores reflect a change in judgment. Subtracting them from the earlier scores would misrepresent how the build changed.

Compare the drive openings on the Magnetar, the galleries along the Pulsar and the light reflected from the corvette’s fittings. Watch the walk and lever pull with the feet in frame. In the observer recordings, listen around 30 seconds for how much of the low impact sound survives the reduction in background hiss.

## How to read the scores

These are subjective developer ratings from stills, motion and stereo recordings. At 6, the simulation is visible or audible at normal viewing distances. At 8, a favorable shot can pass for live action. At 8.5, that impression should survive ordinary changes in angle, speed and lighting. At 9.5 it should also hold up in an unedited close-up. Sound needs to work in isolation and in a busy battle. The style scores judge how well the original designs and sounds fit a grounded space drama. Exact correspondence to a particular production remains unverified.

| Aspect | /10 | Current result and remaining limits |
| --- | ---: | --- |
| Fleet silhouettes | 6.7 | The long neck of the Donnager and split bow of the Truman read from a distance. Oversized brackets and repeated vents make capital ships look like miniatures. |
| Magnetar | 6.6 | Ribs now curve into six clear drive openings. Some ribbons still have blunt ends in profile. Similar bells and a regular window strip interrupt the organic surface. |
| Armor depth and surface finish | 6.7 | Gallery recesses, access tubes and railings cast real shadows. Rolled edges catch the sun on fittings. Large pale panels and some angled surfaces look uniform or stretched. |
| Earth and orbital light | 7.8 | Earth’s limb and the shift from day to night hold up during a roll. Water and high clouds look too uniform in overhead shots. |
| Hull lighting and exposure | 7.0 | The sun and the bright side of Earth now shape the lighting independently of the camera. Dark recesses lose detail and the pale Truman can look flat in direct light. |
| Main drive and maneuvering jets | 6.3 | White centers and reflected blue light work at a distance. Neighboring plumes resemble parallel smoke trails. At close range the central glow has a circular boundary. |
| Impacts and venting | 7.3 | At a glancing angle the first impact exposes a deep lip. It can disappear at a distance. A large breach still produces a cloud that resembles rolling smoke. |
| Local damage and joint response | 8.5 | Compartment failure damages nearby equipment and weakens connected joints. Surviving joints hold at zero health. Simplified volumes and fixed connection points still limit the model. |
| Fracture, debris and wreckage | 6.9 | Folded plates, twisted ribs and exposed tanks give the interior depth. The corvette break has thin slivers and clean cut ends. Both halves remain rigid. |
| Interiors and deck layout | 7.5 | Engineering and the bridge have different equipment and layouts. The sloped desk has live attitude and velocity. The physical controls are scenery. Bays and open floor space still repeat. |
| Suits, equipment and helmets | 7.6 | Role-specific filters, lights and shoulder seals distinguish the crew. Thick fittings and opaque visors still make some close-ups look like models. |
| Crew movement and contact | 6.6 | The operator shifts weight onto each planted foot and crouches into the lever pull. The patient stays bent over and the helper sizes a loose collar at the shoulder. Some tool changes remain abrupt. |
| Decompression and free drift | 7.7 | The arm release, torn opening and first rotation connect well. The sweep over Earth and sudden change in light around 10.5 seconds distract from the drift. |
| Camera and focus | 6.9 | The camera follows the task without the old scripted pullback. Several jobs still return to a similar centered composition. The jack can obscure the operator at extreme manual angles. |
| Visual style consistency | 6.8 | The deck equipment and suited crew fit the industrial setting. The repeated fittings and soft mottling on the Magnetar are less convincing in profile. |
| SFX perspective and dynamics | 8.1 | In observer mode the stern moves through the stereo field and distant leaks recede. Pulse and breathing stay centered outside. Interior sounds still convey limited depth. |
| SFX timbre and dramatic style | 7.2 | Three short blast variants and irregular metal contacts give hits different attacks. The tool clicks and thumps repeat during long stretches. The exterior mix is cinematic. |

Two independent AI reviewers assessed selected captures without seeing previous ratings. Neither saw an entire play session or compared the recordings with production footage.

## Evidence

The eight original menu and battle frames in the local review package were saved before the first graphics changes. Matched views also use a clean rebuild of `26be944650b8d4aa0ddc8c64fa6947875d3cc4aa`, the parent of the first graphics commit. The new captures use a clean export. All 365 tracked files in the test project matched `2f1ac0e` after integration. The separate role and stern inspections used the respective component builds. Exterior frames and the breach movie preceded the final changes to the repair sheet and nearby patient. The six-task movie includes both fixes. The package contains 24 paired views and eight untouched first-session frames. The SHA-256 checksums of those originals and the earlier audio clip were checked after the refresh. No still has been retouched.

- The ship views use Godot 4.7.2 Forward+, 1600 × 900, 60 fixed frames per second, seed 3, hidden HUD and the same ship-relative camera on both builds. The orbit uses a 35° field of view. The damage views use 34° and a scripted hit at frame 48. The contact point moves with the revised hull. The separation sequence forces one joint to fail at frame 100. The diagnostic core view hides the detached piece. Two additional 1280 × 720 inspection views on the corvette force one joint at frame 44 to expose the torn rooms.
- The menu uses the game’s 1920 × 1080 preview. The 50v50 comparison shows frame 97 from each automatic observer. Both versions start with the same seed and fleets. The observer selects its own angle. The 46-second movie records the automated camera and game mix with the HUD hidden.
- F6 did not exist in the original build. Its 30 fps movie stages the viewpoint, a crew task and a breach eight seconds in. The tester moves a 25 mm piston and the dial follows that stroke. The dial is a visual cue, independent of simulated pressure. The simulation drives the release and drift. Seven inspection stills use a separate camera to show the fittings. The 30-second task recording stages six jobs on the same deck. It sets the camera once and lets the F6 camera frame each job. The separate full-body test moves the camera around the jack. The helper holds a loose collar at the second suit’s sleeve for sizing. The recording does not show the collar attached.
- The stereo comparison follows the same timing for thrust, two hits, a leak and a break. At 2.6 seconds the revised clip switches to the inside of the suit. The separate mixer recording exercises three impact locations, a footfall, the tester, pressure loss, suit isolation, separation, both ratchet strokes, the roller and a slate tap. In the sustained effect, correlation at a 20 ms lag dropped from 0.786 to 0.018 in an isolated test. This measures the old periodic buzz, independent of perceived sound quality.

The sound combines synthesis with [recorded hull contacts, tools and machinery](../assets/hull/README.md) and [mask breathing](../assets/suit/README.md). [Orbital imagery credits](../README.md) cover the desktop and Web maps. Contains modified EUMETSAT data.

### Independent viewing notes

The exterior reviewer examined full-size views and scored them as stills. Their strongest view was the lit cavity on the Donnager at 6.3. The weakest was the sunlit Truman at 3.4. The crew reviewer examined the motion, listened to mono downmixes and measured the stereo channels. These observations came before the two fixes below.

| Exterior stills | /10 | Crew and sound | /10 |
| --- | ---: | --- | ---: |
| Hull shape | 5.8 | Crew tasks | 4.0 |
| Scale | 3.8 | Interiors | 6.5 |
| Magnetar | 4.1 | Suits | 7.0 |
| Materials and depth | 4.2 | Movement | 5.0 |
| Lighting | 5.2 | Ejection | 7.0 |
| Drive effects | 4.0 | Camera | 5.5 |
| Earth | 6.2 | SFX perspective | 7.5 |
| Impact and fracture | 5.5 | SFX timbre | 6.0 |
| Debris | 4.0 | | |

The task script moved the patient to another deck between frames 156 and 157. The new script keeps the patient in place throughout. F6 now keeps a nearby incapacitated crew member in the detailed suit between jobs. I checked the transition in the new recording. The other defect was visible in frames 543–551. Moving the backing 4 mm below the sheet eliminated the flicker in all nine frames. A contact test failed on the old geometry and passed on the new one. These frame numbers refer to the raw 30 fps recording. The distributed clip skips the first 0.18 seconds. There is no post-fix independent score.

## Checks

The hull suite covers 20 classes. It checks local damage to modules and joints, transmission across connected sections, ejection and the survival of intact joints at zero health. A queued failure that separates with a compartment can produce one visual flash on that piece. It cannot damage the remaining ship or trigger another break.

- In a 70-second headless 50v50 run, the simulation recorded 507 hits on wreckage. This count varies between battles. A local host and client agreed on the surviving sections, one separated group, 11 remaining crew and one person overboard. Both reported section mask 119 and fragment velocity (9.25946, 4.406401, 705.9227) m/s to the precision logged. The earlier mixed-version and late-join tests passed.
- The 17 conventional hulls total 498,537 triangles, up from 493,661. The Donnager grew from 67,477 to 72,353 and the Pulsar from 27,560 to 29,310. The Magnetar grew from 179,380 to 197,080 visual triangles with eight surfaces and the same 10,192 collision triangles. A geometry sweep checked 176,380 triangles in its curved shell for invalid or reversed faces. The 20 classes retained their structural layouts, armor and collision geometry.
- The drive test exercises four bells at high and low thrust, idle and return from distance. Each bell’s share of light follows its opening area. The renderer selects complete groups within a ten-light budget. The shader samples five depths through a jet. An eight-frame side view of the escaping gas showed less alignment of image gradients along one axis, with the median falling from 0.486 to 0.309.

- All 21,600 sampled sightlines into the six drives were clear after moving the solid caps out of the openings. The Magnetar flank test sampled both light channels at 316 one-meter intervals from four directions per side. Occluded samples fell from 1,138 of 2,528 to zero. The test ignores intersections within 24 cm of the centerline. It cannot rule out broken highlights from other angles.
- The Pulsar shadow test sampled 500 columns of the same upper plate at 1600 × 900. With both variants using the revised lighting and high filter quality, the standard deviation from a fitted line fell from 0.77 to 0.31 pixels after switching from contact hardening to fixed filtering. A green-channel threshold of 32 out of 255 was used. Thresholds of 28 and 36 gave the same direction of improvement.
- A development sweep checked 1,943,594 triangles across 152 joint sides. It found no nonfinite vertices or reversed faces and flagged 1,571 very small or degenerate triangles. The temperature and tear geometry changes leave simulated break points unchanged.
- During the lever pull, peak wrist deflection fell from 67.2° to 25.2°. At 2.8 g, vertical chest travel increased from 101 to 170 mm. The boot and collar tests cover 30, 60 and 120 Hz at two loads for walking and both sides for patient contact. Maximum support-foot drift was 0.005 mm. The largest collar contact error was 0.642 mm. A separate mirrored check of the glove against a switch reduced maximum penetration from about 6 to 0.13 mm.
- At 33 ms after the staged release, the largest wrist-to-handle error fell from 72.5 to 4.6 mm. At 67 ms the fingers were extended and the nearest grip center was 63.3 mm away. Both ends of the tester stroke were sampled. A separate check moves the operator sideways while the jack and cassette retract and checks that the mounts stay within 1 mm of their deck positions.
- The mixer checks boot takes, pulse after pressure loss, glove contact and tool timing. The four pulse pairs measured 221, 195, 239 and 202 ms between peaks, replacing a fixed 218 ms. The three glove drags reached half their energy after 74, 115 and 153 ms. A held contact triggers one drag.
- In the preceding build, at frame 279 of the staged breach sequence the isolated suit covered 28,440 pixels, up from 18,174. Median brightness in those pixels rose from 16 to 104 on an 8-bit scale. This comparison uses pixels with alpha above 240 and includes the change in camera angle. It measures visibility at one instant.

- Each intact hull uses a visibility map computed from six views of its geometry. The maps total about 9.7 MiB. They darken recesses without adding geometry. After separation the renderer drops this shading so missing sections cannot continue to shade the ship. Desktop rendering now uses 4× MSAA. Web and mobile retain 2×. Rebuild maps after changing the hulls with `godot -s tools/bake_hull_visibility.gd` on a machine with a Vulkan rendering device. For one class, append `-- corvette`.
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
| `2f1ac0e` | 30.2 ms | 36.5 ms | 51.5 ms |

The latest full-window median corresponds to about 33 frames per second. The total includes simulation, draw submission, presentation, scheduling and readbacks. The longer tail is visible in real time. Fixed-step recordings hide stalls. The runs share a workstation with other activity, so single runs cannot isolate the cost of each change.

Both runs below use `2f1ac0e`, render the same 1600 × 900 viewport and save 12 full-size screenshots. The smaller window tests virtual display overhead. Frames 97, 186 and 280 matched byte for byte between runs. The small window result does not predict native full-screen performance.

| Window on Xvfb | Median frame | 95th percentile | 99th percentile | Median viewport GPU time |
| --- | ---: | ---: | ---: | ---: |
| 1600 × 900 | 30.19 ms | 36.47 ms | 51.48 ms | 3.86 ms |
| 400 × 225 | 8.55 ms | 17.57 ms | 26.12 ms | 1.73 ms |

The extra blast takes use 104,912 bytes of cached mono PCM. Preparing the two blast families took a median 75.3 ms, up from 40.3 ms in seven trials. In two renders of the same 674 events, observer audio above 2 kHz averaged −40.2 and −58.4 dBFS during seconds 30–39. The band below 150 Hz stayed at −30.2 dBFS. Both mixes peaked at −3.4 dBFS. This comparison controls the events and camera positions. Individual takes can vary.

Across five alternating trials, median CPU time to generate both sides of a break rose by about 7.5% on the corvette and 3.4% on the Donnager. Generation runs on worker threads. Uploading a new mesh can still stall a frame.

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
