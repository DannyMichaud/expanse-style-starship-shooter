# Realism review

Game build `585ee05` · Original `26be944` · 12 December 2026

**7.69/10 in my live-action review, up from 7.48.** Local damage and joint response is the only one of 17 aspects I rate at least 8.5. None reaches 9.5. Two independent AI reviews averaged **7.3/10 for exterior stills** and **7.9/10 for crew footage and sound**. Each reviewer assessed a different subset. The ratings are subjective and do not establish a match to the show.

Compare the Truman in full sun with the Donnager in grazing light. Look for the stepped joint on the Truman and the narrow glazed decks on the Donnager. Inspect all six luminous centers on the Magnetar from the rear. In the six-task film, watch the patient’s shoulder and helmet respond to the glove. Listen to the abrupt change in perspective at eight seconds in the breach film.

## How to read the scores

These are subjective developer ratings from stills, motion and stereo recordings. At 6, the simulation is visible or audible at normal viewing distances. At 8, a favorable shot can pass for live action. At 8.5, that impression should survive ordinary changes in angle, speed and lighting. At 9.5 it should also hold up in an unedited close-up. Sound needs to work in isolation and in a busy battle. The style scores judge how well the original designs and sounds fit a grounded space drama. Exact correspondence to a particular production remains unverified.

| Aspect | /10 | Current result and remaining limits |
| --- | ---: | --- |
| Fleet silhouettes | 7.2 | The split bow, recessed collar, pod jackets and tapered shrouds separate the larger ships. Large brackets and trim still occupy similar proportions on a corvette and a capital ship. |
| Magnetar | 7.3 | The grain now follows the curved flanks. Asymmetric lips surround the recessed fittings and the blue channels recede under the folds. Several tips look blunt and the shoulders have a similar gloss. |
| Armor depth and surface finish | 7.3 | Tile beds, recessed grips, aged coatings and worn edges read well in close views. Some grilles repeat, and streaks across painted panels still show too little distinction between paint and metal. |
| Earth and orbital light | 7.9 | The atmospheric rim, twilight and clouds hold up in orbit. The view straight down still shows even blue water and flat cloud cover. The sky model was unchanged in this pass. |
| Hull lighting and exposure | 7.4 | SMAA softens bright stair steps. Worn pale panels keep their edges in daylight. Grazing highlights look more natural than direct sun on the Truman. |
| Main drive and maneuvering jets | 7.4 | Exhaust begins at the modeled throat of every bell. The mantle varies between drives and strands drift from the core. Aft views can still resemble a cluster of spotlights. |
| Impacts and venting | 7.6 | A pressure surge follows the puncture and a single directional flash scatters cooler dust. Smoke-like curling persists, and shadowed dust is faint in OpenGL. |
| Local damage and joint response | 8.5 | Nearby components and connected joints take damage. Intact joints hold at zero health. The simulation still uses defined attachment points and simplified compartment volumes. |
| Fracture, debris and wreckage | 7.7 | Folded and weathered flakes tumble among identifiable debris. Large pieces move rigidly and the smaller chips are concentrated at the break. |
| Interiors and deck layout | 7.9 | Curved plumbing, recessed monitor glass, patch leads and moving attitude scales give work areas distinct functions. The six-bay layout and exceptionally clean floor still repeat. |
| Suits, equipment and helmets | 7.9 | The shoulder yoke gathers as the arm lifts. Pads roll with the fingers and glove poses vary with load. Body proportions remain similar and the dark visors can look empty. |
| Crew movement and contact | 7.5 | Touch shifts the patient’s shoulder before the helmet turns. The worker moves across the boots on a loaded stroke. The walk remains upright and the unassisted slump follows a timed cycle. |
| Decompression and free drift | 8.2 | The suit tucks and reaches again after release, with the released tool and scattered debris on separate paths. Sudden changes in shadow and fill light still weaken the effect. |
| Camera and focus | 7.7 | Working distance and offset vary with the task. The wrists stay visible in the normal work view. The wider orbit can hide a grip behind the post, and the drifting suit is tracked very precisely. |
| Visual style consistency | 7.2 | Distinct station hardware, suit seams and surface wear reinforce the industrial setting. The large hulls still look miniature in some daylight shots. |
| SFX perspective and dynamics | 8.2 | The breach goes from hull impact and cabin air to close breathing and pulse. Changes in interior distance are subtle. The exterior mix still takes cinematic liberties. |
| SFX timbre and dramatic style | 7.8 | The latch, ratchet and stop are easier to distinguish with shorter sleeve sounds. Some rasps and breath intervals repeat. Recorded surfaces and air approximate cloth. |

