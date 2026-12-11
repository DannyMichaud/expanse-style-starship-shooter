# Hull contact recordings

These edits use the public high-quality Freesound previews. Each author released the recording under [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/). The ship mix combines three distinct impacts with synthesized vibration. A separate strain recording accompanies the joint failure.

| File | Recording | Start (s) | Speed | High / low pass (Hz) | Output (s) |
| --- | --- | ---: | ---: | ---: | ---: |
| plate.wav | [Heavy Metal Door 2 by Sheyvan](https://freesound.org/people/Sheyvan/sounds/524231/) | 0.109 | 0.63 | 99 / 5700 | 0.87 |
| skin.wav | [Heavy Metal Door 3 by Sheyvan](https://freesound.org/people/Sheyvan/sounds/524284/) | 0.213 | 0.84 | 157 / 6400 | 0.80 |
| brace.wav | [R09-01-Metal Door Slam.wav by craigsmith](https://freesound.org/people/craigsmith/sounds/483191/) | 1.023 | 0.70 | 78 / 3900 | 0.98 |
| strain.wav | [Metallic Groan by hinchinbrook](https://freesound.org/people/hinchinbrook/sounds/496836/) | 5.480 | 0.76 | 99 / 3100 | 1.08 |

## Crew tools

Two strokes alternate on successive pulls. A short rolling pass and a separate contact from the same recording accompany the seal tool and the slate.

| File | Recording | Start (s) | Speed | High / low pass (Hz) | Output (s) |
| --- | --- | ---: | ---: | ---: | ---: |
| ratchet_a.wav | [Ratchet Wrench Slow Multiple by Rudmer_Rotteveel](https://freesound.org/people/Rudmer_Rotteveel/sounds/591528/) | 0.891 | 0.87 | 130 / 6800 | 0.40 |
| ratchet_b.wav | [Ratchet Wrench Slow Multiple by Rudmer_Rotteveel](https://freesound.org/people/Rudmer_Rotteveel/sounds/591528/) | 1.744 | 0.73 | 130 / 6800 | 0.40 |
| roller.wav | [Small wooden cart by Sonicquinn](https://freesound.org/people/Sonicquinn/sounds/518790/) | 0.126 | 1.88 | 180 / 4800 | 0.95 |
| slate.wav | [Small wooden cart by Sonicquinn](https://freesound.org/people/Sonicquinn/sounds/518790/) | 2.541 | 1.15 | 180 / 4100 | 0.092 |

Each edit fades in over 1 ms (75 ms for the groan) and peaks near −1.5 dBFS. Hull contacts decay over the last 55% of the clip and crew tools over the last 9%. Keep the Godot import at uncompressed 16-bit mono PCM at 22,050 Hz. The mixer reads the hull samples directly at startup to build the cached sounds.

## Drive machinery

The loop in `flow.wav` combines two CC0 field recordings. [Industrial ventilation at hydroelectric plant by Exacom](https://freesound.org/people/Exacom/sounds/273193/) starts at 2.30 s, plays at 0.81 speed and passes through 78 Hz and 3300 Hz filters. [Groaning turbine by genghisattenborough](https://freesound.org/people/genghisattenborough/sounds/785570/) starts at 0.97 s, plays at 0.73 speed and uses 94 Hz and 950 Hz filters. Each layer wraps with a 1.23 s equal-power crossfade. The 10.71 s mix uses a 1 to 0.61 RMS ratio and peaks near −1.5 dBFS. The game varies its pitch with hull length and thrust independently of the bass vibration.
