# Realism review

Game build `b55f518` · Original `26be944` · 12 December 2026 · Pass 20

**8.30/10 overall, up from 8.26.** Two of 17 categories reached 8.5 in my review. Local damage and joint response held at 8.5, and decompression and free drift joined it. None has reached 9.5. Fleet scale, the repeated walk cycle and recognizable sound samples stand out in long takes.

Try the Calyx close-up in split view. Follow the recessed panels along the petal roots, then switch to the Truman stern to see how much of the drive housing survives the glare. In the crew film, watch the glove between 8 and 12 seconds as the repair tool separates. In the stereo comparisons, listen for differences in the third and fourth strikes and the whistle in the exhale.

## How to read the scores

These are subjective developer ratings from stills, motion and audio evidence. For pass 20 I listened to excerpts of the stereo comparisons and examined the measured loudness and repetition. At 6, the simulation is visible or audible at normal viewing distances. At 8, a favorable shot can pass for live action. At 8.5, that impression should survive ordinary changes in angle, speed and lighting. At 9.5 it should also hold up in an unedited close-up. Sound needs to work in isolation and in a busy battle. The style scores judge how well the original designs and sounds fit a grounded space drama. Exact correspondence to a particular production remains unverified.

| Aspect | /10 | Current result and remaining limits |
| --- | ---: | --- |
| Fleet silhouettes | 8.1 | The Calyx petals join around a darker core. The Vesper has raised housings and the Borealis has deep gantries, though distant pods can still look like miniatures. |
| Magnetar | 8.2 | The curved collar holds its shading as the camera moves. Branches of light persist along individual folds. Regularly repeated plates and hard highlights at the stern still give away the geometry. |
| Armor depth and surface finish | 8.4 | Overlapping plates, gaps and ribbed drive jackets catch light at different depths. Restored panels stand out on the pale hulls. Flat expanses between repeated fittings still lack signs of use. |
| Earth and orbital light | 8.3 | Layered clouds and a thin band of light near dusk give the horizon depth. From directly above, small clouds still repeat. |
| Hull lighting and exposure | 8.3 | Reflected light picks out shadowed flanks. Curved ridges no longer change shading abruptly where two projections meet. Direct sunlight can make the Magnetar shell look waxy. |
| Main drive and maneuvering jets | 8.2 | The liner stays visible at an oblique angle through the plume. White shafts and repeated concentric rings still stand out in a direct stern view. |
| Impacts and venting | 8.3 | The flash follows the plating and jets carry fragments from the opening. Broad bursts retain an even radial pattern as they fade. |
| Local damage and joint response | 8.5 | Damage reaches nearby components and connected joints. Intact joints hold at zero health. The simulation still uses predefined seams and simplified compartment volumes. |
| Fracture, debris and wreckage | 8.4 | Several deck layers are visible inside a failed joint. Bent edges cool while the pieces drift. Broad torn sheets can still look too alike. |
| Interiors and deck layout | 8.4 | The cylinder rack, tie-downs and service fittings bring depth to the deck. The clear center and evenly spaced wall bays still look staged. |
| Suits, equipment and helmets | 8.4 | Collar latches, chest controls and a pilot hose distinguish jobs. Similar shoulder poses and a glassy gaze stand out at close range. |
| Crew movement and contact | 8.1 | Boots hold across task changes, the helmet settles more slowly and hands follow the work. The walk remains too regular and the brace rises quickly. |
| Decompression and free drift | 8.5 | Fingers open, the tool separates and the crew member checks the helmet while tumbling. The room stays visible through release. The opening looks unusually circular. |
| Camera and focus | 8.3 | The view follows the work with less rotation. The person drifts away from center after ejection. The climb above a repair still feels automated. |
| Visual style consistency | 8.1 | Small fittings and grazing light suit the different fleets. Faces and repeating structures are less convincing than the best worn hulls. |
| SFX perspective and dynamics | 8.4 | Close strikes separate from the retreating rumble and the isolated suit excludes distant action. Overlapping exterior hits can be difficult to place. |
| SFX timbre and dramatic style | 8.2 | The lighter exhale has lost most of its whistle and strikes vary in weight and decay. A hollow knock and the double pulse are easy to recognize in quiet stretches. |

## Evidence

The eight first-session menu and battle frames were saved before any graphics changes. The 38 paired views use that original menu or a clean rebuild of `26be944650b8d4aa0ddc8c64fa6947875d3cc4aa`, the parent of the first graphics commit. Six new pairs cover the Calyx, Vesper, Borealis and Truman. I checked all 219 tracked files of the rebuilt game against the original commit. The archived first-session frames, existing baseline pairs and original stereo clip passed their SHA-256 checks. The screenshots are unretouched. Each of the four new original-build runs reported four leaked ObjectDB instances on shutdown after saving the frames.

All 379 tracked files in the test copy matched `b55f518` before the scorecard update. Eight unrelated local edits to controls, communications, the HUD and the menu stayed outside the build. Only the original-build pairs and the eight first-session screenshots represent the game before this project began. Crew views have no original counterpart. The individual comparisons are labeled by pass.

