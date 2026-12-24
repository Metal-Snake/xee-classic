# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.5.0] - 2026-12-24

### Added

- A strip with thumbnails of all pictures of the folder, archive or document below the
  picture (View > Show Thumbnails, ⌘T). A click shows the picture. It works for all formats
  Xee reads. In full screen it is shown or hidden separately.
- Moving files to the Trash, moving, copying and renaming them can be undone and redone
  (Edit > Undo, ⌘Z), also after going on to other pictures. Undo never overwrites a file.
- Pictures can be sorted by kind, and every sort order can be reversed (Sort Order menu; the
  default is in the Advanced settings).
- The destination folders for copying and moving follow their folder when it is renamed or
  moved. Folders that are missing are shown dimmed.
- All pictures of a folder can be renamed from a pattern (File > Rename All Files, ⇧⌘Return),
  with numbers and the old names, and a preview. It is one step for undo.
- Turned and flipped PNG, TIFF and HEIC pictures can be saved without loss (File > Save
  Losslessly): only the orientation in the file changes. This needs the setting
  "Automatically orient image". Not for cropped pictures and files with several pages.
- The menu "Open in Editor" is now called "Open With" and also lists programs that can only
  show the picture, under a heading of their own below the editors.
- Pictures in ZIP archives packed with Zstandard or XZ open, as do those in 7z archives packed
  with Zstandard.
- Packed TAR archives open: `.tar.gz`, `.tar.bz2`, `.tar.xz`, `.tar.zst` and their short forms
  such as `.tgz`. The Open dialog offers them.
- Animated PNG and WebP pictures play, as do HEIC and AVIF sequences. Turned animated PNGs can
  be saved without loss and stay animated.

### Changed

- Pictures are turned automatically by the orientation in the file, unless this was switched
  off in the settings. Before, it had to be switched on.
- When a moved or copied file replaces another one, the old file goes to the Trash.
- Folders with many pictures open faster.

### Fixed

- ⌘A selects all the text in a text field.
- The list of destination folders keeps its order; it was reversed at every start.
- Return copies or moves the picture to the chosen destination folder; it did nothing.
- The shortcuts in the list of destination folders can be read in dark mode.
- Pictures unpacked from an open archive are deleted from the temporary folder when Xee quits.
- ZIP and TAR archives made on a Mac no longer show additional, unreadable pictures.
- After full screen the window fits the picture chosen there, instead of returning to its
  old size.
- PNG files with an orientation are turned automatically like other pictures.
- Saving a JPEG with an invalid orientation in its EXIF data losslessly could read outside of
  Xee's memory.
- Pictures with broken colour information, for example some damaged PGM files, no longer
  crash Xee.

## [0.4.2] - 2026-12-24

### Added

- ARC archives made by SEA ARC 7 open.
- The Open dialog offers TAR and ARC archives.

### Changed

- libjpeg-turbo, which reads JPEG files, is updated to 3.2.2.

### Fixed

- Xee no longer crashes when a folder changes just before its window is closed.
- ARC archives with broken data compressed by the method Crushed could write outside of
  Xee's memory.
- ZIP archives with the old compression method Shrink unpack completely.
- TAR and cpio archives and ISO images that contain a RAR archive open themselves, not the
  archive inside.
- Pictures in some ZIP archives made by old MS-DOS programs are no longer left out.

## [0.4.1] - 2026-12-24

### Fixed

- Photoshop files: Xee crashed on every compressed PSD, which is what Photoshop normally
  writes, and showed uncompressed ones without their layers. Layers, 16-bit files and
  pictures up to 30,000 pixels wide show again.
- Copying or moving a picture to a destination no longer deletes it when the destination is
  the same file under another path (through a symbolic link, or a path that differs in upper
  and lower case). A file that is to be replaced stays until the new one is complete.
- Saving a JPEG losslessly no longer leaves the original cut off when writing fails, for
  example on a full disk.
