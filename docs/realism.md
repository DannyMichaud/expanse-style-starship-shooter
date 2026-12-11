# Realism review

Game revision `6ed7088` · Original revision `26be944` · 11 December 2026

**7.79/10 average, with 0 of 17 aspects at 9.5.** The last review of `531bfcb` averaged 7.53. Each aspect must reach 9.5 independently.

## How to read the scores

These are subjective developer ratings of the game in motion, paused frames and stereo recordings. At 6, the simulation is visible or audible at normal viewing distances. At 8, a favorable shot can pass for live action. At 9.5, that impression should hold through camera changes, moving subjects and an unedited close-up. Sound needs to hold up both in isolation and in a busy battle. The style scores judge the consistency of the original designs and sound with a grounded space drama. Exact correspondence to a particular production has not been established.

| Aspect | /10 | What still gives it away |
| --- | ---: | --- |
| Fleet silhouettes | 7.5 | The capitals have open trusses and stepped housings. The mounting blocks on several smaller ships still look oversized. |
| Magnetar | 7.5 | The new cheek plates continue through the shoulders, but the marbled fins and rectangular structures along the top look like different builds. |
| Armor depth and surface finish | 7.5 | Countersinks and the inner edges of grooves shift with the viewing angle. Repeated grilles, grid spacing and hard edges remain obvious at grazing angles. |
| Earth and orbital light | 8.5 | Two cloud layers cast separate shadows. Surface detail softens near the limb and the weather is a static snapshot. |
| Hull lighting and exposure | 8.0 | The painted faces keep their color in direct sun. Narrow rims can still turn white and shaded details sometimes disappear during a roll. |
| Main drive and maneuvering jets | 7.5 | Flow starts at the individual nozzles. Long burns still produce unusually parallel columns with similar internal patterns. |
| Impacts and venting | 7.5 | Scorched lips and angled cavity walls respond to the hit. The cavity on intact armor uses a surface effect, so a side view cannot see through it. |
| Local damage and joint response | 8.5 | Damage reaches nearby equipment and connected joints. An open joint interrupts that path. Loads still use estimated contact areas and simplified compartments. |
| Fracture, debris and wreckage | 8.0 | Local scraps inherit the section’s motion and delayed flashes stay with it. Large pieces remain rigid, and multiplayer peers can diverge after another collision. |
| Interiors and deck layout | 7.5 | Hatches, labeled cases, communications panels and air lines have depth. The close view reuses one bay. Its hatches are scenery and the ship lacks a continuous walkable interior. |
| Suits, equipment and helmets | 7.5 | The garment bends at the elbows and knees. The live tester reflects in the visor, but the room reflection is baked, the visor is opaque and the harness remains stiff. |
| Crew movement and contact | 7.5 | Individual fingers close on the grips and release in flight. Several tasks share the same tester motion. Finger contact uses authored poses and can clip. |
| Decompression and free drift | 7.5 | The interior lens follows the suit through folded skin and torn wiring. The near-side handoff preserves framing, but the lighting cuts abruptly and the loose wiring stays still. |
| Camera and focus | 8.5 | The observer keeps rotating hulls in frame more reliably. It still favors a few large subjects and the cabin focus falls off too uniformly. |
| Visual style consistency | 7.0 | Surface detail, apparent scale and lighting quality still vary among ship classes and between the cabin and exterior. |
| SFX perspective and dynamics | 8.5 | Distance filtering, stereo position, pressure and wall clearance affect the mix. The exterior deliberately carries cinematic sound in vacuum. Fast cuts can hide quiet contacts. |
| SFX timbre and dramatic style | 8.0 | Three recorded impacts, metal strain and mask breaths vary the sound. The drive and instrument cycles and the timing of repeated failures still sound synthetic. |

A separate AI review of eight sets of stills gave scores from 5.4 to 7.6, with Earth highest. It flagged the regular teeth around the breach and the glove shapes before the last two geometry changes. It also found the contrast between the Magnetar’s fins and upper structures more distracting than the earlier review did. That assessment prompted a closer look at the exterior ratings. The table includes motion and sound and reflects the final changes. Neither review was a blind audience test.

## Evidence

The eight original menu and battle frames in the local review package were saved before the first graphics changes. Matched views also use a clean rebuild of `26be944650b8d4aa0ddc8c64fa6947875d3cc4aa`, the parent of the first graphics commit. The updated captures use a clean export of the tracked files at `6ed7088`. No still has been retouched.

