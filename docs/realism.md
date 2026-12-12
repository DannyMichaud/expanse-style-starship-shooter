# Realism review

Fleet build `105ffd2` · F6 camera update `a9d2846` · Original `26be944` · 11 December 2026

**8.15/10 average, with 3 of 17 aspects at 8.5 or above.** The target is **8.5 in each aspect**, including both sound scores. The previous build `360c197` averaged 8.03 and passed the same three categories covering Earth, damage and sound perspective. Small score changes reflect judgment about the new footage. They are too small to establish a change in perceived realism on their own.

The most visible gains are the corvette’s layered armor, the exposed pipework at a break and the crew member’s departure from the ship. The remaining work is most apparent in front-lit hulls, close hand movements and the repetition of mechanical sounds across tasks.

## How to read the scores

These are subjective developer ratings from stills, motion and stereo recordings. At 6, the simulation is visible or audible at normal viewing distances. At 8, a favorable shot can pass for live action. At 8.5, that impression should survive ordinary changes in angle, speed and lighting. At 9.5 it should also hold up in an unedited close-up. Sound needs to work in isolation and in a busy battle. The style scores judge how well the original designs and sounds fit a grounded space drama. Exact correspondence to a particular production remains unverified.

| Aspect | /10 | Current result and remaining limits |
| --- | ---: | --- |
| Fleet silhouettes | 8.0 | Different drive layouts and the Pulsar’s swept rails make the classes easier to identify. The Morrigan and heavy frigate still look alike from astern. |
| Magnetar | 8.1 | The folded shell catches narrow bands of color around the glazed deck. The bow still has intersecting ribbons and boxy fittings stand out against the curved shell. |
| Armor depth and surface finish | 8.2 | The corvette’s curved jackets and sockets stand proud of the armor. Metal, enamel and ceramic respond differently to the sun. Up close, the same wear repeats around many seams. |
| Earth and orbital light | 8.5 | The illuminated limb and thinning clouds convey scale through the roll. Night terrain has little relief and the weather is static. |
| Hull lighting and exposure | 8.0 | Shadowed joints stay dark between plates as the hull rolls. Shadows cast across the corvette still show steps, particularly in the impact close-up. |
| Main drive and maneuvering jets | 8.0 | The oblique exhaust has moving knots behind a bright throat. The axial view shows concentric polygons and a straight blue flare. Capital ships have very similar plumes on each engine. |
| Impacts and venting | 8.0 | A close hit exposes folded metal and a channel for escaping gas. The four newest supported holes on an intact ship have modeled depth. Older hits, corners and fragments use a surface effect. |
| Local damage and joint response | 8.5 | Nearby joints and components take damage together. A zero-health wreck stays connected wherever the joints hold. Collision volumes and joint locations remain simplified. |
| Fracture, debris and wreckage | 8.2 | The torn compartment exposes service channels, crushed tanks, pipe connections and loose lines. The hot rim runs too evenly around parts of the cut and larger fragments stay rigid. |
| Interiors and deck layout | 8.0 | The tester has a fixed mount, piston and dial. Engineering and operations have distinct fittings. Empty floor space around equipment and the repeating storage bays stand out in wide shots. |
| Suits, equipment and helmets | 8.0 | The visor reflects the room, and the webbing and stitched suit panels show wear. Fingers still look parallel and the boot and wrist joints have a hard segmented outline. |
| Crew movement and contact | 8.2 | The technician looks down and bears on the piston with both hands. The shoulders follow the stride. Ankle movement and contact with another crew member still look stiff. |
| Decompression and free drift | 8.3 | The escaping crew member reaches, tucks and counters the spin. The tool and wires stay visible as the opening recedes. Some side exits still switch straight to the exterior view. |
| Camera and focus | 8.1 | The F6 lens lags behind the launch and leaves room ahead of the suit. A brief dissolve is visible against the rail. The staged tasks repeat the same frontal approach. |
| Visual style consistency | 7.8 | The cockpit fittings and suit hardware share a convincing scale. Exterior lettering looks freshly overlaid in places where the adjacent armor looks worn. |
| SFX perspective and dynamics | 8.5 | Breathing recedes in the wide cabin. At the breach the machinery falls away and the heartbeat stays close. Machinery changes little with viewing angle. Exterior sound is cinematic. |
| SFX timbre and dramatic style | 8.1 | The tester draws have distinct attacks, with separate cuff and buckle contacts. The longer task reel still reveals repeated breaths and similar metallic clicks. |

Two independent AI reviewers scored selected captures without seeing earlier ratings. Their results appear below. They were stricter on the surface finish, character movement and the sound of the tools. Neither reviewer saw an entire play session or compared the recordings with production footage.

## Evidence

The eight original menu and battle frames in the local review package were saved before the first graphics changes. Matched views also use a clean rebuild of `26be944650b8d4aa0ddc8c64fa6947875d3cc4aa`, the parent of the first graphics commit. The fleet, component, deck, task and sound captures use a clean export of `105ffd2`. The crew and breach movie and its stills use `a9d2846`. Only the F6 transition and its test changed between those builds. The package contains 24 paired views and eight untouched first-session frames. The SHA-256 checksums of those originals and the earlier audio clip were checked after the refresh. No still has been retouched.