- JPEG pictures wider than about 41,000 pixels no longer crash Xee.
- JPEG pictures with a broken reference to their EXIF thumbnail can be rotated and cropped
  losslessly again.
- Renaming a picture so that only upper and lower case change works.
- IFF-ILBM pictures without an aspect ratio no longer have a height of 0.
- Colours: black and white PNM pictures in text form (P1) are no longer inverted, 16-bit
  PNM pictures and 16-bit pictures in PDF files no longer look like noise, and PCX
  pictures of version 3 are no longer all black.
- XPM pictures with comments, or with quotes or backslashes as pixel characters, show
  correctly.
- IPTC properties: text that is not in UTF-8 shows instead of being left out, and repeated
  entries such as keywords stand under their own heading.
- The Properties window showed the wrong year for dates in the days around New Year.
- Save As: choosing another format changes the extension of the file name again. Before, a
  PNG saved as JPEG kept its name and could replace the original. Saving as Photoshop file
  works again; PICT and SGI are only offered when macOS can write them.
- Cropping: the selection stays inside the picture, and leaving the crop tool without a
  selection no longer moves a rotated or cropped picture out of view. The status bar shows
  the right distance to the lower edge.
- Zooming with the trackpad stops at the smallest and largest zoom level.
- Archives: RAR 5 files packed with a small dictionary and LHA files with the method
  `-lh3-` unpack correctly.

### Security

- Broken or malicious files could make Xee write or read outside of its memory: Maya IFF,
  PNM, Photoshop PICT, IFF-ILBM, Dreamcast PVR and PSD pictures, JPEG metadata, and a
  `.DS_Store` file in the parent of an opened folder.
- Broken PCX, PNM, XBM, XPM, PSD, PDF and SWF files, JPEG metadata and IFF-ILBM colour
  cycling no longer crash Xee or keep it busy for ever.
- A picture in an archive that unpacks to an enormous size no longer fills the disk: at
  most 4 GB, and half of the free space, are written per picture.
- Damaged RAR 5 archives no longer make Xee hang, and damaged 7z archives no longer use up
  the memory.
- Broken or malicious archives could make Xee write or read outside of its memory, crash or
  hang. The library that reads them, XADMaster, was checked completely and corrected in
  about 80 of its files; RAR, 7z, ZIP, TAR, CAB, LHA, StuffIt, XZ, PDF and many old Amiga
  formats were affected.
- Double-clicking an address in the Properties window only opens web pages (http and
  https). Addresses come from the picture file and could open local files or programs.
- Crashes when a folder changes while its pictures are being switched, and when saving.
- The app no longer allows other programs to attach to it as debuggers do
  (`get-task-allow`).

## [0.4.0] - 2026-12-17

### Added

- View > Actual Size in Points, also in the General settings as "Actual size: One image
  pixel per point (Retina)": on a Retina screen, 100% then shows one image pixel per
  point (two by two screen pixels) instead of one per screen pixel, so pictures appear at
  the size other apps show them. Off by default; switching it keeps the zoom level, and
  open windows change size at once. A window moved to a screen with another resolution
  keeps its zoom level too.

## [0.3.3] - 2026-12-05

### Added

- A search field in the Formats settings. It finds formats by name, extension (with or
  without the dot) or type, and whole groups by their name; the Select all and Deselect
  all buttons and a group's checkbox then act on the formats found. When the search is
  cleared, the groups are open or folded as before.
- The search in the Keyboard settings finds shortcuts typed as text, such as "cmd+a",
  "⌘A" or "ctrl-shift-1". It finds every shortcut with at least the modifiers typed:
  "cmd+a" finds ⌘A and ⇧⌘A, and modifiers alone ("opt") every shortcut that uses them. The modifiers and keys go by their usual English names
  (cmd, opt or alt, ctrl, shift; left, space, esc, return, ...) or by their symbols.

