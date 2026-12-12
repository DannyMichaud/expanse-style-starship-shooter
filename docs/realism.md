# Realism review

Game build `7847e41` · Original `26be944` · 12 December 2026 · Pass 17

**8.06/10 overall, up from 7.96.** Local damage and joint response is the only category of 17 at 8.5. None reaches 9.5. The most visible gains are the scale of the capital ships and the depth of the Magnetar’s nose. The weakest area remains sustained crew movement.

Start with the cranes and pressure vessels on the Borealis. On the Magnetar, look between the jaws for the separate leaves around the bright core. In the medical clip watch the patient’s shoulder move under the helper’s hand and the helmet follow. For sound, compare the six impacts from the same distance with the second take starting at 7.36 seconds.

## How to read the scores

These are subjective developer ratings from stills, motion and audio evidence. For pass 17 I listened to excerpts of the stereo comparisons and examined the recorded levels and spectra. At 6, the simulation is visible or audible at normal viewing distances. At 8, a favorable shot can pass for live action. At 8.5, that impression should survive ordinary changes in angle, speed and lighting. At 9.5 it should also hold up in an unedited close-up. Sound needs to work in isolation and in a busy battle. The style scores judge how well the original designs and sounds fit a grounded space drama. Exact correspondence to a particular production remains unverified.

| Aspect | /10 | Current result and remaining limits |
| --- | ---: | --- |
| Fleet silhouettes | 7.9 | The paired gantries, pressure vessels, watch deck and open galleries give the largest ships recognizable human-scale landmarks. The smaller fixtures are still boxy. |
| Magnetar | 8.0 | Nine overlapping leaves cup a luminous curved core. The upper and lower ridges follow different lines. Some repeated fluting and angular tips still stand out up close. |
| Armor depth and surface finish | 8.1 | Individual ceramic caps show recessed seats and changes of finish. Fasteners and worn edges catch the light. Repetition is still easy to spot across broad faces. |
| Earth and orbital light | 8.1 | Cloud detail and the turn into night remain strong. The edge of the atmosphere forms a fairly even band across wide views. |
| Hull lighting and exposure | 7.9 | The steel braces keep more detail in direct sun and the highlight follows the rolled rim of each maneuvering port. Side light still gives the best sense of depth. |
| Main drive and maneuvering jets | 7.8 | Maneuvering jets cancel when the commands oppose one another. More of the core shows against Earth. The long wakes can still resemble parallel streaks of smoke. |
| Impacts and venting | 7.9 | Smaller sparks and a narrower stream of gas keep more of the torn metal visible. The gas can still look too dense during release. |
| Local damage and joint response | 8.5 | Nearby components and connected joints take damage. Intact joints hold at zero health. The model uses predefined seams and simplified compartment volumes. |
| Fracture, debris and wreckage | 8.2 | Folded straps, curling fragments and open deck ends read as torn metal. Two isolated slabs beyond a transverse break are gone. Some cuts still have triangular edges, and the final tear can appear late. |
| Interiors and deck layout | 8.2 | The new service frames, overhead supports, pipe runs and local shadows give the bay depth. The open floor and matching wall bays are conspicuous in wide shots. |
| Suits, equipment and helmets | 8.2 | The eyes converge on the tester, the lids follow the gaze, and brow and mask profiles vary by role. Similar body shapes and stiff faces are still apparent in a group. |
| Crew movement and contact | 7.8 | The patient yields to pressure, then the head follows. The helper picks the correct hand after a change of task. The walk still has an even pace, with little shift through the hips. |
| Decompression and free drift | 8.2 | The tool and person separate in the gas, then tumble against Earth. Vapor covers a visible change from cabin to exterior. The pose remains continuous. |
| Camera and focus | 8.0 | The camera holds its angle through short pauses and shows both crew members and the reader during triage. The orbit in free drift follows the body very precisely. |
| Visual style consistency | 7.9 | The hardware has a more consistent human scale, particularly on the work ships. Repeated surface patterns and similar drive trails still tie unrelated ships together. |
| SFX perspective and dynamics | 8.3 | The recorded fleet mix separates foreground hits from distant clatter. Suit breathing and a soft pulse take over after the break. The breathing rhythm becomes predictable. |
| SFX timbre and dramatic style | 8.0 | The metal impacts alternate between a low thump, a snap and a scraping tail. Long bursts reveal a loop and some discharges still share a hollow resonance. |

## Evidence

The eight first-session menu and battle frames were saved before any graphics changes. The 28 paired views use that original menu or a clean rebuild of `26be944650b8d4aa0ddc8c64fa6947875d3cc4aa`, the parent of the first graphics commit. Four additional angles come from the same original orbit captures. Their first frames and the camera script matched the archived ones byte for byte. The first-session frames, existing baseline pairs and original stereo clip passed their SHA-256 checks. The captures are unretouched.

All 373 tracked files in the test export matched `7847e41`. Eight local edits to controls, communications, the HUD and the menu stayed outside this build. The network check preceded final sound and surface shading changes.

