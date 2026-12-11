# Realism review

Game revision `531bfcb` · Original revision `26be944` · 11 December 2026

**0 of 17 aspects meet the 9.5/10 target.** Each aspect must clear it independently. These are a developer's subjective ratings of the in-game captures and stereo recordings. There has been no blind audience test or production reference match.

A 6 has visible or audible simulation artifacts at ordinary viewing distances. An 8 can sell the illusion in a favorable shot. A 9.5 needs to hold up like live action in motion and on an unedited pause, across camera changes, distances and lighting conditions. For sound, listen both in isolation and under a busy battle mix. The style ratings judge consistency with the grounded space drama the game aims for. The designs and sounds are original interpretations.

| Aspect | /10 | What still gives it away |
| --- | ---: | --- |
| Fleet silhouettes | 7.5 | The larger designs have distinct massing. Several hulls still share long lofts and simple transitions. |
| Magnetar | 8.0 | Varying the crests and adding overlapping scales helped. The symmetry and hard boundaries between layers remain conspicuous. |
| Armor depth and surface finish | 8.0 | Fitted lids, rails and recessed heat exchangers break up the silhouette. Panel wear repeats across unrelated surfaces. |
| Earth and orbital light | 8.5 | The thinner atmospheric edge reads well in orbit. Cloud relief and surface lighting still look layered near the horizon. |
| Hull lighting and exposure | 7.5 | Earth light now reveals more of the shaded plating. Some sunlit rims still clip to white. |
| Main drive and maneuvering jets | 7.5 | The throat remains visible at full burn. The jets still share similar flow patterns and taper too uniformly. |
| Impacts and venting | 7.5 | Entry and exit scars peel in different directions and cool irregularly. The local hole is a raised mesh over the hull, and some cloud shapes repeat. |
| Local damage and joint response | 8.0 | Nearby components and joints take damage independently. Load paths are simplified. The zero-health check preserves surviving joints. |
| Fracture, debris and wreckage | 7.5 | Folded plates, internal frames and service lines are visible at a break. Detached sections stay rigid and lack progressive buckling. |
| Interiors and deck layout | 7.0 | Hatches, scrubbers and gantries distinguish the bays. The close camera still uses a modular set, and the ship has no continuous walkable interior. |
| Suits, equipment and helmets | 7.5 | The shaped visor, suit controls and hinges work in close-up. The visor is opaque, the cabin reflection is baked, and the limbs read as rounded segments. |
| Crew movement and contact | 6.5 | Rolling foot contact, hip shift and seated grip alignment help. Repairs still use generic reach gestures, and the body lacks natural variation. |
| Decompression and free drift | 7.5 | The camera stays inside until the suit reaches the breach and follows the actual body outside. The departure path and tumbling lack secondary contact. |
| Camera and focus | 7.5 | The observer frames individual ships and briefly cuts wide. A fast turn can still crop the bow or stern. The switch from cabin to exterior is a visible cut. |
| Visual style consistency | 7.0 | Practical detail varies across factions and distances. The Magnetar and spacesuits remain interpretations. |
| SFX perspective and dynamics | 8.0 | Overlapping hits retain separate stereo positions and distance filtering. Room reflections use one profile and the cinematic exterior carries sound in vacuum. |
| SFX timbre and dramatic style | 7.0 | Footfalls vary and the joint tear has its own mechanical attack. Repeated transients and the respiratory cycle still sound synthesized. |

## Evidence

The first session's saved menu and battle frames predate the graphics edits. For matched views, the original game was also rebuilt from `26be944650b8d4aa0ddc8c64fa6947875d3cc4aa`, the parent of the first graphics commit. The exterior comparison uses Godot 4.7.2 Forward+, 1600 × 900, 60 fixed frames per second, seed 3 and the same camera offsets in units of ship length. The HUD is hidden for those views. The orbit uses a 35° field of view. The damage sequence uses 34°, with a scripted impact at frame 48 and a forced joint failure at frame 100. The menu uses the game's own preview camera at 1920 × 1080. The 50v50 pair uses each version's own automatic observer at frame 97. Both games start with the same two fleets and seed. Their camera positions intentionally differ.

The 46-second 50v50 recording uses the automatic observer and live game mix with UI hidden. The F6 view did not exist in the original build. Its separate 30 fps recording stages the camera, a crew task and a breach at six seconds. The ejection, drift, lighting and audio come from the running game. The before and after stereo recordings use the same timing for drive, two impacts, leakage and a structural break. At 2.6 seconds the new recording switches to the crew perspective. The separate mixer recording checks three bearings and distances, a deck step, pressure loss, suit isolation and joint failure. The sound effects are synthesized in the game. The outside perspective deliberately includes cinematic sound in vacuum.

The close diagnostic view of the break temporarily hides the detached section so the core is visible.

## Checks

The hull suite covered 20 classes, cutaways, damage, joint failure and crew behavior. A 70-second headless 50v50 run exercised the simulation. A local host and client agreed on the separated group, crew count and overboard crew member. Forward+ and OpenGL both rendered the staged crew sequence. The 225-frame mixer check passed with stereo output. These checks test behavior and rendering stability. The scorecard requires separate visual and listening reviews.

The camera test opened and closed F6 17 times per renderer and cycled through five crew members. No orphan nodes remained after closing the camera. A separate F7 test checked switching the HUD, pause and resume, crew and help.

### Frame timing

On a GeForce RTX 4080 under Xvfb, the 1600 × 900 Forward+ observer run started with 50 ships per side and two Magnetars. After 90 warmup frames the next 1,458 frame intervals measured 24.4 ms at the median, 29.5 ms at the 95th percentile and 38.9 ms at the 99th. This was a single fixed-step test including frame captures. The live compositor, VSync, recording and late-battle debris load can change these numbers.

Building a large fracture takes about 230 ms on a desktop worker in a single Donnager sample. Retaining its merged mesh avoids rebuilding those arrays on the main thread. Three isolated runs measured 15–17 microseconds to retrieve the two prepared meshes. First-time mesh uploads can still consume a frame. Preparing the retained section early also uses extra memory for damage that may never sever a joint.

Run from the project root after importing the project. Movie capture needs a display.

```sh
godot --headless --fixed-fps 60 -s tools/check_hulls.gd -- --autotest --seed=3 --ship=corvette
godot --headless --fixed-fps 60 -s tools/check_sfx.gd -- --autotest --seed=3 --ship=corvette
godot --fixed-fps 30 --write-movie /tmp/sfx.avi -s tools/check_sfx.gd -- --autotest --seed=3 --ship=corvette --seconds=10
godot --headless --fixed-fps 60 -- --autotest --observer --squadrons=10 --factions=OUTER,SOL --templates=0,0 --seed=3 --seconds=70
```
