# Realism review

Game build `c76e37d` · Original `26be944` · 12 December 2026 · Pass 19

**8.26/10 overall, up from 8.15.** Of 17 categories, only local damage and joint response reached 8.5. None reaches 9.5. Crew movement and repeated sounds remain the clearest limits in a long take.

Start with the Scirocco shutter bays and the shadowed side of the Donnager. In the damage comparison, follow the impact light across the plating and watch the burst disperse. In the crew film, watch the work light on the suit around 8 seconds. In the audio pairs, compare the tail of the clatter and the spacing of the pulse after the breach.

## How to read the scores

These are subjective developer ratings from stills, motion and audio evidence. For pass 19 I listened to excerpts of the stereo comparisons and examined the measured loudness and repetition. At 6, the simulation is visible or audible at normal viewing distances. At 8, a favorable shot can pass for live action. At 8.5, that impression should survive ordinary changes in angle, speed and lighting. At 9.5 it should also hold up in an unedited close-up. Sound needs to work in isolation and in a busy battle. The style scores judge how well the original designs and sounds fit a grounded space drama. Exact correspondence to a particular production remains unverified.

| Aspect | /10 | Current result and remaining limits |
| --- | ---: | --- |
| Fleet silhouettes | 8.1 | The Scirocco’s shutter bays, the Morrigan’s cowl and the smaller ships’ overlapping plates read as separate structures. The Prism’s long side sections have few details to indicate scale. |
| Magnetar | 8.2 | A second tapered ridge branches from each large arch. Recessed seams and a thin blue vein break up the moving shell. Faceted edges and repeated ridges near the stern still catch the light together. |
| Armor depth and surface finish | 8.3 | Rails, recesses and overlapping plates cast distinct shadows on the smaller hulls. Broad sunlit surfaces on the Truman still look chalky. |
| Earth and orbital light | 8.3 | Layered clouds and a thin band of light near dusk give the horizon depth. Viewed from directly above, the small clouds still repeat. |
| Hull lighting and exposure | 8.3 | Reflected light picks out shadowed flanks without washing out the stars. Some front-lit views of the Magnetar look too evenly lit. |
| Main drive and maneuvering jets | 8.1 | The bright column stays centered while thinner wisps peel away. Viewed from astern, repeated rings and abrupt bright edges are still visible. |
| Impacts and venting | 8.4 | The flash spreads across the plating without a diagonal cutoff. Torn openings vent in wisps, and uneven jets carry fragments away. The largest bursts still have a conspicuous radial pattern. |
| Local damage and joint response | 8.5 | Nearby components and connected joints take damage. Intact joints hold at zero health. The model uses predefined seams and simplified compartment volumes. |
| Fracture, debris and wreckage | 8.3 | The failed joint exposes several deck layers. Detached fittings and cool hull fragments diverge, though folded triangles still repeat and some cross the camera. |
| Interiors and deck layout | 8.3 | The jack, roller and manifold now rise from opening hatches. The empty floor and repeated wall bays still look staged. The hatch frame appears when the task starts. |
| Suits, equipment and helmets | 8.3 | Brows, eyelids and mask shapes vary by role. Better visor visibility helps at working distance, though eyes can appear glassy and suit torsos remain similar. |
| Crew movement and contact | 8.0 | Boots hold while the belt drops and the chest moves forward into a stop. The head leads turns and one arm can tuck in during a stride. The rhythm stays regular and sharp reversals can produce a wide recovery step. |
| Decompression and free drift | 8.4 | The tool leaves the hand, warm light follows the suit through the torn opening and Earth moves behind it. Later in the tumble the limbs still move too predictably. |
| Camera and focus | 8.3 | The camera lags as the person clears the opening. Repeated close orbits and centered tracking still feel automated. The edge of the hatch briefly falls below the frame. |
| Visual style consistency | 8.1 | The small fittings and grazing light make the different fleets feel more consistent. Worn hulls look more convincing than faces, repeated wall bays and some distant fins. |
| SFX perspective and dynamics | 8.4 | The sideways pass recedes more clearly. Breath and a changing pulse take over after ejection. Crowded exterior sounds sometimes run together. |
| SFX timbre and dramatic style | 8.1 | Clatter has a shorter, lighter tail and an audible mechanical release. Hollow knocks and similar whistling breaths are still easy to recognize. |

## Evidence

The eight first-session menu and battle frames were saved before any graphics changes. The 32 paired views use that original menu or a clean rebuild of `26be944650b8d4aa0ddc8c64fa6947875d3cc4aa`, the parent of the first graphics commit. Four new close-ups of the Scirocco, Morrigan, heavy frigate and light cruiser come from the same original orbit captures. Their first frames and the camera script matched the archived ones byte for byte. The first-session frames, existing baseline pairs and original stereo clip passed their SHA-256 checks. The captures are unretouched.

All 378 tracked files in the test copy matched `c76e37d` before the scorecard update. Eight unrelated local edits to controls, communications, the HUD and the menu stayed outside the build. Only the original-build pairs and the eight first-session screenshots represent the game before this project began. Crew views have no original counterpart. The individual comparisons are labeled by pass.