- The ship views use Godot 4.7.2 Forward+, 1600 × 900, 60 fixed frames per second, seed 3, hidden HUD and the same ship-relative camera on both builds. The orbit uses a 35° field of view. The damage views use 34° and a scripted hit at frame 48. The contact point moves with the revised hull. The separation sequence forces one joint to fail at frame 100. The diagnostic core view hides the detached piece. Two additional 1280 × 720 inspection views on the corvette force one joint at frame 44 to expose the torn rooms.
- The menu uses the game’s 1920 × 1080 preview. The 50v50 comparison shows frame 97 from each automatic observer. Both versions start with the same seed and fleets. The observer selects its own angle. The 46-second movie records the automated camera and game mix with the HUD hidden.
- F6 did not exist in the original build. Its 30 fps movie stages the viewpoint, a crew task and a breach eight seconds in. The tester moves a 25 mm piston and the dial follows that stroke. The dial is a visual cue, independent of simulated pressure. The simulation drives the release and drift. Seven inspection stills use a separate camera to show the fittings. The 30-second task recording stages six jobs on the same deck to compare the hand poses and contact sounds. The helper holds a loose collar at the second suit’s sleeve for sizing. The recording does not show the collar attached.
- The stereo comparison follows the same timing for thrust, two hits, a leak and a break. At 2.6 seconds the revised clip switches to the inside of the suit. The separate mixer recording exercises three impact locations, a footfall, the tester, pressure loss, suit isolation, separation, both ratchet strokes, the roller and a slate tap. In the sustained effect, correlation at a 20 ms lag dropped from 0.786 to 0.018 in an isolated test. This measures the old periodic buzz, independent of perceived sound quality.

The sound combines synthesis with [recorded hull contacts, tools and machinery](../assets/hull/README.md) and [mask breathing](../assets/suit/README.md). [Orbital imagery credits](../README.md) cover the desktop and Web maps. Contains modified EUMETSAT data.

### Independent viewing notes

The exterior review covered 21 stills from the fleet build. The second reviewer examined the cabin and breach recording, nine stills and the 30-second task sequence. That reviewer listened to a mono downmix, checked stereo levels and revisited the exit frame by frame after the camera fix.

| Exterior stills | /10 | Crew and sound | /10 |
| --- | ---: | --- | ---: |
| Fleet silhouettes | 7.6 | Interior | 7.0 |
| Magnetar | 7.3 | Suits | 7.4 |
| Armor depth | 7.1 | Movement | 6.7 |
| Armor surface | 6.2 | Ejection | 7.8 |
| Earth | 8.1 | Camera | 7.4 |
| Lighting | 6.7 | SFX perspective | 8.0 |
| Main exhaust | 6.8 | SFX timbre | 6.7 |
| Impacts | 6.9 | | |
| Fracture | 7.0 | | |
| Wreckage | 6.8 | | |

The exterior reviewer identified repeating wear and lettering that looks sharper than the underlying paint, stepped cast shadows and unusually clean equipment at a break. The crew reviewer saw a single-frame jump behind the exiting suit at 8.4 seconds. The revised view aligns both live cameras and blends the images for 206 ms on a front-facing close exit. The reviewer confirmed that the jump was gone but could still see a rail through the wall for a few frames. In the task sequence, the patient moves little and the breathing cadence and metallic sounds recur.

## Checks

The hull suite covers 20 classes. It checks local damage to modules and joints, transmission across connected sections, ejection and the survival of intact joints at zero health. A queued failure that separates with a compartment can produce one visual flash on that piece. It cannot damage the remaining ship or trigger another break.

