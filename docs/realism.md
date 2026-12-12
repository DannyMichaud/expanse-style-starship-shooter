# Realism review

Game build `d9bf0a9` · Original `26be944` · 12 December 2026 · Pass 15

**7.84/10 in my live-action review, previously 7.72.** Local damage and joint response is still the only aspect of 17 at 8.5. None reaches 9.5. Independent AI reviews averaged **7.61/10 for exterior stills** and **7.41/10 for crew footage and sound**. Those reviewers assessed different subsets before the last refinements. These subjective ratings do not establish a match to the show.

Start with the Magnetar’s jaw. The small jets now fire from separate openings alongside the running lights. Compare the top of the corvette in sunlight to the shaded Donnager to see where the scale still breaks down. In the crew films, watch how the operator’s head moves relative to the shoulders and how the hands meet the rising equipment. Listen for individual ratchet strokes as the camera moves closer, then the change to breathing and pulse during the breach.

## How to read the scores

These are subjective developer ratings from stills, motion and stereo recordings. At 6, the simulation is visible or audible at normal viewing distances. At 8, a favorable shot can pass for live action. At 8.5, that impression should survive ordinary changes in angle, speed and lighting. At 9.5 it should also hold up in an unedited close-up. Sound needs to work in isolation and in a busy battle. The style scores judge how well the original designs and sounds fit a grounded space drama. Exact correspondence to a particular production remains unverified.

| Aspect | /10 | Current result and remaining limits |
| --- | ---: | --- |
| Fleet silhouettes | 7.5 | Separate outlets and smaller lights make it easier to judge distances along a hull. Repeated chunky supports still make the largest ships look small. |
| Magnetar | 7.5 | Thruster recesses and lens housings follow the curve of the jaws. The smooth, evenly spaced ridges still look sculpted. |
| Armor depth and surface finish | 7.7 | Raised fittings interrupt the panel seams. The sheen changes across the upper rails. Broad faces could use more variation in wear and repair. |
| Earth and orbital light | 8.1 | Cloud shadows and the bright ocean give distance cues even behind a tumbling suit. The edge of the atmosphere repeats a soft blue strip. The coastline determines the shallows. |
| Hull lighting and exposure | 7.5 | Running lights have colored lenses and mounts. The unlit side of the Donnager holds its shape against Earth. Head-on light still flattens the Truman. |
| Main drive and maneuvering jets | 7.7 | Each jet clears its own bore. Turbulent layers move independently down the main exhaust. Multiple bright wakes can look too closely aligned against Earth. |
| Impacts and venting | 7.7 | The first flash gives way to a directional spray of hot chips and gas. A few jets of gas still look like smoke. |
| Local damage and joint response | 8.5 | Damage reaches nearby components and connected joints. Intact joints hold at zero health. The model uses predefined seams and simplified compartment volumes. |
| Fracture, debris and wreckage | 7.9 | Torn fairings and small tumbling fragments break up the larger silhouettes. The completed tear can replace the first fold visibly. Orange light lasts too uniformly along the cut. |
| Interiors and deck layout | 8.0 | Recessed stores, straps and overhead lifting gear distinguish the work bays. The repeated spacing and the open deck still look staged. |
| Suits, equipment and helmets | 7.9 | Eyes and lids vary under curved glass. Sleeves, masks and gloves support the work animation. Similar builds, collars and smooth skin still give away the models. |
| Crew movement and contact | 7.5 | The shoulders and arms counterbalance the stride while the helmet stays steadier. Boots hold the deck. The cadence repeats and the patient stays half-crouched through too much of the work. |
| Decompression and free drift | 8.2 | The camera clears the opening over several frames. Loose tools, gas and the suit separate as they drift. Even lighting can flatten the suit against Earth. |
| Camera and focus | 7.8 | The automatic view keeps the visor and grips clear of the brace. A manual orbit can still hide a hand, and the camera tracks a drifting suit too closely. |
| Visual style consistency | 7.5 | Practical lights, service access and exposed hardware carry through from the cabin to the hull. Gaps in scale and repeated fittings still separate the close-ups from the fleet views. |
| SFX perspective and dynamics | 8.3 | Tool detail comes forward on approach. Cabin sounds give way to suit conduction and breathing during release. The transition still relies on a small number of listening positions. |
| SFX timbre and dramatic style | 7.9 | Eight ratchet variations change the load and recoil. Breathing and pulse intervals vary with effort. The two-stroke working rhythm and heartbeat are still easy to anticipate. |

