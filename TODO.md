# TODO

- Play animated PNGs (APNG). Today the PNG loader shows only the first frame. Idea from
  MaddTheSane/xee-1 branch `aniPNGs` (2018, unfinished: it counts the frames and sets
  the format to "APNG", but decodes no frames). Instead of patching libpng as that branch
  does, decoding the frames with ImageIO (which reads APNG and its frame delays) is
  likely simpler; the GIF loader shows how frames are handed to the viewer. See also
  the animation loader under "Bundled libraries" below.

- Replace XeeDrawer (the Copy/Move destination list, a child panel stuck to the right
  edge of the window) with an inspector pane: `NSSplitViewController` with
  `NSSplitViewItem inspectorWithViewController:` (macOS 11, so no change of the
  deployment target is needed). XeeDrawer looks odd in full screen, where it floats
  beside the image.
  - Window size: set `collapseBehavior` to
    `NSSplitViewItemCollapseBehaviorPreferResizingSplitViewWithFixedSiblings`; the
    window then grows and shrinks with the pane and the image keeps its size, as with
    the drawer. AppKit breaks this only to keep the window on screen and in full screen,
    where the pane takes room from the image or overlays it, as in Preview or Finder.
  - Gains: native look (Liquid Glass on macOS 26), animation, toggle menu item and
    toolbar button, resizable and remembered width; XeeDrawer (~190 lines of window
    juggling) goes away.
  - Work: put the image view into the split view (BrowserWindow.xib, Auto Layout, which
    the split view controller needs); rework the window size code that accounts for the
    drawer (`XeeController.m`, around lines 774 and 789).
  - Research first: how full screen is built - Xee moves the image view into a window of
    its own (`fullscreenwindow` in `XeeController.m`), which has to fit the split view.

## Bundled libraries

Xee parses files from anywhere, so every bundled parser should be maintained or replaced.
For each library: keep and update it, or let ImageIO (part of macOS) do the work.

General trade-off, true for every library:

- ImageIO gets security fixes with macOS updates, handles colour management (ICC
  profiles, gamma), supports more formats, and removes code we must maintain.
- ImageIO is only as current as the user's macOS (no fixes on an unsupported version),
  its output can change between macOS versions (pixel-exact tests need tolerances), and it
  returns whole images only, so the row-by-row display while loading is lost.

### giflib instead of libungif, or ImageIO (next)

`Vendor/libungif`, version 4.1 (2004/05). Abandoned; continued as giflib 5.2, whose API
differs a lot. The most urgent library.

- For giflib: GIF comment extensions (shown under "File comments"; ImageIO does not seem
  to expose them); frames kept as 1 byte per pixel with Xee's own compositing (ImageIO
  gives composited RGBA frames, 4 bytes per pixel); Xee's exact handling of zero delays,
  disposal and transparency stays unchanged.
- For ImageIO: one animation loader for GIF, APNG, animated WebP and HEIC sequences;
  compositing and disposal done by ImageIO (Xee's ~500 lines go); similar porting effort
  to giflib 5, but with APNG on top.
- Plan if ImageIO: a new animation loader via ImageIO, GIF comments read by a small block
  scan of our own, GIF test files with a tolerance (like the PngSuite tests).
- To research: whether ImageIO really exposes no GIF comments; how ImageIO handles
  zero or tiny delays (kCGImagePropertyGIFUnclampedDelayTime) and broken or truncated
  files compared to Xee today; memory and speed for long animations when frames are
  decoded on demand (CGImageSourceCreateImageAtIndex); whether a test GIF suite with a
  free licence exists.

### libjpeg (keep, update)

`Vendor/libjpeg`, IJG 9b (2016); current is 9f.

- Must stay: the lossless rotate, flip and crop (`XeeJPEGLosslessSaving.m`, using
  libjpeg's `transupp`) has no ImageIO equivalent; ImageIO would re-encode.
- Displaying JPEGs could move to ImageIO (colour management, hardware decoding), keeping
  libjpeg only for lossless saving.
- To research: what changed from 9b to 9f (security fixes); whether libjpeg-turbo (faster,
  well maintained, ships `transupp` too) is a better replacement; whether Xee's JPEG
  loader uses anything ImageIO lacks (progressive display, comments, thumbnails).

### exiftags (replace?)

`Vendor/exiftags`, about 2007, no longer developed. Reads EXIF data including maker notes
(Canon, Nikon, Olympus, ...).

- For exiftags: maker notes in detail, which ImageIO covers only partly.
- For ImageIO: EXIF, GPS, IPTC and XMP from one maintained parser
  (CGImageSourceCopyPropertiesAtIndex).
- To research: which fields the properties panel shows today that ImageIO does not
  give; how JPEG orientation (auto-rotate) is read today; whether that loss matters.

### libpng (done for now)

`Vendor/libpng`, updated to 1.6.59. Stays for still PNGs: row-by-row display, bKGD and
text chunks, pixel-exact PngSuite tests. Animated PNGs via ImageIO, see the APNG item.

### XADMaster.framework (update)

Prebuilt binary, version 3.10, from 2022. Opens images inside archives (ZIP, RAR, 7z, ...);
a lot of parser code. No ImageIO alternative.

- To research: where current sources live (The Unarchiver / MacPaw XADMaster), how far
  they are ahead, and whether building them as a universal framework is practical.

### UniversalDetector.framework (low priority)

Version 1.2. Detects the text encoding of file names in archives. Little risk.

### Own parsers

Xee's own loaders for PSD, PICT, ILBM, PCX, Maya IFF, Dreamcast, PNM, XBM, XPM and SWF
have no external library. ImageIO reads some of these formats (PSD, PICT on older
macOS, PNM?).

- To research: which of them ImageIO reads as well as Xee does; the others could get
  fuzz tests with broken files, as the PngSuite test does for PNG.
