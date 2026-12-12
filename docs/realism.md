# Realism review

Game build `13c7647` · Original `26be944` · 12 December 2026 · Pass 23

**8.45/10 overall, up from 8.39.** Eleven of 17 categories reached the working target of 8.5 in my review. No category reached 9.5. The strongest shot follows a suited crew member through the breach. The regular walking gait, scale of lone ships and sustained mechanical clatter still make the simulation apparent.

In the original comparisons, start with the Helios ring and the stern views of the Corvette, Munroe and Donnager. In the battle movie, watch Okonkwo’s open prow at 41.8 seconds. The slowed comparison shows what changed when another joint failed. In the crew film, watch the glove and loose tool pass the opening at 8.3 seconds. Listen for the shorter return after each loaded pull in the ratchet recording.

## How to read the scores

These are subjective developer ratings from stills, motion and audio evidence. I reviewed stills and frame sequences, listened to mono excerpts and checked the stereo mix measurements. A second review covers all five stereo recordings. At 6, the simulation is visible or audible at normal viewing distances. At 8, a favorable shot can pass for live action. At 8.5, that impression should survive ordinary changes in angle, speed and lighting. At 9.5 it should also hold up in an unedited close-up. Sound needs to work in isolation and in a busy battle. The style scores judge how well the original designs and sounds fit a grounded space drama. Exact correspondence to a particular production remains unverified.

| Aspect | /10 | Current result and remaining limits |
| --- | ---: | --- |
| Fleet silhouettes | 8.4 | Helios has distinct pressure windows, rails and stacked fins around its ring. Several ships still lose their sense of size when seen alone. |
| Magnetar | 8.5 | The three fins have different curves. The matte shell catches light along overlapping folds. Its repeated ridges can still read as carved stone. |
| Armor depth and surface finish | 8.5 | Recesses, railings and engine liners keep their depth as the viewpoint changes. Some broad faces still look uniformly clean. |
| Earth and orbital light | 8.3 | The horizon, cloud cover and reflected light give the fleet altitude. The opening trades most of Earth for a clearer view of the escort. |
| Hull lighting and exposure | 8.5 | More direct light and stronger Earth fill separate the shaded plates. A few glints on the Corvette still go white. |
| Main drive and maneuvering jets | 8.5 | With the engines dark, the eye can follow the vanes into each bell. At full power the white cores obscure that depth. |
| Impacts and venting | 8.5 | Small flashes and escaping gas follow the struck surface. The brightest bursts can obscure the first moments of a failure. |
| Local damage and joint response | 8.5 | Damage spreads to nearby equipment and connected joints. Health reaching zero leaves intact connections in place. The structural model still divides the hull into predefined sections. |
| Fracture, debris and wreckage | 8.4 | Okonkwo’s broken prow stays open through a second failure. The hottest debris is easy to track, though some sheets seem light for their size. |
| Interiors and deck layout | 8.5 | Secured packs, folding seats, hoist cables and a moving hatch make the cabin feel used. Repeated wall panels and shared room layouts remain obvious. |
| Suits, equipment and helmets | 8.5 | Hands stay in contact with equipment and the face reacts to effort through the visor. Brows and eyelids look stiff in tight shots. |
| Crew movement and contact | 8.3 | The recovering foot plants sooner and the knees clear one another more often. The regular side-to-side lean and five overlaps in 45 forced turns remain visible limits. |
| Decompression and free drift | 8.6 | Loose gear separates as the crew member clears the opening. Changing limb positions redirect the tumble, which becomes regular again late in the shot. |
| Camera and focus | 8.5 | The escort crosses behind the lead ship and the breach stays readable through the pullback. The camera still holds centered subjects very steadily. |
| Visual style consistency | 8.3 | The industrial fittings and color treatments hold together across ships. The lighting is more convincing at orbital scale than in the closest facial views. |
| SFX perspective and dynamics | 8.5 | Machinery recedes more clearly with distance. Breathing and pulse take over on release. Exterior sound is a cinematic interpretation. |
| SFX timbre and dramatic style | 8.3 | The jack’s loaded stroke and damped return sound distinct. Sustained contact still sounds like loose stones after several seconds. |