## Evidence

The eight first-session menu and battle frames were saved before any graphics changes. The 28 paired views use that original menu or a clean rebuild of `26be944650b8d4aa0ddc8c64fa6947875d3cc4aa`, the parent of the first graphics commit. Four additional angles come from the same original orbit captures. Their first frames and the camera script matched the archived ones byte for byte. The first-session frames, existing baseline pairs and original stereo clip passed their SHA-256 checks. The captures are unretouched.

All 369 tracked files in the final test export matched `585ee05`. Local work in progress on the HUD, controls and communications stayed outside this build. Fleet timings and the fleet film use `42b50b4`. The final game commit changes close-up crew fixtures and their tests. The six-task, walk and ejection films use the final build. Cabin, equipment and role inspections were captured during integration.

- Godot 4.7.2 Forward+ rendered ship views at 1600 × 900, 60 fixed frames per second and seed 3. The HUD was hidden. Both builds used the same ship-relative orbit with a 35° field of view. The damage sequence used 34° and a scripted impact at frame 48. The contact position follows the hull. One joint was forced to fail at frame 100. The core inspection hides the separated piece. The 1280 × 720 corvette close-ups force one joint at frame 44.
- The menu uses the game’s 1920 × 1080 preview. The 50v50 comparison shows frame 97 with identical starting fleets and seed. The automatic observer chooses its own view. The 46-second movie records the game camera and stereo mix with the HUD hidden.
- The original build had no F6. The 17-second, 30 fps breach clip stages a task and the initial viewpoint, then triggers a breach eight seconds in. The game simulates release and drift. The six-task movie stages one operator and one patient in the same bay, with a pause between jobs and a zoom into and out of the work. The cuff fitting shows sizing against a sleeve. The separate full-body inspection circles the lever.
- Equipment, crew work and release comparisons play the previous and current mixes in that order. Their samples are matched to −22 LUFS so loudness does not decide the comparison. The gallery labels earlier breathing, equipment and observer recordings by pass. The original-build audio comparison follows the same drive, two hits, leak and break. The updated recording moves inside the suit at 2.6 seconds.

The sound combines synthesis with [recorded hull contacts, tools and machinery](../assets/hull/README.md) and [mask breathing](../assets/suit/README.md). [Orbital imagery credits](../README.md) cover the desktop and Web maps. Contains modified EUMETSAT data.

### Independent viewing notes

The exterior reviewer inspected stills at native resolution. The crew reviewer inspected frames and motion sequences in the three clips and listened to the full audio and isolated comparisons in mono. The review did not judge stereo placement or compare the game to production footage.

Two findings prompted follow-up changes. Several jets started beside dark apertures in a rear view. The fixed offset is now replaced by the first ring of each modeled bell. The jack at 11.4 seconds and gauge at 21.7 seconds rose fully extended through the deck. Both now unfold or rise on five nested stages. The scores below precede those fixes.

| Exterior stills | /10 | Crew and sound | /10 |
| --- | ---: | --- | ---: |
| Hull shape | 7.8 | Crew tasks | 7.8 |
| Scale | 6.5 | Interiors | 7.7 |
| Magnetar | 7.1 | Suits | 7.8 |
| Materials and depth | 6.6 | Movement | 7.2 |
| Lighting | 7.5 | Ejection | 8.4 |
| Drive effects | 6.9 | Camera | 7.9 |
| Earth | 8.1 | SFX perspective | 8.6 |
| Impact and fracture | 8.0 | SFX timbre | 7.9 |
| Debris | 7.2 | | |

