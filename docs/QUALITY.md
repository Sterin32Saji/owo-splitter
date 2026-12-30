# How good is it?

Measured on 2026-12-30 with two mixes of 20 seconds whose right answer is known: a **computer voice that speaks** over two pieces of music.
Higher is better (SDR in dB; 6 dB more means half the error). Two short mixes without real singing say little: a proper test with
real multitrack recordings in several languages is still open.

| | Voice 1 | Music 1 | Voice 2 | Music 2 |
|---|---|---|---|---|
| Untouched song | 0.0 | 12.0 | 0.0 | 16.8 |
| Fast (on the phone) | 7.6 | 19.6 | 6.5 | 23.2 |
| Demucs v4, fine-tuned | 11.1 | 23.0 | 11.5 | 28.3 |
| **High quality** (Mel-Band RoFormer) | 16.6 | 28.6 | 18.6 | 35.4 |
| BS-RoFormer | 18.0 | 29.9 | 20.0 | 36.8 |
| **Studio** (the three blended) | 17.6 | 29.6 | 19.9 | 36.7 |

What this says:
- Both desktop modes are far ahead of the fast one: about 9 to 13 dB.
- Studio was a little better than High quality (about 1 dB), and **not** better than BS-RoFormer alone. Demucs therefore counts little in the blend.
- What Studio adds for sure is a second and a third opinion: it shows how much the models disagree about a song.
