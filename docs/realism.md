# Realism review

Game build `c39c3e6` · Original `26be944` · 12 December 2026

**7.72/10 in my live-action review, previously 7.69.** Local damage and joint response is the only one of 17 aspects at 8.5. None reaches 9.5. Two independent AI reviews averaged **7.11/10 for exterior stills** and **7.45/10 for crew footage and sound**. The reviewers assessed different subsets. These subjective ratings do not establish a match to the show.

Compare Truman in direct light with Donnager in shadow. Look for the scale of the equipment along the sides, then check the Magnetar’s tapered jaws against the horizon. In the breach film, watch the operator’s eyes behind the gauge reflection. Listen to the change from machinery to breath and pulse at eight seconds. The flyby recording pairs small and large ships at matched loudness.

## How to read the scores

These are subjective developer ratings from stills, motion and stereo recordings. At 6, the simulation is visible or audible at normal viewing distances. At 8, a favorable shot can pass for live action. At 8.5, that impression should survive ordinary changes in angle, speed and lighting. At 9.5 it should also hold up in an unedited close-up. Sound needs to work in isolation and in a busy battle. The style scores judge how well the original designs and sounds fit a grounded space drama. Exact correspondence to a particular production remains unverified.

| Aspect | /10 | Current result and remaining limits |
| --- | ---: | --- |
| Fleet silhouettes | 7.3 | Smaller fittings and grouped maintenance bays help sell the capital ships’ size. Repeated chunky supports and bright markers still give away the scale. |
| Magnetar | 7.4 | The jaws taper, the longer arches fork, and matte shoulders contrast with glazed ridges. Repeated surface fittings and hard points of light look manufactured against the organic shell. |
| Armor depth and surface finish | 7.5 | Recesses and raised grips cast their own shadows. Pale paint shows panel variation in direct light. Wear remains too regular and projected seams sometimes cross fittings. |
| Earth and orbital light | 8.0 | Cloud shadows, the atmospheric rim and reflected sky give the water depth. The soft blue outline repeats. Shallows are inferred from the shoreline. |
| Hull lighting and exposure | 7.4 | The Donnager holds a strong silhouette against the planet. Direct light on broad faces gives less tonal separation, especially on the Truman. |
| Main drive and maneuvering jets | 7.3 | Luminous centers sit inside the bells. Closely grouped drive beams look too similar. Some maneuvering jets appear to emerge from one bright point. |
| Impacts and venting | 7.6 | The puncture throws directional sparks. Vents now originate on the irregular torn surfaces. Their flow can still resemble smoke. |
| Local damage and joint response | 8.5 | Damage reaches nearby components and connected joints. Intact joints hold at zero health. The model uses predefined seams and simplified compartment volumes. |
| Fracture, debris and wreckage | 7.8 | Skin folds differ on opposite sides. Late chips leave the rotating faces. Detail can still change visibly as the worker finishes. Smaller rectangular pieces repeat. |
| Interiors and deck layout | 8.0 | Air bottles, power panels, recessed displays and worn traffic lanes distinguish work areas. The bays remain evenly spaced and the open floor can look empty. |
| Suits, equipment and helmets | 7.9 | Eyes blink and track behind the curved shield above a breathing mask. Hands follow the grips and tools. Skin, collars and body proportions still look too similar. |
| Crew movement and contact | 7.4 | Boots roll from heel to toe and the torso shifts with braking. The shoulder moves before the patient’s helmet. Hip sway and arm swing still repeat mechanically. |
| Decompression and free drift | 8.1 | Gas, tools and a tumbling suit follow separate paths through the opening. Even light on the drifting suit can flatten it against Earth. |
| Camera and focus | 7.6 | Working distance changes with the task. The brace post can block the operator during an orbit. The camera follows a drifting suit too precisely. |
| Visual style consistency | 7.3 | Functional cabin fittings and varied armor finishes help establish an industrial setting. Large ship details and repeated ports weaken the impression of scale. |
| SFX perspective and dynamics | 8.3 | Observer sound separates frame vibration and exhaust. Retreat changes the balance and level. Moving closer within the cabin has a weaker effect. |
| SFX timbre and dramatic style | 7.9 | The smaller ship has a higher mechanical note, while the larger hull carries more bass. The ratchet and the intervals between breaths and pulses still repeat. |

## Evidence

The eight first-session menu and battle frames were saved before any graphics changes. The 28 paired views use that original menu or a clean rebuild of `26be944650b8d4aa0ddc8c64fa6947875d3cc4aa`, the parent of the first graphics commit. Four additional angles come from the same original orbit captures. Their first frames and the camera script matched the archived ones byte for byte. The first-session frames, existing baseline pairs and original stereo clip passed their SHA-256 checks. The captures are unretouched.

All 371 tracked files in the game export matched `c39c3e6`. Eight local edits to the controls, communications, HUD and menu stayed outside this build. The timing, fleet film and forced separation sequences use that revision. The crew recordings, portraits and intact ship views use the integrated build `01051ae`. The additional close-up of the Magnetar jaw comes from an isolated hull inspection during development. The last change affects the exposed faces of separated ships while the full tear mesh is still being built.