- Godot 4.7.2 Forward+ rendered ship views at 1600 × 900, 60 fixed frames per second and seed 3. The HUD was hidden. Both builds used the same ship-relative orbit with a 35° field of view. The new stern inspection holds the Truman at full indicated thrust. The damage sequence used 34° and a scripted impact at frame 48. The contact position follows the hull. One joint was forced to fail at frame 100. The core inspection hides the separated piece. The 1280 × 720 corvette close-ups force one joint at frame 44.
- The menu uses the game’s 1920 × 1080 preview. The 50v50 comparison shows frame 97 with identical starting fleets and seed. The automatic observer chooses its own view. The 46-second movie records the game camera and stereo mix with the HUD hidden.
- In the 46-second movie the Zenobia loses its forward section at 25.1 s and two of the Truman’s drive pods separate at 38.5 s. The separate corvette comparison uses a forced joint failure and shows the earlier and revised fracture surfaces in two short 15 fps sequences. The Donnager opening is a single view of the updated ship. The split views of the fracture, deck work and release put pass 19 on the left and pass 20 on the right.
- The original game had no F6 view. The crew films stage the tasks and viewpoint. They omit the first six setup frames at 30 fps. In the release film the camera switches from the captain to a member of the repair crew and a breach at about 7.8 seconds sends that person overboard. Release, debris and drift are simulated. The six-task film holds a patient in the bay to compare hand placement during different jobs. The movement clip uses a scripted approach.
- Three new stereo files play pass 19 then pass 20. Both takes use identical inputs. New takes begin at 9.88 s for eight strikes, 21.83 s for suit breathing, and 6.03 and 19.11 s for the two fleet excerpts. Each full fleet replay used 674 recorded requests. The movie has its own live mix. The archive also retains five pass 19 comparisons against pass 18, and pass 18 comparisons against pass 17.
- The pass 17 stereo comparisons use the same 674 event requests for the fleet and a separate set of six events per sound family at 360 m. Both mixes are matched to −22 LUFS for each pair. The newer fleet takes start at 6.03 and 19.11 seconds. For metal impacts, pressure bursts and discharges, listen at 7.36, 22.35 and 37.34 seconds. The archive includes the mixing notes.
- Pass 16 fleet comparisons play the old and revised takes at −22 LUFS. In the first pair the revised mix starts at 6.03 seconds. The second pair starts at 12.33 seconds with its revised take at 19.11. The separate range and vacuum comparison uses −24.4 LUFS and switches takes at 21.83 seconds. See the included audio notes for the event sequence.
- The earlier formation, breakup, impact, joint and crew comparisons retain their pass 18 labels. In those clips the earlier view is on the left.
- Two stereo comparisons at −22 LUFS play pass 14 followed by pass 15. The mechanic’s second take starts at 20.08 seconds. The suit’s second take starts at 21.83 seconds. In the workshop, listen for the ratchet to approach four seconds into each take and recede at 14.6 seconds. The suit sample holds effort steady in vacuum. Each take has the same gain adjustment throughout, apart from short edge fades.
- Older recordings retain their pass numbers. The flyby, drive range and 100-ship comparisons pair passes 13 and 14. The smaller flyby starts at zero and the larger one at 12 seconds. The original-build comparison follows the same drive, two hits, leak and break. The newer take moves inside the suit at 2.6 seconds.

The sound combines synthesis with [recorded hull contacts, tools and machinery](../assets/hull/README.md) and [mask breathing](../assets/suit/README.md). [Orbital imagery credits](../README.md) cover the desktop and Web maps. Contains modified EUMETSAT data.

### Independent viewing notes

Independent AI reviews averaged **7.42 for nine exterior categories**, **8.15 for six crew and camera categories** and **8.05 for stereo sound**. Each reviewer assessed work outside their implementation area. The exterior review included stills, the 50v50 film and damage comparisons. The crew review included three films, close-ups and the stereo comparisons. These scores use different categories from my review. The gap on exteriors is a reason to be cautious about the overall rating.

The exterior reviewer found the Borealis gantries convincing in grazing light. At 29.6 seconds, broad mirrored surfaces made the passing ship look miniature. Bright Magnetar folds and radial fire at 37.5 seconds were also weak spots. The crew reviewer singled out the continuous cabin-to-vacuum transition and the response to a hand on the patient’s shoulder. The walk stayed too upright, the gaze looked fixed, and the pulse still repeated noticeably in quiet passages.

| Exterior | /10 | Crew and sound | /10 |
| --- | ---: | --- | ---: |
| Hull shape | 7.4 | Crew tasks | 8.0 |
| Scale | 6.6 | Interiors | 8.4 |
| Magnetar | 6.8 | Suits | 8.3 |
| Materials and depth | 7.1 | Movement | 7.6 |
| Lighting | 7.3 | Ejection | 8.5 |
| Drive effects | 7.6 | Camera | 8.1 |
| Earth | 8.5 | SFX perspective | 8.3 |
| Impact and fracture | 7.6 | SFX timbre | 7.8 |
| Debris | 7.9 | | |

## Checks