## Evidence

The eight first-session menu and battle frames were saved before any graphics changes. The 53 paired views use that original menu or a clean rebuild of `26be944650b8d4aa0ddc8c64fa6947875d3cc4aa`, the parent of the first graphics commit. Five new pairs show Helios in orbit and at its ring, plus stern views of Munroe, Donnager and the Corvette. I checked all 219 tracked files of the rebuild against the original commit. The first-session frames, earlier baseline pairs and original stereo clip passed their SHA-256 checks. The screenshots are unretouched. After saving the new images the original game reported six leaked ObjectDB instances on exit for Munroe and four each for Helios, Donnager and the Corvette.

All 383 tracked files in the test copy matched `13c7647` before the scorecard update. Eight unrelated local edits to controls, communications, the HUD and the menu stayed outside the build. Only the original-build pairs and the eight first-session screenshots represent the game before this project began. Crew views have no original counterpart. The individual comparisons are labeled by pass.

- Godot 4.7.2 Forward+ rendered ship views at 1600 × 900, 60 fixed frames per second and seed 3. The HUD was hidden. Both builds used the same ship-relative orbit with a 35° field of view. The stern inspection holds the Truman at full indicated thrust. The damage sequence used 34° and a scripted impact at frame 48. The contact position follows the hull. One joint was forced to fail at frame 100. The core inspection hides the separated piece. The 1280 × 720 corvette close-ups force one joint at frame 44.
- The menu uses the game’s 1920 × 1080 preview. The 50v50 comparison shows frame 97 with identical starting fleets and seed. The automatic observer chooses its own view. The 45.9-second movie records the game camera and stereo mix with the HUD hidden.
- The 50v50 movie logs Zenobia’s fore hull separating at 29.3 s and Truman’s drive pods at 38.4 and 38.8 s. Okonkwo loses the prow at 40.7 s and containment at 41.8 s. At 42.6 s Thermopylae loses the troop module and one other section. Five drive nacelles follow at 43.8–43.9 s. The camera catches part of that breakup. The one-third-speed comparison spans 40.9–42.9 s and isolates the last correction within pass 23. Several losses are off camera or hidden by the hull.
- The original game had no F6 view. The crew films stage the tasks and viewpoint. They omit the first six setup frames at 30 fps. In the release film the camera switches from the captain to a member of the repair crew and a breach at about 7.8 seconds sends that person overboard. Release, debris and drift are simulated. The six-task film holds a patient in the bay to compare hand placement during different jobs. The movement clip uses a scripted approach. The two cabin-edge images show the same diagnostic view during pass 21, before and after extending the floor and pressure wall.
- The pass 23 split views place pass 22 on the left and the revised scene on the right. The breakup comparison uses two recordings from pass 23. The separate motion studies isolate the shell, suit and drift changes. The five stereo recordings play pass 22 first with 280 ms of silence before pass 23. The new takes begin at 12.98 s for the jack, 21.83 s for the pulse, 8.08 s for the flyby, 13.98 s for sustained clatter and 6.03 s and 19.11 s for the fleet.
- Five pass 22 stereo files play pass 21 first. The second takes begin at 9.88 s for close strikes, 13.98 s for sustained clatter, 8.08 s for crossing impacts and 21.83 s for the suit. In the 674-request fleet replay the two new excerpts start at 6.03 s and 19.11 s. Each pair has matched loudness and a 280 ms gap. The full movies carry their own game audio.
- The four pass 21 WAVs play pass 20 first. The new takes start at 8.08 s for crossing impacts, 9.88 s for eight discharges, 21.83 s for suit breathing, and 6.03 and 19.11 s for two fleet excerpts. Both fleet replays used the same 674 sound requests. The movie uses a live mix. The archive also retains earlier stereo comparisons and their listening notes.
- The pass 17 stereo comparisons use the same 674 event requests for the fleet and a separate set of six events per sound family at 360 m. Both mixes are matched to −22 LUFS for each pair. The newer fleet takes start at 6.03 and 19.11 seconds. For metal impacts, pressure bursts and discharges, listen at 7.36, 22.35 and 37.34 seconds. The archive includes the mixing notes.
- Pass 16 fleet comparisons play the old and revised takes at −22 LUFS. In the first pair the revised mix starts at 6.03 seconds. The second pair starts at 12.33 seconds with its revised take at 19.11. The separate range and vacuum comparison uses −24.4 LUFS and switches takes at 21.83 seconds. See the included audio notes for the event sequence.
- The earlier formation, breakup, impact, joint and crew comparisons retain their pass 18 labels. In those clips the earlier view is on the left.
- Two stereo comparisons at −22 LUFS play pass 14 followed by pass 15. The mechanic’s second take starts at 20.08 seconds. The suit’s second take starts at 21.83 seconds. In the workshop, listen for the ratchet to approach four seconds into each take and recede at 14.6 seconds. The suit sample holds effort steady in vacuum. Each take has the same gain adjustment throughout, apart from short edge fades.
- Older recordings retain their pass numbers. The flyby, drive range and 100-ship comparisons pair passes 13 and 14. The smaller flyby starts at zero and the larger one at 12 seconds. The original-build comparison follows the same drive, two hits, leak and break. The newer take moves inside the suit at 2.6 seconds.

