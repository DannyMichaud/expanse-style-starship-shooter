# Realism review

Game build `6826ddb` · Original `26be944` · 12 December 2026

**7.38/10 in my live-action review, up from 7.19 in the previous pass.** Local damage and joint response is the only one of 17 aspects I rate at least 8.5. None reaches 9.5. Two independent AI reviews averaged **7.1/10 for exterior stills** and **6.9/10 for the crew clips and sound**. Each reviewer assessed a different subset. The ratings are subjective and do not establish a match to the show.

Start with the two views of the Truman. Look for the crew landings in full sun, then check whether the details still convey the size of the ship in shadow. For motion, watch the jack retract about 15.5 seconds into the six-task sequence and follow the release through the breach at eight seconds in the F6 clip. The equipment audio comparison alternates the previous and current mixes.

## How to read the scores

These are subjective developer ratings from stills, motion and stereo recordings. At 6, the simulation is visible or audible at normal viewing distances. At 8, a favorable shot can pass for live action. At 8.5, that impression should survive ordinary changes in angle, speed and lighting. At 9.5 it should also hold up in an unedited close-up. Sound needs to work in isolation and in a busy battle. The style scores judge how well the original designs and sounds fit a grounded space drama. Exact correspondence to a particular production remains unverified.

| Aspect | /10 | Current result and remaining limits |
| --- | ---: | --- |
| Fleet silhouettes | 6.9 | The split bow and stepped stern of the Truman read well at a distance. Oversized brackets, similar vent sizes and repeated modules weaken the sense of a capital ship’s scale. |
| Magnetar | 7.0 | The flank plates taper into the jaw. The recessed galleries and swept fins hold up better in profile. Smooth highlights, hard shoulder seams and small gray fittings still stand out. |
| Armor depth and surface finish | 7.0 | Doors, landings, shades and stepped linings cast real shadows. Dark seams and cooler weathered stock break up the pale hull. Wide panels still show stretched grain and regular spacing. |
| Earth and orbital light | 7.8 | The limb and twilight transition hold up during a roll. The overhead view has soft cloud detail and even ocean color. |
| Hull lighting and exposure | 7.1 | Blue reflected light separates some dark panels. Direct sunlight still flattens the Truman and the Donnager loses detail on its unlit side. |
| Main drive and maneuvering jets | 6.9 | The bell linings catch light through narrower, distinct exhaust streams. The large arrays still show similar waves and regular circular highlights. |
| Impacts and venting | 7.3 | Punctures leave a rim and local venting. Distant marks are hard to follow. Some spark bursts repeat and gas still rolls like smoke. |
| Local damage and joint response | 8.5 | Damage reaches nearby equipment and connected joints. Intact joints hold at zero health. Fixed attachment points and simplified compartment volumes limit the model. |
| Fracture, debris and wreckage | 7.3 | Curled layers, torn supports, trays and small flakes give a break more depth. Some edges end in thin triangles. The largest separated pieces stay rigid. |
| Interiors and deck layout | 7.6 | Equipment, open floor gratings and recessed fittings distinguish engineering from the bridge. Repeated wall bays, even lighting and nonfunctional controls limit close inspections. |
| Suits, equipment and helmets | 7.6 | Role filters, seams, buckles and the deploying cuff read well at working distance. Repeated folds and rigid finger joints show in close-ups. |
| Crew movement and contact | 6.9 | The patient bends at the hips under contact. The jack retracts in stages and the handle folds clear of the glove. The transition is fast, and operators return to a familiar idle pose. |
| Decompression and free drift | 7.8 | Debris and pressure loss connect the room and the drift. The view changes quickly at the opening. The body settles into a fairly rigid tumble and the shadow transition is abrupt. |
| Camera and focus | 7.2 | The camera keeps the patient nearby between tasks and slows the turn over Earth. Centering and heavy blur still make some angles look staged. |
| Visual style consistency | 7.0 | The work bays, layered fittings and crew gear suit a grounded industrial setting. Similar proportions across ship sizes and the even satin finish on the Magnetar are less convincing. |
| SFX perspective and dynamics | 8.1 | Suit isolation and the change to breathing and heartbeat carry the breach. Two early reflections follow the cabin view and pressure. The fixed delays give a limited sense of room size. |
| SFX timbre and dramatic style | 7.4 | The loaded ratchet, adhesive peel and pressure tester sound more distinct. Repeated breath samples and a lack of soft fabric movement remain audible. Exterior battle sound is cinematic. |

