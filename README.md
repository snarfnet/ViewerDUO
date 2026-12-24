# Viewer DUO

Realistic page-curl book viewer for iPhone, iPad and iPhone Duo. Japanese / English, iOS 17+.

**Pages**
- Formats: PDF, EPUB, TXT, ZIP/CBZ, RAR/CBR, folders of pictures
- Metal page curl (cylinder deformation, dynamic shadow, backside show-through, page-thickness stack)
- Quick swipes and taps are all honoured; a page turned and held lets the next ones run on until the finger is lifted
- Single page / two-page spread; on iPhone Duo the hinge becomes the spine, and half folded on a table the lower half holds the controls
- Text engine on CoreText: vertical writing, ruby, emphasis dots, upright digits, Aozora notation, title page and colophon, 5 typefaces
- 6 desks x 6 papers, warm filter; PDFs and comics can take the colour of the paper
- Double pages of comics divided in two, borders cut off

**Reading**
- Select words on the page: five markers, notes, quote cards, dictionary, translation
- Words inside scans and comics can be selected in the enlarged page (Live Text)
- Scrubber with previews, all pages at a glance, a way back after every jump, full-text search
- Read aloud with the sentence marked (goes on with the screen off), hands-free turning, sleep timer, background sounds
- Two books side by side, turning together
- The story so far, written on the device (Apple Intelligence, iOS 26+)

**Shelf**
- Books on boards, as covers or with their backs to the room; every book can wear another cover, one of eight bindings in ten old colours or a photo; series, favorites, filters, reading journal with a daily goal
- Books being read in the menu of the app icon and in the search of the device
- Classics: opening lines, search and fetching of works from Aozora Bunko (16,000 texts) and Standard Ebooks

## Build

`xcodegen generate`, then open `ViewerDUO.xcodeproj` (Xcode 26+). The iPhone Duo hinge code needs the iOS 27.1 SDK (`DUO_HINGE_SDK`).

## Tests

| What | How | On GitHub |
|---|---|---|
| Models, text, archives, sound | `scripts/run_tests.sh` (macOS or Linux, 10 s) | Verify Viewer DUO |
| Build and pictures of every screen | `scripts/ci_build.sh`, `scripts/ci_shots.sh`, lists in `scripts/shots_*.txt` | Verify Viewer DUO |
| Tapping through the app | `scripts/ci_flow.sh`, `UITests/` | Tap through |
| The classics can still be fetched | `scripts/check_classics.py ja` / `en` | Classics |

Only `build.yml` signs and uploads to App Store Connect.
