# Realism review

Game build `4883e53` · Original `26be944` · 12 December 2026

**7.48/10 in my live-action review, up from 7.38.** Local damage and joint response is the only one of 17 aspects I rate at least 8.5. None reaches 9.5. Two independent AI reviews averaged **7.1/10 for exterior stills** and **7.2/10 for the crew clips and sound**. Each reviewer assessed a different subset. The ratings are subjective and do not establish a match to the show.

Compare the Magnetar’s bow to its broadside. The mineral finish breaks up the bright shoulders, but the pattern stretches across the sides. Check the hatches and rails against the corvette’s lettering. In the crew film, watch the tool at eight seconds and follow the crew member through the opening. The audio pairs let you hear the changes in the breathing, harness and cabin separately from the visuals.

## How to read the scores

These are subjective developer ratings from stills, motion and stereo recordings. At 6, the simulation is visible or audible at normal viewing distances. At 8, a favorable shot can pass for live action. At 8.5, that impression should survive ordinary changes in angle, speed and lighting. At 9.5 it should also hold up in an unedited close-up. Sound needs to work in isolation and in a busy battle. The style scores judge how well the original designs and sounds fit a grounded space drama. Exact correspondence to a particular production remains unverified.

| Aspect | /10 | Current result and remaining limits |
| --- | ---: | --- |
| Fleet silhouettes | 7.0 | The corvette has slimmer collars and seated fittings. The window banks help the Magnetar look larger. Similar bay sizes, lights and clamps across the fleet still confuse scale. |
| Magnetar | 7.1 | The curved shoulders flow into the swept flanks and recessed galleries. Broad stretches of marbling and repeating metal surrounds still look manufactured at the wrong scale. |
| Armor depth and surface finish | 7.1 | Real recesses, access rails and stepped hatch lips put shadows on the surrounding paint. Broad pale areas look plastic in direct sun, and some orange panels look flat. |
| Earth and orbital light | 7.9 | Finer cloud shadows and broken ocean glints hold up through the daylit limb. Overhead cloud coverage still has a uniform grain. |
| Hull lighting and exposure | 7.2 | The brighter side now shows shadows where hardware meets the plating. Front lighting still flattens large modules. High-contrast edges show stair steps. |
| Main drive and maneuvering jets | 7.0 | The core narrows downstream and pulses travel along the stream. Viewed from behind, some bells resemble bright disks. Adjacent jets look too similar. |
| Impacts and venting | 7.3 | The puncture rim and vent trail locate the leak on a moving hull. Distant marks are hard to read and some orange puffs have nearly identical shapes. |
| Local damage and joint response | 8.5 | Damage reaches nearby components and connected joints. Intact joints hold at zero health. Fixed attachment points and simplified compartment volumes limit the model. |
| Fracture, debris and wreckage | 7.5 | Curled plating, bent supports, bottles and painted panels help identify what broke. Flat slivers remain visible and distant debris gathers in a narrow band. |
| Interiors and deck layout | 7.7 | Racks cast localized shadows and lights reflect on the deck as pressure changes. Repeated wall bays, big displays and faceted hardware give away the set. |
| Suits, equipment and helmets | 7.7 | The thinner harness, stitched edges, visor reflections and moving folds read well at working distance. The fingers and shoulder caps remain stiff. |
| Crew movement and contact | 7.1 | The worker leans further into a step and moves at the hips through a brace. The elbows often move together and the patient shows little response to touch. |
| Decompression and free drift | 8.0 | The tool and crew separate cleanly. The body turns as the limbs move. The torn opening looks angular and the person still settles into a rigid tumble. |
| Camera and focus | 7.4 | The view holds on the breach longer and leaves room ahead of the drifting suit. Hull lettering stays legible during pans. Centered task framing still feels rehearsed. |
| Visual style consistency | 7.0 | Industrial work spaces, suits and layered hulls are consistent. The large ships can still look like miniatures and some decorative marks on the Magnetar repeat. |
| SFX perspective and dynamics | 8.2 | The drop from cabin sounds to breathing and heartbeat carries the breach. Reflections follow the nearest walls. Changes in perceived interior distance remain subtle. |
| SFX timbre and dramatic style | 7.5 | Breathing varies with effort, harness friction follows the chest and short tester strokes engage fewer teeth. The fabric sounds synthetic and repeated clatter masks differences between tools. |

