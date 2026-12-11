# Realism review

Game revision `b8d5d25` · Original revision `26be944` · 11 December 2026

**0 of 17 aspects meet the 9.5/10 target.** Each aspect must clear it independently. These are a developer's subjective ratings of the in-game captures and stereo recordings. There has been no blind audience test or production reference match.

A 6 has visible or audible simulation artifacts at ordinary viewing distances. An 8 can sell the illusion in a favorable shot. A 9.5 needs to hold up like live action in motion and on an unedited pause, across camera changes, distances and lighting conditions. For sound, listen both in isolation and under a busy battle mix. The style ratings judge consistency with the grounded space drama the game aims for. The designs and sounds are original interpretations.

| Aspect | /10 | What still gives it away |
| --- | ---: | --- |
| Fleet silhouettes | 7.5 | At close range, several hulls share long, simple lofts and similar transitions. |
| Magnetar | 7.5 | The ribs read as separate layers, but the spacing and bilateral symmetry are conspicuously regular. |
| Armor depth and surface finish | 7.5 | Fitted lids cast real shadows. Panel patterns and abrasion recur across unrelated surfaces. |
| Earth and orbital light | 8.5 | Cloud relief and atmospheric falloff work well in the wide shots. Some limb views still read as a stack of layers. |
| Hull lighting and exposure | 7.0 | Silhouette rims can clip, and some shaded equipment loses its shape. |
| Main drive and maneuvering jets | 7.0 | At steady thrust the bright core and falloff stay too uniform. |
| Impacts and venting | 7.0 | The flash tracks the hit, but bursts can repeat and clouds can look flat edge-on. |
| Local damage and joint response | 8.0 | Nearby components and joints take damage independently. The remaining load paths are simplified. |
| Fracture, debris and wreckage | 7.5 | The torn edge is visible. Detached sections stay rigid and lack progressive buckling. |
| Interiors and deck layout | 6.5 | The near camera uses a reusable bay. Repeating cabinets and transitions to the cutaway reveal it. |
| Suits, equipment and helmets | 7.0 | The gauge, hardware and visor hold up better than the rounded limb forms and rigid webbing. |
| Crew movement and contact | 6.0 | Step timing, weight shifts, reaching and hand contact still look procedural. |
| Decompression and free drift | 7.0 | The camera tracks an actual ejected crew member. The launch path and tumbling pose lack varied contact and recoil. |
| Camera and focus | 7.0 | Focus changes and the cut from cabin to orbit can feel abrupt. |
| Visual style consistency | 6.5 | Practical detail varies across factions and distances. The Magnetar and spacesuits remain interpretations. |
| SFX perspective and dynamics | 7.5 | Pressure, contact and distance affect the mix. Stereo direction changes in steps, and cabin reflections use one small room profile. |
| SFX timbre and dramatic style | 6.5 | The joint tear has a distinct mechanical attack. Repeated transients and the respiratory cycle still sound synthesized. |

## Evidence

The first session's saved menu and battle frames predate the graphics edits. For matched views, the original game was also rebuilt from `26be944650b8d4aa0ddc8c64fa6947875d3cc4aa`, the parent of the first graphics commit. The exterior comparison uses Godot 4.7.2 Forward+, 1600 × 900, 60 fixed frames per second, seed 3 and the same camera offsets in units of ship length. The HUD is hidden for those views. The orbit uses a 35° field of view. The damage sequence uses 34°, with a scripted impact at frame 48 and a forced joint failure at frame 100. The menu uses the game's own preview camera at 1920 × 1080.

The F6 view did not exist in the original build. Its separate 30 fps recording stages the camera, a crew task and a breach at six seconds. The ejection, drift, lighting and audio come from the running game. The stereo mixer recording sequences nearby and distant impacts, a deck step, pressure loss, suit isolation and joint failure. The sound effects are synthesized in the game. The outside perspective deliberately includes cinematic sound in vacuum.

## Checks

The hull suite covered 20 classes, cutaways, damage, joint failure and crew behavior. A 70-second headless 50v50 run exercised the simulation. A local host and client agreed on the separated group, crew count and overboard crew member. Forward+ and OpenGL both rendered the staged crew sequence. The 225-frame mixer check passed with stereo output. These checks test behavior and rendering stability. The scorecard requires separate visual and listening reviews.

Run from the project root after importing the project. Movie capture needs a display.

```sh
godot --headless --fixed-fps 60 -s tools/check_hulls.gd -- --autotest --seed=3 --ship=corvette
godot --headless --fixed-fps 60 -s tools/check_sfx.gd -- --autotest --seed=3 --ship=corvette
godot --fixed-fps 30 --write-movie /tmp/sfx.avi -s tools/check_sfx.gd -- --autotest --seed=3 --ship=corvette --seconds=10
godot --headless --fixed-fps 60 -- --autotest --observer --squadrons=10 --factions=OUTER,SOL --templates=0,0 --seed=3 --seconds=70
```
