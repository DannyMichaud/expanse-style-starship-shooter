# Realism review

Game build `e07e0c9` · Original `26be944` · 12 December 2026 · Pass 16

**7.96/10 in my live-action review, previously 7.84.** Local damage and joint response remains the only aspect of 17 at 8.5. None reaches 9.5. The two sound scores are carried forward pending a listening check. Independent AI reviews averaged **7.67 for exterior stills** and **7.55 for six crew and camera categories**. These subjective ratings do not establish a match to the show.

Compare the rows of windows along the Borealis as the camera moves in. The lighted rooms and open braces give a sense of the size of the ship. At the Donnager split, look for the exposed end of each deck between the folded plates. In the crew footage, watch the hand leave the patient’s shoulder, then the rear knee come up as the helper stands.

## How to read the scores

These are subjective developer ratings from stills, motion and audio evidence. This pass adds measurements of the stereo recordings. I could not audition the updated mixes here. At 6, the simulation is visible or audible at normal viewing distances. At 8, a favorable shot can pass for live action. At 8.5, that impression should survive ordinary changes in angle, speed and lighting. At 9.5 it should also hold up in an unedited close-up. Sound needs to work in isolation and in a busy battle. The style scores judge how well the original designs and sounds fit a grounded space drama. Exact correspondence to a particular production remains unverified.

| Aspect | /10 | Current result and remaining limits |
| --- | ---: | --- |
| Fleet silhouettes | 7.6 | Rows of recessed windows and open service rails give the large ships smaller landmarks. Many secondary fittings still have the proportions of blocks. |
| Magnetar | 7.8 | Overlapping scales and thin mineral seams vary the shoulders and jaw rims. The profile holds up better at a distance than the repeated ridges and bright tips in close-up. |
| Armor depth and surface finish | 7.9 | Paint holds its color in direct sun. Brushed repairs interrupt the mill marks and lighter armor. Rectangular tiling and ceramic bosses repeat across large faces. |
| Earth and orbital light | 8.1 | Cloud detail and the turn into night remain strong. The edge of the atmosphere forms a fairly even band across wide views. |
| Hull lighting and exposure | 7.7 | The hull layers separate best in grazing light. In frontal light the contrast falls and bright edges can shimmer. |
| Main drive and maneuvering jets | 7.8 | Maneuvering jets cancel when the commands oppose one another. More of the core shows against Earth. The long wakes can still resemble parallel streaks of smoke. |
| Impacts and venting | 7.9 | Smaller sparks and a narrower stream of gas keep more of the torn metal visible. The gas can still look too dense during release. |
| Local damage and joint response | 8.5 | Nearby components and connected joints take damage. Intact joints hold at zero health. The model uses predefined seams and simplified compartment volumes. |
| Fracture, debris and wreckage | 8.1 | The cooler torn edges expose separate floor joists, open bays and pieces of skin. Some folds look triangular and the final tear can still replace the initial shape visibly. |
| Interiors and deck layout | 8.1 | The repair kit, tethered headset, ceiling reflections and equipment recesses make the bay look occupied. The open floor and repeating panels give away larger rooms. |
| Suits, equipment and helmets | 8.1 | In close-up the collar has a separate locking mechanism, the masks vary, and glove and harness edges show wear. The body proportions still look too similar. |
| Crew movement and contact | 7.7 | The patient rests on a knee and boot. The helper lowers the kit and shifts weight onto the front foot to stand. The patient remains posed and longer walks still look regular. |
| Decompression and free drift | 8.2 | The tool and person separate in the gas, then tumble against Earth. Vapor covers a visible change from cabin to exterior. The pose remains continuous. |
| Camera and focus | 7.9 | The deck stays fixed through the tested walk and the camera follows the reader down toward the patient. Repeated centered moves still feel automated. |
| Visual style consistency | 7.7 | Smaller access routes and lighting tie the ships to the scale of the occupants. The largest ship fittings still look oversized against those cues. |
| SFX perspective and dynamics | 8.3 | Prior rating. The new mix protects nearby transients and isolates suit playback from distant events. The stereo transitions need a listening check. |
| SFX timbre and dramatic style | 7.9 | Prior rating. The metal contacts spread after the initial hit. The attacks still have similar spectra. Perceived weight and similarity to the production sound are unverified. |

