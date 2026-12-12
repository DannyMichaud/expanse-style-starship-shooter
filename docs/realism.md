# Realism review

Game build `c06865c` · Original `26be944` · 12 December 2026 · Pass 18

**8.15/10 overall, up from 8.06.** Local damage and joint response is the only one of 17 categories at 8.5. None reaches 9.5. Walking and braking still give away the animation most often.

In the formation comparison, look for the smaller escort above and behind the foreground ship. In the cabin, watch the band stay on the patient as the tool comes away. In the breach film, follow the opening around the suit as it crosses the hull. For the clearest audio difference, compare the repeated clatter at a fixed distance.

## How to read the scores

These are subjective developer ratings from stills, motion and audio evidence. For pass 18 I listened to excerpts of the stereo comparisons and examined the measured loudness and repetition. At 6, the simulation is visible or audible at normal viewing distances. At 8, a favorable shot can pass for live action. At 8.5, that impression should survive ordinary changes in angle, speed and lighting. At 9.5 it should also hold up in an unedited close-up. Sound needs to work in isolation and in a busy battle. The style scores judge how well the original designs and sounds fit a grounded space drama. Exact correspondence to a particular production remains unverified.

| Aspect | /10 | Current result and remaining limits |
| --- | ---: | --- |
| Fleet silhouettes | 7.9 | The paired gantries, pressure vessels, watch deck and open galleries give the largest ships recognizable human-scale landmarks. The smaller fixtures are still boxy. |
| Magnetar | 8.1 | Asymmetric fans fold around the bow, short bands of light mark the galleries and the jaw plates vary in size. Some folds intersect abruptly. Too many ridges still catch the same clean highlight. |
| Armor depth and surface finish | 8.2 | Recessed service rails cast real shadows. Mismatched plates and continuous scratches break up the pattern across bevels. Hard sunlight still reveals repeated panels on the broad flanks. |
| Earth and orbital light | 8.1 | Cloud detail and the turn into night remain strong. The edge of the atmosphere forms a fairly even band across wide views. |
| Hull lighting and exposure | 8.0 | Direct light now picks out smaller changes in roughness and the corners of fittings are less conspicuous. Some shadowed hulls almost disappear against space. |
| Main drive and maneuvering jets | 8.0 | The bright centers sit inside the bells and narrow filaments shear apart downstream. The aft view still shows a row of similar blue discs. OpenGL loses some detail in the brightest centers. |
| Impacts and venting | 8.1 | The bright impact dies down to a more continuous jet of gas. A thin bright core and fading violet fringe replace the broad flat trail. Some impact flashes end in a straight line against the hull. |
| Local damage and joint response | 8.5 | Nearby components and connected joints take damage. Intact joints hold at zero health. The model uses predefined seams and simplified compartment volumes. |
| Fracture, debris and wreckage | 8.3 | Outer plating tears away in stages at a failed joint and exposes the decks. The first uncached break can wait for the mesh worker. Angular fragments repeat. |
| Interiors and deck layout | 8.2 | Pipework, seats and equipment look built into the walls. The empty center of the bay and the way the brace rises through the floor still look staged. |
| Suits, equipment and helmets | 8.2 | The eyes converge on the tester, the lids follow the gaze, and brow and mask profiles vary by role. Similar body shapes and stiff faces are still apparent in a group. |
| Crew movement and contact | 7.9 | The planted boot holds under changing loads. The helper closes a cuff and leaves it attached after withdrawing the tool. The stride is still regular and the torso stays too upright as the feet brake. |
| Decompression and free drift | 8.3 | The torn wall stays in view while the tool and crew member leave separately. Cabin light drops quickly on exit. Rear and oblique views can hide the opening in vapor. |
| Camera and focus | 8.3 | The camera keeps a large ship near the lens during formation shots and follows a failing ship independently. Tracking of the person in free drift is still too centered. |
| Visual style consistency | 8.0 | Small lights, fittings and surface wear give the fleet a more consistent scale. Faces, repeating walls, and the clean edges of some flashes still look synthetic. |
| SFX perspective and dynamics | 8.3 | The recorded fleet mix separates foreground hits from distant clatter. Suit breathing and a soft pulse take over after the break. The breathing rhythm becomes predictable. |
| SFX timbre and dramatic style | 8.1 | The sustained clatter varies in speed and rhythm. Four stereo discharges range from sharp cracks to deeper double knocks. One hollow metallic sound still recurs in long bursts. |

## Evidence

The eight first-session menu and battle frames were saved before any graphics changes. The 28 paired views use that original menu or a clean rebuild of `26be944650b8d4aa0ddc8c64fa6947875d3cc4aa`, the parent of the first graphics commit. Four additional angles come from the same original orbit captures. Their first frames and the camera script matched the archived ones byte for byte. The first-session frames, existing baseline pairs and original stereo clip passed their SHA-256 checks. The captures are unretouched.

