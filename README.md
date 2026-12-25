# Rapidboard

**Free whiteboard, works offline.**

Free, offline whiteboard. **Available now for Mac**; a web version and then a Windows version are coming, reading the same board files. A Freeform alternative with an infinite canvas, sticky notes, shapes, connectors and drawing, plus Quick Insert (`/`) and rebindable shortcuts. Good for interviews, system design and brainstorming. No account, open file format.

- **Quick Insert.** Press `/` anywhere on the board, type a few letters ("sti" for sticky note, "arr" for arrow) and press Return. Single keys add items and switch tools, `?` shows every shortcut, and all of them can be changed in Settings.
- **Sharing as files.** Send a board as an editable `.rapidboard` file, or as a PDF or image that opens on any iPhone, Android phone or computer.
- **An open file format.** A board file is a zip with JSON and the original images, documented in [docs/FILE-FORMAT.md](docs/FILE-FORMAT.md), so other apps can read and write boards.
- **For interviews and design sessions:** Rapidboard suits interviews where you **share your screen** (system design, whiteboard coding, walkthroughs). It has **no live co-editing**: the other person sees your screen but can't draw on your board.

Before its first public release, Rapidboard was developed under the name Driftboard. It still opens `.driftboard` files, and on first launch it copies boards and settings from those development builds, leaving the old copies in place.

<!-- Screenshots: add images to docs/screenshots/ and link them here, for example:
![A board in Rapidboard](docs/screenshots/board.png)
-->

Rapidboard has its own name, icon, colors and wording. It is not affiliated with Apple and does not use Apple's artwork, icons or code. The layout (sidebar, toolbar, board) is a common Mac pattern built from standard macOS controls and SF Symbols.