## Evidence

The eight first-session menu and battle frames were saved before any graphics changes. The 28 paired views use that original menu or a clean rebuild of `26be944650b8d4aa0ddc8c64fa6947875d3cc4aa`, the parent of the first graphics commit. Four additional angles come from the same original orbit captures. Their first frames and the camera script matched the archived ones byte for byte. The first-session frames, existing baseline pairs and original stereo clip passed their SHA-256 checks. The captures are unretouched.

All 369 tracked project files in the final test export matched `4883e53`. Local work in progress on the HUD, controls and communications stayed outside this build. The fleet film, timing runs, final exterior comparisons and extended breach film use the integrated build. The crew tasks, equipment and room inspections were recorded during integration. The gallery labels earlier audio and role comparisons separately.

- Godot 4.7.2 Forward+ rendered ship views at 1600 × 900, 60 fixed frames per second and seed 3. The HUD was hidden. Both builds used the same ship-relative orbit with a 35° field of view. The damage sequence used 34° and a scripted impact at frame 48. The contact position follows the hull. One joint was forced to fail at frame 100. The core inspection hides the separated piece. The 1280 × 720 corvette close-ups force one joint at frame 44.
- The menu uses the game’s 1920 × 1080 preview. The 50v50 comparison shows frame 97 with identical starting fleets and seed. The automatic observer chooses its own view. The 46-second movie records the game camera and stereo mix with the HUD hidden.
- The original build had no F6. The 17-second, 30 fps breach clip stages a task and the initial viewpoint, then triggers a breach eight seconds in. The game simulates release and drift. The six-task movie stages one operator and one patient in the same bay, with a pause between jobs and a zoom into and out of the work. The cuff fitting shows sizing against a sleeve. The separate full-body inspection circles the lever.
- The breathing, crew movement and breach pairs play the previous mix first. The separate equipment comparison covers the two preceding passes. The slate starts at 0 seconds, the ratchet at 3.9, the roller at 8.7 and the pressure tester at 12.1. The original-build stereo comparison follows the same drive, two hits, leak and break. The updated version moves inside the suit at 2.6 seconds.

The sound combines synthesis with [recorded hull contacts, tools and machinery](../assets/hull/README.md) and [mask breathing](../assets/suit/README.md). [Orbital imagery credits](../README.md) cover the desktop and Web maps. Contains modified EUMETSAT data.

### Independent viewing notes

The exterior reviewer inspected full-resolution stills in direct sunlight and shadow. The crew reviewer sampled motion throughout the task montage and the first 11.43 seconds of the breach, listened to mono downmixes and checked stereo levels. Neither compared the game with production footage. They reviewed the build before the final contact shadow adjustment and the longer drift recording. The earlier clip ended the camera simulation while the audio was still recording. The new capture follows the person through the last frame.

| Exterior stills | /10 | Crew and sound | /10 |
| --- | ---: | --- | ---: |
| Hull shape | 7.3 | Crew tasks | 6.8 |
| Scale | 6.4 | Interiors | 6.8 |
| Magnetar | 7.0 | Suits | 6.9 |
| Materials and depth | 6.2 | Movement | 6.3 |
| Lighting | 6.9 | Ejection | 7.8 |
| Drive effects | 6.8 | Camera | 7.3 |
| Earth | 8.0 | SFX perspective | 8.3 |
| Impact and fracture | 7.7 | SFX timbre | 7.3 |
| Debris | 7.2 | | |

## Checks

