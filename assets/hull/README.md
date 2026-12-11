# Hull contact recordings

These edits use the public high-quality Freesound previews. Each author released the recording under [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/). The ship mix combines three distinct impacts with synthesized vibration. A separate strain recording accompanies the joint failure.

| File | Recording | Start (s) | Speed | High / low pass (Hz) | Output (s) |
| --- | --- | ---: | ---: | ---: | ---: |
| plate.wav | [Heavy Metal Door 2 by Sheyvan](https://freesound.org/people/Sheyvan/sounds/524231/) | 0.109 | 0.63 | 99 / 5700 | 0.87 |
| skin.wav | [Heavy Metal Door 3 by Sheyvan](https://freesound.org/people/Sheyvan/sounds/524284/) | 0.213 | 0.84 | 157 / 6400 | 0.80 |
| brace.wav | [R09-01-Metal Door Slam.wav by craigsmith](https://freesound.org/people/craigsmith/sounds/483191/) | 1.023 | 0.70 | 78 / 3900 | 0.98 |
| strain.wav | [Metallic Groan by hinchinbrook](https://freesound.org/people/hinchinbrook/sounds/496836/) | 5.480 | 0.76 | 99 / 3100 | 1.08 |

Each edit fades in over 1 ms (75 ms for the groan), decays over its last 55% and peaks near −1.5 dBFS. Keep the Godot import at uncompressed 16-bit mono PCM at 22,050 Hz. The mixer reads these samples directly at startup to build the cached sounds.
