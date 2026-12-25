# The `.rapidboard` file format (version 2)

A Rapidboard board file is an ordinary **zip archive** with a `.rapidboard` extension. Any app or language that can read zip and JSON can open, show, edit and write boards, so a future Android, iPhone, Windows or web version, or someone else's app, can work with the same files.

> **Older names.** The app was developed as Driftboard before its first public release. Files from those builds use the `.driftboard` extension and `"format": "driftboard"`, and are otherwise identical. Readers should accept both, and writers should write the new names.

Rename a board to `.zip` and you can look inside it with any unzip tool.

```
My Board.rapidboard
├── board.json                 required: the board and its items
├── media/<item-id>.<ext>      optional: one file per image, PDF or attached file
└── preview.png                optional: a picture of the whole board
```

- Entries may be **stored** or **deflate**-compressed. Rapidboard compresses `board.json` and stores everything else.
- Paths use forward slashes and UTF-8.
- Readers must ignore entries they don't know about.
- `preview.png` is only for showing the board without drawing it (a file browser, a chat preview). Readers should never treat it as the board's content, and writers may leave it out.

## `board.json`

```json
{
  "format": "rapidboard",
  "version": 2,
  "app": "Rapidboard",
  "board": { ... }
}
```

| Field | Type | Notes |
| --- | --- | --- |
| `format` | string | `"rapidboard"` (or `"driftboard"` in files from before the rename). Reject the file otherwise. |
| `version` | integer | `2` for this spec. Readers should refuse versions higher than they know. |
| `app` | string | Optional. The app that wrote the file. |
| `board` | object | See below. |

### Conventions

- **Coordinates** are in points on an unbounded board. **x grows to the right and y grows downward.** The origin has no special meaning.
- **Rects** are `[[x, y], [width, height]]`, where `x, y` is the top-left corner. Example: `[[100, 50], [200, 120]]`.
- **Points** are `[x, y]`, **sizes** are `[width, height]`.
- **Colors** are objects with sRGB components from 0 to 1: `{"r": 1, "g": 0.89, "b": 0.48, "a": 1}`.
- **Ids** are UUID strings, such as `"6F1C2B9E-3A0B-4C51-9C1D-2E8B5C1F0A77"`.
- **Dates** are ISO 8601 in UTC, such as `"2026-12-25T05:30:00Z"`.
- **Rotation** is in radians, around the center of the item's rect. Positive values turn clockwise on screen.
- In the Board, Item and TextStyle objects, every field except those marked required may be missing, and readers use the defaults listed here. Inside Table, Drawing and Connector objects, every field shown is required, except a connector end's `itemID` and `side`. Unknown fields must be ignored, and a writer that edits a file should keep fields it doesn't understand where it can.

### Board

| Field | Type | Default | Notes |
| --- | --- | --- | --- |
| `id` | UUID | new id | |
| `title` | string | `"Untitled"` | |
| `created`, `modified` | date | now | |
| `items` | array of Item | **required** | Drawing order: later items are on top. |
| `background` | string | `"plain"` | `"plain"`, `"grid"` or `"dots"`. |
| `viewport` | object | none | `{"offset": [x, y], "zoom": 1.0}`: where the view was. `offset` is where board point (0, 0) appears on screen. |
| `scenes` | array | `[]` | Saved views: `{"id": UUID, "name": string, "rect": Rect}`. |
| `canvasColor` | Color | none | A fixed board color. None means the board follows light and dark mode. With a fixed color, items keep their light-mode colors. |

### Item

Every item has these fields. Which other fields matter depends on `kind`.