## Evidence

The eight first-session menu and battle frames were saved before any graphics changes. The 28 paired views use that original menu or a clean rebuild of `26be944650b8d4aa0ddc8c64fa6947875d3cc4aa`, the parent of the first graphics commit. Four additional angles come from the same original orbit captures. Their first frames and the camera script matched the archived ones byte for byte. The first-session frames, existing baseline pairs and original stereo clip passed their SHA-256 checks. The captures are unretouched.

All 371 tracked files in the tested export matched `d9bf0a9`. Eight local edits to controls, communications, the HUD and the menu stayed outside the export. The final timing runs, fleet still and three main crew films use this build. The exterior and cabin gallery, portraits and battle film were captured during integration. Detail views include closer inspections of the revised nozzles and lights. The last two commits changed crew motion, framing and deployable equipment.

- Godot 4.7.2 Forward+ rendered ship views at 1600 × 900, 60 fixed frames per second and seed 3. The HUD was hidden. Both builds used the same ship-relative orbit with a 35° field of view. The damage sequence used 34° and a scripted impact at frame 48. The contact position follows the hull. One joint was forced to fail at frame 100. The core inspection hides the separated piece. The 1280 × 720 corvette close-ups force one joint at frame 44.
- The menu uses the game’s 1920 × 1080 preview. The 50v50 comparison shows frame 97 with identical starting fleets and seed. The automatic observer chooses its own view. The 46-second movie records the game camera and stereo mix with the HUD hidden.
- The original build had no F6. The 17-second, 30 fps breach clip stages a task and the initial viewpoint, then triggers a breach eight seconds in. The game simulates release and drift. The six-task movie stages one operator and one patient in the same bay, with a pause between jobs and a zoom into and out of the work. The cuff fitting shows sizing against a sleeve. The separate movement film uses the automatic crew camera with a scripted approach. Side-by-side gait and slow-motion breach comparisons show intermediate animation checks.
- Two stereo comparisons at −22 LUFS play pass 14 followed by pass 15. The mechanic’s second take starts at 20.08 seconds. The suit’s second take starts at 21.83 seconds. In the workshop, listen for the ratchet to approach four seconds into each take and recede at 14.6 seconds. The suit sample holds effort steady in vacuum. Each take has the same gain adjustment throughout, apart from short edge fades.
- Older recordings retain their pass numbers. The flyby, drive range and 100-ship comparisons pair passes 13 and 14. The smaller flyby starts at zero and the larger one at 12 seconds. The original-build comparison follows the same drive, two hits, leak and break. The newer take moves inside the suit at 2.6 seconds.

The sound combines synthesis with [recorded hull contacts, tools and machinery](../assets/hull/README.md) and [mask breathing](../assets/suit/README.md). [Orbital imagery credits](../README.md) cover the desktop and Web maps. Contains modified EUMETSAT data.

### Independent viewing notes

One reviewer inspected 20 native-resolution stills. The other examined crew frames and contact sheets and listened to mono audio. That leaves stereo placement outside the independent review. The scores below precede the changes to the bright rim and dark triangle in a Magnetar jet, repeated light patches on the corvette, the sudden appearance of a waist-high work fixture and the abrupt camera transition through the breach.

| Exterior stills | /10 | Crew and sound | /10 |
| --- | ---: | --- | ---: |
| Hull shape | 8.3 | Crew tasks | 7.3 |
| Scale | 6.9 | Interiors | 7.4 |
| Magnetar | 7.1 | Suits | 7.2 |
| Materials and depth | 7.0 | Movement | 6.7 |
| Lighting | 7.6 | Ejection | 8.0 |
| Drive effects | 7.5 | Camera | 7.2 |
| Earth | 8.6 | SFX perspective | 8.2 |
| Impact and fracture | 7.9 | SFX timbre | 7.3 |
| Debris | 7.6 | | |

## Checks

The hull suite covers 20 classes. It checks local damage to modules and joints, transmission across connected sections, ejection and the survival of intact joints at zero health. A queued failure that separates with a compartment can produce one visual flash on that piece. It cannot damage the remaining ship or trigger another break.