## Evidence

The eight first-session menu and battle frames were saved before any graphics changes. The 28 paired views use that original menu or a clean rebuild of `26be944650b8d4aa0ddc8c64fa6947875d3cc4aa`, the parent of the first graphics commit. Four additional angles come from the same original orbit captures. Their first frames and the camera script matched the archived ones byte for byte. The first-session frames, existing baseline pairs and original stereo clip passed their SHA-256 checks. The captures are unretouched.

All 371 tracked files in the final test export matched `e07e0c9`. Eight local edits to controls, communications, the HUD and the menu stayed outside this build. The timing runs, exterior captures and fleet film are from `35d2f48`. The final change affected only the crew camera border, framing, recovery from a kneel and the contact test. The main crew clips use the final build.

- Godot 4.7.2 Forward+ rendered ship views at 1600 × 900, 60 fixed frames per second and seed 3. The HUD was hidden. Both builds used the same ship-relative orbit with a 35° field of view. The damage sequence used 34° and a scripted impact at frame 48. The contact position follows the hull. One joint was forced to fail at frame 100. The core inspection hides the separated piece. The 1280 × 720 corvette close-ups force one joint at frame 44.
- The menu uses the game’s 1920 × 1080 preview. The 50v50 comparison shows frame 97 with identical starting fleets and seed. The automatic observer chooses its own view. The 46-second movie records the game camera and stereo mix with the HUD hidden.
- The 7.3-second Borealis comparison runs the same 38° camera move in passes 15 and 16. The older build is on the left. These images specifically test the latest change. The gallery’s original-build comparisons remain separate.
- The original game had no F6 view. The crew films stage the tasks and viewpoint. They omit the first six setup frames at 30 fps. In the release film the camera switches from the captain to the engineer and a breach at about 7.8 seconds sends the engineer overboard. Release, debris and drift are simulated. The six-task film holds a patient in the bay to compare hand placement during different jobs. The movement clip uses a scripted approach.
- Pass 16 fleet comparisons play the old and revised takes at −22 LUFS. In the first pair the revised mix starts at 6.03 seconds. The second pair starts at 12.33 seconds with its revised take at 19.11. The separate range and vacuum comparison uses −24.4 LUFS and switches takes at 21.83 seconds. See the included audio notes for the event sequence.

- Two stereo comparisons at −22 LUFS play pass 14 followed by pass 15. The mechanic’s second take starts at 20.08 seconds. The suit’s second take starts at 21.83 seconds. In the workshop, listen for the ratchet to approach four seconds into each take and recede at 14.6 seconds. The suit sample holds effort steady in vacuum. Each take has the same gain adjustment throughout, apart from short edge fades.
- Older recordings retain their pass numbers. The flyby, drive range and 100-ship comparisons pair passes 13 and 14. The smaller flyby starts at zero and the larger one at 12 seconds. The original-build comparison follows the same drive, two hits, leak and break. The newer take moves inside the suit at 2.6 seconds.

The sound combines synthesis with [recorded hull contacts, tools and machinery](../assets/hull/README.md) and [mask breathing](../assets/suit/README.md). [Orbital imagery credits](../README.md) cover the desktop and Web maps. Contains modified EUMETSAT data.

### Independent viewing notes

One reviewer inspected 20 exterior shots, including an intermediate Borealis broadside before the rail was added. A second reviewer examined crew footage, stills, spectra and stereo measurements. Both reviewed areas outside their own implementation work. Audio playback was unavailable, so the two independent sound estimates are provisional and are excluded from the six-category crew average.

The crew review caught the helper rising in a fraction of a second and the exterior HUD showing faintly through the borders. The independent scores precede the changes to the stance transition and the opaque border. The first few frames showing the observer and crew selection were capture setup.

| Exterior stills | /10 | Crew and sound | /10 |
| --- | ---: | --- | ---: |
| Hull shape | 7.7 | Crew tasks | 7.4 |
| Scale | 7.2 | Interiors | 7.8 |
| Magnetar | 7.5 | Suits | 7.7 |
| Materials and depth | 7.1 | Movement | 6.9 |
| Lighting | 7.9 | Ejection | 8.0 |
| Drive effects | 7.5 | Camera | 7.5 |
| Earth | 8.6 | SFX perspective, provisional | 7.9 |
| Impact and fracture | 7.8 | SFX timbre, provisional | 7.0 |
| Debris | 7.7 | | |

