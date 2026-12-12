# Realism review

Game build `47d6085` · Original `26be944` · 12 December 2026 · Pass 22

**8.39/10 overall, up from 8.35.** Six of 17 categories reached the 8.5 working target in my review. The biggest gains were in surface relief, the variety of debris and the way the suits react to a grip. None reached 9.5. The scale of the fleet, the way people turn and repeating sounds still give the game away.

Compare Leonidas in orbit with the close view of Munroe’s windows. In the battle film, look behind the ship at 41 seconds and watch the sections separate from 42.6 seconds. In the crew film, follow the hands and loose tool through the opening at 7.8–8.5 seconds. On headphones, compare the first and fifth strikes in each take of the close sound test.

## How to read the scores

These are subjective developer ratings from stills, motion and audio evidence. For pass 22 I listened to excerpts of the stereo comparisons and examined the measured loudness and repetition. At 6, the simulation is visible or audible at normal viewing distances. At 8, a favorable shot can pass for live action. At 8.5, that impression should survive ordinary changes in angle, speed and lighting. At 9.5 it should also hold up in an unedited close-up. Sound needs to work in isolation and in a busy battle. The style scores judge how well the original designs and sounds fit a grounded space drama. Exact correspondence to a particular production remains unverified.

| Aspect | /10 | Current result and remaining limits |
| --- | ---: | --- |
| Fleet silhouettes | 8.3 | Leonidas and Munroe have distinct service decks and Amun-Ra has shallow housings down the flank. Repeated bevels still make large ships look small. |
| Magnetar | 8.4 | The ribs overlap at the jaw and the wake now clears its lip. The shell carries a fine grain, though the glossy bands still repeat. |
| Armor depth and surface finish | 8.5 | Window frames, thermal panels and catwalks cast real shadows. Under hard light the seams and paint still vary less than on a working vessel. |
| Earth and orbital light | 8.3 | Clouds vary along weather fronts and the pale upper layer is softer. The limb at 13.8 s looks convincing. Some patterns recur in the zoom. |
| Hull lighting and exposure | 8.4 | The observer spends more time on the sunlit broadside. The brightest empty engine bells still draw attention away from the plating. |
| Main drive and maneuvering jets | 8.3 | The bright core fades before the plume. Adjacent outlets cool at different rates. Straight approach shots still show a very regular pattern. |
| Impacts and venting | 8.5 | Paint strips away around the contact. The vent starts at the hole and catches the light on its way out. Dense showers can obscure the opening. |
| Local damage and joint response | 8.5 | Nearby components and connected joints take damage. Zero health alone leaves intact sections together. The structural model still uses fixed joints. |
| Fracture, debris and wreckage | 8.5 | Torn steel and decks remain visible as sections separate. The smaller pieces now vary in thickness and fade at different rates. Distant tracks sometimes line up. |
| Interiors and deck layout | 8.4 | Engineering has layered access bays and service panels. The equipment still sits on very regular tile spacing and the same layout recurs. |
| Suits, equipment and helmets | 8.5 | The visor lets more of the eyes through, the cuff creases on a grip and the shoulder bears fabric folds. Masks still fit different faces very similarly. |
| Crew movement and contact | 8.3 | The releasing elbow follows through and the knees stay apart. An abrupt reversal still produces one deeply banked step and a quick turn. |
| Decompression and free drift | 8.5 | Venting and loss of support coincide. The camera follows the drifting body with less swing. The subsequent tumble is unusually regular. |
| Camera and focus | 8.4 | More shots keep a second ship in view and the breach stays readable. Fewer opening shots show escorts, and the frontal approach to tasks repeats. |
| Visual style consistency | 8.2 | Layered hulls, practical cabin lights and quieter exhaust fit the setting. Faces and identical fittings remain stylized, especially in close-ups. |
| SFX perspective and dynamics | 8.4 | Crossing impacts have clearer stereo placement. The mix narrows to mask and pulse after ejection. Near and far levels are 1.5 dB closer together. |
| SFX timbre and dramatic style | 8.3 | Short strikes sound less alike. Sliding contact fills gaps between knocks. Longer ratchet passages and the paired heartbeat are still recognizable loops. |

