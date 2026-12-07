# Mac screenshots (2880 × 1800)

Four shots for the Mac App Store (`APP_DESKTOP`), in the same style as the iPhone, iPad and
iPhone Duo sets: a white headline on the dark purple taken from the icon, and the app's window
running off the bottom edge. Made for 1.6; they replace two plain window pictures.

| Shot | Headline | Capture |
|---|---|---|
| mac-01 | Animated captions, word by word | the editor (Granular Volume reel, 4.5 s) |
| mac-02 | Fifteen styles, all yours to change | the style gallery |
| mac-03 | Fix the words, retime on a timeline | the editor (Mic Icon reel, 5.2 s) |
| mac-04 | Save projects, pick up where you left off | the empty window with Recent Projects |

## Recipe

1. **Projects.** The same three `.captioner` projects with their videos inside as the iPhone and
   iPad set (see `../iPhone-iPad/README.md`), copied to a scratch folder first, since an open
   project saves its changes.
2. **Captures** (`raw/`). The Debug Mac build, started with `open -n -a Captioner.app --env …`:
   `CAPTIONER_DEBUG_OPEN=<a>:<b>:<c>` (the three projects), `CAPTIONER_DEBUG_SELECT=<name>` (which
   one to show; they finish opening in no fixed order), `CAPTIONER_DEBUG_SEEK`,
   `CAPTIONER_DEBUG_SHEET=gallery`, `CAPTIONER_DEBUG_RECENTS=<list>` (a Recent Projects list of its
   own) and `CAPTIONER_SNAPSHOT_SIZE=1440x900` with `CAPTIONER_SNAPSHOT=/some/file.png` and a long
   `CAPTIONER_SNAPSHOT_DELAY` (the size is only applied when a snapshot is asked for). With a size
   set, the app also draws its windows as active even when another app is in front, so nobody's
   work is interrupted. Then `screencapture -x -o -l <window id>` (the id from
   `CGWindowListCopyWindowInfo` for the app's process): the real window with its video, clear
   corners and no shadow. A sheet is captured together with its window.
3. **Compose.** `cd Marketing && swift make-store-shots.swift` writes `mac-0N.png` here.

The captures here were taken on a display at 1×, so the window is 1440 × 900 pixels and is
enlarged about 1.7 times on the page. Taken on a Retina display the same recipe gives a
2880 × 1800 capture and a sharper page.