### Fixed

- The settings window can no longer be made smaller than its contents; before, it shrank
  down to its title bar and the controls slid over each other. A window saved too small
  opens at the minimum size.
- Command-A selects the text in the search fields of the settings. Elsewhere it keeps its
  shortcut.

### Changed

- The Keyboard settings list the actions under headings: the menus of the menu bar, in
  their order and with their commands in menu order, then Scrolling, Copy and Move and
  Other for the actions that have no menu item. Before, all actions came in one
  alphabetical list. The headings are in bold and the actions indented under them. The
  search shows the headings of the actions it finds. As in the Formats list, the rows
  have more room between them and the shortcuts column takes the room a wider window
  gives.

## [0.3.2] - 2026-12-05

### Added

- The Formats settings show the formats in groups (common, modern, HDR, camera raw,
  Apple, Windows, other, comic book archives) that fold and unfold; Xee Classic
  remembers which are folded. A group's tick shows whether all, some or none of its
  formats open with Xee Classic, and ticks or unticks them all at once. A click anywhere
  in a row is enough: it folds or unfolds a group and ticks or unticks a format. The rows
  have more room between them, so they are easier to hit.
  The extensions column takes the room a wider window gives, so long lists such as
  JPEG's can be read in full.
- Started without a picture, from the Dock, Launchpad or the Finder, Xee Classic shows
  the Open dialog instead of only its menu bar; a click on the Dock icon while no window
  is open does the same. A new setting in Advanced turns this off. (Xee did this once;
  it stopped working when macOS no longer told apps that the Finder started them.)

### Changed

- The names of the formats in the Formats settings are translated, for example
  "JPEG-Bild" in German.

### Fixed

- Chinese: "Deselect all" in the Formats settings said "Invert selection", and the
  "Extensions" column said "Feature extensions".
- Japanese: the "Deselect all" button was cut off and read like "Select all".

## [0.3.1] - 2026-12-05

### Added

- HEIC, HEIF, WebP and AVIF pictures (HEIC is what iPhones take) are listed in the
  Formats settings and in the Finder's "Open With", so Xee Classic can be made their
  default app. It could already show them when opened directly.
- A "Select common" button in the Formats settings makes Xee Classic the app for JPEG,
  PNG, GIF, TIFF, HEIC and WebP. macOS asks once for each format.
- Japanese: the messages, the Image Info panel and the EXIF labels and values are
  translated; before, only the menus and windows were.