- The ship views use Godot 4.7.2 Forward+, 1600 × 900, 60 fixed frames per second, seed 3, hidden HUD and the same ship-relative camera on both builds. The orbit uses a 35° field of view. The damage views use 34° and a scripted hit at frame 48. The contact point moves with the revised hull. The separation sequence forces one joint to fail at frame 100. The diagnostic core view hides the detached piece.
- The menu uses the game’s 1920 × 1080 preview. The 50v50 comparison shows frame 97 from each automatic observer. Both versions start with the same seed and fleets. The observer selects its own angle. The 46-second movie records the automated camera and game mix with the HUD hidden.
- F6 did not exist in the original build. Its 30 fps movie stages the viewpoint, a crew task and a breach eight seconds in. The simulation drives the release and drift. The three deck inspection stills use a separate close camera to show the fittings.
- The stereo comparison follows the same timing for thrust, two hits, a leak and a break. At 2.6 seconds the revised clip switches to the inside of the suit. The separate mixer recording exercises three impact locations, a footfall, the tester, pressure loss, suit isolation and separation.

The sound combines synthesis with [recorded metal contacts](../assets/hull/README.md) and [mask breathing](../assets/suit/README.md). [Orbital imagery credits](../README.md) cover the desktop and Web maps. Contains modified EUMETSAT data.

## Checks

The hull suite covers 20 classes. It checks local damage to modules and joints, transmission across connected sections, ejection and the survival of intact joints at zero health. A queued failure that separates with a compartment can produce one visual flash on that piece. It cannot damage the remaining ship or trigger another break.

- In a 70-second headless 50v50 run, the simulation recorded 350 hits on wreckage. A local host and client agreed on the separated group, crew count and one person overboard. Mixed-version and late-join tests passed.
- Sending the release pose and time reduced the host/client fragment position difference from 78.16 m to 2.1 mm at 3.9 seconds in a free drift test. A run with 130 ms delay, 41 ms jitter and 4% packet loss measured 1.2 mm. These are individual samples. Visible flashes can still differ by a physics tick and later collision impulses are not replicated.
- Projection tests cover 2,880 combinations of class, roll and viewing geometry. In two 50v50 camera runs the projected hull bounds exceeded the frame in 854 of 2,031 samples before the camera change and 0 of 2,013 after it. Median occupancy after the change was 78.5% of the limiting screen dimension. These measurements exclude wide shots and destruction holds. The subjects differed between runs.
- Forward+ and OpenGL both rendered the crew and separation sequences. A camera stress test closed F6 17 times per renderer and cycled through five crew members without orphan nodes. The 225-frame stereo mixer test checked sample format, peaks, routing, distinct takes, compartment reflections and isolation after ejection.

### Frame timing

The timing runs used a GeForce RTX 4080 under Xvfb, Forward+ at 1600 × 900, two Magnetars and a 50v50 battle. Each run measures 1,458 frame intervals after 90 warmup frames. The spectator HUD and occasional screenshot readbacks are included.

| Build | Median | 95th percentile | 99th percentile |
| --- | ---: | ---: | ---: |
| Earlier review `531bfcb` | 24.4 ms | 29.5 ms | 38.9 ms |
| `c31c179` | 31.2 ms | 53.0 ms | 77.9 ms |
| `6ed7088` | 34.7 ms | 60.9 ms | 100.9 ms |

These are individual runs on a shared workstation. A separate live demo remained open during the two newer runs. The last timing run had no other capture jobs. Both newer measurements were slower than the earlier review. The recordings use a fixed simulation step, so smooth video playback can hide the frame time spikes.

The detailed cabin has 57,782 triangles on one surface, down from 60,212. In paired tests its median construction time was 43.1 ms. The more complex breach edge took 2.62 ms to construct once, up from 1.69 ms. The first close-up garment build can also add 14–19 ms.

Building a large fracture takes about 230 ms on a desktop worker in a single Donnager sample. Retaining its merged mesh avoids rebuilding those arrays on the main thread. Three isolated runs measured 15–17 microseconds to retrieve the two prepared meshes. First-time mesh uploads can still consume a frame. Preparing the retained section early also uses extra memory for damage that may never sever a joint.

Run from the project root after importing the project. Movie capture needs a display.

```sh
godot --headless --fixed-fps 60 -s tools/check_hulls.gd -- --autotest --seed=3 --ship=corvette
godot --headless --fixed-fps 60 -s tools/check_sfx.gd -- --autotest --seed=3 --ship=corvette
godot --fixed-fps 30 --write-movie /tmp/sfx.avi -s tools/check_sfx.gd -- --autotest --seed=3 --ship=corvette --seconds=10
godot --headless --fixed-fps 60 -- --autotest --observer --squadrons=10 --factions=OUTER,SOL --templates=0,0 --seed=3 --seconds=70
```