The hull suite covers 20 classes. It checks local damage to modules and joints, transmission across connected sections, ejection and the survival of intact joints at zero health. A queued failure that separates with a compartment can produce one visual flash on that piece. It cannot damage the remaining ship or trigger another break.

- All 20 structural signatures matched the previous build. A 70-second headless 50v50 run recorded 605 hits on wreckage. A sweep over 152 joint sides and 2,038,389 faces found no inverted, collapsed or nonfinite faces. All 18 debris mesh and livery combinations passed. At close range, 48 of 192 debris slots per livery are reserved for parts shed from a failed seam. The small parts are visual only.
- Four local server and client pairs agreed on one drifting person, eleven aboard, section mask 119, one separated piece and its initial velocity. Minor rounding differences remained in distant joint health. A worker thread crashed once in the preceding pass. The earlier dump did not identify a failing script. The crash did not recur in these tests and its cause remains unresolved.
- The 17 conventional hulls total 544,774 triangles, up from 536,783. The corvette has 38,641 across six material surfaces. The Magnetar has 241,296 across eight. Its geometry checks covered 2,528 channels and 4,320 windows. The two replacement meshes retain the structural and collision data of the previous hulls.
- Both Forward+ and OpenGL passed the visual breach and F6 checks. The additional shutter and contact shading run only on Forward+ battle views. A four-pixel test stripe spread to eight pixels during a pan and returned to four at rest, after a cut and after a viewport resize. The HUD stayed sharp. At a 2 cm step, the normalized red channel dropped from 0.984 to 0.776 at the base while both open faces remained at 0.984. Turning off the effect failed the motion check as expected.
- Left and right approaches passed at 30, 60 and 120 Hz. At 0.55 g the walking lean rose from 6.1° to 11.3°. Chest travel during a brace rose from 155 mm to 188 mm. The operator’s helmet and both wrists stayed in frame for 576 sampled work poses. These tests measure contact and visibility. The simulated fabric folds do not model cloth collisions and passing bodies cannot block the approximate strip reflections on the deck.
- With the same 1280 × 720 camera input, the breach remained visible for 0.396 seconds, up from 0.206. Peak rotation held at 37.07°/s. The camera blends aligned interior and exterior views. Opposite-side exits retain a shorter transition. In a 180-step test the new suit counter-rotation preserved the simulated trajectory and spin.
- Headless sound checks and the 225-frame stereo test passed. The new breathing uses eight edits of existing recordings. In a 20-second effort sample there were seven draws, up from four. Across 935 task frames, integrated loudness moved from −35.9 to −36.0 LUFS and true peak from −17.3 to −19.0 dBTP. The matched 361-frame breach samples both measured −29.7 LUFS. Exterior sound remains cinematic.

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

The first full-window median corresponds to about 26 frames per second. Timings include simulation, draw submission, presentation, scheduling and readbacks. A fixed-step recording hides real-time stalls.

The previous and current builds ran again back to back on the same shared machine. Load varied during the runs. The median frame time rose by 2.45 ms (6.5%) and median viewport GPU time rose by 0.03 ms between the two repeats. A single pair cannot isolate the cost of any effect.

| Build and window on Xvfb | Median frame | 95th percentile | 99th percentile | Median viewport GPU time |
| --- | ---: | ---: | ---: | ---: |
| 4883e53 at 1600 × 900 | 38.33 ms | 50.06 ms | 80.62 ms | 3.37 ms |
| 4883e53 at 400 × 225 | 19.10 ms | 27.43 ms | 39.07 ms | 2.58 ms |
| 6826ddb repeat at 1600 × 900 | 37.53 ms | 45.92 ms | 53.87 ms | 3.38 ms |
| 4883e53 repeat at 1600 × 900 | 39.98 ms | 49.34 ms | 66.66 ms | 3.41 ms |

The first two runs rendered the same 1600 × 900 viewport and saved 12 full-size screenshots. Frames 97, 186 and 280 matched byte for byte. The smaller window tests virtual display overhead and cannot predict native full-screen speed.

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
