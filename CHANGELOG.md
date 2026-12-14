# Changelog

Notable changes, newest first. There are no tagged releases yet, so changes are grouped by date.
Details of each feature are in [docs/](docs/); the full history is in `git log`.

## Unreleased

### Added
- "What's new": a ring first among the stories for a week, and a row in Settings. Each time the app is opened the
  dog in the ring says hello. It is a demo to try by hand: lifting from a photo, a sticker, and sharing from another
  app.
- Hold on something in a photo to lift it out: it rises off the dimmed picture with a menu to copy it with a
  transparent background, share it, save it, make a sticker of it, or search for photos like it. Its model is built
  into the app, so it works at once and without the internet. Saved cut-outs go to their own gallery
  folder, which indexing leaves out. Holding and then drawing a loop lifts everything inside it, such as a group
  of people. A short tip shows how, the first time a photo is opened. The things inside a loop light up one by one as they
  are found.
- A sticker maker: put lifted objects from several photos together with words, emoji and a background, move, pinch
  and turn them, then share or save the result. It opens from "Sticker" on a lifted object, and from the button of the
  Collections tab.
- "Refine" on a lifted object, from its menu or on the sticker board: take out what came with it, or add back what was
  missed, by tapping, drawing round or brushing, with undo.
- "Lift subject" in the share sheet of other apps: share a picture from the gallery to lift something out of it,
  then go back to where you were.
- Short messages have an icon at the left that tells what kind of message it is: saved, copied, merged, separated, sent, up to date, nothing new, a warning or a failure. A screen reader says Warning or Error first for the last two.
- A start animation: the icon's slider sweeps across, then a big lens grows out of it and opens the app. With
  Android's "Remove animations" on, it shows a still picture instead.
- A new app icon: "lf" carved into a landscape that fills the whole icon, with a slider line through the f: the
  app's own colours on the left and the earlier blue and green on the right. It follows the launcher's shape and
  has a one-colour version for Android's themed icons.
- Pressing a tab in the bottom bar lifts the teal chip onto it, dragging pulls the chip across the tabs, and the
  tab changes when you let go. The chip moves on springs, so taps slide it too. It stretches with speed, leans
  after the finger up and down. Pushed hard toward an end, or pulled up or down, the whole bar stretches that
  way as one capsule and springs back. A plain tap leaves the bar alone. The Search button gives under
  a press and springs back when let go.
- Stories on the Search tab. There is a ring for each person and for the built-in collections that are
  nice to look at (beach, flowers, mountains and so on). Tap a ring to watch a short story of its photos
  and videos. A ring turns grey for a day after you open it, then has a new story with pictures it has
  not shown before. Once you have seen them all a Refresh button asks for new ones, and a long press on
  a ring leaves it out for a while. A note tells you when your stories have refreshed, with a row of the
  rings that are ready (it can be turned off in Settings). It names the people first and the collections
  after, in a sentence of their own. It comes a day after you last used the app,
  even if you have never opened a ring. If it goes unanswered the next one waits 2, then 4, then 7 days,
  and after four there are no more until you open the app. At most one a day, never on a day a daily
  memory went out (two days running at most), and a tap opens the Search tab.
- A new "New collection" sheet. It previews what the words find (how many, the best few photos
  and who is in them) as you type, takes other ways of saying it, can include photos, videos or
  both, and names the collection from the words. Before anything is typed it offers a few ideas,
  and a collection can start from a photo instead of words.

- A preview build (`.preview`): runs at release speed but installs next to the app in use, with its
  own data. See `docs/development.md`.
- A note that asks you to finish indexing, when less than nine tenths of the photos and videos on the phone are in
  the search index. It says what is waiting (how many photos and videos) and what you are missing: how much can be
  searched, more of someone you know, photos of this day, or what search can see. It comes three days after you last
  used the app, then 7 and 14 days later if unanswered, and then no more. It makes no sound, and its Index now
  button opens the Library and starts the scan. It can be turned off in Settings.
- A way to report a problem or send a suggestion, in Settings > About, for everyone. Send opens the person's own email
  app with the message, the app's log and any screenshots or recordings already attached, and nothing is sent until
  they press Send there. The log can be left out, read and copied from that page. It can contain photo file addresses.