The sound combines synthesis with [recorded hull contacts, tools and machinery](../assets/hull/README.md) and [mask breathing](../assets/suit/README.md). [Orbital imagery credits](../README.md) cover the desktop and Web maps. Contains modified EUMETSAT data.

### Independent viewing notes

Independent AI reviewers scored the first integrated pass 23 fleet recording, the crew footage and five stereo pairs. The means were **7.79 for nine exterior categories**, **7.78 for six crew and camera categories** and **7.60 for sound**. These are separate judgments with different groupings from the developer review. The exterior reviewer saw the ship before the last Helios and breakup corrections.

The exterior review favored the sunlit pass over Earth at 8–15 seconds and flagged the loss of scale at 32–36 seconds. It also caught the temporary plating across the severed prow at 41.8 seconds. The crew review favored the view through the breach at 8.26 seconds and flagged the gait at 1.6–3.2 seconds, the reset between jobs and the repeating clatter in the sustained recording.

| Exterior | /10 | Crew and sound | /10 |
| --- | ---: | --- | ---: |
| Hull shape | 8.3 | Crew tasks | 7.7 |
| Scale | 7.5 | Interiors | 8.0 |
| Magnetar | 7.9 | Suits | 7.8 |
| Materials and depth | 7.8 | Movement | 7.0 |
| Lighting | 8.0 | Ejection | 8.3 |
| Drive effects | 8.2 | Camera | 7.9 |
| Earth | 8.3 | SFX perspective | 8.2 |
| Impact and fracture | 6.7 | SFX timbre | 7.0 |
| Debris | 7.4 | | |

## Checks

The hull suite covers 20 classes. It checks local damage to modules and joints, transmission across connected sections, ejection and the survival of intact joints at zero health. A queued failure that separates with a compartment can produce one visual flash on that piece. It cannot damage the remaining ship or trigger another break.