All 378 tracked files in the game export matched `c06865c` before the scorecard update. Eight local edits to controls, communications, the HUD and the menu stayed outside the build. The comparison films isolate different changes within the pass. Only the original-build pairs and the eight first-session screenshots represent the game before this project began. The exterior and cabin tests ran before the last camera adjustment to breakup shots. The hull suite and the full 50v50 film ran again after that change.

- Godot 4.7.2 Forward+ rendered ship views at 1600 × 900, 60 fixed frames per second and seed 3. The HUD was hidden. Both builds used the same ship-relative orbit with a 35° field of view. The damage sequence used 34° and a scripted impact at frame 48. The contact position follows the hull. One joint was forced to fail at frame 100. The core inspection hides the separated piece. The 1280 × 720 corvette close-ups force one joint at frame 44.
- The menu uses the game’s 1920 × 1080 preview. The 50v50 comparison shows frame 97 with identical starting fleets and seed. The automatic observer chooses its own view. The 46-second movie records the game camera and stereo mix with the HUD hidden.
- The 3.2-second formation film runs the old and new camera on the same simulation at 30 fps. The 6.3-second breakup film compares two camera revisions within pass 18. At about 32 seconds in the full movie the Prism loses three outer sections. The joint and impact films show the old and revised effects at quarter speed. The crew comparisons show passes 17 and 18. In all seven the earlier take is on the left. The earlier Borealis and triage comparisons show passes 16 and 17.
- The original game had no F6 view. The crew films stage the tasks and viewpoint. They omit the first six setup frames at 30 fps. In the release film the camera switches from the captain to the engineer and a breach at about 7.8 seconds sends the engineer overboard. Release, debris and drift are simulated. The six-task film holds a patient in the bay to compare hand placement during different jobs. The movement clip uses a scripted approach.
- The four new stereo comparisons play pass 17 then pass 18 at −22 LUFS. New takes begin at 13.98 s for sustained clatter, 9.88 s for the eight discharges, 8.08 s for the retreat and 6.03 and 19.11 s for the two fleet excerpts. These are matched event replays. The full fleet film has its own live mix.
- The pass 17 stereo comparisons use the same 674 event requests for the fleet and a separate set of six events per sound family at 360 m. Both mixes are matched to −22 LUFS for each pair. The newer fleet takes start at 6.03 and 19.11 seconds. For metal impacts, pressure bursts and discharges, listen at 7.36, 22.35 and 37.34 seconds. The archive includes the mixing notes.
- Pass 16 fleet comparisons play the old and revised takes at −22 LUFS. In the first pair the revised mix starts at 6.03 seconds. The second pair starts at 12.33 seconds with its revised take at 19.11. The separate range and vacuum comparison uses −24.4 LUFS and switches takes at 21.83 seconds. See the included audio notes for the event sequence.

- Two stereo comparisons at −22 LUFS play pass 14 followed by pass 15. The mechanic’s second take starts at 20.08 seconds. The suit’s second take starts at 21.83 seconds. In the workshop, listen for the ratchet to approach four seconds into each take and recede at 14.6 seconds. The suit sample holds effort steady in vacuum. Each take has the same gain adjustment throughout, apart from short edge fades.
- Older recordings retain their pass numbers. The flyby, drive range and 100-ship comparisons pair passes 13 and 14. The smaller flyby starts at zero and the larger one at 12 seconds. The original-build comparison follows the same drive, two hits, leak and break. The newer take moves inside the suit at 2.6 seconds.

The sound combines synthesis with [recorded hull contacts, tools and machinery](../assets/hull/README.md) and [mask breathing](../assets/suit/README.md). [Orbital imagery credits](../README.md) cover the desktop and Web maps. Contains modified EUMETSAT data.

### Independent viewing notes

Independent AI reviews averaged **8.12 for nine exterior categories** and **7.72 for six crew and camera categories**. Each reviewer assessed work outside their implementation area. The exterior review covered stills and the impact and fracture comparisons. The crew review covered three clips, ten stills and excerpts from all four sound comparisons. Both reviews preceded the final camera, violet trail and OpenGL changes.

The exterior reviewer singled out the stepped stern, recessed rails and layers inside an opening. Repeated caps on the Scirocco and folded triangular fragments stood out. The crew reviewer found the handoff and transition to suit audio convincing. The walking rhythm, upright braking stance and repeated chest equipment looked staged. The scores below are separate from the developer ratings.

| Exterior | /10 | Crew and sound | /10 |
| --- | ---: | --- | ---: |
| Hull shape | 8.2 | Crew tasks | 7.7 |
| Scale | 8.0 | Interiors | 7.9 |
| Magnetar | 7.9 | Suits | 7.8 |
| Materials and depth | 8.0 | Movement | 7.1 |
| Lighting | 8.3 | Ejection | 8.1 |
| Drive effects | 7.8 | Camera | 7.7 |
| Earth | 8.6 | SFX perspective | 8.3 |
| Impact and fracture | 8.3 | SFX timbre | 7.5 |
| Debris | 8.0 | | |