## Evidence

The eight first-session menu and battle frames were saved before any graphics changes. The 48 paired views use that original menu or a clean rebuild of `26be944650b8d4aa0ddc8c64fa6947875d3cc4aa`, the parent of the first graphics commit. Six new pairs show Leonidas, Munroe and Amun-Ra in orbit and at close range. I checked all 219 tracked files of the rebuild against the original commit. The first-session frames, earlier baseline pairs and original stereo clip passed their SHA-256 checks. The screenshots are unretouched. After saving the new images the original game reported six leaked ObjectDB instances on exit for Munroe and four for Amun-Ra.

All 381 tracked files in the test copy matched `47d6085` before the scorecard update. Eight unrelated local edits to controls, communications, the HUD and the menu stayed outside the build. Only the original-build pairs and the eight first-session screenshots represent the game before this project began. Crew views have no original counterpart. The individual comparisons are labeled by pass.

- Godot 4.7.2 Forward+ rendered ship views at 1600 × 900, 60 fixed frames per second and seed 3. The HUD was hidden. Both builds used the same ship-relative orbit with a 35° field of view. The stern inspection holds the Truman at full indicated thrust. The damage sequence used 34° and a scripted impact at frame 48. The contact position follows the hull. One joint was forced to fail at frame 100. The core inspection hides the separated piece. The 1280 × 720 corvette close-ups force one joint at frame 44.
- The menu uses the game’s 1920 × 1080 preview. The 50v50 comparison shows frame 97 with identical starting fleets and seed. The automatic observer chooses its own view. The 45.9-second movie records the game camera and stereo mix with the HUD hidden.
- The 50v50 movie logs Zenobia’s fore hull separating at 29.3 s and Truman’s drive pods at 38.4 and 38.8 s. Okonkwo loses the prow at 40.7 s and containment at 41.8 s. At 42.6 s Thermopylae loses the troop module and one other section. Five drive nacelles follow at 43.8–43.9 s. The camera catches part of that breakup. The half-speed clip starts at 41.9 s. Several losses are off camera or hidden by the hull.
- The original game had no F6 view. The crew films stage the tasks and viewpoint. They omit the first six setup frames at 30 fps. In the release film the camera switches from the captain to a member of the repair crew and a breach at about 7.8 seconds sends that person overboard. Release, debris and drift are simulated. The six-task film holds a patient in the bay to compare hand placement during different jobs. The movement clip uses a scripted approach. The two cabin-edge images show the same diagnostic view during pass 21, before and after extending the floor and pressure wall.
- Five pass 22 stereo files play pass 21 first. The second takes begin at 9.88 s for close strikes, 13.98 s for sustained clatter, 8.08 s for crossing impacts and 21.83 s for the suit. In the 674-request fleet replay the two new excerpts start at 6.03 s and 19.11 s. Each pair has matched loudness and a 280 ms gap. The full movies carry their own game audio.
- The four pass 21 WAVs play pass 20 first. The new takes start at 8.08 s for crossing impacts, 9.88 s for eight discharges, 21.83 s for suit breathing, and 6.03 and 19.11 s for two fleet excerpts. Both fleet replays used the same 674 sound requests. The movie uses a live mix. The archive also retains earlier stereo comparisons and their listening notes.
- The pass 17 stereo comparisons use the same 674 event requests for the fleet and a separate set of six events per sound family at 360 m. Both mixes are matched to −22 LUFS for each pair. The newer fleet takes start at 6.03 and 19.11 seconds. For metal impacts, pressure bursts and discharges, listen at 7.36, 22.35 and 37.34 seconds. The archive includes the mixing notes.
- Pass 16 fleet comparisons play the old and revised takes at −22 LUFS. In the first pair the revised mix starts at 6.03 seconds. The second pair starts at 12.33 seconds with its revised take at 19.11. The separate range and vacuum comparison uses −24.4 LUFS and switches takes at 21.83 seconds. See the included audio notes for the event sequence.
- The earlier formation, breakup, impact, joint and crew comparisons retain their pass 18 labels. In those clips the earlier view is on the left.
- Two stereo comparisons at −22 LUFS play pass 14 followed by pass 15. The mechanic’s second take starts at 20.08 seconds. The suit’s second take starts at 21.83 seconds. In the workshop, listen for the ratchet to approach four seconds into each take and recede at 14.6 seconds. The suit sample holds effort steady in vacuum. Each take has the same gain adjustment throughout, apart from short edge fades.
- Older recordings retain their pass numbers. The flyby, drive range and 100-ship comparisons pair passes 13 and 14. The smaller flyby starts at zero and the larger one at 12 seconds. The original-build comparison follows the same drive, two hits, leak and break. The newer take moves inside the suit at 2.6 seconds.

