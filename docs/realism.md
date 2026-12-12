# Realism review

Game build `f42cb4a` · Original `26be944` · 12 December 2026 · Pass 21

**8.35/10 overall, up from 8.30.** Three of 17 categories reached the 8.5 working target in my review. Directional venting joined local damage and decompression. None reached 9.5. The largest gaps are scale in fleet shots, weight transfer in the walk and repetition in the sound.

Start with Crucible in orbit and switch to Anvil’s windows. Compare the shadow under each frame with the surrounding paint. In the crew film, follow the hands and the loose tool at 7.8–8.5 seconds. In the crossing impacts comparison, listen for the change in direction after 8.08 seconds.

## How to read the scores

These are subjective developer ratings from stills, motion and audio evidence. For pass 21 I listened to excerpts of the stereo comparisons and examined the measured loudness and repetition. At 6, the simulation is visible or audible at normal viewing distances. At 8, a favorable shot can pass for live action. At 8.5, that impression should survive ordinary changes in angle, speed and lighting. At 9.5 it should also hold up in an unedited close-up. Sound needs to work in isolation and in a busy battle. The style scores judge how well the original designs and sounds fit a grounded space drama. Exact correspondence to a particular production remains unverified.

| Aspect | /10 | Current result and remaining limits |
| --- | ---: | --- |
| Fleet silhouettes | 8.2 | Crucible’s crossbeams meet the hull, and Anvil and Borealis have distinct service decks. Similar rectangular profiles and repeated fittings still make some ships look small. |
| Magnetar | 8.3 | Separate folds and irregular mineral layers hold up well in grazing light. The violet trail slips across the lower jaw around 5.5 seconds in the fleet film. |
| Armor depth and surface finish | 8.4 | Recessed machinery and the shadows beneath raised fittings give the plating depth. Some lit windows look suspended when the darker backing disappears at a distance. |
| Earth and orbital light | 8.3 | The new tracking shots hold Earth behind the ships. The atmospheric rim reads well, but similar cloud ripples repeat across large areas. |
| Hull lighting and exposure | 8.4 | Small steps now cast directional shadows onto the hull. At 36–38 seconds the near ship loses detail against black space. |
| Main drive and maneuvering jets | 8.2 | The exhaust narrows and cools at different rates along each plume. Several drives still fade together and leave straight white streaks. |
| Impacts and venting | 8.5 | Hot fragments travel out of the opening as the vapor dissipates. In the Helios test, the steel around the brightest flash looks unusually clean. |
| Local damage and joint response | 8.5 | Damage reaches nearby components and connected joints. Intact joints hold at zero health. The simulation still uses predefined seams and simplified compartment volumes. |
| Fracture, debris and wreckage | 8.4 | Exposed decks and torn steel remain visible as sections drift apart. The small bright chips still look similar in size and thickness. |
| Interiors and deck layout | 8.4 | Labels match the hatches, the brace opens in stages and seal tracks stay on the work. The pressurized cabin stays enclosed on a wide orbit. Regular wall bays and open floors look staged. |
| Suits, equipment and helmets | 8.4 | Gaze and blinking follow the head turn, and the shoulder moves under the harness. Portraits still show glossy eyes, and gloves flex little at the fingers. |
| Crew movement and contact | 8.2 | The glove settles on the strap during long walks and the body carries weight through a stop. The torso stays too upright, and the knees cross during a tight reversal. |
| Decompression and free drift | 8.5 | The tool separates before the arms settle. A folded opening matches on both sides of the wall. Its outline repeats, and Earth sweeps past quickly late in the tumble. |
| Camera and focus | 8.4 | Slower turns keep both hands in frame. The exterior camera tracks along the hull. The crew camera still returns to similar frontal views. |
| Visual style consistency | 8.2 | The revised service decks and less symmetrical camera angles help distinguish the fleets. Faces and orderly interiors remain less convincing than the strongest hull shots. |
| SFX perspective and dynamics | 8.4 | Crossing impacts are easier to place. Breathing takes over when a crew member leaves the ship. Dense volleys still compress the sense of distance. |
| SFX timbre and dramatic style | 8.2 | The mechanical return is shorter and the paired pulse less uniform. Individual strikes and the pitch of the exhale are still recognizable across repeated cues. |

## Evidence

The eight first-session menu and battle frames were saved before any graphics changes. The 42 paired views use that original menu or a clean rebuild of `26be944650b8d4aa0ddc8c64fa6947875d3cc4aa`, the parent of the first graphics commit. Four new pairs show Anvil and Crucible in orbit and at close range. I checked all 219 tracked files of the rebuilt game against the original commit. The archived first-session frames, existing baseline pairs and original stereo clip passed their SHA-256 checks. The screenshots are unretouched. Each of the two new original-build runs reported six leaked ObjectDB instances on shutdown after saving the frames.