- In a 70-second headless 50v50 run, the simulation recorded 440 hits on wreckage. This count varies between battles. A local host and client agreed on the surviving sections, one separated group, 11 remaining crew and one person overboard. Both reported the same section mask (119) and the same initial velocity for the piece to the precision logged. The earlier mixed-version and late-join tests passed.
- The 17 conventional hulls now total 462,736 triangles. The corvette went from 23,330 to 27,618. The Magnetar has 147,140 visual triangles, eight surfaces and 10,192 collision triangles. All 20 classes retained their armor and collision checksums and structural layouts. The fracture sweep covered 152 joint sides and 126 masks.
- Each intact hull uses a visibility map computed from six views of its geometry. The maps total about 9.7 MiB. They darken recesses without adding geometry. After separation the renderer drops this shading so missing sections cannot continue to shade the ship. Desktop rendering now uses 4× MSAA. Web and mobile retain 2×. Rebuild maps after changing the hulls with `godot -s tools/bake_hull_visibility.gd` on a machine with a Vulkan rendering device. For one class, append `-- corvette`.
- The hull suite verifies each map and the shading of exposed edges. It checks that both sides of a convex edge receive highlights and the diagonal splitting a flat panel does not. Director checks cover close holds, switching between two ships, reset and manual follow during a nearby loss. A separate 46-second camera test caught and eliminated a seven-frame cut between groups. A fresh destruction event can still interrupt a hold.
- The breach test checks the four most recent supported openings, replacement of old marks, immediate transfer to a fragment and cleanup. The visual openings do not change the collision mesh. An isolated 200-mark stress test averaged 23 microseconds per mark after warmup.
- A development sweep sampled 26,442 frames at 24, 30, 60 and 144 Hz. The glove grips and connections to the tester stayed within 0.001 mm. A separate sweep covered 42,000 poses across eight spin vectors and 7,224 transition samples. The initial 410 ms of the pose matched the prior release. These measurements check alignment. They do not measure perceived effort.
- The torn cabin wall grew from 4,066 to 8,090 triangles. It uses one surface shared between openings. The median CPU cost to build it the first time rose from 3.63 to 6.84 ms. The F6 regression checks that the deck camera stays live with a matched field of view and a detailed suit during the transition, then closes the view while its lights are active.
- The vent test filled the pool with 48 openings and 1,344 packets. It checked pressure loss, continued drift after sealing, transfer to the separated section, eventual decay and reset. The equipment test switched from a flight deck to a reactor section and back.
- In an earlier test, sending the release pose and time reduced the host/client fragment position difference from 78.16 m to 2.1 mm at 3.9 seconds in a free drift test. A run with 130 ms delay, 41 ms jitter and 4% packet loss measured 1.2 mm. These are individual samples. Visible flashes can still differ by a physics tick and later collision impulses are not replicated.
- Projection tests cover 2,880 combinations of class, roll and viewing geometry. In two earlier 50v50 camera runs the projected hull bounds exceeded the frame in 854 of 2,031 samples before the camera change and 0 of 2,013 after it. Median occupancy after the change was 78.5% of the limiting screen dimension. These measurements exclude wide shots and destruction holds. The subjects differed between runs.
- Forward+ and OpenGL both rendered the crew and separation sequences. A camera stress test closed F6 17 times per renderer and cycled through five crew members without orphan nodes. A separate regression test closes the view during the lit handoff and waits five frames for cleanup on each renderer. It caught a renderer crash in development. The view now hides both lights before removing their mask from the departing suit. The 225-frame stereo mixer test checked sample format, peaks, routing, distinct takes, compartment reflections, chest expansion on intake, relaxation on exhale and isolation after ejection.

The clean editor import for `105ffd2` succeeded. An earlier import for `360c197` aborted on exit after reporting completion. An immediate repeat and a second fresh import with separate user and cache directories succeeded. All 46 imported files matched byte for byte.

### Frame timing

The fleet timings for `105ffd2` exclude the F6 camera update. The timing runs used a GeForce RTX 4080 under Xvfb, Forward+ at 1600 × 900, two Magnetars and a 50v50 battle. Each run measures 1,458 frame intervals after 90 warmup frames. The spectator HUD and occasional screenshot readbacks are included.

| Build | Median | 95th percentile | 99th percentile |
| --- | ---: | ---: | ---: |
| Earlier review `531bfcb` | 24.4 ms | 29.5 ms | 38.9 ms |
| `c31c179` | 31.2 ms | 53.0 ms | 77.9 ms |
| `6ed7088` | 34.7 ms | 60.9 ms | 100.9 ms |
| `c12d2c6` | 31.1 ms | 38.2 ms | 52.4 ms |
| `4ddfddf` | 40.0 ms | 70.9 ms | 97.4 ms |
| `360c197` | 27.2 ms | 32.6 ms | 42.8 ms |
| `105ffd2` | 26.9 ms | 47.7 ms | 74.3 ms |

These are individual runs on a shared workstation. The latest 1600 × 900 median changed little, but the 95th percentile rose from 32.6 to 47.7 ms and the 99th rose from 42.8 to 74.3 ms. These captures do not isolate the cost of the new shading or 4× MSAA. Fixed-step recordings hide frame time spikes.

The separate virtual display disconnected after both benchmarks, just as the movie recorder started. Godot crashed during shutdown. The movie was recorded again on the display used by the other capture jobs.

The two measurements below ran consecutively after the other captures finished. Both rendered at 1600 × 900 and saved 12 full-size screenshots. Frames 97, 186 and 280 matched byte for byte. The battles diverged later. The smaller window is a diagnostic for virtual display overhead. It does not represent normal play or change the game's settings.

| Window on Xvfb | Median frame | 95th percentile | 99th percentile | Median viewport GPU time |
| --- | ---: | ---: | ---: | ---: |
| 1600 × 900 | 26.89 ms | 47.71 ms | 74.25 ms | 1.88 ms |
| 400 × 225 | 14.64 ms | 22.26 ms | 32.64 ms | 1.69 ms |

The new tester assembly adds 2,744 triangles in three cached meshes. The equipment and storage remain restricted to the active cabin. The aisle clearance is unchanged.

An isolated comparison built and merged both sides of a break. With the new tank and service details, median CPU time for the Donnager rose from 1,073 to 1,130 ms. For the corvette it moved from 371 to 370 ms. This includes work spread across worker threads. First-time uploads can still stall a frame.

Run these checks from the project root after importing the project. Movie capture, the visual tests and the benchmark need a display.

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