The sound combines synthesis with [recorded hull contacts, tools and machinery](../assets/hull/README.md) and [mask breathing](../assets/suit/README.md). [Orbital imagery credits](../README.md) cover the desktop and Web maps. Contains modified EUMETSAT data.

### Independent viewing notes

Independent AI reviews of `849ee5a` averaged **7.52 for nine exterior categories**, **7.93 for six crew and camera categories** and **8.25 for stereo sound**. The reviewers used different category groups. Their scores are separate judgments and reflect the footage before the corrections below.

The exterior reviewer singled out the horizon and light on the hull at 13.8 s, then the exposed structure after 42.2 s. The empty engine bells between 28.2 and 33.4 s made the ship look miniature. The second reviewer found the suit isolation after the breach convincing but noted that the patient stayed almost still across jobs. Two specific problems stood out in motion. A bright round disk appeared at 40.8–41.7 s in the fleet movie and an entire hatch appeared in one frame at 4.1 s in the movement clip.

| Exterior | /10 | Crew and sound | /10 |
| --- | ---: | --- | ---: |
| Hull shape | 7.8 | Crew tasks | 7.9 |
| Scale | 6.8 | Interiors | 7.8 |
| Magnetar | 7.4 | Suits | 8.2 |
| Materials and depth | 7.3 | Movement | 7.4 |
| Lighting | 7.2 | Ejection | 8.3 |
| Drive effects | 7.7 | Camera | 8.0 |
| Earth | 8.3 | SFX perspective | 8.6 |
| Impact and fracture | 7.8 | SFX timbre | 7.9 |
| Debris | 7.4 | | |

## Checks

The hull suite covers 20 classes. It checks local damage to modules and joints, transmission across connected sections, ejection and the survival of intact joints at zero health. A queued failure that separates with a compartment can produce one visual flash on that piece. It cannot damage the remaining ship or trigger another break.

