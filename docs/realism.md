# Realism review

Game build `0cb52b0` · Original `26be944` · 11 December 2026

**8.23/10 average, with 3 of 17 aspects at 8.5 or above.** The target is **8.5 for every aspect**, including both sound scores. Earth, damage response and sound perspective meet that mark in the developer review. Independent reviewers were stricter, particularly on armor finish, character movement and equipment sound.

The previous review averaged 8.15 with the same three aspects at target. The small difference in average is within the uncertainty of a subjective review. The clearest improvements are easier to see and hear in individual shots. Look for the split metal around the corvette impact, the helper’s arm crossing the chest at 28 seconds in the task film and the change in room sound when the cabin opens at eight seconds in the breach film.

## How to read the scores

These are subjective developer ratings from stills, motion and stereo recordings. At 6, the simulation is visible or audible at normal viewing distances. At 8, a favorable shot can pass for live action. At 8.5, that impression should survive ordinary changes in angle, speed and lighting. At 9.5 it should also hold up in an unedited close-up. Sound needs to work in isolation and in a busy battle. The style scores judge how well the original designs and sounds fit a grounded space drama. Exact correspondence to a particular production remains unverified.

| Aspect | /10 | Current result and remaining limits |
| --- | ---: | --- |
| Fleet silhouettes | 8.0 | The swept rails on the Pulsar and the wide drive clusters on the light cruiser read clearly. The Morrigan and heavy frigate are still hard to distinguish from astern. |
| Magnetar | 8.1 | Light separates the folded shell from the inset deck. Rectangular fittings and breaks in the luminous lines still interrupt the curves around the bow. |
| Armor depth and surface finish | 8.2 | The corvette’s bow access panels, sockets and handles have visible depth. Wear now follows the plate boundaries through painted markings. Fine mottling still repeats and the fasteners look too clean. |
| Earth and orbital light | 8.5 | The atmospheric rim, cloud bands and dusk gradient hold up through the roll. The nearest cloud layer looks flat and the weather is static. |
| Hull lighting and exposure | 8.2 | Finer shadows ground the new fittings. Ten running lights sit on the fin tips of three classes. Some diagonal shadows still step across the armor, and exhaust casts little light back onto the stern. |
| Main drive and maneuvering jets | 8.1 | The individual drives vary in brightness and the axial glare falls off sooner. Looking straight up the bell still reveals radial streaks and a polygonal rim. |
| Impacts and venting | 8.3 | A close hit reveals split layers, darkened folds and fine cracks as the heat fades. Gas can look like long strips. Corners, fragments and older marks use surface effects. |
| Local damage and joint response | 8.5 | Failed components can damage nearby joints and other components. Zero health alone leaves intact joints connected. Collision volumes and joint locations remain simplified. |
| Fracture, debris and wreckage | 8.4 | Bent pipes, discolored tanks and localized heat give the torn rooms more depth. Thin scraps still dominate the break at a distance. Large fragments move as rigid bodies. |
| Interiors and deck layout | 8.1 | The pilot couch has a visible base, isolation pads, calf supports and woven restraints. The surrounding lockers repeat and the deck fittings have uniformly clean edges. |
| Suits, equipment and helmets | 8.1 | Each helmet keeps its own wear pattern as the camera moves. Visor reflections and stitched panels read well. The gloved fingers still curl in parallel. |
| Crew movement and contact | 8.2 | The helper turns to the patient and rolls the wrist while checking the collar. Both hands stay on the tool. The walk is stiff, and a patient under pressure shows little weight shift. |
| Decompression and free drift | 8.3 | The escaping crew member reaches, tucks and counters the spin while the tool and cables separate. Some side exits still cut directly to the exterior view. |
| Camera and focus | 8.1 | F6 follows the departing crew member into space. The brief overlap of the wall and outer hull is visible during the transition. Repeated frontal task views feel staged. |
| Visual style consistency | 8.0 | The deck fittings, suit hardware and worn hull markings share a common scale. Small fixtures look overly regular next to the curved alien shells. |
| SFX perspective and dynamics | 8.6 | Cabin machinery moves across the stereo field with the listener. At the breach, the room falls away while pulse and breathing stay close. Exterior sound remains cinematic. |
| SFX timbre and dramatic style | 8.2 | The tester ratchet and stop are distinct from the lower rumble and peel of the roller. Breath and pulse vary with effort. Repeated footfalls and a familiar underlying beat still stand out. |

Two independent AI reviewers scored selected captures without seeing earlier ratings. Their results appear below. They were stricter on the surface finish, character movement and the sound of the tools. Neither reviewer saw an entire play session or compared the recordings with production footage.

## Evidence

The eight original menu and battle frames in the local review package were saved before the first graphics changes. Matched views also use a clean rebuild of `26be944650b8d4aa0ddc8c64fa6947875d3cc4aa`, the parent of the first graphics commit. All current captures come from one clean export of `0cb52b0`. The package contains 24 paired views and eight untouched first-session frames. The SHA-256 checksums of those originals and the earlier audio clip were checked after the refresh. No still has been retouched.

