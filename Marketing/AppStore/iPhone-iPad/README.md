# iPhone and iPad screenshots (1320 × 2868 and 2064 × 2752)

Four shots each for the App Store's iPhone 6.9" (`APP_IPHONE_67`) and iPad 13" (`APP_IPAD_PRO_3GEN_129`)
slots: a white headline over the app in Apple's device frames, on a dark purple taken from the
icon, in the style of WaveCast's store pages. First used on 1.5.

| Shot | Headline | Devices |
|---|---|---|
| 01 | Animated captions, word by word | the editor |
| 02 | Fifteen styles, all yours to change | the style gallery and the Style sheet |
| 03 | Fix the words, retime on a timeline | the editor on iPad and iPhone |
| 04 | Save projects, pick up where you left off | Save Project and the home screen's Recent Projects |

## Recipe

1. **Projects.** The simulator has no speech models, so each video is captioned on the Mac and
   saved as a project with its video inside, which the simulator then opens:
   `CAPTIONER_DEBUG_OPEN=/path/video.mp4 CAPTIONER_DEBUG_SAVE_PROJECT=/path/name.captioner CAPTIONER_DEBUG_SAVE_INCLUDE=1`
   on the Debug Mac build. The videos are three of Stephen's reels (Granular Volume, Mic Icon,
   Disk View). Recognition slips were corrected in the project's JSON, and the Granular Volume
   project's `style.sizeScale` was raised to 0.072 so the caption reads at store size.
2. **Captures** (`raw/`). Two simulators on iOS 27.2, light appearance, 9:41: an iPhone 18 Pro Max
   and an iPad Pro 13-inch. `simctl launch` with `SIMCTL_CHILD_CAPTIONER_DEBUG_OPEN=<project>`,
   `_SEEK`, `_SHEET=gallery|style|project` and `_STILL=1` (the 27.x simulator can't play the
   preview, so the frame is drawn), then `simctl io <udid> screenshot`. Opening each project once
   fills Recent Projects for the home screen.
3. **Frames.** `frames -c Silver -o framed raw/iphone-*.png` and `frames -o framed raw/ipad-*.png`
   (the Frames CLI; `framed/` is not kept in the repository).
4. **Compose.** `cd Marketing && swift make-store-shots.swift` writes `iphone-0N.png` and `ipad-0N.png` here.