- The reactor close-up shows up to three blue-white leaks on the surviving hull. A test removes the hull, restores it, tears off the forward section and checks for stale light sources. It passes in Forward+ and OpenGL. The final flash comes through the two closest openings when both traces meet the hull. In the earlier build a single pulse extended well beyond the silhouette. Both renderers also passed the crew and scar transfer checks. In the fragment test, 283 simulation samples agreed. The 144 fragment slots filled under load, 94 remained active at 12 s and all were free by 20 s.
- The structural layout, collision shapes, armor, equipment and crew stations matched pass 21 for all 20 classes. The 60 thruster transforms on the three revised ships matched. Four visibility maps matched independent bakes. Triangle counts went from 20,373 to 22,812 on Munroe, 45,064 to 49,551 on Leonidas and 17,264 to 14,750 on Amun-Ra. Magnetar retained 320,374 triangles. Its shell shader adds two texture samples in the lit region.
- In an instrumented 100-ship recording I sampled the view every third frame at 30 fps. A second ship counted if its center was in frame, its projected hull bounds did not overlap the primary and it filled at least 3% of the width or 5.5% of the height. I excluded inactive ships and those with too little apparent length. These geometric tests measure separation. A viewer may still miss a ship. With the previous geometry the original camera scored 245/462, two trials scored 197 and 237, and the selected angle rule scored 289. In the first eight seconds it dropped from 34/80 to 20/80. Between 32 and 40 seconds it rose from 45/80 to 80/80. The camera faced into the light on 32 earlier samples and none of the selected trial.
- At 1280 × 720, a 72° lens and equivalent range by class, the distant meshes reduced the total from 1,178,528 triangles to 737,348 across 20 intact ships. An 8° lens restored every full mesh. Torn sections retain full detail.
- Six 70-second headless 50v50 runs at 60 Hz with seed 3 agreed on 328 events, seven periodic reports and the final statistics after removing frame rate. They included 525 contacts with wreckage. I checked both cameras in the first and final builds, one run after the reactor leak and hatch corrections and a pass 21 build with only the hull and visibility changes. Pass 21 had 310 events and 1,306 contacts. Its first difference was Donnager’s drive loss at 37.9 s, now at 37.6 s. The hull changes alone reproduce the new sequence. Which individual contact caused the difference is still unknown. Neither run had a winner at 70 s.
- In two local multiplayer runs, the server and client agreed on the 12 crew profiles before the breach, the 11 aboard and the one overboard afterward. A joint held at 99.9% damage. After it failed, both peers agreed on one detached piece and its initial velocity, a disabled drive and intact remote sensors. Late joiners were outside the test.
- The instrumented camera tests agree with one another on 112 events. The ordinary movie capture logs 106. Their first difference occurs at 4.9 s versus 6.2 s. Comparisons use the same recording method on both sides. The 106 events and final statistics agreed across the initial movie, the surface leak correction and the revised flash.
- Contact tests covered 30, 60 and 120 Hz. At 120 Hz the peak elbow speed during a forced release fell from 27.35 to 4.47 m/s. Minimum knee spacing rose from 177 to 234 mm. In the hard turn, boot clearance measured 42.6–46.8 mm. In the four seconds starting four seconds after ejection, peak camera speed fell from 23.65 to 17°/s. Both wrists stayed in view for all 1,164 samples, although the closest approach to the frame edge shrank from 12.1% to 9.3%. The gaze comparison covered 60 matching poses across two renderers. The new aperture test failed on all three fixtures in the previous deck build. The corrected opening grows from a seam. All three tests passed and the base remained fixed. The well is a visual effect over an intact deck tile. A quiet rack slide now plays only as the brace deploys for the nearby listener.
- The audio suite passed headless and at movie frame 225. The median correlation of repeated strike attacks fell from 0.76 to 0.58 across four takes. For 15 crossing impacts the median left/right difference increased from 4.34 to 4.89 dB RMS. The moving observer’s near-to-far difference fell from 21.36 to 19.86 dB. All 17 breath transitions and eight close strikes kept their timing. The voice pool remained at 20 with 5,440,494 bytes of PCM. The 674-request replay changed from −24.6 to −24.7 LUFS before matching, with the true peak unchanged at −3.4 dBTP. The six matched pairs peak at or below −2.0 dBTP. They predate the brace sound. That separate comparison plays the revised clip at 3.70 s with the same gain on both halves. Other breaths and tool sounds can differ.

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
| `47d6085` | 33.3 ms | 42.9 ms | 68.2 ms |

I ran pass 21 and the first pass 22 build (`849ee5a`) without screenshots. The median rose 1.15 ms and the 99th percentile fell 10.50 ms. Background CPU work varied, so these timings cannot establish a consistent speed change. The final run includes the reactor, flash, hatch and sound corrections. It began after the other test jobs finished.

| Build and window on Xvfb | Median frame | 95th percentile | 99th percentile | Median viewport GPU time |
| --- | ---: | ---: | ---: | ---: |
| Pass 22 before corrections at 1600 × 900 | 32.87 ms | 53.10 ms | 103.51 ms | 6.18 ms |
| Pass 21 at 1600 × 900 without capture | 41.63 ms | 60.29 ms | 90.91 ms | 4.24 ms |
| Pass 22 before corrections at 1600 × 900 without capture | 42.78 ms | 57.35 ms | 80.41 ms | 5.02 ms |
| Pass 22 final at 1600 × 900 | 33.32 ms | 42.94 ms | 68.15 ms | 3.94 ms |

All four runs logged the same 37 events. With capture enabled in the final build, median readback took 2.81 ms and the median PNG write took 130.62 ms. The 12 frames with a screenshot took a median 178.00 ms. The slowest frame was 354.67 ms.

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