- The ship views use Godot 4.7.2 Forward+, 1600 × 900, 60 fixed frames per second, seed 3, hidden HUD and the same ship-relative camera on both builds. The orbit uses a 35° field of view. The damage views use 34° and a scripted hit at frame 48. The contact point moves with the revised hull. The separation sequence forces one joint to fail at frame 100. The diagnostic core view hides the detached piece. Two additional 1280 × 720 inspection views on the corvette force one joint at frame 44 to expose the torn rooms.
- The menu uses the game’s 1920 × 1080 preview. The 50v50 comparison shows frame 97 from each automatic observer. Both versions start with the same seed and fleets. The observer selects its own angle. The 46-second movie records the automated camera and game mix with the HUD hidden.
- F6 did not exist in the original build. Its 30 fps movie stages the viewpoint, a crew task and a breach eight seconds in. The tester moves a 25 mm piston and the dial follows that stroke. The dial is a visual cue, independent of simulated pressure. The simulation drives the release and drift. Seven inspection stills use a separate camera to show the fittings. The 30-second task recording stages six jobs on the same deck to compare the hand poses and contact sounds. The helper holds a loose collar at the second suit’s sleeve for sizing. The recording does not show the collar attached.
- The stereo comparison follows the same timing for thrust, two hits, a leak and a break. At 2.6 seconds the revised clip switches to the inside of the suit. The separate mixer recording exercises three impact locations, a footfall, the tester, pressure loss, suit isolation, separation, both ratchet strokes, the roller and a slate tap. In the sustained effect, correlation at a 20 ms lag dropped from 0.786 to 0.018 in an isolated test. This measures the old periodic buzz, independent of perceived sound quality.

The sound combines synthesis with [recorded hull contacts, tools and machinery](../assets/hull/README.md) and [mask breathing](../assets/suit/README.md). [Orbital imagery credits](../README.md) cover the desktop and Web maps. Contains modified EUMETSAT data.

### Independent viewing notes

The exterior reviewer examined 21 stills from `95dbe13`. The reviewer’s observation that a red light appeared to float under a fin led to the correction on three ships. The exterior scores below predate that fix. The crew reviewer examined four stills, the cabin and breach film and six staged tasks, then revisited the final recordings. They listened to the sound in mono and checked stereo levels separately.

| Exterior stills | /10 | Crew and sound | /10 |
| --- | ---: | --- | ---: |
| Fleet silhouettes | 7.7 | Interior | 7.2 |
| Magnetar | 7.6 | Suits | 7.4 |
| Armor depth | 7.4 | Movement | 7.0 |
| Armor surface | 6.5 | Ejection | 7.8 |
| Earth | 8.2 | Camera | 7.4 |
| Lighting | 6.8 | SFX perspective | 8.1 |
| Main exhaust | 7.0 | SFX timbre | 7.4 |
| Impacts | 7.8 | | |
| Fracture | 7.5 | | |
| Wreckage | 7.4 | | |

The exterior reviewer found convincing depth in the impact close-up, along with repeating surface patterns and a ring of highlights on the torn plates. The crew reviewer caught an elbow passing through the chest at 28 seconds. After the fix, they confirmed a continuous arm silhouette on the reach and return. They could distinguish the seal roller from the tester, though loud impacts compete with it around 23–26 seconds. The cabin and hull still overlap briefly at 8.53 seconds during ejection.

## Checks

The hull suite covers 20 classes. It checks local damage to modules and joints, transmission across connected sections, ejection and the survival of intact joints at zero health. A queued failure that separates with a compartment can produce one visual flash on that piece. It cannot damage the remaining ship or trigger another break.