The hull suite covers 20 classes. It checks local damage to modules and joints, transmission across connected sections, ejection and the survival of intact joints at zero health. A queued failure that separates with a compartment can produce one visual flash on that piece. It cannot damage the remaining ship or trigger another break.

- All 20 classes retained their structural layout, armor, collision shapes, equipment and crew stations. All five new visibility maps matched independent bakes byte for byte. The Calyx and Vesper changes moved 20 and 10 visual outlets respectively. All 24 pod seats examined across those two classes and the Borealis met the hull, and all 60 outlet centerlines cleared it.
- Full mesh triangle counts rose from 26,929 to 38,291 on the Calyx, 12,472 to 15,170 on the Vesper, 84,489 to 86,352 on the Borealis, 96,722 to 103,050 on the Truman and 305,884 to 320,526 on the Magnetar. The Magnetar still uses eight surfaces. For a cut at joint zero, the measured combined fracture geometry fell from 95,402 to 94,472 triangles on the corvette and from 238,709 to 238,167 on the Donnager.
- Forward+ rendered the integrated film, hull views and crew films. OpenGL checks included the Magnetar and a controlled corvette fracture. The new electrical effect keeps a path between frames and uses six vertices per span, down from twelve.
- At 1280 × 720, a 72° lens and equivalent range by class, the distant meshes reduced the total from 1,166,935 triangles to 719,169 across 20 intact ships. An 8° lens restored every full mesh. Torn sections retain full detail.
- The 70-second headless 50v50 runs with seed 3 at 60 Hz matched between regular and wide cameras. All 352 logged events, seven periodic reports and final statistics agreed after omitting frame rate. The run included 675 contacts with wreckage. Pass 19 logged 320 events and 1,126 wreck contacts. The first difference occurred at 32.5 s. Substituting only the five hull scripts and their visibility maps into the previous build reproduced the new sequence and totals through 70 s. The game uses hull geometry in some clearance checks. This result isolates the change to the hull set without identifying a specific contact.
- An earlier test compared crew counts and missed a multiplayer identity mismatch. In a control run on pass 19, the server showed Mendez overboard and the client showed Takeda in the same slot. The server now sends names, origins and four traits once per spawn. In six local matches the server and client agreed on all 12 profiles before the breach, the 11 aboard and the one overboard afterward. A weakened joint held. After failure the peers agreed on mask 119, one detached piece and its initial velocity, a disabled drive and intact remote sensors. This check covers a live local client. It does not replay old debris to a late joiner.
- Two development runs of the F6 check reported success and stalled during exit. Seven follow-up runs, four under a debugger, exited cleanly. The cause remains unknown. The integrated crew and breach checks exited normally on both Forward+ and OpenGL.
- At 30, 60 and 120 Hz, the largest planted boot drift was 0.007 mm walking and 0.001 mm turning. A 130 mm boot reset disappeared in the staged handoff and the measured boot and grip drift rounded to zero. Peak helmet speed fell from 11.68–12.20 to 7.59–8.37 radians per second. A drift check spanning 24 profiles and 360 ticks each preserved the simulated paths and base spin. All 908 sampled helmet checks maintained contact. Over 905 task frames, total camera yaw travel fell from 361° to 278°.
- Godot audio checks passed headless and at movie frame 225. The eight comparison takes measured −22.0 LUFS with true peaks at or below −2.3 dBTP. Across eight exhales, median energy at 750–1200 Hz fell from 49.1% to 4.9% of the energy at 300–4700 Hz. The timing of all 17 breath cues held. The loudest and quietest of eight nearby strikes differed by 12.7 dB RMS, up from 7.0 dB. The moving listener retained a 21.36 dB near-to-far drop. The updated cache stores 130,536 more bytes of PCM and uses the existing voices.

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

With capture off, median frame time fell 1.47 ms against the fresh pass 19 control. The 99th percentile fell 4.79 ms and the longest interval rose from 77.39 to 80.62 ms. With screenshots enabled, median pass 20 readback took 2.71 ms and the median PNG write took 105.32 ms. Frames with a screenshot took a median 138.04 ms. These runs include software display presentation and vary substantially across runs on this machine. The previous entry in the long history comes from the prior session.

| Build and window on Xvfb | Median frame | 95th percentile | 99th percentile | Median viewport GPU time |
| --- | ---: | ---: | ---: | ---: |
| Pass 19 at 1600 × 900 | 32.28 ms | 44.81 ms | 70.87 ms | 1.89 ms |
| Pass 20 at 1600 × 900 | 29.79 ms | 36.78 ms | 62.59 ms | 1.41 ms |
| Pass 20 at 400 × 225 | 12.67 ms | 19.98 ms | 46.46 ms | 1.37 ms |
| Pass 20 at 1600 × 900 without capture | 30.67 ms | 40.63 ms | 48.59 ms | 1.44 ms |
| Pass 19 at 1600 × 900 without capture | 32.14 ms | 42.48 ms | 53.38 ms | 2.47 ms |

Both pass 20 windows rendered at 1600 × 900. Seven of 12 screenshots matched byte for byte. Between 0.19% and 3.13% of pixels differed in the other five. All five timing runs logged the same 37 events. The smaller window results cannot predict full-screen performance.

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