## Evidence

The eight first-session menu and battle frames were saved before any graphics changes. The 28 paired views use that original menu or a clean rebuild of `26be944650b8d4aa0ddc8c64fa6947875d3cc4aa`, the parent of the first graphics commit. Four additional angles come from the same original orbit captures. Their first frames and the camera script matched the archived ones byte for byte. The first-session frames, existing baseline pairs and original stereo clip passed their SHA-256 checks. The captures are unretouched.

All 365 tracked project files in the final test export matched `6826ddb`. Local work in progress on the HUD, controls and communications stayed outside this build. The original F6 role comparison and the observer audio pair in the gallery are labeled with their earlier versions. The six-task and full-body recordings include the final brace fix. The fleet film and timing tests use the final game build. Some exterior and cabin stills were taken during integration before the last changes to ribbon placement and the jack.

- Godot 4.7.2 Forward+ rendered ship views at 1600 × 900, 60 fixed frames per second and seed 3. The HUD was hidden. Both builds used the same ship-relative orbit with a 35° field of view. The damage sequence used 34° and a scripted impact at frame 48. The contact position follows the hull. One joint was forced to fail at frame 100. The core inspection hides the separated piece. The 1280 × 720 corvette close-ups force one joint at frame 44.
- The menu uses the game’s 1920 × 1080 preview. The 50v50 comparison shows frame 97 with identical starting fleets and seed. The automatic observer chooses its own view. The 46-second movie records the game camera and stereo mix with the HUD hidden.
- The original build had no F6. The 30 fps breach clip stages a task and the initial viewpoint, then triggers a breach eight seconds in. The game simulates release and drift. The six-task movie stages one operator and one patient in the same bay, with a pause between jobs and a zoom into and out of the work. The cuff fitting shows sizing against a sleeve. The separate full-body inspection circles the lever.
- Each pair in the equipment recording plays the previous mix first. The slate starts at 0 seconds, the ratchet at 3.9, the roller at 8.7 and the pressure tester at 12.1. The original-build stereo comparison follows the same drive, two hits, leak and break. The updated version moves inside the suit at 2.6 seconds.

The sound combines synthesis with [recorded hull contacts, tools and machinery](../assets/hull/README.md) and [mask breathing](../assets/suit/README.md). [Orbital imagery credits](../README.md) cover the desktop and Web maps. Contains modified EUMETSAT data.

### Independent viewing notes

The exterior reviewer looked at full-resolution still sequences, including direct sun and deep shadow. The crew reviewer sampled frames and listened to both clips. Neither saw the previous scores or compared the game to production footage. Their numbers below precede two follow-up fixes. They observed a streak ahead of the corvette and a jack sliding through the deck. The streak now follows the displayed hull translation. The jack retracts in stages.

| Exterior stills | /10 | Crew and sound | /10 |
| --- | ---: | --- | ---: |
| Hull shape | 7.4 | Crew tasks | 6.3 |
| Scale | 6.3 | Interiors | 6.6 |
| Magnetar | 7.3 | Suits | 6.8 |
| Materials and depth | 6.5 | Movement | 5.9 |
| Lighting | 7.0 | Ejection | 7.6 |
| Drive effects | 7.1 | Camera | 6.9 |
| Earth | 8.0 | SFX perspective | 7.9 |
| Impact and fracture | 7.9 | SFX timbre | 7.0 |
| Debris | 6.8 | | |

## Checks