- Godot 4.7.2 Forward+ rendered ship views at 1600 × 900, 60 fixed frames per second and seed 3. The HUD was hidden. Both builds used the same ship-relative orbit with a 35° field of view. The damage sequence used 34° and a scripted impact at frame 48. The contact position follows the hull. One joint was forced to fail at frame 100. The core inspection hides the separated piece. The 1280 × 720 corvette close-ups force one joint at frame 44.
- The menu uses the game’s 1920 × 1080 preview. The 50v50 comparison shows frame 97 with identical starting fleets and seed. The automatic observer chooses its own view. The 46-second movie records the game camera and stereo mix with the HUD hidden.
- The original build had no F6. The 17-second, 30 fps breach clip stages a task and the initial viewpoint, then triggers a breach eight seconds in. The game simulates release and drift. The six-task movie stages one operator and one patient in the same bay, with a pause between jobs and a zoom into and out of the work. The cuff fitting shows sizing against a sleeve. The separate full-body inspection circles the lever.
- Three stereo comparisons cover flyby size, drive range and the 100-ship event and camera trace. Each segment is matched to −22 LUFS, with pass 13 followed by pass 14. The smaller flyby starts at zero and the larger one at 12 seconds. The earlier comparisons retain their pass numbers. The original-build audio comparison follows the same drive, two hits, leak and break. The updated recording moves inside the suit at 2.6 seconds.

The sound combines synthesis with [recorded hull contacts, tools and machinery](../assets/hull/README.md) and [mask breathing](../assets/suit/README.md). [Orbital imagery credits](../README.md) cover the desktop and Web maps. Contains modified EUMETSAT data.

### Independent viewing notes

The exterior reviewer inspected stills and detail crops. The crew reviewer inspected frames from the three crew clips and listened in mono to the clips and sound comparisons. Stereo placement and an exact production match remain unverified.

One still showed a flat gray closure on the forward half of the Donnager at frame 125. Other runs showed the completed tear at the same time. The reviewer’s scores precede the fix. I reproduced the delay and tested the revised version with the two halves finishing separately. Large end plates now buckle while the full cut is pending. The final mesh still replaces that first layer in one update.

| Exterior stills | /10 | Crew and sound | /10 |
| --- | ---: | --- | ---: |
| Hull shape | 7.8 | Crew tasks | 7.3 |
| Scale | 6.5 | Interiors | 7.6 |
| Magnetar | 7.0 | Suits | 7.3 |
| Materials and depth | 6.7 | Movement | 6.6 |
| Lighting | 7.2 | Ejection | 7.9 |
| Drive effects | 6.9 | Camera | 7.2 |
| Earth | 8.0 | SFX perspective | 8.2 |
| Impact and fracture | 7.3 | SFX timbre | 7.5 |
| Debris | 6.6 | | |

## Checks

The hull suite covers 20 classes. It checks local damage to modules and joints, transmission across connected sections, ejection and the survival of intact joints at zero health. A queued failure that separates with a compartment can produce one visual flash on that piece. It cannot damage the remaining ship or trigger another break.

- Structural layouts, armor, collision boxes and mounted equipment matched the previous release on all 20 classes. The 70-second 50v50 simulation counted 611 hits on wreckage before and after the immediate plate fix. A sweep of 152 joint sides checked 2,077,660 fracture faces for winding, area and finite coordinates. The hull test separately checks the initial folds on each isolated section.
- Six local server and client pairs agreed on one drifting person, eleven aboard, section mask 119, one separated piece and its initial velocity within each pair. Joint health differed slightly in network precision. These are six-second local tests. An earlier pass had one unexplained server crash.
- Conventional hulls total 620,226 triangles, up from 564,504. Truman has 85,425 in seven material surfaces, Donnager 99,832 in eight. The Magnetar has 244,416. Its new tips are cosmetic and extend up to 13 m beyond the previous ends. The collision geometry stayed fixed. The 16 modified hulls have new visibility maps.
- The isolated 18° Earth view at 1600 × 900 took 0.342 ms median GPU time over 120 samples on an RTX 4080, previously 0.314 ms. The ocean and cloud shading uses the existing maps. Repeated fixed views were byte-identical. The full game’s breach and F6 checks passed in Forward+ and OpenGL, as did the orbital camera checks in Forward+. WebGL was not tested.
- Contact checks at 30, 60 and 120 Hz covered both sides, 0.55 g and 2.8 g. In the walking test, each boot struck heel-first and rolled off the toe three times. Step length ranged from 0.510 to 0.633 m. Maximum planted drift at 30 Hz fell from 3.426 to 0.007 mm. Natural movement still requires visual judgment.
- Headless and 225-frame stereo sound tests passed. In the controlled flyby the 35–100 Hz share of the signal was 25.5% for the 44 m ship and 64.6% for the 485 m ship. The drive fell 12.1 dB during withdrawal, previously 8.1 dB. The model uses hull length as a proxy for size. A newly synthesized layer took about 128 ms to generate once on the loaded test machine.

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

The median corresponds to about 33 frames per second. The back-to-back full-size runs differed by 2.51 ms at the median in favor of the new build. Its 95th percentile was 1.87 ms slower. The timing includes simulation, draw submission, presentation, scheduling and image readbacks. Shared workstation load varies. One comparison cannot establish a repeatable speed change. The fixed-step movies hide real-time stalls.

| Build and window on Xvfb | Median frame | 95th percentile | 99th percentile | Median viewport GPU time |
| --- | ---: | ---: | ---: | ---: |
| 02dfffa at 1600 × 900 | 33.11 ms | 39.97 ms | 57.83 ms | 3.51 ms |
| c39c3e6 at 1600 × 900 | 30.60 ms | 41.84 ms | 56.06 ms | 3.11 ms |
| c39c3e6 at 400 × 225 | 20.80 ms | 31.24 ms | 56.81 ms | 2.71 ms |

The last two runs rendered the same 1600 × 900 viewport and saved 12 full-size screenshots. Frames 97, 186 and 280 matched byte for byte. The smaller window tests virtual display overhead and cannot predict native full-screen speed.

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