All 379 tracked files in the test copy matched `f42cb4a` before the scorecard update. Eight unrelated local edits to controls, communications, the HUD and the menu stayed outside the build. Only the original-build pairs and the eight first-session screenshots represent the game before this project began. Crew views have no original counterpart. The individual comparisons are labeled by pass.

- Godot 4.7.2 Forward+ rendered ship views at 1600 × 900, 60 fixed frames per second and seed 3. The HUD was hidden. Both builds used the same ship-relative orbit with a 35° field of view. The stern inspection holds the Truman at full indicated thrust. The damage sequence used 34° and a scripted impact at frame 48. The contact position follows the hull. One joint was forced to fail at frame 100. The core inspection hides the separated piece. The 1280 × 720 corvette close-ups force one joint at frame 44.
- The menu uses the game’s 1920 × 1080 preview. The 50v50 comparison shows frame 97 with identical starting fleets and seed. The automatic observer chooses its own view. The 45.9-second movie records the game camera and stereo mix with the HUD hidden.
- The 50v50 recording logs Zenobia’s forward section separating at 29.3 s, Truman’s third and fourth drive pods at 38.7 s and its second at 39.3 s, and Okonkwo’s prow at 40.7 s. Some failures happen outside the frame. In the five new split clips, pass 20 is on the left and pass 21 on the right. The camera comparison covers 8.7–16.0 s. The Helios comparison stages the same impact on both sides.
- The original game had no F6 view. The crew films stage the tasks and viewpoint. They omit the first six setup frames at 30 fps. In the release film the camera switches from the captain to a member of the repair crew and a breach at about 7.8 seconds sends that person overboard. Release, debris and drift are simulated. The six-task film holds a patient in the bay to compare hand placement during different jobs. The movement clip uses a scripted approach. The two cabin-edge images show the same diagnostic view during this pass, before and after extending the floor and pressure wall.
- The four pass 21 WAVs play pass 20 first. The new takes start at 8.08 s for crossing impacts, 9.88 s for eight discharges, 21.83 s for suit breathing, and 6.03 and 19.11 s for two fleet excerpts. Both fleet replays used the same 674 sound requests. The movie uses a live mix. The archive also retains earlier stereo comparisons and their listening notes.
- The pass 17 stereo comparisons use the same 674 event requests for the fleet and a separate set of six events per sound family at 360 m. Both mixes are matched to −22 LUFS for each pair. The newer fleet takes start at 6.03 and 19.11 seconds. For metal impacts, pressure bursts and discharges, listen at 7.36, 22.35 and 37.34 seconds. The archive includes the mixing notes.
- Pass 16 fleet comparisons play the old and revised takes at −22 LUFS. In the first pair the revised mix starts at 6.03 seconds. The second pair starts at 12.33 seconds with its revised take at 19.11. The separate range and vacuum comparison uses −24.4 LUFS and switches takes at 21.83 seconds. See the included audio notes for the event sequence.
- The earlier formation, breakup, impact, joint and crew comparisons retain their pass 18 labels. In those clips the earlier view is on the left.
- Two stereo comparisons at −22 LUFS play pass 14 followed by pass 15. The mechanic’s second take starts at 20.08 seconds. The suit’s second take starts at 21.83 seconds. In the workshop, listen for the ratchet to approach four seconds into each take and recede at 14.6 seconds. The suit sample holds effort steady in vacuum. Each take has the same gain adjustment throughout, apart from short edge fades.
- Older recordings retain their pass numbers. The flyby, drive range and 100-ship comparisons pair passes 13 and 14. The smaller flyby starts at zero and the larger one at 12 seconds. The original-build comparison follows the same drive, two hits, leak and break. The newer take moves inside the suit at 2.6 seconds.

The sound combines synthesis with [recorded hull contacts, tools and machinery](../assets/hull/README.md) and [mask breathing](../assets/suit/README.md). [Orbital imagery credits](../README.md) cover the desktop and Web maps. Contains modified EUMETSAT data.

### Independent viewing notes

Independent AI reviews averaged **8.10 for nine exterior categories**, **7.98 for six crew and camera categories** and **7.80 for stereo sound**. The reviewers assessed work outside their own implementation areas and used different categories from the main scorecard. They sampled the footage, diagnostic frames and stereo comparisons before the final cabin, stern and window fixes. These ratings retain their original observations.

The exterior review highlighted the passing ships at 13.5 and 42.7 seconds and the new venting at 1.7–2.4 seconds in the Helios comparison. The crew review singled out the release at 7.8–8.5 seconds. A wide inspection frame also revealed a black gap at the end of the deck. That finding led to the wall extension and a regression test on the actual mesh. The recurring sound of metal and several identical returns remain audible in the discharge comparison.