> **Status:** version 1.0.1. Source: [github.com/evans-prince/rapidboard](https://github.com/evans-prince/rapidboard). Rapidboard was written with an AI coding assistant on a machine without Xcode, then built and tested on a Mac. Please [open an issue](https://github.com/evans-prince/rapidboard/issues) if something doesn't build or behaves oddly.

---

## Install on your Mac

Needs macOS 14 Sonoma or later.

1. Download **Rapidboard.zip** from the [latest release](https://github.com/evans-prince/rapidboard/releases/latest) and double-click it to unzip.
2. Drag **Rapidboard.app** into your **Applications** folder.
3. Open it. The first time, macOS says **"Apple could not verify “Rapidboard.app” is free of malware that may harm your Mac or compromise your privacy."** Click **Done**.
4. Open **System Settings > Privacy & Security** and scroll down to **Security**. Next to the message saying Rapidboard was blocked, click **Open Anyway**.
5. Confirm with your password or Touch ID, then click **Open Anyway** once more.

You only do this once. After that, Rapidboard opens like any other app.

**Why the warning appears:** Apple shows it for any downloaded app that isn't *notarized*. Notarizing needs a paid Apple Developer Program membership (99 USD a year), which this free project doesn't have yet. It isn't a sign that anything harmful was found. The full source is in this repository, so you can read it or build the app yourself (below).

**Using Terminal instead:** after step 2, run

```
xattr -dr com.apple.quarantine /Applications/Rapidboard.app
```

macOS marks every downloaded file as "from the internet", and that mark is what triggers the check. This command removes the mark from this one app, so it opens straight away. Only do this for apps you trust.

## Build from source

### Requirements

- macOS 14 Sonoma or later
- Xcode 15 or later (free from the Mac App Store)
- No Apple Developer account is needed to build and run it on your own Mac

### Build and run

1. Clone the repository (`git clone` followed by the repository's address), or download it as a zip from GitHub's **Code** button and unzip it.
2. Open the `macos` folder and double-click **`Rapidboard.xcodeproj`**. Xcode opens the project.
3. At the top of the Xcode window, make sure the scheme says **Rapidboard** and the destination says **My Mac**.
4. Press **⌘R** (Product > Run). Xcode builds the app and opens it.

The project is set to "Sign to Run Locally", so you don't need to pick a team. If Xcode still asks about signing, open the project settings (click **Rapidboard** at the top of the file list), choose the **Rapidboard** target, open **Signing & Capabilities**, and either pick your personal team or set **Signing Certificate** to **Sign to Run Locally**.

#### Make a copy of the app you can keep and share

1. In Xcode choose **Product > Archive**.
2. When the Organizer window opens, select the archive and click **Distribute App**.
3. Choose **Copy App** (on some Xcode versions: **Custom > Copy App**), then pick a folder.
4. You now have `Rapidboard.app`. Drag it into your **Applications** folder.

A quicker way for your own use: after **⌘R** works, choose **Product > Show Build Folder in Finder**, open `Products/Debug`, and copy `Rapidboard.app` to Applications. Debug builds are a little slower than archived ones.

## Sharing the app with other people

You can zip `Rapidboard.app` and send it to anyone on macOS 14 or later. They'll see the same warning the first time, and open it with the steps in [Install on your Mac](#install-on-your-mac).

**To skip these warnings for everyone**, the app has to be signed with a Developer ID certificate and notarized by Apple. That needs a paid Apple Developer Program membership (99 USD a year). With a membership: set your team in Signing & Capabilities, turn on **Hardened Runtime**, then use **Product > Archive > Distribute App > Developer ID**, and Xcode notarizes it for you.

## Using Rapidboard

### The sidebar and gallery

- **Boards:** All Boards, Recents, Shared (boards people sent you), Favorites and Recently Deleted, each with a count.
- **Folders:** click the folder button at the top of the sidebar to make one. Right-click a folder to rename or delete it (its boards stay in All Boards). New boards made while a folder is selected go into it.
- The sidebar stays visible while a board is open. Hide or show it with the sidebar button.
- Click a board to open it. Right-click for **Rename**, **Duplicate**, **Add to Favorites**, **Move to Folder**, **Share** and **Delete**.
- Deleted boards stay in Recently Deleted for 30 days. Right-click there to **Recover** or **Delete Permanently** (this asks you to confirm). **Delete All** also asks first.
- Search boards by name with the search field.
- Boards save on their own as you work. There is no Save command.

### On a board

- **Toolbar:** back to boards and the board's name on the left (click the name to rename). In the middle: the gallery button (the image library and your Photos), then a group with draw, text box, shapes, sticky note, table and attach. Note cards are in the Insert menu and Quick Insert. On the right: Share and New Board.
- **Bottom left:** zoom out, zoom level (click for presets) and zoom in. Once the board has scenes: previous scene, the scene list and next scene. The star adds a scene from the current view.
- **Bottom right:** show or hide connection arrows, the background menu (Adaptive, eight board colors or any color), and the grid (click to switch dots on or off, hold for grid lines and snapping).
- **Background:** Adaptive boards follow Dark Mode. On a dark board, black text and lines turn light, white turns dark, and colored fills and sticky notes get deeper. A board with its own color (Paper, Midnight and so on) keeps the light colors, and the toolbar takes the board's color.
- **Format bar:** select something and a small bar appears just above it, like Freeform's: the color dot (sticky colors and size, or 12 fill colors, No Fill and any color), the outline button (none, solid, dashed or dotted, width and color), table rows and columns, table borders and fill, and Aa for text (style, bold, italic, underline, strikethrough, size, alignment, font and color). The … button has shape type, shadow, opacity, Copy Style and Paste Style, arrange, group, lock, duplicate and delete. While you type, text controls show under the item.
- **Selecting several items** shows one box with corner dots and a small pill under it: the arrange button (Align, Distribute, Group, or Ungroup for a group) and a lock button.
- **Selection:** blue dots on the corners and sides resize, the circular arrow off the top-right corner rotates, and the green dot changes a rounded rectangle's corners or moves a speech bubble's tail. Locked items show gray crossed dots and an unlock button above them.
- **Drawing:** click the pen button in the toolbar (or press P). A palette at the bottom has lasso select, the drawing tool with five widths (pen, monoline, marker, pencil, crayon, fountain pen, watercolor, highlighter and eraser) and the ink color. Press Done or Escape to stop.
- **Shapes:** the Shapes button opens a grid in Freeform's order: bird, circle and rounded square; block arrow, cube and line; arrow, curve and triangle; pentagon, square and diamond, with up to three shapes you used recently first, then Draw with Pen, Browse Shape Library and More Shapes (26 shapes in four groups) below. New shapes are solid light blue with no border. Library shapes keep their own proportions, so a wide shape comes out wide.
- **Image library (⇧⌘K):** about 1,850 pictures (smileys, people, animals, food, travel, activities, objects, symbols and flags) with search, from the free Twemoji set. The gallery button opens it too. The paperclip button and Insert menu also open the macOS Photos picker, or pick image files. Pictures come with the app, so it works offline.
- **Shape library (⇧⌘L):** about 1,400 filled shapes (animals, objects, people, arrows, weather, travel and more) in 17 categories, with search. They take the shape's fill color like any other shape. Quick Insert finds them too: press / and type "rocket".
- **Connectors:** select or hover over an item to see four blue arrows around it. Drag from an arrow to another item to connect them, or let go on an empty spot to pick what to add there, already connected. The first choice is a copy of the item the line came from (the same library shape, picture or sticky note, at the same size and style). Lines stay attached when items move: each end slides around the outline of its item to face the other end, so a line never cuts across a shape. Double-click a line to give it a label.
- **Selected lines:** blue dots at the ends move them, and the green dot in the middle bends the line (drop it back on the middle to straighten it). A small bar above the line has Line Style (solid, dashed or dotted, width and color), Line Ends (none, arrow, filled arrow or dot at each end) and Connection Style (straight, right angle or curved).
- **Text:** every shape, sticky note, text box and card takes text. Double-click it, press Return, or select it and just start typing. Sticky note text shrinks to fit. Press Escape to stop typing. Double-click an empty spot to start a text box there.
- **Tables:** new tables are 2 by 2 with rounded corners. Double-click a cell to type. Tab moves to the next cell and Return to the cell below. The format bar sets rows, columns and a header row, the borders (all, none, outside, inside, horizontal or vertical), their width and color, and the table fill.
- **Cards and links:** a note card is a white card for longer notes. Paste a web address to make a link card; double-click opens it in your browser (Option-double-click edits it).
- **Photos, PDFs and files:** drag them in from Finder, paste them, or use Attach. Double-click a PDF to open it in Preview, or any other file to open it in its own app.
- **Scenes:** click the star at the bottom left to save the current view as a scene, then step through scenes with the arrows next to it, or ⌥⌘] and ⌥⌘[, like slides; the view glides from one scene to the next. ⇧⌘S adds a scene and ⇧⌘0 zooms to the selection, as in Freeform. The scene list renames, updates, reorders (Move Up and Move Down) and deletes scenes.
- **Find and replace:** ⌘F finds text anywhere on the board, including table cells and file names. Tick Replace to replace one match or all of them.
- **Print and export:** ⌘P prints the whole board on one page. File > Export Scenes as PDF and Print Scenes make one page per scene.
- **Copy and paste style:** ⌥⌘C copies an item's colors, lines and text style, and ⌥⌘V pastes them onto the selection.
- **Pan and zoom:** scroll or swipe with two fingers to move around, pinch or ⌘-scroll to zoom, hold Space and drag to pan.
- **Selecting and arranging:** click, Shift-click, drag a box around items, or draw a loop with the lasso. Drag the circular arrow off the top-right corner, or Command-drag a corner dot, to rotate (hold Shift for 45° steps). Hold Shift while resizing to keep proportions, or turn on Arrange > Constrain Proportions for an item, and Option-drag to make a copy.
- **Pointers:** the pointer turns into resize arrows over the dots and edges of a selection, a turning arrow over the rotate knob, and a hand over connection arrows. You can drag any edge of a selection, not only its dots.
- **Groups:** a selected group shows one box, with a small pill under it. The pill's arrange button offers Ungroup, and its lock button locks or unlocks the group. For several items that aren't grouped, the arrange button offers Align, Distribute, Group and Combine Shapes.
- **Several items at once** can be turned together with the rotate knob of the selection.
- **Photos** start with rounded corners and a soft shadow, like Freeform. Format > Image (or the … menu) has Rounded Corners, Crop… (also a double-click on the picture), Original Size and Replace Image…. Drop a picture onto a plain shape to put the picture inside that shape.
- **Text in notes and shapes:** Format > Autosize Text turns shrinking-to-fit on or off, and Text Position puts text at the top, middle or bottom.
- **Lines:** new connections are straight. Format > Shapes and Lines > Toggle Line Type (⌥⌘L) switches a line between straight, right angle and curved. Insert > Connection Line adds a straight arrow.
- **Version:** the bottom of the sidebar and Settings > General show which version you're running.
- **Smart guides:** while you move or resize items, yellow lines show when edges or centers line up with other items, and short marks show equal spacing between items or matching widths and heights. Items snap into place, and a trackpad with Force Touch taps lightly. A small label by the pointer shows the position (x and y), the size (w and h) or the angle. View > Guides turns each kind on or off; hold ⌘ while dragging to move freely. View > Snap to Grid snaps to the dots.
- **Combining shapes:** select two or more shapes and choose Format > Shapes and Lines > Unite, Intersect, Subtract (cuts the front shapes out of the back one) or Exclude, or use the round button under the selection. Break Apart splits a shape made of separate pieces. Stars and polygons have Points or Sides in the … menu.
- **Pictures:** Format > Image > Mask with Shape cuts a picture to a rounded rectangle, oval, star, heart and more. Remove Background keeps the main subject and makes the rest transparent, using macOS on your Mac (no internet).
- **Drawing your own shapes:** choose Draw with Pen in the Shapes menu (or Insert > Draw Shape with Pen). Click to add corner points, or click and drag to add a curved point. Click the first point to close the shape, which fills it, or press Return to keep an open line. Delete removes the last point.
- **Make Editable:** select a shape and choose Make Editable (Format > Shapes and Lines, the … menu or right-click). Drag the points, drag the round handles to change curves (hold Option to move one handle alone), double-click a point to switch between a corner and a curve, click the outline to add a point, and press Delete to remove the selected one. Press Return or click away when done. Shapes you drew show Edit Points instead.
- **Audio and video:** drag a video or audio file onto the board. Videos show their first frame with a play button; double-click to play right on the board, with the usual controls and full screen. The x stops it. Option-double-click opens the file in its own app instead.
- **Animated GIFs** play on the board once they're at least 60 points across on screen.
- **3D models:** drag in a USDZ, OBJ, STL, PLY, DAE or SCN file. Double-click the model, then drag across it to turn it; press Return or Esc when done. Right-click for Reset 3D View.
- **Link previews:** paste a web address to make a link card. Rapidboard fetches the page's title and picture (turn this off in Settings). Web addresses typed in any text show blue and underlined; ⌘-click one to open it.
- **Branching connections:** Option-drag a line that starts on an item to pull out a new line from the same spot.
- **Lists:** ⇧⌘7 makes bulleted lines and ⇧⌘8 numbered lines in the selected items; press again to remove them.
- **Styles for new items:** Format > Save Style for New Items makes new shapes, sticky notes (text style) or text boxes start with the selected item's look. Reset Styles for New Items goes back to the usual look.
- **Right-click** an item or the board for a quick menu.
- **Undo and redo** with ⌘Z and ⇧⌘Z.

### Sharing a board

The **Share** menu in the toolbar has two kinds of sharing. Each one opens the macOS share sheet (AirDrop, Messages, Mail, WhatsApp and any other sharing app you have).

- **Board File for Rapidboard (⌥⇧⌘S):** the editable board. The other person opens it in Rapidboard and can change it. Other apps can read and edit it too, using the open format in [docs/FILE-FORMAT.md](docs/FILE-FORMAT.md).
- **PDF (⌥⌘P) or Image (PNG):** a **view-only copy** that opens on any iPhone, Android phone, Windows PC or Mac. People without Rapidboard can look at it but not edit it.

Also:

- **File > Export…** saves any of the three to a folder you choose, and **Print…** prints the board.
- In the gallery you can drag a board straight out to Finder, Mail or Messages, or right-click it and choose **Share**.
- To open a board someone sent you, double-click the `.rapidboard` file, drop it on the Rapidboard window, or use **File > Open Shared Board…** (⇧⌘O). It is added to **Shared** as a new board, so it never replaces one of yours.

### Quick Insert

Press **/** on the board, type part of a name and press Return. The best match shows in grey as you type, like Tab completion in Terminal, and **Tab** moves through the other matches. For example, "cir" finds circle, "tab" finds table and "pe" finds pen. It covers every shape, sticky note, text, card, table, photo or file, line, arrow, and the pen, highlighter, eraser, hand and select tools. The item appears where the pointer was.

### Default keyboard shortcuts

Single keys work when the board has focus and you aren't typing. New items appear where the pointer is.

| Action | Key | Action | Key |
| --- | --- | --- | --- |
| Quick insert | / | Note card | C |
| Table | ⇧T | Find on board | ⌘F |
| Shape library | ⇧⌘L | | |
| Select tool | V | Sticky note | S |
| Hand tool | H | Text box | T |
| Line | L | Rectangle | R |
| Arrow | A | Rounded rectangle | ⇧R |
| Pen | P | Oval | O |
| Highlighter | ⇧P | Diamond | D |
| Eraser | E | Triangle | Y |
| Shortcut sheet | ? | Star | ⇧S |
| Speech bubble | B | Block arrow | ⇧A |
| Edit text | Return | Stop editing or leave a tool | Escape |
| Delete | ⌫ | Nudge (10 pt with ⇧) | Arrow keys |
| Next item | Tab | Pan | Space + drag |
| New board | ⌘N | Open shared board | ⇧⌘O |
| Share board | ⌥⇧⌘S | Export board file | ⌥⌘E |
| Export PDF | ⇧⌘E | Export PNG | ⌥⇧⌘E |
| Insert photo or file | ⇧⌘I | Duplicate | ⌘D |
| Group | ⌘G | Ungroup | ⇧⌘G |
| Lock or unlock | ⌘L | Bring forward / backward | ⌘] / ⌘[ |
| Bring to front / send to back | ⇧⌘] / ⇧⌘[ | Align left / right | ⌥⌘← / ⌥⌘→ |
| Align top / bottom | ⌥⌘↑ / ⌥⌘↓ | Zoom in / out | ⌘= / ⌘- |
| Actual size | ⌘0 | Zoom to fit | ⌘1 |
| Zoom to selection | ⇧⌘0 | Show or hide grid | ⌘' |
| Connection dots on or off | ⌥⌘K | Light or dark board | ⌥⌘D |
| Add scene | ⇧⌘S | Next / previous scene | ⌥⌘] / ⌥⌘[ |
| Share as PDF | ⌥⌘P | Print | ⌘P |
| Shortcut sheet | ⌘/ | Undo / redo | ⌘Z / ⇧⌘Z |

**Turning single keys off:** **View > Single-Key Shortcuts**, the switch at the top of **Settings > Shortcuts**, or the switch in the `?` sheet. When it is off, plain keys like S or R never add items; shortcuts with ⌘ or ⌃, `/` for Quick Insert and `?` still work. With one item selected, typing always writes in that item.

**Changing shortcuts:** open **Rapidboard > Settings… (⌘,) > Shortcuts**, click a shortcut and press the new keys. Escape cancels and Delete removes a shortcut. If the keys are already used, the other action loses its shortcut and Settings tells you which one. Menu commands need ⌘ or ⌃ so they never interfere with typing. Pentagon, hexagon, align centers, align middles and distribute have no shortcut by default; you can give them one.

## Project layout

One repository holds every version of Rapidboard. Each app has its own top-level folder, and they all share the board format in `docs/`.

```
rapidboard/
├── README.md
├── LICENSE                   MIT License for Rapidboard's own code
├── ThirdPartyLicenses.txt    Licences for the bundled shape and image libraries
├── .gitignore                Xcode, Node and Tauri build files
├── docs/
│   ├── FILE-FORMAT.md        The open board file format (shared by every app)
│   ├── example.rapidboard    An example board made by a script
│   ├── listing.md            Ready-to-paste text for app directories
│   ├── rapidboard-project-report.pdf
│   └── icon-preview.png
├── macos/                    The Mac app (available now)
│   ├── Rapidboard.xcodeproj  Xcode project (open this)
│   ├── project.yml           Optional XcodeGen spec that matches the project
│   └── Rapidboard/
│       ├── App/        App entry point, menus, window state, file opening
│       ├── Model/      Board, items, colors, geometry
│       ├── Library/    Board storage, the .rapidboard file format, import and export
│       ├── Rendering/  Drawing of shapes, text, connectors, images; PDF, PNG and thumbnails
│       ├── Editor/     Board editing: undo, selection, arrange, clipboard, sharing
│       ├── Canvas/     The AppKit canvas: mouse, trackpad, keyboard, text editing, drag and drop
│       ├── Shortcuts/  Shortcut actions, key bindings and the saved choices
│       ├── Views/      SwiftUI windows: gallery, board screen, format bar, cheat sheet, Settings
│       └── Resources/  App icon, accent color, Info.plist with the board file type,
│                       ShapeLibrary.json, the image library and the licence notices
├── web/                      Coming: the browser version (TypeScript, runs offline)
└── windows/                  Coming: the Windows app (the web version inside Tauri)
```

`web/` and `windows/` aren't in the repository yet; they'll be added in those folders when they're built.

Boards are stored in `~/Library/Application Support/Rapidboard/` (one `.rapidboard` file per board, plus thumbnails and an index). **Settings > General > Show in Finder** opens that folder.

### The `.rapidboard` file

A board file is a zip archive containing `board.json` (the board and its items), a `media` folder with the original images, PDFs and attached files, and a `preview.png`. The full spec is in [docs/FILE-FORMAT.md](docs/FILE-FORMAT.md). Unknown fields are ignored and missing ones get defaults, so files from other apps and later versions still open. Boards saved by early development builds are still read.

## If the build fails

- **A name or argument label Xcode doesn't recognize** in a SwiftUI or AppKit call: Xcode usually offers a **Fix** button that applies the right spelling. This can happen with a newer or older Xcode than the one Rapidboard was last built with.
- **"Main actor-isolated" warnings** are warnings only. The project uses the Swift 5 language mode with minimal concurrency checking. If Xcode switches the project to Swift 6, set **Build Settings > Swift Language Version** back to **Swift 5**.
- **Signing errors:** see the note under "Build and run".

If none of these helps, copy the error from Xcode's Issue navigator (⌘5) into a GitHub issue.

## What's included and what's missing

Included: board folders, Favorites, Recents, Shared and Recently Deleted with restore; board search; an endless board with pan and zoom, light or dark; sticky notes in 7 colors and 3 sizes; text boxes; note cards; link cards; tables with border presets; 26 shapes plus a library of about 1,400; connectors with labels, three connection styles, line ends, bends and dotted or dashed lines; eight drawing tools with five widths, eraser and lasso; board background colors; shadows; adjustable corners and bubble tails; photos, PDFs and any other file; select, multi-select, move, resize, rotate, duplicate, group, lock, stacking order, align and distribute; fill, border, font and text styling; smart guides for edges, centers, equal spacing and equal sizes, with snapping and position and size labels; snap to grid; combining shapes; masking pictures and removing backgrounds; bulleted and numbered lines; styles for new items; resize pointers and edge resizing; turning several items together; photo crop, rounded corners and replace; pictures inside shapes; autosize text and text position; clickable links in PDFs; drawing your own shapes with the pen; Make Editable; audio and video players; animated GIFs; 3D models you can turn; link previews and clickable web addresses in text; branching connections; scenes with scene PDFs; find and replace; copy and paste style; undo and redo; copy and paste; automatic saving; export to PDF and PNG; printing; sharing as files; Quick Insert and rebindable shortcuts.

Still missing compared with Freeform on the Mac:

- **iCloud sync and live collaboration** (both left out on purpose).
- **iPhone and iPad apps.**
- **Rich text inside one item.** Font, size, bold and colors apply to all of an item's text. Lists are plain bullet or number characters, and vertical text alignment isn't there yet.
- **Pressure and tilt** for drawing: mice and trackpads have none, so the pen, crayon and watercolor looks are imitations. The Fill drawing tool and a ruler are missing.
- **Generate Shape and Generate Image,** which use Apple's AI, and Content Hub's online images. The image library and Photos picker cover pictures offline.
- **PDFs show their first page** only; double-click to read the rest in Preview.
- **Presenting scenes full screen.** Scenes glide the view, but there is no presentation mode yet.
- **Tables:** dragging the lines between rows and columns, selecting single cells, a fill for one cell, and pinning pictures or shapes into a cell.
- **Diagram mode** (automatic layout of connected shapes) and handwriting recognition.
- **Nested groups.**

## Privacy

- Boards stay on your Mac, in `~/Library/Application Support/Rapidboard`. There are no accounts, no analytics and no tracking.
- The only network requests are **link previews**: when you add a link card, Rapidboard loads that web page to show its title and picture, using Apple's LinkPresentation framework. Turn this off in **Settings > General > Fetch link previews**.
- Sharing uses the macOS share sheet, so a board only goes where you send it.

## Credits

- **Shape library:** [Phosphor Icons](https://phosphoricons.com) 2.1.1, fill style, MIT License, Copyright (c) 2023 Phosphor Icons. Brand logos are not included.
- **Image library pictures:** [Twemoji](https://github.com/jdecked/twemoji) 15, Copyright 2020 Twitter, Inc and other contributors, licensed under [CC-BY 4.0](https://creativecommons.org/licenses/by/4.0/). Shown as PNG pictures and not otherwise changed. Twemoji is not affiliated with Rapidboard.
- **Image library names and keywords:** [Emojibase](https://emojibase.dev), MIT License, Copyright (c) 2017-2019 Miles Johnson.

The full notices are in [ThirdPartyLicenses.txt](ThirdPartyLicenses.txt), and a copy ships inside the app.

## License

Rapidboard's own code is released under the MIT License; see [LICENSE](LICENSE). The bundled shape and image libraries keep their own licences, listed under Credits.

## Distributing a signed build

Builds made with "Sign to Run Locally" open on other Macs only after the Gatekeeper steps above. To publish a build that opens without warnings you need an Apple Developer Program membership (99 USD a year): set your team, turn on Hardened Runtime, then use **Product > Archive > Distribute App > Developer ID** so Xcode signs and notarizes it. Before publishing widely, change the bundle identifier `app.rapidboard.Rapidboard` and file type `app.rapidboard.board` to a reverse-DNS name you own, and keep the file type the same afterwards so shared boards keep opening.

## Known limitations

- **Text styling applies to a whole item**, not to individual words.
- **Rotated text is edited upright**, then shown rotated again when you finish.
- **Tables** have rows of equal height and columns of equal width.
- **Shared files embed images at up to 2400 pixels** on the longest side. Attached files can be up to 50 MB each.
- **Single-key shortcuts** work only when the board has focus. Click the board first if a key does nothing.
- **Opening a shared board** always adds a new copy; it never updates an existing board.