| Field | Type | Default | Notes |
| --- | --- | --- | --- |
| `id` | UUID | new id | Unique within the board. |
| `kind` | string | **required** | `sticky`, `text`, `shape`, `card`, `table`, `image`, `pdf`, `file`, `drawing`, `connector`. |
| `frame` | Rect | **required** | The unrotated rect. For connectors it is ignored by readers. |
| `rotation` | number | `0` | Radians. Not used by connectors. |
| `groupID` | UUID | none | Items sharing a group id are selected and moved together. |
| `locked` | bool | `false` | Locked items can't be moved, edited or deleted until unlocked. |
| `opacity` | number | `1` | 0 to 1. |
| `text` | string | `""` | Text of sticky notes, text boxes, shapes and cards, and the label of a connector. Plain text; new lines are `\n`. |
| `textStyle` | TextStyle | see below | Applies to all of the item's text. |
| `fill` | Color | none | Background color. None means transparent. |
| `stroke` | Color | none | Border or line color. None means no border. |
| `strokeWidth` | number | `2` | Points. |
| `dashed` | bool | `false` | |
| `dotted` | bool | `false` | Round dots. Wins over `dashed`. |
| `shadow` | bool | `false` | A soft drop shadow under the item. |
| `cornerRadius` | number | none | For `roundedRectangle` shapes: the corner radius as a fraction (0 to 1) of half the shorter side. None means 0.36. For `image` items: rounded corners of that size; none means square corners. |
| `tail` | Point | none | For `speechBubble` shapes: where the tail points, in fractions of the frame (0,0 is the top-left corner, 1,1 the bottom-right; usually outside). With a tail, the bubble's body is an ellipse filling the frame. |
| `shape` | string | `"rectangle"` | For `shape` items. See the list below. |
| `table` | Table | none | For `table` items. |
| `drawing` | Drawing | none | For `drawing` items. |
| `connector` | Connector | none | For `connector` items. |
| `mediaFile` | string | none | For `image`, `pdf` and `file` items: the path of the item's data inside the zip, for example `"media/6f1c2b9e-....png"`. |
| `fileName` | string | none | For `file` items: the original file name, including its extension. |
| `link` | string | none | A web address. Rapidboard shows cards with a link as link cards and opens the address on double-click. |
| `libraryShape` | LibraryShape | none | For `shape` items from the shape library, and shapes made with Unite, Intersect, Subtract, Exclude or Break Apart: the outline as SVG path data. When set, draw it instead of `shape`. |
| `maskShape` | string | none | For `image` items: a shape name (see Shapes). Draw only the part of the picture inside that shape, stretched to the frame. |
| `keepProportions` | bool | none | Whether resizing keeps the item's proportions. None means the usual: yes for sticky notes, images and PDFs, no for everything else. |
| `outline` | Outline | none | For `shape` items drawn with the pen or made editable: the outline point by point. When set, draw it instead of `libraryShape` and `shape`. |
| `linkTitle` | string | none | For link cards: the page title from the link preview. A link card with a `linkTitle` or an image (`mediaFile`) shows as a preview: the picture on top, then the title and site. |
| `modelAngles` | `[x, y]` | none | For `file` items holding a 3D model: how far it is turned, in radians. x turns it left and right, y tips it forward and back. |
| `imageCrop` | `[[x, y], [w, h]]` | none | For `image` items: the part of the picture shown, in fractions of the whole picture (top-left origin). Stretch that part to the frame. |
| `autosizeText` | bool | none | For sticky notes and shapes: false keeps `textStyle.fontSize`; none or true shrinks text to fit. |
| `textVertical` | string | none | For sticky notes and shapes: `"top"`, `"middle"` or `"bottom"`. None means middle. |
| `points` | integer | none | For `star` shapes: the number of points (3 to 40, default 5). For `pentagon`, `hexagon` and `octagon`: the number of sides. |

### Kinds