| Exterior | /10 | Crew and sound | /10 |
| --- | ---: | --- | ---: |
| Hull shape | 8.3 | Crew tasks | 8.1 |
| Scale | 7.7 | Interiors | 7.7 |
| Magnetar | 8.2 | Suits | 8.2 |
| Materials and depth | 7.9 | Movement | 7.6 |
| Lighting | 8.1 | Ejection | 8.3 |
| Drive effects | 8.0 | Camera | 8.0 |
| Earth | 8.3 | SFX perspective | 8.1 |
| Impact and fracture | 8.4 | SFX timbre | 7.5 |
| Debris | 8.0 | | |

## Checks

The hull suite covers 20 classes. It checks local damage to modules and joints, transmission across connected sections, ejection and the survival of intact joints at zero health. A queued failure that separates with a compartment can produce one visual flash on that piece. It cannot damage the remaining ship or trigger another break.

- The five classes with window frames over reserved lettering areas had 21 intersections in total. The new placement rule reserves each full word for paint. A separate scan of 271 longitudinal window runs and cap faces found zero intersections after the fix. I checked the window rims against the word bounds, repeated the sightline tests for both flanks and rendered the corrected markings. The earlier Munroe fails the new test on both sides. The side-window test excludes sloping bow strips and transverse bridge glass.
- Across 20 classes, structural layout, armor, collision shapes, equipment and crew stations matched pass 20. All 60 visual outlets on Anvil, Crucible and Borealis matched. Six updated visibility maps matched independent bakes byte for byte. Full mesh triangle counts went from 26,701 to 26,336 on Anvil, 42,941 to 42,653 on Crucible, 86,352 to 94,710 on Borealis, 20,621 to 20,373 on Munroe, 45,188 to 45,064 on Leonidas and 320,526 to 320,374 on Magnetar. Each of the six uses eight material surfaces.
- Forward+ rendered the comparisons. OpenGL checks included Magnetar, Crucible, crew views and controlled failure. The camera test covers 20 classes, 24 rotations, three aspect ratios and four lens settings. A small step cast a measurable shadow three pixels beyond the contact edge, with 0.871 intensity on the shaded side and 0.969 on the lit side. In a 100-event stress test the effect changes preserved the simulation samples. Each burst uses 720 quads instead of 774, including 96 dust and vapor quads, down from 172.
- At 1280 × 720, a 72° lens and equivalent range by class, the distant meshes reduced the total from 1,174,116 triangles to 725,204 across 20 intact ships. An 8° lens restored every full mesh. Torn sections retain full detail.
- The 70-second headless 50v50 runs at 60 Hz and seed 3 matched between regular and wide cameras. All 310 logged events, seven periodic reports and final statistics agreed after omitting frame rate. They included 1,306 contacts with wreckage. Pass 20 logged 352 events and 675 contacts. The first difference occurred at 30.5 s. Substituting only the revised hulls, window placement and visibility maps into the previous build reproduced the new sequence and totals through 70 s. The specific contact that changed the sequence remains unknown. Compared with the earlier pass 21 window layout, the first event difference occurs at 59.0 s. That trial had 327 events and 1,350 contacts. The 45.9 s movie retained all 104 events across the window correction.
- In two local multiplayer runs, the server and client agreed on the 12 crew profiles before the breach, the 11 aboard and the one overboard afterward. A joint held at 99.9% damage. After it failed, both peers agreed on one detached piece and its initial velocity, a disabled drive and intact remote sensors. Late joiners were outside the test.
- One instrumented 100-ship recording on the unmodified pass 20 control `c913c8d` crashed during AI work on the first tick. Ten repeated startup checks and a full recording succeeded afterward. No cause or fix has been established. The instrumented camera runs agreed with each other but produced a different event sequence from the ordinary movie recording, beginning at 4.9 s versus 6.2 s. Comparisons here use the same recording method on both sides.
- At 30, 60 and 120 Hz, measured peak boot speed in the reversal fell from 7.48 to 6.11 m/s, glove speed from 7.21 to 5.62 m/s and helmet speed from 8.37 to 6.93 rad/s. The hand held the harness for 383–483 ms. A sudden sideways departure from the lever can still pull the trailing elbow quickly. The gaze checks covered 10,800 samples and 20 poses on each renderer. In 582 work frames both glove centers stayed visible. Peak camera turn rate fell from 56.9°/s to 23.8°/s. The cabin boundary test failed before the wall fix and passed afterward on both renderers. All 3,861 sampled vertices on the torn lip matched inside and out. All 74 sampled release positions matched the previous motion.
- Godot audio checks passed headless and at movie frame 225. The median difference between left and right attack levels for 15 crossing impacts grew from 1.37 to 4.34 dB RMS. Across four discharges the 115–490 Hz tail fell 3.6 dB. Pulse correlation fell from 0.80 to 0.59, and 360 beat pairs passed the spacing check. All 17 breath transitions matched. The pool remains at 20 voices with 5,440,494 bytes of PCM. The first fleet pair measured −22.5 LUFS, the other eight excerpts −22.0 LUFS. All measured at or below −2.0 dBTP.