- Czech: the menus and the password dialog are translated. Every language now has the
  last few texts that were missing ("Print…", "Quit application when last window is
  closed" and two messages).

### Removed

- Xee Classic no longer claims `.xeeicons` icon sets. Installing them had been switched
  off since 2017, because changing the app's own files breaks its signature; opening one
  only showed a message saying so.

### Fixed

- Browsing a folder or an archive skipped TIFF, BMP, JPEG 2000, HEIC, WebP, AVIF and
  the other formats that Xee Classic reads through macOS.
- The Formats settings ticked formats that macOS still opened with another app, such
  as JPEG and PNG with Preview, so ticking them did nothing. They now show which app
  really opens each format and change it the way macOS expects, with its confirmation;
  a declined change leaves the tick off, and unticking hands the format back to the app
  it opened with before.

## [0.3.0] - 2026-12-04

### Added

- German: menus, windows, settings, messages and the Image Info panel.
- The EXIF labels and values in the Image Info panel are translated into German, Czech,
  Spanish, Russian and Chinese.
- Decimal numbers in the Image Info panel (EXIF values, GPS position, GIF playing time
  and other values) use the decimal separator of the region set in System Settings,
  for example "f/1,8" in Germany.
- Colour management: PNG and JPEG pictures are shown in the colours their embedded ICC
  profile describes (for example Display P3 from iPhones, or Adobe RGB), as Preview shows
  them. PNGs without a profile use their sRGB, gamma and chromaticity chunks.
- Wide colour: the picture is shown in Display P3, so photos in P3 (every iPhone photo)
  or Adobe RGB keep their full saturation on wide-gamut screens instead of being clipped
  to sRGB.
- The licences of the bundled libraries come with the app
  (`THIRD-PARTY-LICENSES.md` in its Resources folder), and the About window lists the
  current libraries.
- A licence: the changes of Xee Classic are under the MIT License; the original Xee by
  Dag Ågren stays in the public domain.

### Changed

- CMYK JPEGs are converted to RGB by macOS with their embedded CMYK profile (else
  Generic CMYK) instead of a simple formula, so their colours now match Preview.
- The list of destinations for Copy File and Move File is a pane on the right side of
  the window instead of a drawer. The window grows by the pane's width, so the picture
  keeps its size; the pane can be resized, and it fits into full screen.
- EXIF metadata in the Image Info panel is read by macOS (ImageIO) instead of exiftags
  from 2007. It now shows the lens model, time zones and other fields that cameras have
  written since 2010, GPS position, altitude and direction in a readable form, and
  clearer values (for example "1/250 s", "f/1.8", "Did not fire, forced off").

### Fixed

- With "Strip 16-bit data" turned off, 16-bit PNG and PNM pictures came out garbled
  when copied, saved or turned into thumbnails (wrong byte order).
- Pictures in 7z archives and other solid archives (CB7, solid RAR) after the first one
  often failed to open: loading the next picture in advance and showing the current one
  unpacked from the archive at the same time and garbled each other.
- The Image Info panel was unreadable in dark mode (light text on a white background);
  it now follows light and dark mode, section headers included.
- EXIF data that is broken or cut short could crash Xee Classic.
- Saving a JPEG losslessly after turning it wrote orientation 0 instead of 1 when the
  EXIF data is big-endian, as from iPhones and macOS, and never swapped the focal plane
  resolution of turned images.
- CMYK JPEGs with an Adobe marker but no YCCK conversion, as written by many programs
  including macOS itself, were shown as a negative.
- Animated GIFs: areas that a frame clears when it ends ("restore to background") become
  transparent, as in web browsers. Before, Xee filled them with a colour, often taken
  from the wrong palette.
- Animated GIFs: frames that reach past the edge of the image are drawn up to the edge
  instead of being left out.
- Animated GIFs whose first frame is replaced by "restore to previous" showed stray
  pixels in later frames.
- Going back to an earlier frame of an animated GIF could fill the image with the wrong
  colour where the first frame is transparent.
- PNG images with a palette of 1, 2 or 4 bits and a background colour of their own
  (bKGD chunk) showed a wrong background behind transparent areas.

### Security

- The archive library XADMaster (with UniversalDetector) is built from current sources
  instead of a binary from 2022: from cooViewer's fork, which adds about 50 fixes for
  overflows, crashes and endless loops found by fuzzing (RAR, ZIP, 7z, LZH, StuffIt, Tar,
  ISO and others) to MacPaw's 2026 fixes. Among them: a crafted ISO image no longer makes
  Xee Classic hang. ZIP archives with many pictures also open faster.
- exiftags, a parser for EXIF metadata last updated in 2007, is gone.
- JPEG files are read with libjpeg-turbo 3.2.1 instead of IJG libjpeg 9b from 2016.
  libjpeg-turbo is tested continuously against broken and malicious files and fixes
  security problems quickly. It also opens JPEGs faster, using the vector units of
  Apple silicon and Intel processors. Lossless rotating and cropping work as before.
- GIF files are read with giflib 6.1.3 instead of libungif 4.1 from 2005, which is no
  longer maintained. Every frame of a GIF test suite looks exactly as before.
- The bundled libpng, which reads PNG files, is updated from 1.2.56 (2015) to 1.6.59, with
  the security fixes of the last ten years. Every image of the PngSuite test set decodes
  exactly as before.

## [0.2.0] - 2026-11-28

### Added

- A search field above the keyboard shortcut list in the settings. It shows the actions
  whose name or shortcut contains the text, so "zoom" finds the zoom commands and "+" the
  command on the + key.

### Changed

- The app is now called Xee Classic (`Xee Classic.app`), so it is easy to tell apart from Xee³.
- The Animation toolbar group shows Previous Frame before Next Frame.

### Fixed

- The status bar follows light and dark mode and stays readable when the window is in the
  background. Its icons are system symbols in the text colour.
- Every keyboard shortcut of a command works, not only the first one, for example + and -
  for zooming. So do the shortcuts of actions that are not in a menu: Escape, Return,
  Delete and Copy/Move to Destination.
- The toolbar icons are readable in dark mode. They now use system symbols, which follow
  light and dark mode and show clearly when a button is unavailable.

## [0.1.0] - 2026-11-27

The first release of this fork, based on Xee 2.3.

### Added

- Runs natively on Apple silicon and Intel Macs (universal app) and builds with the
  macOS 27 SDK.
- Installable with Homebrew: `brew install --cask metal-snake/tap/xee-classic`.
- The print panel lets you choose between printing the whole image and only the part
  visible in the window. Both print from the image at full resolution, and Xee remembers
  the choice.

### Changed

- Xee now needs macOS 12 Monterey or later.
- Images are drawn with Metal instead of OpenGL. Images without a colour profile are shown
  as sRGB.
- The Copy/Move destination list opens as a panel next to the window instead of a drawer.

### Fixed

- Opening any image crashed on 64-bit Macs.
- On Retina screens the crop frame appeared at half the size and position of the mouse
  selection, and dragging moved the image only half as far as the pointer.
- Choosing Rename or Replace in the "file already exists" sheet did nothing.
- Background colours chosen in the preferences were saved in a format Xee could not read
  back. Colours saved this way are reset to the defaults once.

## Xee 2 before this fork

These versions came from the projects this fork is based on.

### 2.3

- Latest libpng (1.2.58) and jpeg (9b) with bug fixes.
- More recent exiftags with wider Exif support.
- Merged the Russian translation with CocoaBob's changes.
- Quitting the app after closing the last window is now optional.
- Added basic printing support.
- Dropped PowerPC support.

### 2.2.1

By CocoaBob.

- All toolbar and status bar icons have been redrawn to support Retina displays.
- The image view supports Retina displays too.
- Removed the automatic Open dialog at launch.
- Quit the app automatically when the last window is closed.
- Changed the default background colour from black to grey.
- Optimised the drawing of status bar icons.

[Unreleased]: https://github.com/Metal-Snake/xee-classic/compare/v0.5.0...HEAD
[0.5.0]: https://github.com/Metal-Snake/xee-classic/compare/v0.4.2...v0.5.0
[0.4.2]: https://github.com/Metal-Snake/xee-classic/compare/v0.4.1...v0.4.2
[0.4.1]: https://github.com/Metal-Snake/xee-classic/compare/v0.4.0...v0.4.1
[0.4.0]: https://github.com/Metal-Snake/xee-classic/compare/v0.3.3...v0.4.0
[0.3.3]: https://github.com/Metal-Snake/xee-classic/compare/v0.3.2...v0.3.3
[0.3.2]: https://github.com/Metal-Snake/xee-classic/compare/v0.3.1...v0.3.2
[0.3.1]: https://github.com/Metal-Snake/xee-classic/compare/v0.3.0...v0.3.1
[0.3.0]: https://github.com/Metal-Snake/xee-classic/compare/v0.2.0...v0.3.0
[0.2.0]: https://github.com/Metal-Snake/xee-classic/compare/v0.1.0...v0.2.0
[0.1.0]: https://github.com/Metal-Snake/xee-classic/releases/tag/v0.1.0