## Checks

The hull suite covers 20 classes. It checks local damage to modules and joints, transmission across connected sections, ejection and the survival of intact joints at zero health. A queued failure that separates with a compartment can produce one visual flash on that piece. It cannot damage the remaining ship or trigger another break.

- Structural, armor, collision and equipment data for all 20 classes matched the previous release. The headless 70-second 50v50 test recorded 223 hits on wreckage. A deliberately weakened joint held at 92% damage. Its failure released one corvette section and a directional cloud, using 21 of 1,344 dust slots and 163 of 768 metal spray slots. Small debris is visual only.
- Six local server and client pairs agreed on one drifting person, eleven aboard, section mask 119, one separated piece and its initial velocity. A distant joint showed a small rounding difference. An auxiliary WebSocket port was occupied in one run, which still passed over UDP. Both listeners started in the two reruns after the exhaust fix. A prior server worker crash has not recurred in these tests. Its cause remains unresolved.
- The 17 conventional hulls total 564,504 triangles, up from 544,774. The Truman has 76,915 in seven material surfaces and the Donnager 84,356 in eight. The Magnetar has 241,176 in eight. Its isolated checks found no degenerate or reversed faces in 215,508 loft triangles. All 4,320 window and 2,528 channel probes were clear.
- All 62 exhaust origins matched the first ring of their respective liners. The light cruiser test checks the stream, glow and flare at full and quarter throttle and through changes in level of detail. Restoring the old offset failed this check. Rear views of the Magnetar confirm that all six columns meet the lit centers in Forward+ and OpenGL.
- Forward+ uses SMAA after 4× multisampling on the main battle view. It avoids reusing past frames at a camera cut. The motion and contact tests passed, as did the breach and F6 checks in both Forward+ and OpenGL. The shutter and extra contact shading remain exclusive to Forward+. WebGL was not tested.
- Contact tests covered both sides at 30, 60 and 120 Hz. The patient’s shoulder yielded 34.6–41.5 mm and the helmet followed 167–183 ms later. The lever stroke shifted weight laterally by 125–200 mm. The three fixtures kept their bases fixed. Their moving parts cleared the floor by at least 58.5 mm. Wide views can still show stowed fixtures appearing at task boundaries.
- In the 1280 × 720 camera test, helmet and wrist centers stayed in frame for 576 work samples. Peak task rotation fell from 73.51°/s to 58.58°/s. The view traveled through a larger total arc. Peak exterior rotation held at 37.07°/s. The 330-step drift test checked the simulated trajectory and spin and required at least 35 cm of travel per wrist in the suit frame from seconds seven through eleven.
- Headless and 225-frame stereo checks passed. With the fan isolated, sound after two slate contacts fell by 7.1 and 4.4 dB RMS. The tail after the tester seated fell by 3.9 dB. In the matched 935-frame task sequences, integrated loudness moved from −36.0 to −36.8 LUFS. The matched breach samples went from −29.7 to −29.9 LUFS. The exterior mix was unchanged.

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

The current median corresponds to about 37 frames per second. Timings include simulation, draw submission, presentation, scheduling and readbacks. A fixed-step movie hides real-time stalls.

The two game builds ran back to back. The new build’s median frame took 0.96 ms less and the 95th percentile took 1.18 ms more. Median viewport GPU time rose by 0.17 ms. Load on the shared workstation varies. This pair alone cannot establish a repeatable speed change.

| Build and window on Xvfb | Median frame | 95th percentile | 99th percentile | Median viewport GPU time |
| --- | ---: | ---: | ---: | ---: |
| 4883e53 repeat at 1600 × 900 | 28.12 ms | 35.23 ms | 65.43 ms | 2.78 ms |
| 42b50b4 at 1600 × 900 | 27.16 ms | 36.41 ms | 51.58 ms | 2.95 ms |
| 42b50b4 at 400 × 225 | 12.51 ms | 17.60 ms | 31.80 ms | 1.81 ms |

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