## Checks

The hull suite covers 20 classes. It checks local damage to modules and joints, transmission across connected sections, ejection and the survival of intact joints at zero health. A queued failure that separates with a compartment can produce one visual flash on that piece. It cannot damage the remaining ship or trigger another break.

- Structural layouts, armor, collision shapes, equipment, crew stations and nozzle positions agreed with the previous build across 20 classes. Repeated mesh and port lists matched. The Magnetar grew from 279,676 to 293,052 triangles across eight surfaces. Its regenerated visibility map matched an independent bake with checksum 2856834919.
- Over 1,360 rendered frames at 1100 × 618, two formation shots lasted 209 frames in total. The largest ship with its center in view had a median projected length of 3.65% of the frame width with the old director and 28.71% with the new one. Two ships exceeded 4% of the width in 104 frames, up from zero. This estimates projected hull length along the ship’s axis. It excludes exhaust. The normal automatic shots kept all eight corners of the subject bounds in frame. Breakup holds were checked separately. The final test shifts the previous subject by about 385 m while tracking a different ship’s failure. The camera must stay within 2% of its distance to the wreck.
- OpenGL exhausted its instance buffer with 669 drive meshes in this 50v50 mix. The previous build reported 414 allocation errors and 523 duplicate errors in 16 frames. Private materials in Compatibility removed these errors. A separate test added 512 wake heads. Both renderers passed. The cost is more materials on OpenGL. Forward+ kept two shared drive materials.
- At 1280 × 720, a 72° lens and equivalent range by class, the distant meshes reduced the total from 1,112,248 triangles to 666,485 across 20 intact ships. An 8° lens restored every full mesh. Torn sections retain full detail.
- The old camera and new camera initially diverged at 5.9 seconds. Camera-dependent arcs consumed the simulation’s random numbers. Visual and listener effects now draw separately, so old seeds can produce a different battle. With the fix and seed 3, the old director, new director, panoramic view and a repeat agreed on all 335 logged events, seven periodic ship reports and the final totals, including 882 contacts with wreckage, over 70 seconds at 60 Hz. The comparison ignores the reported frame rate. This does not establish identical play at other tick rates or across machines.
- Six short local server and client pairs agreed on the counts of one person adrift and eleven aboard, section mask 119, one separated piece and its initial velocity within each pair. Joint health differed slightly in network precision. The check does not compare individual crew identities. An earlier pass had an unexplained server crash.
- Forward+ and OpenGL passed crew, breach and cleanup checks. The external view reuses the torn outline from the cabin. All 3,318 sampled points matched. The rolling exterior tear is limited to six nearby transverse openings. This limit affects the brief overlay only.
- The cuff test approaches both arms at 30, 60 and 120 Hz. Each run recorded one closure, a maximum alignment error below 0.63 mm and tool withdrawal of 0.538–0.566 m. The variable-load gait tests kept planted boot drift under 0.011 mm. In the scripted approach, knee separation during braking increased from 227–229 mm to 281–308 mm. Sharp turns still need review.
- Godot audio tests passed headless and at movie frame 225. At the old 2.65-second repeat interval the peak absolute correlation of the sustained waveform fell from 0.998 to 0.025. The corresponding 10 ms loudness pattern fell from 0.847 to 0.037. All ten matched excerpts measured −22.0 LUFS, with a maximum −4.2 dBTP. The raw fleet replay changed from −23.2 to −23.1 LUFS.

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
| `c06865c` | 27.0 ms | 41.2 ms | 104.5 ms |

In this comparison the median frame took 0.41 ms longer. The 99th percentile rose by 23.36 ms in a single run of each build. The camera framing and simulated battle both changed between passes. The times include virtual display presentation, and occasional slow frames remain visible. Earlier runs on the same computer vary substantially.

| Build and window on Xvfb | Median frame | 95th percentile | 99th percentile | Median viewport GPU time |
| --- | ---: | ---: | ---: | ---: |
| Pass 17 at 1600 × 900 | 26.56 ms | 41.99 ms | 81.15 ms | 4.44 ms |
| Pass 18 at 1600 × 900 | 26.97 ms | 41.23 ms | 104.51 ms | 5.12 ms |
| Pass 18 at 400 × 225 | 8.61 ms | 11.91 ms | 35.24 ms | 2.42 ms |

Both pass 18 windows rendered at 1600 × 900. Six of the twelve images matched byte for byte, including frames 97, 186 and 280. Both runs logged the same 37 events. These checks compare simulation totals separately from pixel identity. The smaller window results cannot predict full-screen performance.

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