## Checks

The hull suite covers 20 classes. It checks local damage to modules and joints, transmission across connected sections, ejection and the survival of intact joints at zero health. A queued failure that separates with a compartment can produce one visual flash on that piece. It cannot damage the remaining ship or trigger another break.

- Structural layouts, armor triangles, collision boxes, installed equipment and nozzle positions matched the previous build across all 20 classes. Two builds of every mesh and port list agreed. All 400 outlets passed the throat, rim and centerline tests. Reversal checks covered 120 changes of command.
- The Morrigan had obstructions in front of all 64 original window samples, including duplicates from overlapping strips. The revised hull has 22 unobstructed openings. The new test checks each fitted pane on the Morrigan, Nathan Hale, Anvil, Crucible and Borealis. Other classes also use hand-built glazing or organic surfaces. The check makes no claim about every pane on those ships.
- Conventional hulls total 699,791 triangles, previously 665,541. Truman has 89,705 on seven material surfaces, Donnager 115,670 on eight and Borealis 80,195 on eight. The Magnetar has 266,148 on eight, up from 251,064. Ten visibility maps changed.
- Two 70-second headless 50v50 runs with seed 3 agreed on all 299 time-stamped events and battle totals, including 507 hits on wreckage. Pass 15 had 759 hits. The first event difference appears at 15.7 seconds. Using only the new ship builder and Magnetar definition in pass 15 reproduced the new event sequence through 24 seconds. Some interactions use the outer mesh. The exact contact responsible remains unconfirmed.
- Six short local server and client pairs agreed on the counts of one person adrift and eleven aboard, section mask 119, one separated piece and its initial velocity within each pair. Joint health differed slightly in network precision. The check does not compare individual crew identities. An earlier pass had an unexplained server crash.
- The integrated crew and breach tests passed in Forward+ and OpenGL, along with the orbital lens test in Forward+. GPU memory ran low during parallel captures. Staggered runs of the Magnetar, fracture, Borealis and Morrigan succeeded in OpenGL. WebGL remains untested.
- Checks at 30, 60 and 120 Hz covered both sides. In the first quarter second after the helper released the patient the hips originally rose 359–360 mm out of 396 mm. The same test now measures 86–89 mm. Maximum knee pad gap was 0.013 mm, peak triage hand gap 0.424 mm and peak cuff gap 0.358 mm. Walking under 0.55 g and 2.8 g gave a step length of 0.491–0.651 m.
- Headless and 225-frame stereo audio checks passed. Twelve muted events while adrift used to affect subsequent breath variations. The difference between the control and test recordings fell from −38.2 to −101.6 dBFS RMS. Stereo impact samples use 511,556 additional bytes and the original pool of 20 voices. A quiet distant sound can be dropped when the pool is full.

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

At 1600 × 900 the new median was about 27 frames per second. This pair of runs took 2.62 ms longer per frame at the median on pass 16. The 95th percentile rose by 2.73 ms. These measurements include simulation, draw submission, presentation and image readbacks. The shared machine and virtual display contribute to the variation. The fixed-step movies hide real-time stalls.

| Build and window on Xvfb | Median frame | 95th percentile | 99th percentile | Median viewport GPU time |
| --- | ---: | ---: | ---: | ---: |
| Pass 15 at 1600 × 900 | 33.86 ms | 44.79 ms | 57.10 ms | 2.82 ms |
| Pass 16 at 1600 × 900 | 36.48 ms | 47.52 ms | 74.74 ms | 4.35 ms |
| Pass 16 at 400 × 225 | 13.65 ms | 26.28 ms | 41.04 ms | 4.04 ms |

Both pass 16 windows rendered the same 1600 × 900 viewport and saved 12 full-size screenshots each. Frames 97, 186 and 280 matched byte for byte across window sizes. The other nine differed. The smaller window tests virtual display overhead and cannot predict native full-screen speed.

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