- Structural layouts, armor, collision boxes and equipment matched the previous build. The maneuvering nozzles moved. Probes initially found 78 obstructed centerlines. All 400 now clear the exterior, and repeated mesh and mounting checks agreed across all 20 classes.
- Conventional hulls total 665,541 triangles, previously 620,226. Truman has 88,009 in seven material surfaces and Donnager 102,498 in eight. The Magnetar has 251,064. All 20 ships have fresh visibility maps. Engineering gained 12,034 triangles with the same light and instance counts.
- Each group of five small fragments uses 32 triangles and 26 vertices. The pool stayed within 1,536 entries per livery during 10,000 insertions. These visual fragments have no effect on the joint rules.
- Two headless 70-second 50v50 simulations with seed 3 agreed on battle events and totals, including 759 hits on wreckage. Pass 14 recorded 611. Events between builds diverged around 39.6 seconds. Some contacts depend on hull geometry. The cause of the first divergence remains unconfirmed.
- Six short local server and client pairs agreed on one person adrift, eleven aboard, section mask 119, one separated piece and its initial velocity within each pair. The comparison checked counts and did not identify individual crew. Joint health differed slightly in network precision. An earlier pass had one unexplained server crash.
- The breach and crew views passed in Forward+ and OpenGL. Orbital lens checks passed in Forward+. WebGL was not tested.
- Contact checks at 30, 60 and 120 Hz covered both sides, 0.55 g and 2.8 g. Peak-to-peak helmet motion fell from 336–345 to 89–102 mm and peak bank from 6.9–8.8° to 0.8°. Free wrist variation rose from 97–121 to 270–311 mm. Maximum planted boot drift was 0.008 mm.
- Headless and 225-frame stereo sound checks passed. At steady effort the 26.7-second vacuum tests each contained 37 pulse peaks. The standard deviation of pulse intervals rose from 34 to 44 ms. Inhale interval deviation rose from 277 to 385 ms over eight intervals. The 24-second flyby retained all four drive, flow, maneuver and vent loop recordings byte for byte.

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

The new build ran at about 26 and 22 frames per second at the median. In the first pair, median frame time rose 6.99 ms and the 95th percentile rose 6.73 ms. Running pass 15 first in a second pair reduced the median difference to 2.23 ms and the 95th percentile difference to 3.00 ms. Both comparisons favor pass 14 for frame time. The GPU timings moved in opposite directions. The full-size runs include simulation, draw submission, presentation, scheduling and screenshot readbacks. The virtual display and other work on the same machine contribute to the variation. The fixed-step movies hide real-time stalls.

| Build and window on Xvfb | Median frame | 95th percentile | 99th percentile | Median viewport GPU time |
| --- | ---: | ---: | ---: | ---: |
| Pass 14 at 1600 × 900, first pair | 31.59 ms | 42.84 ms | 63.25 ms | 3.23 ms |
| Pass 15 at 1600 × 900, first pair | 38.58 ms | 49.57 ms | 120.86 ms | 2.83 ms |
| Pass 14 at 1600 × 900, reverse order | 43.52 ms | 55.03 ms | 79.67 ms | 3.04 ms |
| Pass 15 at 1600 × 900, reverse order | 45.75 ms | 58.03 ms | 82.18 ms | 3.34 ms |
| Pass 15 at 400 × 225 | 20.73 ms | 31.52 ms | 53.74 ms | 2.60 ms |

Both window sizes rendered the same 1600 × 900 viewport and saved 12 full-size screenshots each. Three of 12 frames matched byte for byte across window sizes, at frames 97, 186 and 280. Comparing the two full-size runs of pass 15 also produced three exact matches, at 97, 186 and 483. Treat later images as variable across runs. The smaller window tests virtual display overhead and cannot predict native full-screen speed.

Run these checks from the project root after importing the project. Movie capture, the visual tests and the benchmark need a display.

```sh
godot --headless -s tools/check_crew_contact.gd
godot --headless --fixed-fps 60 -s tools/check_hulls.gd -- --autotest --seed=3 --ship=corvette
godot --headless --fixed-fps 60 -s tools/check_sfx.gd -- --autotest --seed=3 --ship=corvette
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
