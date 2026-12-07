# The Captioner project file (`.captioner`)

A project holds one video's work: where the video is, its captions with every word's timing,
and everything that shapes how they look. The same file opens in Captioner on the Mac, iPhone,
iPad and Android. This page is the reference both codebases follow; `project-samples/` has
files to test against.

- Extension: `.captioner`. Uniform type `fm.beard.captioner.project` (conforms to `public.data`).
  MIME type, where one is needed: `application/x-captioner-project`.
- Format version: `1`. A reader must refuse a file whose `version` is higher than it knows, with
  a message asking the user to update, and must ignore keys it does not know.
- Captioner 1.6 added keys without changing the version; each is marked "since 1.6" below. An
  older app opens a 1.6 project and leaves those out: the captions sit in one position, hold
  between phrases as before, and wrap unbalanced. Saving there writes the file without them.

## Two layouts

**A project that points to its video** is a plain UTF-8 JSON document, the object described below.

**A project that includes its video** is:

| Bytes | Content |
|---|---|
| `0 ..< V` | the video file, byte for byte (`V` is its length) |
| next `N` bytes | the JSON document, UTF-8 |
| next 8 bytes | `N` as an unsigned 64-bit big-endian integer |
| last 8 bytes | the ASCII text `CAPTNRPJ` |

To read a file, look at its last 8 bytes. If they are `CAPTNRPJ`, read `N` from the 8 bytes
before them; the JSON is the `N` bytes before that, and everything before the JSON is the video.
Otherwise the whole file is JSON. The video comes first so that saving again only has to cut the
file back to `V` bytes and write a new JSON and trailer, without copying the video.

To play an included video, copy the first `V` bytes out to a file named `video.fileName` in the
app's own storage (reuse the copy if it is already there with the same length). If the video the
project came from is still where `video.path` says and is exactly `V` bytes long, that file can
be used instead.

## The JSON document

Written as one line. Times are seconds as numbers. Dates are ISO 8601 in UTC
(`2026-12-05T14:10:17Z`). Binary values are standard Base64 strings. Colors are
`{"red","green","blue","alpha"}`, each 0 to 1 in sRGB. **Writers write every key marked
required**; optional keys are left out when they have no value (never written as `null`).
Readers treat a missing optional key as its default, and ignore `null`.

A shortened example (one caption, two words, colors and the poster cut):

```json
{
  "format": "fm.beard.captioner.project",
  "version": 1,
  "app": { "platform": "macOS", "version": "1.5", "build": "14" },
  "id": "66F30B15-781C-4B8A-A195-965EEDD8BC12",
  "created": "2026-12-05T14:13:08Z",
  "modified": "2026-12-05T14:13:10Z",
  "video": {
    "fileName": "Sample.mp4",
    "byteCount": 99969,
    "duration": 3.0833333333333335,
    "width": 360,
    "height": 640,
    "embedded": false,
    "path": "/Users/example/Movies/Sample.mp4"
  },
  "language": "en-US",
  "source": { "kind": "video" },
  "words": [
    { "text": "Hello", "start": 0, "end": 0.24 },
    { "text": "from", "start": 0.24, "end": 0.54 }
  ],
  "captions": [
    {
      "id": "2C54DE86-C17A-4AC8-A57F-97B38853BBC5",
      "words": [
        { "text": "Hello", "start": 0, "end": 0.24 },
        { "text": "from", "start": 0.24, "end": 0.54 },
        { "text": "captioner.", "start": 0.54, "end": 1.26 }
      ]
    }
  ],
  "edited": false,
  "speakers": { "mode": "off", "count": 0 },
  "style": {
    "id": "karaoke",
    "name": "Karaoke",
    "font": { "type": "system", "design": "sansSerif" },
    "weight": "bold",
    "sizeScale": 0.05,
    "letterCase": "asSpoken",
    "letterSpacing": 0,
    "lineSpacing": 0.18,
    "textColor": { "red": 1, "green": 1, "blue": 1, "alpha": 1 },
    "strokeWidth": 0,
    "strokeColor": { "red": 0, "green": 0, "blue": 0, "alpha": 1 },
    "shadowRadius": 0.1,
    "shadowOpacity": 0.7,
    "shadowColor": { "red": 0, "green": 0, "blue": 0, "alpha": 1 },
    "highlight": "color",
    "activeTextColor": { "red": 1, "green": 0.6235294117647059, "blue": 0.0392156862745098, "alpha": 1 },
    "highlightColor": { "red": 0.8392156862745098, "green": 0.13725490196078433, "blue": 0.7254901960784313, "alpha": 1 },
    "popActiveWord": false,
    "lineBackground": false,
    "lineBackgroundColor": { "red": 0, "green": 0, "blue": 0, "alpha": 0.7 },
    "cornerRadius": 0.22,
    "progressiveReveal": false,
    "singleWord": false,
    "grouping": { "maxWordsPerLine": 4, "maxLines": 2, "maxCharactersPerLine": 24, "maxDuration": 5, "pauseBreak": 0.9 },
    "speakerColors": [
      { "red": 1, "green": 0.8392156862745098, "blue": 0.0392156862745098, "alpha": 1 },
      { "red": 0.39215686274509803, "green": 0.8235294117647058, "blue": 1, "alpha": 1 },
      { "red": 0.18823529411764706, "green": 0.8196078431372549, "blue": 0.34509803921568627, "alpha": 1 },
      { "red": 1, "green": 0.43137254901960786, "blue": 0.8627450980392157, "alpha": 1 }
    ]
  },
  "placement": {
    "landscape": { "vertical": 0.88, "alignment": "center", "horizontalInset": 0.06, "maxWidth": 0.88 },
    "portrait": { "vertical": 0.75, "alignment": "center", "horizontalInset": 0.06, "maxWidth": 0.88 }
  },
  "text": { "showPunctuation": true, "titleCase": false, "showCurseWords": true },
  "watermark": { "opacity": 0.85, "width": 0.18, "position": "topRight", "margin": 0.04 },
  "poster": "/9j/4AAQSkZJRgABAQAA..."
}
```