The hull suite covers 20 classes. It checks local damage to modules and joints, transmission across connected sections, ejection and the survival of intact joints at zero health. A queued failure that separates with a compartment can produce one visual flash on that piece. It cannot damage the remaining ship or trigger another break.

- Two 70-second headless 50v50 runs recorded 534 and 593 hits on wreckage. Counts vary between battles. All 20 structural signatures matched the previous build. A fracture sweep covered 152 joint sides and 2,040,679 faces. It found no inverted or nonfinite faces. The 1,571 near-zero-area slivers present in the previous test remain.
- One dedicated server crashed in a worker thread after connection. The dump showed the main thread waiting on a parallel physics group. It did not identify the failing script. Five successive local host and client reruns passed. A separate check after the ribbon and mesh job changes passed too. Within each successful pair, both peers agreed on one drifting person, eleven aboard, section mask 119, one separated piece and its initial velocity. The crash remains unresolved. Preallocating the mesh job dictionary addresses a separate risk of resizing while a worker writes.
- The 17 conventional hulls total 536,783 triangles, up from 498,537. The Truman has 66,468, the Donnager 75,073 and the Magnetar 213,776. The Magnetar uses eight material surfaces. Its isolated geometry checks sampled 2,528 channels and 2,970 sightlines into the windows. Fixtures, hatches, liners and the added floor detail are visual geometry. The hull tests check open drive throats, face orientation and 20 baked visibility maps.
- The corvette’s electrical ribbons previously rendered a physics tick ahead of the hull. A repeat orbit confirmed that the floating streak disappeared from the side and overhead views. The display correction accounts for translation. At high angular speeds a small offset can remain.
- The joint and breach checks covered mark replacement, release, transfer to a fragment and cleanup. Both Forward+ and OpenGL passed the visual breach and F6 checks. The cabin floor check found a maximum rise of 3.5 mm in the walking area. The floor mesh adds about 10,000 triangles in operations or 13,600 in engineering.
- Left and right approaches at 30, 60 and 120 Hz kept the patient contact gap under 0.36 mm. The operator’s helmet and both wrists stayed in frame for 576 sampled work poses. A separate 1,001-step brace test measured less than 0.001 mm of socket and grip drift. These measurements check contact, independent of how natural the performance looks.
- With identical 1280 × 720 camera input, the peak rotation during ejection fell from 104.25°/s to 38.99°/s. The updated recording leaves the rotation to F6 after release and measured 37.07°/s in the same test. The quick change in brightness is sunlight crossing the suit at the edge of the ship’s shadow.
- Both the headless sound checks and the 225-frame stereo test passed. In the staged task recording, the overlap with a launch sound at 22.74–23.12 seconds fell by 11.7 dB RMS. The roller’s share of energy below 230 Hz fell from 73% to 47%, while the 800–2400 Hz band rose from 4% to 13%. All three tester strokes reached half energy between 248 and 272 ms.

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
| `6826ddb` | 32.3 ms | 39.0 ms | 48.1 ms |

The current full-window median corresponds to about 31 frames per second. The total includes simulation, draw submission, presentation, scheduling and readbacks. Fixed-step movies hide real-time stalls. These single runs share a workstation and cannot isolate the cost of an individual effect.

Both runs below used `6826ddb`, rendered the same 1600 × 900 viewport and saved 12 full-size screenshots. Frames 97, 186 and 280 matched byte for byte. The small-window result tests virtual display overhead and cannot predict native full-screen speed.

| Window on Xvfb | Median frame | 95th percentile | 99th percentile | Median viewport GPU time |
| --- | ---: | ---: | ---: | ---: |
| 1600 × 900 | 32.32 ms | 39.02 ms | 48.08 ms | 3.33 ms |
| 400 × 225 | 9.58 ms | 14.72 ms | 21.80 ms | 1.90 ms |

In five alternating samples the median CPU time to build both torn surfaces rose 3.8% for the corvette and 4.0% for the Donnager under parallel load. Mesh generation runs on worker threads. Uploading the result can still stall a frame.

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