- A card under the title of the home screen when a newer version of the app is waiting in Google Play. It offers
  Update and Not now, shows a progress line while the update downloads, and asks to restart once it is ready.
  Not now hides the card until the app is opened again, and it comes back each time until the app is updated.
  Until the app is updated, the settings gear has a dot and Settings has an Update section at the top, also after Not
  now. A copy of the app that did not come from Google Play never shows any of this.
- A Note from the developer. Once 600 photos and videos have been indexed, the report tile becomes the developer's
  note: who makes the app and why it is free, a link to the code on GitHub, a Buy Me a Coffee button and the same
  report box. A green dot on the settings button and on the tile points to it until it has been opened. It stays
  unlocked if the index is cleared later.
- A Your data page, opened from the note above the scan or from Settings > Your data. It shows real pictures of what is
  indexed, the faces and the collections, and what the app has made, has the two Clear data buttons and the questions
  about how the app works, and links to the source code. The note above the scan has a first point about indexing first.
  The scan settings are folded into the Start button, and a stopped scan folds into a Paused row with a ring for each
  step. The tour's search film now starts with the scan card and its Start button. Settings > Help is now App tour.
- New photos and videos are indexed by themselves, faces included, a minute after they arrive and when the battery is not
  low. Up to 10 are indexed silently, up to 100 with a notification, and a bigger batch asks first with an Index button.
  Only the new ones are indexed, never the older gaps. It can be turned off in Settings > Auto index new media, where it can also be set to photos or videos only.
  The Search tab shows a card with the newest of them, in a row you can scroll sideways, under the search bar, until the app is closed.
- A finger that keeps holding is told to let go, a slow lift says it is still finding, and deleting from a
  sticker can be undone.

### Changed
- The Library scan is now three plain steps (reading photos and videos, finding people, search ready) with real numbers, replacing the chip that cut photos into patches and lifted faces out of them, which a tester found alarming after allowing photo access. The chip code is kept, commented out.
- The app keeps its own log file, because some phones do not let an app read its log back. The performance logs are
  always on, and the Diagnostics section of Settings is gone.
- Changing a collection opens the same sheet as making one, filled in, so the words, other ways of saying it, what is
  included and the name can all be changed with a preview, and a collection made from a photo can look like another.
- The daily memory and the stories note are now on from the start. They go out only while Android allows
  notifications for the app. The app asks for that once, when your first scan ends or is stopped, and Settings shows
  a banner at the top of Notifications while it is off. Switches stay as you left them when the permission is refused. On Android 12
  and older, turning notifications on now opens App info, because those versions have no prompt.
- The round action button on the People and Collections tabs reacts faster: it moves into and out of the search
  button, and its actions come out and go back, in about two thirds of the time. The motion itself is the same.
- Every short message in the app (Copied, Merged with Undo, Saved with View and so on) now looks the same and is
  worded the same way: a short sentence ending in a full stop, on a dark frosted card that sits clear of the bottom
  bar. A new one replaces the one on screen, and it can be swiped away. A message with a button, such as the Undo
  after a merge, shows the time left as a line that shrinks. With Remove animations on, nothing slides or shrinks.
- The tour replayed from Settings > App tour no longer pretends to download the search model: it has no
  download card and no note about downloading.
- A milestone notification ("Naveen is in 250 of your photos") shows a collage: five photos of the
  person from across their years, the latest good one big, and how many more there are on the last.
- Then and now offers every photo from the start and from lately (up to 40 at each end, a burst counting
  once), not just three. Choose Then or Now, then scroll the row of photos like a wheel; the one in the
  middle is compared. A swipe runs on and slows down, and the row always stops on a photo.
- The circles round a person's photo sit further out, so no caption covers the photo, and their words can
  be tapped too. Four circles go round it: With someone, Save photos, Hide and a quieter Fix mistakes at
  the bottom. Tapping Fix mistakes moves the others up round the ring while it turns into Shown twice and
  Not them and Mixed up come out of it; a small close on the photo folds them back.
  Tapping a circle asks a question about that person and plays a short looping film of what it does, made
  from their own faces and photos, in place of the paragraph that explained it.