### Top level

| Key | Type | Required | Meaning |
|---|---|---|---|
| `format` | string | yes | Always `fm.beard.captioner.project`. |
| `version` | integer | yes | `1`. |
| `app` | object | yes | Who wrote the file: `platform` (`macOS`, `iOS`, `Android`), `version`, `build`, all strings. Informational. |
| `id` | string | yes | A UUID for the project. It stays the same through every save, so apps can tell a project from a copy of another. Compare without regard to case. |
| `created`, `modified` | date | yes | When the project was first saved and last saved. |
| `video` | object | yes | See below. |
| `language` | string | yes | The spoken language as a BCP 47 tag (`en-US`, `es`, `zh-Hans`). An app that only knows languages uses the part before the first hyphen. |
| `source` | object | yes | `{"kind":"video"}` when the captions came from the video's speech, or `{"kind":"subtitles","name":"clip.srt"}` when they were imported from a subtitle file. |
| `words` | array of word | yes | The words as recognized (or imported, or translated), in order. "Rebuild from Transcript" regroups these. May be empty if the video was saved before it had captions; the app then generates them. |
| `captions` | array of caption | yes | The captions as shown, in order, without overlaps. |
| `edited` | boolean | yes | True once the captions were changed by hand. While false, changing the style's `grouping` regroups `words` into new captions. |
| `translation` | object | no | Present while the captions are a translation: `target` (BCP 47 tag of the language translated into), `originalWords`, `originalCaptions` (what to go back to). Since 1.6, also `originalEdited`: `true` when the original captions had been changed by hand, so going back restores `edited`; left out when false. |
| `speakers` | object | yes | `mode`: `"off"`, `"automatic"`, or `"2"`, `"3"`, `"4"` (how many voices to look for). `count`: how many voices the last detection found (0 if none). |
| `style` | object | yes | See below. |
| `placement` | object | yes | `landscape` and `portrait`, each `{vertical, alignment, horizontalInset, maxWidth}`. `vertical` is the center of the caption block, 0 at the top edge to 1 at the bottom; `alignment` is `leading`, `center` or `trailing`; the other two are fractions of the frame width. |
| `positions` | array of position | no | Since 1.6. Where the captions move to a different place on the frame, in time order. See below. Left out when the video has one position. |
| `text` | object | yes | `showPunctuation`, `titleCase`, `showCurseWords` (booleans). Since 1.6, `hideFillerWords` (boolean, false when missing): filler sounds such as "um" and "uh" are not drawn or written to caption files; their words stay in `words` and `captions` with their timing. |
| `dictionary` | string | no | Since 1.6. The UUID of the user dictionary (a list of spellings kept in the app's settings on the Mac) applied to this video. The spellings are already in `words` and `captions`; the id only reconnects the list on a device that has it. Another device ignores it and may drop it. |
| `watermark` | object | yes | `opacity`, `width` (fraction of the frame width), `position` (`topLeft`, `top`, `topRight`, `left`, `center`, `right`, `bottomLeft`, `bottom`, `bottomRight`), `margin` (fraction of the frame's shorter side). When there is a watermark, also `fileName` and `image`, the picture file's bytes in Base64 (PNG, JPEG, HEIC and so on). No `fileName` means no watermark. |
| `fontFile` | object | no | When `style.font` is a `custom` font: `fileName` and `data` (the font file in Base64), so the project looks the same on a device that does not have the font. |
| `poster` | string | no | A small JPEG (at most 480 pixels on its longer side) of a frame with a caption on it, for lists of projects. |

### `video`

| Key | Type | Required | Meaning |
|---|---|---|---|
| `fileName` | string | yes | The video's file name with its extension. |
| `byteCount` | integer | yes | Its size in bytes. When `embedded`, this equals `V`. |
| `duration` | number | yes | Seconds. |
| `width`, `height` | integer | yes | The frame as displayed (after rotation). |
| `embedded` | boolean | yes | True when the video is inside the file (the second layout). |
| `path` | string | no | Where the video was on the device that saved the project. |
| `homePath` | string | no | The same place relative to the user's or app's home folder, when it is inside it (`Documents/Imports/clip.mov`). An iPhone app's container moves between installs; this still finds the file. |
| `bookmark` | string | no | Apple platforms: a bookmark for the file, which follows it when it is renamed or moved. Other platforms neither write nor use it. |

Finding the video of a project that does not include it, in order: the bookmark (Apple), `homePath`
under the home folder, `path`, then a file called `fileName` in the same folder as the project.
If none is there, ask the user to choose the video, open the project with it, and save the
project again so it remembers the new place. A project made on another device will usually need
this unless it includes the video.

### word and caption

A word is `{"text","start","end"}` with an optional `"speaker"` (1 to 4). A caption is
`{"id","words"}` with an optional `"speaker"` (1 to 4, the voice it is colored for); `id` is a UUID
string. A caption's own start and end are its first word's `start` and last word's `end`. A blank
caption (it holds its place and shows nothing) has one word whose `text` is empty.

Since 1.6 a caption may carry `"endsOnTime"` (boolean, false when missing). A caption normally
stays on screen after its last word until the next caption starts, for at most the app's hold
time (a setting, one second by default), so captions do not flicker off between phrases. One
whose end was set by hand (dragged on the timeline or typed in Edit Timing) has `endsOnTime`
true and leaves exactly at its last word's `end`. When a caption is split, the second part keeps
the value and the first part goes back to false; a merged caption takes the second one's.

### position (since 1.6)

`{"id","time","placement"}`. `id` is a UUID string, `time` is seconds, and `placement` has the
same shape as the top-level `placement`. The top-level `placement` applies from the start of the
video to the first position's `time`; each position applies from its `time` to the next one's.
A position starts at a caption, so `time` equals that caption's start and moves with it when the
caption is retimed. The position of a caption is decided by its own start: one that is still on
screen when the next position begins stays where it was. No two positions share a `time`.

### `style`

| Key | Type | Meaning |
|---|---|---|
| `id`, `name` | string | The preset or saved style it came from (`highlight`, `karaoke`, `saved-<uuid>` and so on) and its display name. |
| `font` | object | `{"type":"system","design":"sansSerif"}` (`design`: `sansSerif`, `rounded`, `serif`, `monospaced`), `{"type":"installed","family":"Avenir Next"}`, or `{"type":"custom","fileName":"Brand.ttf"}`. A device without an installed family falls back to the system font. |
| `weight` | string | `regular`, `medium`, `semibold`, `bold`, `heavy`, `black`. |
| `sizeScale` | number | Font size as a fraction of the frame's shorter side. |
| `letterCase` | string | `asSpoken`, `uppercase`, `lowercase`. |
| `letterSpacing` | number | Tracking in ems. |
| `lineSpacing` | number | Extra space between lines, as a fraction of the font size. |
| `textColor`, `strokeColor`, `shadowColor`, `activeTextColor`, `highlightColor`, `lineBackgroundColor` | color | |
| `strokeWidth`, `shadowRadius`, `cornerRadius` | number | Fractions of the font size. |
| `shadowOpacity` | number | 0 to 1. |
| `highlight` | string | How the spoken word stands out: `none`, `box`, `color`, `underline`. |
| `popActiveWord`, `lineBackground`, `progressiveReveal`, `singleWord` | boolean | |
| `grouping` | object | `maxWordsPerLine`, `maxLines`, `maxCharactersPerLine` (integers), `maxDuration`, `pauseBreak` (seconds). |
| `balanceLines` | boolean | Since 1.6; true when missing. A caption that wraps onto more than one line is wrapped at the narrowest width that keeps the same number of lines, so the lines come out near equal and the last is never one stranded word. False wraps each line as full as it goes. |
| `speakerColors` | array of color | Four colors, for speakers 1 to 4. |

All of these are required when writing. A reader gives a missing one the app's default for a new style.

Balanced wrapping, so every app breaks lines in the same places: measure each word and a space
in the caption's font. Wrap greedily at the allowed width (`maxWidth` of the frame) and note the
number of lines. Then search between the widest single word and the allowed width, halving the
range up to 16 times or until it is under half a pixel, for the narrowest width at which greedy
wrapping still gives no more lines than that, and use the wrap from that width.

## Saving

A project is saved once by the user (name, place, whether to include the video). After that the
app writes every change to the same file about a second after the last edit, and once more when
the video leaves the queue or the app goes to the background. `modified` and `poster` are
refreshed on each save; `id` and `created` never change.

Each app keeps its own list of recently saved or opened projects (newest first, keyed by `id`)
and shows it where a user starts: the File menu and empty window on the Mac, the home screen on
iPhone, iPad and Android.

## Samples

`project-samples/Sample.captioner` points to its video. The path in it does not exist, so opening
it finds `Sample.mp4` beside it when the app can see that folder, and asks for the video otherwise.
`project-samples/Sample With Video.captioner` includes the video. Both were written by Captioner
1.5 for the Mac from `Sample.mp4`, with the Karaoke style.
`project-samples/Sample 1.6.captioner` was written by 1.6 from the same video and has the keys
added in 1.6: two positions, a caption with `endsOnTime`, `balanceLines` and `hideFillerWords`.