- Godot 4.7.2 Forward+ rendered ship views at 1600 × 900, 60 fixed frames per second and seed 3. The HUD was hidden. Both builds used the same ship-relative orbit with a 35° field of view. The damage sequence used 34° and a scripted impact at frame 48. The contact position follows the hull. One joint was forced to fail at frame 100. The core inspection hides the separated piece. The 1280 × 720 corvette close-ups force one joint at frame 44.
- The menu uses the game’s 1920 × 1080 preview. The 50v50 comparison shows frame 97 with identical starting fleets and seed. The automatic observer chooses its own view. The 46-second movie records the game camera and stereo mix with the HUD hidden.
- In the 46-second film, the Prism loses three outer sections at 32.2 s. They stay roughly parallel for a moment after their joints fail. The damage comparison shows a controlled hit followed by two staged bursts. The breach and damage comparisons play at half speed. The walk plays in real time. Pass 18 is on the left and pass 19 on the right. The separate hatch inspection shows samples from the three new fixtures.
- The original game had no F6 view. The crew films stage the tasks and viewpoint. They omit the first six setup frames at 30 fps. In the release film the camera switches from the captain to a member of the repair crew and a breach at about 7.8 seconds sends that person overboard. Release, debris and drift are simulated. The six-task film holds a patient in the bay to compare hand placement during different jobs. The movement clip uses a scripted approach.
- Five new stereo comparisons play pass 18 then pass 19. Both takes use the same events or crew inputs. New takes begin at 13.98 s for sustained clatter, 9.88 s for the eight discharges, 8.08 s for the retreat, 21.83 s for the suit pulse, and 6.03 and 19.11 s for two fleet excerpts. Each full fleet replay used 674 recorded requests. The 46-second movie has its own live mix. The archive also retains the pass 18 comparisons against pass 17.
- The pass 17 stereo comparisons use the same 674 event requests for the fleet and a separate set of six events per sound family at 360 m. Both mixes are matched to −22 LUFS for each pair. The newer fleet takes start at 6.03 and 19.11 seconds. For metal impacts, pressure bursts and discharges, listen at 7.36, 22.35 and 37.34 seconds. The archive includes the mixing notes.
- Pass 16 fleet comparisons play the old and revised takes at −22 LUFS. In the first pair the revised mix starts at 6.03 seconds. The second pair starts at 12.33 seconds with its revised take at 19.11. The separate range and vacuum comparison uses −24.4 LUFS and switches takes at 21.83 seconds. See the included audio notes for the event sequence.
- The earlier formation, breakup, impact, joint and crew comparisons retain their pass 18 labels. In those clips the earlier view is on the left.
- Two stereo comparisons at −22 LUFS play pass 14 followed by pass 15. The mechanic’s second take starts at 20.08 seconds. The suit’s second take starts at 21.83 seconds. In the workshop, listen for the ratchet to approach four seconds into each take and recede at 14.6 seconds. The suit sample holds effort steady in vacuum. Each take has the same gain adjustment throughout, apart from short edge fades.
- Older recordings retain their pass numbers. The flyby, drive range and 100-ship comparisons pair passes 13 and 14. The smaller flyby starts at zero and the larger one at 12 seconds. The original-build comparison follows the same drive, two hits, leak and break. The newer take moves inside the suit at 2.6 seconds.

The sound combines synthesis with [recorded hull contacts, tools and machinery](../assets/hull/README.md) and [mask breathing](../assets/suit/README.md). [Orbital imagery credits](../README.md) cover the desktop and Web maps. Contains modified EUMETSAT data.

### Independent viewing notes

Independent AI reviews averaged **8.16 for nine exterior categories**, **7.95 for six crew and camera categories** and **7.75 for stereo sound**. Each reviewer assessed work outside their implementation area. The exterior review included stills, the 50v50 film and damage comparisons. The crew review included three films, close-ups and excerpts from the five stereo comparisons. The reviewers scored the footage before the final walking adjustment and the breach caption change.

The exterior reviewer liked the stepped stern, recessed bays and puncture depth. The reviewer found the Prism’s detached sections hard to distinguish from an intact ship at a distance. The battle log confirms their separation. The crew reviewer singled out the brief transition from cabin to vacuum and the deployment of the brace. The repeated arm swing and an early “Overboard” caption prompted the last two changes. The independent scores below are separate from the developer ratings.

| Exterior | /10 | Crew and sound | /10 |
| --- | ---: | --- | ---: |
| Hull shape | 8.1 | Crew tasks | 7.8 |
| Scale | 7.9 | Interiors | 8.3 |
| Magnetar | 8.1 | Suits | 8.1 |
| Materials and depth | 8.1 | Movement | 7.3 |
| Lighting | 8.2 | Ejection | 8.3 |
| Drive effects | 7.9 | Camera | 7.9 |
| Earth | 8.6 | SFX perspective | 8.2 |
| Impact and fracture | 8.4 | SFX timbre | 7.3 |
| Debris | 8.1 | | |

## Checks

The hull suite covers 20 classes. It checks local damage to modules and joints, transmission across connected sections, ejection and the survival of intact joints at zero health. A queued failure that separates with a compartment can produce one visual flash on that piece. It cannot damage the remaining ship or trigger another break.