- Clearer words in the menu you get by holding a person, and on their page: Save all their photos, Photos
  with someone else, Merge duplicates, Separate two people and Check their faces, each with a line saying
  what it is for. The three that fix mistakes are now together at the bottom under "Fix mistakes".
- The bolt button no longer strikes (no shake, flash, ring, lightning or flicker). Its actions now bud out of
  it like drops of the same liquid, pinch off and settle, and are drawn back in the same way; the bolt turns
  into a close mark while they are out, with one light tap of haptics.
- With nothing indexed yet, Search, Collections, Faces and the zip export each show a small moving
  picture of what they will hold, made of the tour's sample photos: example searches putting the best
  photos first (as in the tour), collection tiles getting covers, people as stacks of faces with some
  still to be named, and zip rows being chosen. Their Start indexing button starts the scan, as the
  Library's chip does, and shows it in the Library.
- The row of collections and the row of people on the Search tab are replaced by the story rings.
  After a search the rings shrink into a strip above the results, and "Stories" in the strip goes back.
- The scan notification is shorter and clearer. Indexing shows one bar in two parts, photos then
  videos, each as long as its share, and names the part it is on ("Indexing photos · 7%").
  Faces show only while they are being found, in the scan chip's violet, with a line saying what
  they are found in. Both show how fast they go ("6.2 photos a second"). The time left is written
  out ("about 1 h 20 min left"). On Android 16 it is a live update with the percentage in a chip
  in the status bar. Tapping it opens the Library tab, where the scan is, instead of Search.
- On the People tab, tapping "Add name" under someone without a name asks for their name. Before,
  that took a long press or opening the person.
- Search shows 20 results by default, up from 10. A number you have picked stays as it is.
- The search button no longer opens the keyboard. It comes up when you tap the search box.
- Collections you made that have something in them now come first on the Collections tab,
  before the built-in ones.
- Collections tab: each collection is one cover photo filling a rounded tile, with its name, item
  count and a "New" tag. Covers load as tiles come on screen, at the size each tile needs.
- The actions at the top of the Collections and People tabs (New collection, Select collections,
  Timeline, Select people, Update people) moved to a round bolt button above the search button.
  On a tab without actions, or while scrolling down, it merges into the search button.
- README shortened to one line per feature; feature details moved to `docs/` (architecture,
  people, memories, export, development).
- Videos look different from photos in the scan chip. The video rolls in as a strip of film, its
  timeline ticks once for each frame taken, the frames fan out and are read together, and the
  video drops into the strip as one tile with a play mark and its number of frames.
- The scan chip loads small thumbnails (400 pixels instead of 1600), so it does less work while
  a scan runs.

### Removed
- The Skip button on the first-run tour. The tour replayed from App tour can still be closed.
- The local model server for debug builds (`model_host/serve.py`). Debug builds now download the
  search model from the GitHub release, like release builds.

### Fixed
- The app asks Android for a larger share of memory, so it should be less likely to close from running out of it
  with a big library.
- Photos the phone stored sideways now show the right way up in the full screen view and in the grid, so
  face names sit on the faces.
- The search index is read in bulk when the app starts, instead of one number at a time, a scan no longer makes the app read the whole index again after every batch, and the collections are scored on a few threads, so the stories, the collections and the faces should be ready sooner with a big library.
- The time left while indexing is no longer far too short when a scan carries on or most of the library is already indexed, and it counts videos, which take longer than photos. The scan notification shows the same figure.
- A scan that ended or was cut short while the app was closed now shows on the scan card as finished or paused, with how far it got, and its button picks it up again. The Indexing was interrupted banner is gone.
- A screen reader can now choose a photo in the Then and now row and press the circles round a person's
  photo (each is one button, named by its words). The little films in the person bubbles keep their size
  when the text size is large.
- Search now reads a photo the right way up. Photos the phone stored sideways (with a tag saying how to
  turn them) were indexed lying on their side, which could make search miss them. Photos indexed before
  this keep their old vectors until they are scanned again.