- Godot 4.7.2 Forward+ rendered ship views at 1600 × 900, 60 fixed frames per second and seed 3. The HUD was hidden. Both builds used the same ship-relative orbit with a 35° field of view. The damage sequence used 34° and a scripted impact at frame 48. The contact position follows the hull. One joint was forced to fail at frame 100. The core inspection hides the separated piece. The 1280 × 720 corvette close-ups force one joint at frame 44.
- The menu uses the game’s 1920 × 1080 preview. The 50v50 comparison shows frame 97 with identical starting fleets and seed. The automatic observer chooses its own view. The 46-second movie records the game camera and stereo mix with the HUD hidden.
- The 7.3-second Borealis comparison runs the same 38° camera move in passes 16 and 17. The medical comparison also pairs these two builds. The earlier version is on the left. The 28 original-build comparisons remain separate.
- The original game had no F6 view. The crew films stage the tasks and viewpoint. They omit the first six setup frames at 30 fps. In the release film the camera switches from the captain to the engineer and a breach at about 7.8 seconds sends the engineer overboard. Release, debris and drift are simulated. The six-task film holds a patient in the bay to compare hand placement during different jobs. The movement clip uses a scripted approach.
- The pass 17 stereo comparisons use the same 674 event requests for the fleet and a separate set of six events per sound family at 360 m. Both mixes are matched to −22 LUFS for each pair. The newer fleet takes start at 6.03 and 19.11 seconds. For metal impacts, pressure bursts and discharges, listen at 7.36, 22.35 and 37.34 seconds. The archive includes the mixing notes.
- Pass 16 fleet comparisons play the old and revised takes at −22 LUFS. In the first pair the revised mix starts at 6.03 seconds. The second pair starts at 12.33 seconds with its revised take at 19.11. The separate range and vacuum comparison uses −24.4 LUFS and switches takes at 21.83 seconds. See the included audio notes for the event sequence.

- Two stereo comparisons at −22 LUFS play pass 14 followed by pass 15. The mechanic’s second take starts at 20.08 seconds. The suit’s second take starts at 21.83 seconds. In the workshop, listen for the ratchet to approach four seconds into each take and recede at 14.6 seconds. The suit sample holds effort steady in vacuum. Each take has the same gain adjustment throughout, apart from short edge fades.
- Older recordings retain their pass numbers. The flyby, drive range and 100-ship comparisons pair passes 13 and 14. The smaller flyby starts at zero and the larger one at 12 seconds. The original-build comparison follows the same drive, two hits, leak and break. The newer take moves inside the suit at 2.6 seconds.

The sound combines synthesis with [recorded hull contacts, tools and machinery](../assets/hull/README.md) and [mask breathing](../assets/suit/README.md). [Orbital imagery credits](../README.md) cover the desktop and Web maps. Contains modified EUMETSAT data.

### Independent viewing notes

The independent AI reviews averaged **8.16 for nine exterior categories** and **7.57 for six crew and camera categories**. Each reviewer assessed work outside their implementation area. The exterior review used stills from the integrated build and supporting shots. It cannot assess flicker or the full flight of a fragment. The crew review included three videos, ten stills and the two stereo comparisons. Sound is scored separately.

The exterior reviewer singled out the glazing and the folded deck layers. Repeated ridges and broadside panel patterns remain visible. The crew reviewer saw a good shoulder touch at 3.9–4.5 seconds, but the cuff transfer at 28.7 seconds was hard to read. The cut from the red bulkhead to space still shows through the vapor.

| Exterior stills | /10 | Crew and sound | /10 |
| --- | ---: | --- | ---: |
| Hull shape | 8.3 | Crew tasks | 7.3 |
| Scale | 8.1 | Interiors | 7.9 |
| Magnetar | 7.9 | Suits | 7.8 |
| Materials and depth | 7.9 | Movement | 7.0 |
| Lighting | 8.3 | Ejection | 7.8 |
| Drive effects | 7.8 | Camera | 7.6 |
| Earth | 8.6 | SFX perspective | 8.2 |
| Impact and fracture | 8.4 | SFX timbre | 7.5 |
| Debris | 8.1 | | |

## Checks

The hull suite covers 20 classes. It checks local damage to modules and joints, transmission across connected sections, ejection and the survival of intact joints at zero health. A queued failure that separates with a compartment can produce one visual flash on that piece. It cannot damage the remaining ship or trigger another break.