- **`sticky`**: a square note filled with `fill`. Text is centered and shrinks to fit the note.
- **`text`**: a text box. Text starts at the top left (with 4 pt padding); the box grows downward to fit.
- **`shape`**: the outline named by `shape`, filled with `fill` and outlined with `stroke`. Text is centered inside.
- **`card`**: a rounded card filled with `fill` (white by default), 16 pt padding, text from the top. Grows to fit.
- **`table`**: a grid; see Table.
- **`image`**: a picture (PNG, JPEG, GIF, HEIC or WebP) drawn to fill `frame`.
- **`pdf`**: a PDF document. Rapidboard shows its first page in `frame`.
- **`file`**: any other attached file, shown as an icon, name and size. Apps should let people open or save it.
- **`drawing`**: freehand ink; see Drawing.
- **`connector`**: a line or arrow, optionally attached to items; see Connector.

### Shapes

`rectangle`, `roundedRectangle`, `oval`, `diamond`, `triangle`, `rightTriangle`, `parallelogram`, `trapezoid`, `pentagon`, `hexagon`, `octagon`, `capsule`, `blockArrow` (pointing right), `arrowLeft`, `arrowUp`, `arrowDown`, `doubleArrow`, `chevron`, `star`, `heart`, `plus`, `lightning`, `cloud`, `speechBubble`, `document`, `cylinder`.

Every shape is drawn to fill the item's frame. An app that doesn't know a shape name should draw a rectangle.

### LibraryShape

```json
{ "name": "bird", "viewBox": 256, "paths": ["M236.44,73.34,213.21,57.86A60,60,0,0,0,1..."] }
```

- `paths`: SVG path data (the `d` attribute), drawn in a square from 0,0 to `viewBox`,`viewBox` and stretched to fill the item's frame. Fill every path with the item's `fill` using the nonzero rule, then outline with `stroke` if set.
- `bounds`: optional `[[x, y], [width, height]]`. When present, stretch that part of the viewBox (not the whole square) to fill the item's frame. Rapidboard sets it so a shape's frame fits its outline tightly.
- `evenOdd`: optional bool. When true, fill with the even-odd rule instead of nonzero.
- `name`: the shape's name in Rapidboard's library, for display only. Everything needed to draw it is in `paths`. Shapes made by combining others have names starting with `custom-`.
- Rapidboard's library comes from Phosphor Icons (MIT License). An app that can't read SVG paths can draw the fallback in `shape`.

### Outline

```json
{ "contours": [ { "closed": true, "points": [
  { "point": [0, 1] },
  { "point": [0.5, 0], "inHandle": [0.2, 0], "outHandle": [0.8, 0] },
  { "point": [1, 1] }
] } ] }
```

- Coordinates are fractions of the item's frame: `[0, 0]` is the top-left corner and `[1, 1]` the bottom-right. Points and handles may sit slightly outside.
- Each contour starts at its first point. Between two points draw a straight line when the first has no `outHandle` and the second no `inHandle`; otherwise a cubic curve whose controls are the first point's `outHandle` (or the point itself) and the second point's `inHandle` (or the point itself).
- A `closed` contour also joins its last point to its first and is filled with `fill` (nonzero rule). Open contours are only outlined with `stroke`.

### Attached media

`file` items whose `fileName` ends in a video extension (such as `.mov` or `.mp4`) or an audio extension (such as `.m4a` or `.mp3`) are shown as players, and `.usdz`, `.usd`, `.obj`, `.stl`, `.ply`, `.dae`, `.abc` and `.scn` files as 3D models. The data is stored like any other file. Images whose data is a GIF keep every frame and play when shown large enough.

### TextStyle

| Field | Type | Default |
| --- | --- | --- |
| `fontFamily` | string | none (the system font) |
| `fontSize` | number | `18` |
| `bold`, `italic`, `underline`, `strikethrough` | bool | `false` |
| `alignment` | string | `"center"` (`"left"`, `"center"` or `"right"`) |
| `color` | Color | `{"r": 0.114, "g": 0.114, "b": 0.122, "a": 1}` (near black) |

Near-black text and lines are shown in a light color when the board is drawn dark, so files look right in both appearances.

### Table

