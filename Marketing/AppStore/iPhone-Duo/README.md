# iPhone Duo screenshots (inner display, 2853 × 2007)

Four shots for the App Store `APP_IPHONE_DUO` slot, which earns the "Made for iPhone Duo" badge,
in the same style as the iPhone, iPad and Mac sets since 1.6: a white headline on the dark purple
taken from the icon, and the unfolded Duo in Apple's frame running off the bottom edge.

| Shot | Headline | Capture |
|---|---|---|
| duo-01 | Animated captions, word by word | the editor (Granular Volume reel, 4.5 s) |
| duo-02 | Fifteen styles, all yours to change | the style gallery |
| duo-03 | Fix the words, retime on a timeline | the editor (Mic Icon reel, 5.2 s) |
| duo-04 | Save projects, pick up where you left off | the home screen with Recent Projects |

## Recipe (1.6)

1. **Projects.** The same three `.captioner` projects with their videos inside as the iPhone and
   iPad set (see `../iPhone-iPad/README.md`).
2. **Simulator.** The "iPhone Duo" simulator (iOS 27.2), light appearance,
   `simctl status_bar … override --time 9:41`. Unfold it: Claude's simulator tool does this with
   `set_posture open`; by hand, unfold it in Device Hub. Build the Debug "Captioner iOS" scheme for
   it and install.
3. **Captures** (`raw/`). `simctl launch` with `SIMCTL_CHILD_CAPTIONER_DEBUG_OPEN=<project>`,
   `_SEEK`, `_SHEET=gallery`, `_STILL=1` and `_RECENTS=shots` (a list of its own, so only the three
   projects show on the home screen), then a screenshot of the inner display, 2853 × 2007.
   `simctl io … screenshot` hung on this runtime; the simulator tool's screenshot saves the same
   full-size picture.
4. **Frames.** The Frames CLI or its MCP on `raw/*.png` into `framed/` (not kept in the
   repository): it picks "iPhone Duo Inner Landscape" from the size.
5. **Compose.** `cd Marketing && swift make-store-shots.swift` writes `duo-0N.png` here.

## The 1.2.1 set

`1.2.1/` holds the five shots first used on iOS 1.2.1 (8) and their captures, one device under
a headline on the icon's magenta-to-violet gradient. What follows is how those were made.

| Shot | Video (BT Shorts) | Seek | Look | Headline |
|---|---|---|---|---|
| 01-editor | iPhone Duo Split Apps | 2.6 | Highlight | Captions that follow every word. |
| 02-side-by-side | iPhone Duo Action Control | 4.3 | `STYLE=headline` | Your video and captions, side by side. |
| 03-styles | iPhone Duo Action Control | 2.0 | sheet `gallery` | Fifteen styles to start from. |
| 04-watermark | iPhone Duo Apple Pay | 6.2 | `WATERMARK=` Bearded Teacher Logo YT, trimmed | Your logo on every frame. |
| 05-dark | iPhone Duo App - Sequel | 1.9 | `STYLE=boxed`, dark appearance | Dark mode. All on device. |

## Recipe

1. **Captions.** The simulator has no speech models, so transcribe on the Mac with the app's own
   engine into a one-word-per-cue SRT (the importer keeps real word timings that way):
   `swiftc -O -default-isolation MainActor -framework AVFoundation -framework Speech -framework AppKit -framework Accelerate Shared/Model/Transcript.swift Shared/Model/MediaAudioReader.swift Shared/Model/TranscriptionEngine.swift Shared/Model/LanguageCatalog.swift Marketing/duo-tools/wordsrt-stubs.swift Marketing/duo-tools/wordsrt.swift -o wordsrt`,
   then `./wordsrt video.mp4 video.srt`. Fix brand words by hand (Duo, Split View, Sequel, Touch ID).
2. **Simulator.** "iPhone Duo (Captioner)" (EDC71188-CED7-47BD-93C0-8056DD3A7F77, iOS 27.1, the only
   runtime with the Duo). Build the Debug "Captioner iOS" scheme for it and install;
   `simctl status_bar … override --time 9:41`.
3. **Capture.** `Marketing/duo-tools/capture-duo.sh raw/NN.png <media folder> "<video>" <seek> [sheet]`.
   It uses DEBUG-only launch hooks in the iOS app: `CAPTIONER_DEBUG_SEEK`, `_SHEET`, `_STYLE`,
   `_WATERMARK` (EditorView) and `CAPTIONER_DEBUG_STILL` (MobilePreviewView), which draws the
   current frame through the export composition because iOS 27.0/27.1 simulator players can't
   draw a custom composition. The fold can't be scripted, so the app is moved to a hidden
   951 × 669 pt "Resizable" display with `devicectl device appResize`; that capture has the
   inner display's exact size and layout but no status bar. For a status bar, unfold the
   simulator in Device Hub and capture with `simctl io <udid> screenshot --display=primary-1`.
4. **Compose.** `swiftc -O Marketing/compose-duo-frame.swift -o Marketing/compose-duo`, then
   `Marketing/compose-duo 2853 2007 raw/NN.png NN.png "Headline"`. The bezel and Apple's license
   are in `Marketing/Bezels/` (copied from Kan Do).