- All 20 classes retained their structural layout, armor, collision shapes, equipment and crew stations. Nine of 32 maneuvering pods on four classes refitted to the new armor, moving 33 visual outlets. The seats still touch the hull, all 400 outlet centerlines clear it, and direction and section assignments stayed fixed. Repeated builds matched. All six visibility maps agreed byte for byte with independent bakes. The Magnetar grew from 293,052 to 305,884 triangles across eight surfaces.
- In a lighting test, mean grayscale on a shadowed Donnager patch rose from 11.1 to 20.5 on a 0–255 scale. The bright corvette control rose from 86.1 to 88.8. The 1600 × 900 crops were 302 × 108 at (550, 365) in orbit shot 1 and 890 × 72 at (204, 537) in shot 3. These are display values from the lighting study, measured before the combined fleet capture.
- The integrated 46-second film used Forward+. Additional OpenGL captures covered the Magnetar, Borealis, Morrigan, a forced fracture and a crew handoff. The OpenGL explosion fades more quickly into darkness and the empty jack recess looks darker.
- At 1280 × 720, a 72° lens and equivalent range by class, the distant meshes reduced the total from 1,130,042 triangles to 678,513 across 20 intact ships. An 8° lens restored every full mesh. Torn sections retain full detail.
- The 70-second headless fleet runs with seed 3 at 60 Hz matched between regular and wide cameras. All 320 logged events, seven periodic reports and the final statistics agreed after omitting the frame rate. The result includes 1,126 contacts with wreckage. The first logged change against pass 18 was at 38.9 seconds. Replacing only the six hulls and their visibility maps in pass 18 reproduced the new sequence through 44 seconds. Replacing only the Magnetar matched pass 18 through that point. The game uses the drawn hull for some clearance checks. This test isolates the change to the hull set without establishing a particular point of contact.
- Six short local server and client pairs agreed on the counts of one person adrift and eleven aboard, section mask 119, one separated piece and its initial velocity within each pair. Joint health differed slightly in network precision. The check does not compare individual crew identities. An earlier pass had an unexplained server crash.
- The first Forward+ crew test printed success and hung on exit. Its cause is unknown. Four reruns exited cleanly, including the final build. Both Forward+ and OpenGL passed the crew and breach checks. The rolling exterior tear is limited to six nearby transverse openings. The brief overlay is independent of the number of simulated breaches.
- At 30, 60 and 120 Hz, the largest observed planted boot drift was 0.007 mm walking and 0.001 mm turning. Scripted turns maintained 199–203 mm between ankles. During braking the belt dropped about 31–75 mm and the chest followed through another 22–49 mm. In the 0.8–2.5 s walk sample, the final arm and shoulder adjustment increased one wrist’s vertical range from 84 to 189 mm. The mean torso lean increased from 12.5° to 16.0°. A separate 90 Hz sample found no tool vertices inside moving hatch doors. A 12-profile check of 4,320 drift steps preserved the simulated paths and spin.
- Godot audio tests passed headless and at movie frame 225. All twelve excerpts measured −22.0 LUFS and peaked at or below −2.3 dBTP. The 46.6-second stereo replays both measured −23.1 LUFS and −3.4 dBTP. The difference between near and far levels increased from 19.8 to 21.4 dB. Variation in the time between suit pulses increased from 44 to 78 ms, measured as the standard deviation of peak intervals.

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

With screenshots enabled, median frame time rose 0.38 ms and the 99th percentile rose 7.32 ms compared with the pass 18 control. In pass 19 the median readback took 3.18 ms and the median PNG write took 121.75 ms. Frames with a screenshot took a median 167.49 ms. The longest interval fell from 204.56 to 96.86 ms in a separate run without capture. Without capture the median rose 0.41 ms from pass 18 to pass 19 and the 99th percentile fell 2.56 ms. These timings include software display presentation. Run-to-run variation on this machine is substantial.

| Build and window on Xvfb | Median frame | 95th percentile | 99th percentile | Median viewport GPU time |
| --- | ---: | ---: | ---: | ---: |
| Pass 18 at 1600 × 900 | 42.62 ms | 57.94 ms | 82.95 ms | 3.65 ms |
| Pass 19 at 1600 × 900 | 43.00 ms | 55.66 ms | 90.27 ms | 3.96 ms |
| Pass 19 at 400 × 225 | 19.60 ms | 29.88 ms | 62.51 ms | 3.31 ms |
| Pass 19 at 1600 × 900 without capture | 41.81 ms | 52.99 ms | 60.39 ms | 4.16 ms |
| Pass 18 at 1600 × 900 without capture | 41.40 ms | 53.14 ms | 62.95 ms | 4.00 ms |

Both pass 19 windows rendered at 1600 × 900. Frames 97, 186, 1,274 and 1,399 matched byte for byte. In the other eight snapshots 0.55% to 2.96% of pixels differed. All five runs logged the same 37 events. The smaller window results cannot predict full-screen performance. These measurements predate the final F6 walking and caption adjustments, which are outside the observer view.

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