- Structural layouts, armor triangles, collision boxes, installed equipment and nozzle positions matched the previous build across all 20 classes. Two builds of every mesh and port list agreed. All 400 outlets passed the throat, rim and centerline tests. Reversal checks covered 120 changes of command.
- The first Borealis cab produced eight malformed runs and eight blocked window samples. The revised cab uses four outward-facing panes. All five classes with longitudinal window checks passed. Other classes use hand-built glazing or organic surfaces.
- Conventional hulls total 737,809 triangles, previously 699,791. Truman has 96,722 on seven material surfaces, Donnager 118,361 on eight and Borealis 84,489 on eight. The Magnetar has 279,676 on eight, up from 266,148. All 20 visibility maps were rebuilt.
- A 1280 × 720 test drew each intact class at the same distance relative to its length. With detail selection off, the sum was 1,098,872 triangles. With a 72° lens and selection enabled, it was 662,701, down 39.7%. An 8° lens restored the full count on all 20 ships. Torn sections retain full detail. The index buffers add memory. In 60 unlit silhouette comparisons at 8.2 ship lengths, 176 of 56,635 covered pixels disappeared (0.31%). The worst view lost 28 of 971 pixels on the corvette (2.88%). These counts measure coverage, with a threshold of 0.25 on the red channel. They do not measure changes to color or shading.
- A 70-second 50v50 run with seed 3 and a control build without the new distance indices agreed on all 263 time-stamped events and battle totals, including 138 hits on wreckage. Pass 16 recorded 507. The first event difference appears at 15.7 seconds. With the new builder and finish in the old build, adding only the Borealis definition reproduced the new sequence through 23 seconds. Substituting just Truman, Donnager or Magnetar kept the previous sequence. Some game interactions use the drawn exterior. The exact contact behind the difference remains unconfirmed.
- Six short local server and client pairs agreed on the counts of one person adrift and eleven aboard, section mask 119, one separated piece and its initial velocity within each pair. Joint health differed slightly in network precision. The check does not compare individual crew identities. An earlier pass had an unexplained server crash.
- Crew and breach tests passed in Forward+ and OpenGL. One Forward+ crew test printed success and hung on exit. A repeat exited normally. The orbital lens check passed. The Magnetar, fracture, Borealis and Morrigan also rendered in OpenGL. WebGL remains untested.
- Contact checks covered both sides at 30, 60 and 120 Hz. The patient’s helmet moved 163 mm before contact. The shoulder compressed by 42–53 mm and the helmet turn trailed it by 125–208 ms. The largest triage hand gap was 0.437 mm. A separate stress test measured up to 0.66 mm.
- Godot audio checks passed headless and at movie frame 225. The four metal attacks span 230–1,358 Hz in spectral centroid over their first 90 ms, up from 629–704 Hz across three attacks. The raw fleet replay changed from −22.6 to −23.2 LUFS. True peak changed from −3.4 to −3.1 dBTP. Cached audio grew by 352,486 bytes. Median CPU time for headless startup and sound generation increased by 85 ms across three runs. A continuous burst can expose the 2.65-second loop.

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
| `4883e53` | 38.3 ms | 50.1 ms | 80.6 ms |
| `42b50b4` | 27.2 ms | 36.4 ms | 51.6 ms |
| `c39c3e6` | 30.6 ms | 41.8 ms | 56.1 ms |
| `d9bf0a9` | 38.6 ms | 49.6 ms | 120.9 ms |
| `d9bf0a9` repeat | 45.8 ms | 58.0 ms | 82.2 ms |
| `35d2f48` | 36.5 ms | 47.5 ms | 74.7 ms |
| `7847e41` | 46.3 ms | 72.4 ms | 114.2 ms |

In the full-size virtual window the median rose by 4.62 ms (about 24 to 22 frames per second), and the 95th percentile rose by 13.77 ms. This includes simulation, submission, presentation and screenshot readbacks. Fixed-step films hide these stalls. The shared machine and virtual display contribute to variation. The smaller window isolates part of the presentation cost while retaining a 1600 × 900 render.

| Build and window on Xvfb | Median frame | 95th percentile | 99th percentile | Median viewport GPU time |
| --- | ---: | ---: | ---: | ---: |
| Pass 16 at 1600 × 900 | 41.70 ms | 58.58 ms | 101.81 ms | 5.65 ms |
| Pass 17 at 1600 × 900 | 46.32 ms | 72.35 ms | 114.16 ms | 10.05 ms |
| Pass 17 at 400 × 225 | 16.42 ms | 30.24 ms | 65.96 ms | 5.61 ms |

The two pass 17 windows each recorded twelve 1600 × 900 images. Frames 97, 186 and 280 matched byte for byte. Nine later images differed, though both recorded the same 31 time-stamped events. The 400 × 225 result cannot predict native full-screen performance.

A separate control kept the pass 17 assets and skipped the distance index buffers. It used the same seed, 1,458 samples, 1600 × 900 viewport and 400 × 225 presentation with screenshots disabled. These are the four runs in order. Both control runs submitted 1,050,961 visible primitives at the median. Both runs with distance detail enabled submitted 850,357, a 19.1% reduction. The first control was much slower than the second, so these results do not establish a consistent GPU speedup.

| Distance detail | Median frame | 95th percentile | Median viewport GPU |
| --- | ---: | ---: | ---: |
| Off | 14.92 ms | 25.61 ms | 4.99 ms |
| On | 8.45 ms | 11.78 ms | 2.21 ms |
| On | 8.48 ms | 11.84 ms | 2.45 ms |
| Off | 9.68 ms | 15.81 ms | 2.34 ms |

Run these checks from the project root after importing the project. Movie capture, the visual tests and the benchmark need a display.

```sh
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
