# Fleet performance and visual review

[Play Flip & Burn on the Slopporium](https://p2ds-slopporium.ca/games/flip-and-burn/) · Game `eccd174` · 12 December 2026

At 3840 × 2160, the final Linux 100v100 test improved from **86.28 to 124.64 FPS** at equal simulation work. The real-time pilot averaged **61.26 FPS**. The slowest full second delivered 22 frames. The game still dips below 60 FPS.

The embedded browser test with 200 ships averaged **28.59 animation callbacks per second**. Use a smaller battle for smoother browser play. The 4K tests below distinguish earlier builds from the final release.

## 100 ships per side on Linux

These real-time runs start with 100 ships on each side and allow losses. They use the OUTER and SOL fleets with seed 3. The director follows the battle automatically with the HUD visible. The pilot flies a Corvette using a sequence of control inputs. Runs with different frame timing can play out differently.

The test machine ran NixOS on a Ryzen 7 9800X3D with an RTX 4080. Godot 4.7.2 used Forward+, Vulkan, scale 1.0 at 3840 × 2160, 4× MSAA, PulseAudio and 60 Hz physics. VSync was off on a private Wayland display. The timings measure game frames. A monitor may display fewer of them.

| Camera and version | Mean FPS | Slowest 10 s FPS | Slowest 1 s FPS | p95 ms | Over 16.67 ms | Other CPU cores | Sim / wall s |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Director, before the HUD changes (`974a415`) | 144.13 | 66.1 | 34 | 14.42 | 2.21% | 5.54 | 179.4 / 179.5 |
| Director, busy machine (`0761ee6`) | 60.23 | 20.5 | 15 | 42.84 | 33.49% | 13.71 | 179.0 / 192.9 |
| Pilot, busy machine (`0761ee6`) | 45.71 | 24.0 | 18 | 47.35 | 52.26% | 12.47 | 74.0 / 80.9 |
| Director, compact HUD test build | 145.10 | 78.9 | 33 | 14.95 | 2.62% | 7.15 | 179.2 / 179.3 |
| Director, earlier HUD `26eaddf` | 71.33 | 26.9 | 7 | 36.86 | 26.92% | 11.72 | 179.3 / 189.2 |
| Pilot, earlier HUD `26eaddf` | 38.66 | 22.8 | 14 | 46.59 | 72.60% | 13.64 | 103.4 / 112.1 |
| Pilot, earlier HUD repeat | 115.65 | 41.6 | 24 | 16.06 | 4.18% | 5.08 | 104.3 / 104.8 |
| Director, earlier HUD repeat | 119.23 | 50.1 | 30 | 16.91 | 5.50% | 7.41 | 179.3 / 179.7 |
| Final package, pilot | 61.26 | 30.5 | 22 | 36.99 | 40.51% | 10.56 | 103.8 / 106.3 |

The measurement excludes the first 90 frames. The slowest windows include all complete intervals of one and ten seconds of wall time, including those that cross reporting boundaries. The 95th percentile (p95) is the frame time at or below which 95% of frames finished. The final column compares simulated seconds and elapsed seconds. Physics runs at 60 Hz with a maximum of two steps per frame. A large shortfall means the simulation itself slowed.

The CPU column estimates how many of the 16 logical cores were busy outside the test group, sampled about twice per second. Other programs were active and their load changed. The director at `974a415` delivered 144.13 FPS overall and 66.1 FPS through its slowest ten seconds. On a much busier machine the slowest ten seconds at `0761ee6` dropped to 20.5 FPS. These runs show the range observed across loads and revisions. The fixed-step runs below give a better comparison of the code.

The pilot run recorded 6,509 frames with 50% average system GPU utilization. The 44.1 kHz stereo recording had no abrupt cuts to silence.

## Comparing equal simulation work

The fixed-step comparison renders one frame per simulation tick. Each run covered 72 seconds with seed 3 and the same fleets, graphics settings and audio. After warmup, each capture contains 4,230 frames. The sequence starts from 200 ships and allows damage and losses. FPS here measures throughput. A run can finish faster or slower than real time.

| Release and run | FPS | 95th ms | 99th ms | Over 16.67 ms | Other CPU load¹ |
| --- | ---: | ---: | ---: | ---: | ---: |
| Original performance baseline | 69.11 | 23.81 | 34.18 | 22.32% | 5.03 |
| Baseline with collision fix | 79.25 | 21.30 | 31.83 | 15.39% | 5.59 |
| Accelerated | 116.21 | 15.26 | 19.74 | 3.19% | 5.20 |
| Accelerated repeat | 114.11 | 14.68 | 19.59 | 2.48% | 5.71 |
| Collision fix repeat, busier machine | 66.07 | 28.28 | 37.65 | 33.62% | 8.26 |
| Original baseline, heavy load | 38.20 | 39.69 | 56.30 | 91.73% | 13.69 |
| Before HUD revision, heavy load | 45.61 | 37.92 | 51.49 | 72.74% | 14.28 |
| Compact HUD test build | 95.29 | 16.24 | 20.29 | 4.33% | 8.86 |
| Earlier HUD `26eaddf` | 88.44 | 19.05 | 23.54 | 10.14% | 8.32 |
| Corrected baseline, retest | 67.19 | 24.78 | 36.00 | 25.58% | 7.26 |
| Earlier HUD, retest | 103.51 | 18.46 | 23.03 | 8.49% | 6.85 |
| Corrected baseline, final pair | 86.28 | 20.14 | 30.50 | 10.35% | 3.91 |
| Final package | 124.64 | 11.88 | 15.51 | 0.50% | 3.96 |

¹ Estimated logical cores in use outside the test process group. See the real-time runs above for the sampling method.

At lower background load, the collision-corrected reference and the accelerated build went from 79.25 to 116.21 FPS, **1.47×**. The close pass from 30 to 70 seconds improved from 67.46 to 96.85 FPS. GPU time for the full run stayed similar at 5.41 and 5.46 ms. The two runs with about eight other cores busy went from 66.07 to 88.44 FPS (1.34×). Only individual operations reached 4×.

In the back-to-back retest, the corrected reference averaged **67.19 FPS** and the packaged build at `26eaddf` averaged **103.51 FPS** (1.54×). The 30–70 second pass rose from 61.57 to 85.21 FPS. The slowest complete ten seconds of wall time went from 43.3 to 59.5 FPS. Both runs rendered 4,230 measured frames and matched all 1,082 normalized records.

In the final pair the corrected reference ran at 86.28 FPS and the packaged game at 124.64 FPS (1.44×). The 30–70 second pass measured 73.18 and 111.21 FPS. Their slowest ten-second windows averaged 60.3 and 97.4 FPS.

The initial reference from `0a35151` plus timing instrumentation had a collision bug. Growing a shared results buffer could lose the first chunk of hits. The fix in `1021d01` changes battle outcomes, which makes the original a poor control. Against the corrected reference, the accelerated builds and the Linux release matched 1,082 normalized records including events, orders, status and final ship state. This checks one seed. A replay with different input timing or a different platform can diverge.

## Where work was saved

- **Fleet queries.** In a 68-sample editor test scanning 17,559 entries the median fell from 1.231 to 0.266 ms, or 4.63×. At 24,000 entries it went from 1.582 to 0.358 ms. The two implementations matched across 4,195,883 test cases. Building the spatial index for 200 ships and 45 fragments took 0.163 ms instead of 0.563 ms in a separate test.
- **Simulation.** The engine reuses ordered snapshots of the fleet while ships move. Repair teams reuse valid jobs and invalidate them when the damage changes. The game keeps its 60 Hz physics step.
- **Damage.** The renderer reuses intact deck sections during a fracture. Workers pack torn surfaces before the main thread publishes complete meshes. A damaged ship can stay together until a joint fails. The new edge calculation matched 1,141 original profiles byte for byte on Linux. In the isolated test, pairing and interpolating 4.8 million vertices took 122 ms in native code and 1,703 ms in GDScript. This speedup applies only to bevel generation.
- **Browser damage.** Fractures reuse intact collision triangles and rebuild the tree in the same order as a fresh mesh. A separate WebAssembly test compared 176 section selections across all 20 classes. All 56,320 queries agreed on hit or miss, position, face and normal, including shots through shared edges. The Web build also spreads bevel preparation over multiple frames.
- **Effects and sound.** Short streaks use tapered quads. Trails use the displayed frame to position the newest end. Repeated sounds and effects reuse resources. The mechanical loop is baked from a deterministic stereo mix.

## Browser performance

The public build uses a single game thread with a separate AudioWorklet for playback. Godot 4.7.2 runs the collision scanner and fracture geometry code in WebAssembly. The browser needs WebGL 2 and the WebAssembly exception encoding used by this engine. The site can serve the game without cross-origin isolation.

### Full tab at 3840 × 2160

Chromium 141 used the RTX 4080 via ANGLE. The benchmark used the release engine and game pack. A private copy supplied benchmark arguments at startup. The public page opens the regular menu. The render scale was 1.0 with 2× MSAA and the compatibility renderer. These measurements use the game's own frame timer after 90 warmup frames. Both battles run for 72 simulated seconds, including warmup.

| Ships | Mean FPS | p95 ms | p99 ms | Sim s | Wall s | Abrupt audio gaps | Other CPU cores | GPU |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 100 vs 100, earlier HUD | 14.73 | 96.00 | 115.30 | 69.00 | 140.55 | 7 (142.2 ms) | 14.56 | 28% |
| 100 vs 100, earlier HUD repeat | 23.08 | 90.40 | 113.70 | 70.10 | 101.80 | 5 (203.2 ms) | 7.41 | 27% |
| 5 vs 5, earlier HUD | 58.45 | 22.10 | 25.40 | 70.43 | 70.08 | 3 (121.9 ms) | 9.03 | 34% |
| 5 vs 5, final with audio trace | 61.18 | 24.20 | 26.60 | 70.43 | 70.47 | 0 (0.0 ms) | 3.37 | 56% |

The 4K 200-ship measurements used the earlier HUD at `26eaddf`. The last row used the final engine and game data with an audio and shader trace. The last column shows system-wide GPU utilization. Background CPU load differed between runs. The final 200-ship browser test used the embedded player.

### Embedded game at 1307 × 735

These Chromium tests opened the actual menu, selected a 200-ship battle and used the flight controls inside a 1366 × 900 window. The browser reported animation frame callbacks over the last 54 seconds. The audio check covered the recording from launch, including the first few seconds of flight. These callback rates are a different measurement from in-game FPS.

| Run | Callbacks/s | p95 ms | Longest ms | Other CPU cores | Abrupt audio gaps |
| --- | ---: | ---: | ---: | ---: | ---: |
| Earlier audio buffering, 54 s | 24.24 | 61.7 | 169.0 | 6.27 | 7 (174.2 ms) |
| Final package | 28.59 | 59.3 | 89.5 | 5.48 | 0 (0.0 ms) |

### Sound and controls

The export tool prepares hulls, crew geometry and most of the sound library ahead of time. Both exports produced the same game data. At seeds 3 and 7613 all 89 sounds matched, including the 76 baked clips. Each comparison covered 3,684,876 bytes of PCM. A separate test checked eight browser startup paths and 78 playback cases.

The playback worklet keeps a small reserve when the game thread falls behind and drains it gradually as frame times recover. There is a latency tradeoff. Very long frames or repeated stalls can still empty the queue. Silence after a sound stops can also be intentional. A recording alone cannot classify every quiet passage. The tables report abrupt cuts to silence detected in the stereo output, including short gaps at audio block boundaries.

A separate 4K Chromium test traced shader program links and sampled the AudioWorklet queue in a private copy of a ten-ship battle. With the earlier HUD build (`26eaddf`), 37 programs linked after the first nine seconds. The output queue ran dry three times after the first audible signal, losing 145.1 ms of sound in total. In the final test all 87 program links finished within nine seconds. The queue stayed supplied after sound began, and the stereo recording showed no abrupt cuts or clipping. Mean audio lead was 92.9 ms. The trace excluded a startup clock discontinuity before any sound. These figures describe one scenario and do not guarantee uninterrupted audio in larger battles.

Keyboard, mouse and seat changes were tested in Chromium 141 and Firefox 142. Both browsers opened the crew view, switched people, returned to flight and entered and left fullscreen in the same session. Firefox switched from a 1236 × 656 canvas to 3840 × 2160 and back. Chromium switched from 1221 × 656 to its 1280 × 800 test viewport and back. The separate 4K benchmarks used a full tab in Chromium. Chromium also covered the menu cutaway, zoomed helmet, help, X-ray and tactical map. The WebGL renderer runs at a different quality level from Forward+. Browser warnings included unsupported clipboard policy names and depth-texture filtering on Firefox.

The page was checked at nine widths from 320 to 3840 CSS pixels. A touch device shows a keyboard and mouse notice before loading the game. Fullscreen keeps the match. Full-Tab starts a new session. The embedded player grows to 1920 × 1080 where the window has room. A minimum height on the decorative background canvas keeps it drawable while a window shrinks to one pixel and returns.

### Simulation and network checks

A fixed-step 34-second Web battle with 200 ships reproduced all 519 normalized records from the script implementation. The Web engine also ran checks for fleet queries, fracture geometry across 20 hulls, the crew camera and decompression.

A browser client joined a Linux dedicated server over a local WebSocket connection. It received 311 snapshots and 311 detailed updates with 50 ships active and 75 in reserve. A click captured the pointer. An Internet relay was outside this test.

At 1600 × 900, the script reference completed the fixed-step Web test at 27.56 FPS and the final game at 51.60 FPS. Other CPU usage fell from 12.63 to 3.97 logical cores between runs, so the difference cannot be attributed to code alone.

## How the new HUD reads

In pilot view with more than 20 ships, the display alternates between fleets when placing names. The selected ship comes first, subject to space around the sight and the player’s hull. The radar zooms in steps when most visible ships approach. Its radius stays at 60 km in small battles. Distant ships keep bearing marks on the rim. Crew alerts wrap across two lines and a routine call no longer suppresses the next urgent warning.

The X-ray display reserves every crew marker before placing labels. A check of the side projection across all 20 undamaged starting layouts placed 168 of 175 role labels with zero label collisions. The Nathan Hale omitted one label, the Truman two and the Magnetar four. Those crew still have location dots and roster entries. This check covers stationary starting positions. Crew can move and change jobs during combat.

Press **M** to open the tactical display. Side panels list orders for allies and class and distance for visible contacts. They use the same visibility rules as the plot. Each list shows up to ten entries and gives the viewed ship and current target priority. A list can show fewer ships than the fleet started with. On the flight display the nearest countdown stays beside its direction marker. If the second countdown would cover it, just the text moves.

In the 1280 × 800 Chromium window, the game occupied 1221 × 656 pixels. The original order text was hard to read and only two allied orders fit near the bottom of the plot. The revised display showed all five allied orders at once. In a separate 1221 × 656 compatibility-renderer capture of a 200-ship battle, both ten-row panels fit. Some command rings still overlapped.

| Readability in the embedded game | Earlier display | Final display |
| --- | ---: | ---: |
| Flight | 7.5 | 7.5 |
| Tactical map | 6.5 | 8.5 |
| X-ray | 7.5 | 7.5 |
| Mode switches | 7.5 | 7.5 |
| Help | 8.0 | 8.0 |
| Mean | 7.4 | 7.8 |

These subjective scores cover text and layout in stills. The browser HUD by itself fell short of an 8.0 average. All five views met the 7.5 floor in the final review. The secondary flight panels, X-ray legend and keycaps remain small. Fullscreen gives these labels more room. The separate 200-ship tactical view scored 8.0.

## Visual and sound review

The desktop review totals **136.4 / 170**, an average of **8.02 / 10**. The lowest rating is **7.5 / 10**. This is a narrow pass against an average above 8.0 and a floor of 7.5. A single change of half a point in one category could move the average below 8.0.

These are subjective developer judgments informed by independent AI reviews of stills, motion and recorded audio. The [earlier realism review](realism.md) used a different set of captures and reviewers. The numerical difference between reviews cannot quantify the effects of optimization. The measurements below use the same camera and simulation where possible. Contact tests, frame timings, stereo measurements and sample comparisons cover specific technical properties. They cannot establish live-action realism.

| Aspect | /10 | What stood out |
| --- | ---: | --- |
| Fleet silhouettes | 8.2 | The larger ships stay distinct through the pass. Distant escorts can lose scale against empty sky. |
| Magnetar | 7.8 | The unequal fins catch light at different angles. Repetition along the shell still shows up close. |
| Armor depth and finish | 8.1 | Raised seams, recessed bays and liners hold their shape in motion. The smallest fittings disappear at distance. |
| Earth and orbital light | 8.3 | Clouds and the blue limb establish altitude. The horizon can be a stronger visual cue than the ships. |
| Hull light and exposure | 7.9 | Shadow detail reads in Earth light. Small plates can still flash white as they turn. |
| Drive and maneuvering jets | 8.0 | The trails follow the turn and fade with age. Bright cores obscure the bell interiors at full power. |
| Impacts and venting | 7.9 | Tapered streaks separate in dense crossings. Bright impacts can obscure the first gas jets. |
| Local damage and joints | 8.3 | A damaged ship can remain whole. Failed connections and damage to nearby components have separate effects. |
| Fracture and debris | 8.3 | Open ends show internal decks and torn skins. Smaller pieces can be hard to track in crossfire. |
| Interiors and deck layout | 8.3 | Racks, displays and overhead runs establish depth. Some fixtures repeat between ships. |
| Suits and equipment | 7.8 | The visor, lap restraints and glove joints read clearly. Facial movement remains limited. |
| Crew movement and contact | 7.8 | The glove closes before the handle lifts. Finger timing and torso movement remain stiff. |
| Decompression and drift | 8.2 | The suit stays aligned as the camera follows it outside. The handoff happens quickly. |
| Camera and focus | 8.0 | Close passes retain a readable foreground. Framing can linger on centered subjects. |
| Style consistency | 7.8 | The industrial details cohere across views. The interiors show more geometric edges than the exterior. |
| Sound perspective and dynamics | 8.2 | Relative level, direction and hull filtering separate the exterior from the listener inside. |
| Sound timbre and dramatic style | 7.5 | The loaded mechanism and release sound distinct. A hollow knock and a regular rhythm remain in the sustained sequence. |

The embedded Web review at 1280 × 800 covered the flight deck (7.7), seated contact (7.7) and equipment (7.6). The revised lap belt anchors to the couch, the helmet edge is smoother, and the gloves meet the control bar. Several seated crew still share similar poses. These stills cover three aspects only. Web audio continuity and frame times require separate checks.

## Repeating the measurements

Use the [build instructions](../README.md) to build the optional accelerator and export the game. Check that the game reports `native_scan=true`, 200 ships, 3840 × 2160 pixels and scale 1.000. Start with the director camera and the HUD enabled.

```sh
./dist/linux-native/FlipAndBurn.x86_64 --display-driver wayland --audio-driver PulseAudio \
  --disable-vsync --resolution 3840x2160 -- --autotest --bench-fleet --observer \
  --squadrons=20 --factions=OUTER,SOL --templates=0,0 --seed=3 --seconds=180 \
  --bench-frames=live.csv
python3 tools/report_fleet.py live.csv --slowest 1 --slowest 10
python3 tools/report_fleet.py live.csv --start 30 --end 70 --bucket 10
```

For the pilot run, replace `--observer` with `--player-manual --ship=corvette`, use `--seconds=105` and change the output filename. Keep the same fleets and seed.

For the throughput comparison, add `--fixed-fps 60` before the argument separator, use `--seconds=72` and give each run a different CSV filename. For a matched script control, compare with the collision fix and timing harness on the original performance baseline. Disabling the extension in a modern build retains the other optimizations.

For Web timing, serve a private copy of the release with `./serve-web.sh`. For the benchmark only, set the export configuration’s `args` before the engine starts. Use the same gameplay arguments from `--` through `--seconds=72` and omit the CSV path. Use a 3840 × 2160 browser viewport with a device scale factor of one, keep the tab in the foreground, click to activate audio and read the `FLEET` results in the console. Check the reported pixel dimensions. The production copy starts normally at the menu.