- The final regression recreates the Munroe’s two successive breaks while the second mesh is pending. In the initial movie the ship retained four of five sections after the prow loss, then three after the side section broke away. Plain end plates briefly covered the first tear from 41.80 to about 42.37 s. The renderer now carries forward the earlier cut and exposed interior when all the old cut faces remain aboard. If a section containing a previous cut leaves, the shared interior cannot safely be reused. That case still waits for the new mesh. The corrected movie shows open space throughout the second break.
- Structural layout, collision boxes, armor, equipment, crew stations and maneuvering jet transforms matched pass 22 for all 20 classes. Independent bakes of all 20 visibility maps matched byte for byte. Helios grew from 34,254 to 48,224 triangles and six to seven surfaces. A pair of overlapping heat shields was removed before the last bake. Magnetar went from 320,374 to 319,048 triangles. Across the fleet, full detail rose from 1,178,528 to 1,179,784 triangles. Distant detail fell from 737,348 to 659,023.
- In a camera trial on pass 22 geometry, I sampled every third frame at 30 fps. During the opening eight seconds, a distinct escort was in frame on 80 of 80 samples, up from 20. The new angle sacrifices the early view of Earth. The independent 225-frame camera check measured travel of 14.4% of the frame and a peak turn of 0.05° per frame. The camera tests and ordinary recording use different capture methods.
- The main light increased from 5.68 to 8.95 and Earth fill from 0.78 to 1.17 in engine units. Stronger highlights in a trial obscured detail. The new deck props add 6,006 triangles to shared cabins and another 2,946 to engineering without extra draws. The lowest overhead rigging clears the deck by 2.12 m. The cabin uses faction-specific trim over a common layout.
- Two headless 70-second 50v50 runs on the corrected Helios build, one per camera at 60 Hz with seed 3, agreed on 351 events, seven periodic reports and final statistics after removing frame rate. There were 877 contacts with wreckage. Pass 22 had 328 events and 525 contacts. The first periodic difference was one fewer round in the 20-second report. I did not isolate the individual cause. Neither current run had a winner at 70 seconds.
- In local multiplayer checks, the server and client agreed on the 12 crew profiles before the breach, the 11 aboard and the one overboard afterward. A joint held at 99.9% damage. After it failed, both peers agreed on one detached piece and its initial velocity, a disabled drive and intact remote sensors. Late joiners were outside the test.
- All three 30 fps fleet recordings agreed on 106 events, four periodic reports and the final statistics including 28 wreck contacts. They span the Helios correction and the fix for the second fracture. The hull suite passed again on the final build. The 30 fps movie and 60 Hz headless runs produce different encounters.
- Foot contact tests ran at 30, 60 and 120 Hz. In 45 synthetic turns, overlapping steps fell from 27 to five, with no overextended steps in the revised set. At 120 Hz peak knee speed on reversal fell from 6.81 to 4.15 m/s. The gaze test covered 32,400 checks across 32 poses. The crew view passed on Forward+ and OpenGL. Across 273 ejection samples the initial pose, velocity, spin and health matched. The suit approximates a changing distribution of mass. Peak normalized angular momentum error over 18 seconds was 0.000081.
- The sound checks passed headless and at movie frame 225. All 12 ratchet cues and 17 breathing transitions kept their original timing, take and pitch. The median level difference between pull and return grew from 0.78 to 1.77 dB. The moving listener’s near-to-far change grew from 19.87 to 26.53 dB. The voice pool remained at 20 with 5,440,494 bytes of PCM. The replay covered 673 requests while the listener was active and one after its last frame. Loudness went from −24.7 to −24.8 LUFS and the true peak held at −3.4 dBTP. The matched excerpts peak at or below −2.0 dBTP.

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
| `13c7647` | 30.2 ms | 40.0 ms | 61.0 ms |

Pass 23 logged the same 37 events as pass 22 over the benchmark interval. Median GPU time was 2.70 ms. The 12 screenshot frames took a median 159.06 ms, including 119.29 ms for PNG writing. The slowest frame took 361.49 ms. This was one run, so timing differences do not establish a speedup. The live Wayland session also warned that the compositor lacked FIFO support, which can affect pacing.

#### Pass 22 timing comparison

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
godot --headless --fixed-fps 30 -s tools/check_observer_pass.gd -- --autotest --observer --cinematic --squadrons=10 --factions=OUTER,SOL --templates=0,0 --seed=3 --seconds=12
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