- In a 70-second headless 50v50 run, the simulation recorded 440 hits on wreckage. This count varies between battles. A local host and client agreed on the surviving sections, one separated group, 11 remaining crew and one person overboard. Both reported the same section mask (119) and the same initial velocity for the piece to the precision logged. The earlier mixed-version and late-join tests passed.
- The 17 conventional hulls now total 464,880 triangles. The corvette grew from 27,618 to 29,762 with 72 fittings on the tapered bow. The Magnetar has 147,140 visual triangles, eight surfaces and 10,192 collision triangles. The 20 classes retained their structural layouts, armor and collision checksums. The fracture sweep covered 152 joint sides and 126 masks. All 34,772 triangles in the revised torn tubes passed winding and area checks.
- The Donnager, Vesper and Calyx now mount their running lights at the swept tips. All ten lamp centers were within 0.004 mm of a triangle on their own section. Smaller apparent gaps on other classes, including the corvette and Helios, still warrant review.
- In an isolated test of the sunlight change, the standard deviation of a straight shadow edge from a fitted line fell from 2.67 to 0.47 pixels across 507 columns. Three samples at the far end of a 178-frame pullback matched the old lighting exactly. This test preceded the changes to the hull finish.
- At 30, 60 and 120 Hz the collar test checked a patient on either side. At full reach the supporting forearm stayed at least 279 mm forward of the chest origin. On the old pose one elbow passed 34 mm behind that origin. The new test checks both the sleeve contact and the tool grip within 1 mm. The largest measured error was 0.36 mm rounded up.
- The sound test checks for a changing pulse after pressure loss and distinct travel times for the roller and tester. In two isolated 22-second recordings with the same effort, stress and seed, heartbeat intervals went from 793–794 ms on `95dbe13` to 700–764 ms. This checks variation only. The pulse still uses one source recording.
- Each intact hull uses a visibility map computed from six views of its geometry. The maps total about 9.6 MiB. They darken recesses without adding geometry. After separation the renderer drops this shading so missing sections cannot continue to shade the ship. Desktop rendering now uses 4× MSAA. Web and mobile retain 2×. Rebuild maps after changing the hulls with `godot -s tools/bake_hull_visibility.gd` on a machine with a Vulkan rendering device. For one class, append `-- corvette`.
- The hull suite verifies each map and the shading of exposed edges. It checks that both sides of a convex edge receive highlights and the diagonal splitting a flat panel does not. Director checks cover close holds, switching between two ships, reset and manual follow during a nearby loss. A separate 46-second camera test caught and eliminated a seven-frame cut between groups. A fresh destruction event can still interrupt a hold.
- The breach test checks the four most recent supported openings, replacement of old marks, immediate transfer to a fragment and cleanup. The visual openings do not change the collision mesh. An isolated 200-mark stress test averaged 23 microseconds per mark after warmup.
- A development sweep sampled 26,442 frames at 24, 30, 60 and 144 Hz. The glove grips and connections to the tester stayed within 0.001 mm. A separate sweep covered 42,000 poses across eight spin vectors and 7,224 transition samples. The initial 410 ms of the pose matched the prior release. These measurements check alignment. They do not measure perceived effort.
- The torn cabin wall grew from 4,066 to 8,090 triangles. It uses one surface shared between openings. The median CPU cost to build it the first time rose from 3.63 to 6.84 ms. The F6 regression checks that the deck camera stays live with a matched field of view and a detailed suit during the transition, then closes the view while its lights are active.
- The vent test filled the pool with 48 openings and 1,344 packets. It checked pressure loss, continued drift after sealing, transfer to the separated section, eventual decay and reset. The equipment test switched from a flight deck to a reactor section and back.
- In an earlier test, sending the release pose and time reduced the host/client fragment position difference from 78.16 m to 2.1 mm at 3.9 seconds in a free drift test. A run with 130 ms delay, 41 ms jitter and 4% packet loss measured 1.2 mm. These are individual samples. Visible flashes can still differ by a physics tick and later collision impulses are not replicated.
- Projection tests cover 2,880 combinations of class, roll and viewing geometry. In two earlier 50v50 camera runs the projected hull bounds exceeded the frame in 854 of 2,031 samples before the camera change and 0 of 2,013 after it. Median occupancy after the change was 78.5% of the limiting screen dimension. These measurements exclude wide shots and destruction holds. The subjects differed between runs.
- Forward+ and OpenGL both rendered the crew and separation sequences. A camera stress test closed F6 17 times per renderer and cycled through five crew members without orphan nodes. A separate regression test closes the view during the lit handoff and waits five frames for cleanup on each renderer. It caught a renderer crash in development. The view now hides both lights before removing their mask from the departing suit. The 225-frame stereo mixer test checked sample format, peaks, routing, distinct takes, compartment reflections, chest expansion on intake, relaxation on exhale and isolation after ejection.

The clean editor import of `0cb52b0` and both renderer checks passed. The tests used a separate export so local work in progress on the HUD and controls did not enter the captures.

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

The latest run was slower. Median frame time rose by 5.0 ms and the 95th percentile by 11.0 ms compared with `105ffd2`. These are individual runs on a shared workstation, so the numbers do not isolate the cost of each change. The fixed-step films hide frame time spikes.

The two measurements below ran consecutively before the other capture jobs. Both rendered at 1600 × 900 and saved 12 full-size screenshots. Frames 97, 186 and 280 matched byte for byte. The smaller window is a diagnostic for virtual display overhead. It does not represent normal play or change the game’s settings.

| Window on Xvfb | Median frame | 95th percentile | 99th percentile | Median viewport GPU time |
| --- | ---: | ---: | ---: | ---: |
| 1600 × 900 | 31.91 ms | 58.74 ms | 84.00 ms | 3.25 ms |
| 400 × 225 | 18.97 ms | 27.80 ms | 40.13 ms | 2.18 ms |

The helmet finish shares meshes and textures across crew members. It adds four texture samples per close-up helmet pixel. The last sound revision added 33,078 bytes of cached mono PCM.

An isolated test built both sides of a break three times before adding the new bow fittings. With the revised tank and service details, median CPU time for the Donnager changed from 1,330 to 1,332 ms and for the corvette from 477 to 472 ms. This includes work spread across worker threads. First-time uploads can still stall a frame.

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