```json
{ "rows": 3, "columns": 3, "hasHeader": true,
  "cells": [["Name", "Role", "Notes"], ["", "", ""], ["", "", ""]] }
```

Rows share the frame's height equally and columns share its width equally. `cells` is a list of rows, each a list of strings. If it has the wrong number of rows or columns, readers pad it with empty strings or cut it to `rows` × `columns`. When `hasHeader` is true the first row is bold with a light background. `fill` is the table background and `stroke` the grid line color. The outside corners are rounded (12 pt). `borders` (optional) says which lines are drawn: `"all"` (default), `"none"`, `"outside"`, `"inside"`, `"horizontal"` or `"vertical"`.

### Drawing

```json
{ "baseSize": [220, 90],
  "strokes": [ { "points": [[4, 10], [12, 18], [30, 22]], "color": {...}, "width": 3, "isHighlighter": false } ] }
```

Stroke points are relative to the frame's top-left corner, measured when the frame had size `baseSize`. When the frame is resized, scale the points by `frame.width / baseSize.width` and `frame.height / baseSize.height`. Highlighter strokes are drawn semi-transparent with a multiply blend.

Each stroke may have a `brush`: `"pen"` (thinner at the ends), `"monoline"` (even width), `"marker"`, `"pencil"`, `"crayon"` (speckled), `"fountainPen"` (thick and thin with direction), `"watercolor"` (soft and see-through) or `"highlighter"`. Without one, the stroke is a pen stroke, or a highlighter stroke when `isHighlighter` is true. An app that doesn't know a brush can draw an even line.

### Connector

```json
{ "style": "curved", "startHead": "none", "endHead": "arrow",
  "start": { "itemID": "6F1C...", "side": "right", "point": [310, 120] },
  "end":   { "point": [520, 260] } }
```

- `style`: `"straight"`, `"curved"` or `"elbow"` (right angles).
- `startHead`, `endHead`: `"none"`, `"arrow"` (open), `"triangle"` (filled) or `"circle"`.
- Each end is either **attached** (`itemID` and `side` set) or **free** (only `point`).
  - An attached end follows the item when it moves. Rapidboard draws it where a line from the item's center toward the other end (the other item's center, or the free point) leaves the item's outline, a few points outside it, so lines never cross the shapes they join. For `elbow` lines it leaves from the middle of the side that faces the other end. `side` (`top`, `right`, `bottom` or `left`) records the side the line was first attached to; early development builds put the end at the middle of that side, after the item's rotation, which is also acceptable.
  - `point` is always present: for attached ends it is the last known position, so the line still makes sense if the item is missing.
- Curved lines leave each attached end straight out from the outline, then curve toward the other end.
- `bend` (optional, a point `[x, y]`): for curved lines, how far the middle of the line is pulled away from the midpoint of a straight line between the ends. With a bend, the line is the quadratic curve through `start`, `midpoint + bend` and `end`. Attached ends then face the bend point. Ignored for straight and elbow lines.
- `text` on a connector is a label drawn at the middle of the line.
- `stroke`, `strokeWidth` and `dashed` style the line. `frame` is not meaningful for connectors.

## Reading older files

The earliest development builds (then called Driftboard) wrote version 1 files: the bytes `DRIFTBOARD1` followed by zlib-compressed JSON with images and PDFs inline as base64 (`imageData` and `pdfData` fields). Rapidboard still reads them. Plain JSON files (starting with `{`) with inline base64 media are also accepted, which is handy for scripts.

## Writing a board from another app

The smallest valid file is a zip with this `board.json`:

```json
{
  "format": "rapidboard",
  "version": 2,
  "board": {
    "title": "Hello",
    "items": [
      { "kind": "sticky", "frame": [[0, 0], [200, 200]], "text": "Hi there",
        "fill": {"r": 1, "g": 0.886, "b": 0.478, "a": 1} }
    ]
  }
}
```

`docs/example.rapidboard` in this repository is a fuller example with a shape, a table, a connector and an image.
