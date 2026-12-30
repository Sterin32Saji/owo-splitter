# The trained models

None of them is in this repository or in the app. The app fetches them from Hugging Face when a person asks for it, and checks size and SHA-256.

| Model | By | Used in | Terms |
|---|---|---|---|
| Mel-Band RoFormer (vocals) | Kimberley Jensen | High quality, Studio | MIT, stated by its maker: https://huggingface.co/KimberleyJSN/melbandroformer |
| BS-RoFormer (ep 317) | viperx | Studio | **None stated by its maker.** Treat it as not licensed. |
| Demucs v4, fine-tuned | Alexandre Défossez, Meta | Studio | Code MIT. About the trained model its maker wrote that the licence "is not clear", because MUSDB contains recordings meant for research: https://github.com/adefossez/demucs |

The files in the form this app reads were made by the authors of stems.cpp: https://huggingface.co/thepatch

The app says this before it fetches the two that are unclear. High quality never needs them.