- A daily memory's picture fills its card. A face photo that was too narrow for the wide card showed
  with grey bands at the sides; it now closes in on the faces instead.
- With "Remove animations" on in the phone's accessibility settings, stories now keep their five seconds
  a picture instead of rushing past, and "Tap a face to see who" stays up long enough to read. Loops
  (shimmers, pulses, spinning rings, the scan glow) now rest on a still frame, the tab bar and Search
  button no longer spring or stretch, and the app jumps to a story, page or place in a list instead of
  sliding there.
- When Android has stopped asking for a permission (it was turned down twice), the app no longer
  fails without a word. A dialog says what is off, what it is needed for and where to turn it on in
  App info for that Android version, and opens App info. This covers photo and video access (the
  scan chip used to close by itself), notifications for the scan, the daily memory and stories, and
  storage for saving a copy on Android 9 and older, which was never asked for before and failed. A
  first "Don't allow" now shows a short line saying what the permission is needed for.
- Stop indexing now shows "Stopping…" with a spinner right away, and ignores further taps while
  the scan finishes the photos in progress. Before, nothing changed for a few seconds, so it
  looked like the tap had not worked.
- Undoing a merge of two people gives back every face that was theirs, also one moved to them with "Not this
  person" before the merge.

## 2026-10-23

### Changed
- Search model switched to Apple MobileCLIP-S0: 104 MB download instead of 606 MB, about as fast,
  and more accurate. Image model fp32 on XNNPACK, text model int8.
- The search index records which model made it; an index from another model is rebuilt, and
  people and faces are kept.
- Photos are decoded in full colour for the search model.
- Search result pictures load three at a time.

### Fixed
- Search tokenizer now matches CLIP's own (spaces, numbers, ending on the end token).
- NaN vectors are never stored, so a broken model cannot make every search rank the same.

### Added
- Debug builds install as a separate app (`.debug`) with model and scan benchmark screens.

## 2026-10-22

### Changed
- License changed from MIT to AGPL-3.0, with a commercial license on request. Added
  `CONTRIBUTING.md` (contributor license agreement) and `TRADEMARKS.md`.

### Added
- Settings > About > License shows the copyright, license and package licenses.

## 2026-10-21

### Added
- First-run tour, replacing the model download screen on a fresh install; replay from
  Settings > About > Help.
- Pause and resume for the model download.
- Settings > About: build details (version, build, commit) and a link to the source code.
- Silent video previews in the grids (Settings > Videos).

### Changed
- On this day moved to the Collections tab; it can be exported as a zip or hidden.
- Sharper pictures in the timeline, month tiles and memory notifications.
- Colours moved into the theme.

### Removed
- The iOS, web, Windows, Linux and macOS folders: the app is Android only.

## 2026-10-15

### Added
- People timeline with moments and "Your story".
- On this day, Then and now, and two daily memory notifications.

## 2026-10-13

### Changed
- Library, People, Collections and Search screens redone; 21 built-in collections.

## 2026-10-12

### Changed
- App renamed to Lost & Found.

## 2026-10-11

### Added
- Zip export of collections and people, with optional parts and a file list.
- A "New" tag for items found by the latest scan.

### Changed
- Stricter "Same person?" suggestions.

## 2026-10-02 to 2026-10-06

### Changed
- Search model moved from PyTorch Mobile to ONNX Runtime (release APK 398 MB to 131 MB).
- Faces are found in step with indexing; only the small MobileFaceNet face model ships, bundled.
- The Library shows the scan with the face scan following indexing.

### Added
- Search by people with "@" mentions, and person-filtered collections.

## 2026-09-25 to 2026-09-28

### Added
- People: face recognition, grouping, find by people, tappable faces in the viewer.
- Face recognition in videos.
- Collections, a "Similar to this" strip in the viewer, and a redesigned viewer.

## 2026-09-06 to 2026-09-10

### Added
- Background scanning with a foreground service, live speed and ETA, and a recently indexed strip.
- Search while a scan is running.

### Changed
- New design system; Home split into Search and Library tabs.

## 2026-08-15

- First version: on-device photo and video search with CLIP.