### Frame timing

The timing runs used a GeForce RTX 4080 under Xvfb, Forward+ at 1600 × 900, two Magnetars and a 50v50 battle. Each run measures 1,458 frame intervals after 90 warmup frames. The main history includes the spectator HUD and 12 synchronous screenshots. The shorter comparison table includes two runs without screenshots.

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
| `4883e53` | 38.3 ms | 50.1 ms | 80.6 ms |
| `42b50b4` | 27.2 ms | 36.4 ms | 51.6 ms |
| `c39c3e6` | 30.6 ms | 41.8 ms | 56.1 ms |
| `d9bf0a9` | 38.6 ms | 49.6 ms | 120.9 ms |
| `d9bf0a9` repeat | 45.8 ms | 58.0 ms | 82.2 ms |
| `35d2f48` | 36.5 ms | 47.5 ms | 74.7 ms |
| `7847e41` | 46.3 ms | 72.4 ms | 114.2 ms |
| `c06865c` | 27.0 ms | 41.2 ms | 104.5 ms |
| `c76e37d` | 43.0 ms | 55.7 ms | 90.3 ms |
| `b55f518` | 29.8 ms | 36.8 ms | 62.6 ms |
| `f42cb4a` | 35.6 ms | 52.8 ms | 104.0 ms |

The five comparison runs used the previous build and an intermediate pass 21 build with repositioned markings on two ships and the earlier visibility maps. The final build reserves lettering space on every fabricated hull and uses new visibility maps. Its timing appears separately. With capture off, the intermediate build had a 4.05 ms lower median and a 16.58 ms higher maximum than the fresh pass 20 control. This machine was busy with other CPU work and some low-priority headless geometry checks. The wide variation between sessions makes a speedup uncertain.

| Build and window on Xvfb | Median frame | 95th percentile | 99th percentile | Median viewport GPU time |
| --- | ---: | ---: | ---: | ---: |
| Pass 20 at 1600 × 900 | 51.63 ms | 72.75 ms | 103.61 ms | 12.87 ms |
| Pass 21 trial at 1600 × 900 | 47.63 ms | 68.96 ms | 94.43 ms | 8.52 ms |
| Pass 21 trial at 400 × 225 | 23.34 ms | 38.27 ms | 67.94 ms | 6.21 ms |
| Pass 21 trial at 1600 × 900 without capture | 48.80 ms | 68.10 ms | 86.29 ms | 8.96 ms |
| Pass 20 at 1600 × 900 without capture | 52.85 ms | 72.31 ms | 90.49 ms | 13.99 ms |
| Pass 21 final at 1600 × 900 | 35.55 ms | 52.78 ms | 104.00 ms | 6.15 ms |

Both trial windows rendered at 1600 × 900. Four of 12 screenshots matched byte for byte. Between 0.56% and 2.76% of pixels differed in the other eight. All five comparison runs logged the same 37 events. The smaller window results cannot predict full-screen performance. The final build recorded the same 37 events. Its median readback took 3.44 ms and median PNG write took 121.25 ms. Frames with a screenshot took a median 158.63 ms.

An earlier control kept the pass 17 assets and skipped the distance index buffers. It used the same seed, 1,458 samples, 1600 × 900 viewport and 400 × 225 presentation with screenshots disabled. These are the four runs in order. Both control runs submitted 1,050,961 visible primitives at the median. Both runs with distance detail enabled submitted 850,357, a 19.1% reduction. The first control was much slower than the second, so these results do not establish a consistent GPU speedup.

| Distance detail | Median frame | 95th percentile | Median viewport GPU |
| --- | ---: | ---: | ---: |
| Off | 14.92 ms | 25.61 ms | 4.99 ms |
| On | 8.45 ms | 11.78 ms | 2.21 ms |
| On | 8.48 ms | 11.84 ms | 2.45 ms |
| Off | 9.68 ms | 15.81 ms | 2.34 ms |

Run these checks from the project root after importing the project. Movie capture, the visual tests and the benchmark need a display.

```sh
./tools/check_observer.sh 70
./tools/check_breach_sync.sh
godot --headless -s tools/check_crew_contact.gd
godot --headless --fixed-fps 60 -s tools/check_hulls.gd -- --autotest --seed=3 --ship=corvette
godot --headless --fixed-fps 60 -s tools/check_sfx.gd -- --autotest --seed=3 --ship=corvette
godot --audio-driver Dummy --fixed-fps 60 -s tools/check_fleet_detail.gd
godot --audio-driver Dummy --fixed-fps 60 -s tools/check_orbital_lens.gd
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
