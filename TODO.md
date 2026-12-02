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
  and its output can change between macOS versions (pixel-exact tests need tolerances).
- Display while loading: an incremental source (CGImageSourceCreateIncremental) gives
  partial images of a PNG while the data comes in, but none of a GIF (tested
  2026-12-02 on macOS 27.2). For JPEG not tested yet.

### giflib instead of libungif, or ImageIO (next)

`Vendor/libungif`, version 4.1 (2004/05). Abandoned; continued as giflib 5.2. The most
urgent library.

Tested 2026-12-02 on macOS 27.2 with a hand-made GIF (comment, sub-rectangle frames,
transparency, all disposal cases, delays of 0 to 50 ms):

- Comments: ImageIO does expose them, as the undocumented key "Comment 0", "Comment 1",
  ... in the container's GIF dictionary (CGImageSourceCopyProperties).
- Delays: ImageIO turns 0 and 10 ms into 100 ms and keeps 20 ms and more - the same rule
  as Xee (0 or 1 hundredth becomes 10). The raw value is in UnclampedDelayTime. (The SDK
  header claims everything under 100 ms is raised; that is not what happens.)
- Frames: ImageIO returns every frame composited to the full canvas as RGBA, 4 bytes
  per pixel. Xee keeps every frame as 1 byte per pixel (only its own rectangle) and
  composites into one RGBA canvas.
- Disposal "restore to background" where the background index is the transparent index,
  in a GIF whose first frame has no transparency: ImageIO fills the area with opaque
  black (the frame even loses its alpha channel). Xee makes it transparent, as browsers
  do. When the first frame is transparent already, ImageIO gets it right (see the test
  suite below).
- Porting to giflib 5 is small: Xee uses only the low-level reading functions
  (DGifGetRecordType, DGifGetImageDesc, DGifGetLine, DGifGetExtension(Next)), which giflib
  5 kept; DGifOpen and DGifCloseFile take an extra error argument.

So:

- For giflib: the smallest change, Xee's behaviour stays exactly as it is (including
  the disposal case above), little memory per frame, pixel-exact tests possible.
- For ImageIO: one animation loader for GIF, APNG, animated WebP and HEIC sequences;
  compositing and disposal done by ImageIO (Xee's ~500 lines of GIF code go). But a
  different result for the disposal case above, and 4 bytes per pixel per frame unless
  frames are decoded on demand.
- Suggestion: giflib 5 for GIF now (quick, no change in behaviour); an ImageIO animation
  loader for APNG and animated WebP separately.
- Test files:
  - [peterdn/gif-test-suite](https://github.com/peterdn/gif-test-suite) (BSD-2-Clause,
    made with ImageMagick, derived from SerenityOS): 13 GIFs - loop and no loop,
    interlacing, variable delays, transparency, every disposal method, frames outside the
    canvas - each with its expected frames as PNG. Take it as a reference test for the GIF
    loader, like the PngSuite test (keep its LICENSE next to the files). ImageIO matches
    every expected frame (checked 2026-12-02). For Xee, watch
    `animated_transparent_loop_frames_out_of_bounds.gif`: `XeeGIFFrame dispose:` skips
    frames that reach outside the canvas.
  - Our own hand-made GIF (`XeeTests/gif/make_edge_case_gif.py`, writes it to the path
    given): comment, zero and 10 ms delays, the black-disposal case above.
    Truncated variants are easy to make by cutting files.
  - [sampletestfiles.com](https://www.sampletestfiles.com/formats/gif/) (CC0): generic
    GIFs by file size, 1 KB to 100 MB, the large ones with 119 to 568 frames. No edge
    cases or broken files, but good as load tests for memory and speed of long
    animations. Download once, don't fetch at test time (their terms ask for that).
- To research: how ImageIO and Xee handle broken or truncated GIFs; memory and speed for
  long animations when ImageIO frames are decoded on demand
  (CGImageSourceCreateImageAtIndex), with the large sampletestfiles.com GIFs.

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
- Test files: [sampletestfiles.com media edge cases](https://www.sampletestfiles.com/media-edge-cases/)
  (CC0) has `image-exif-orientation-1.jpg` to `-8.jpg` (all eight EXIF orientations),
  plus a CMYK, a progressive and an odd-sized (333x197) JPEG - useful for auto-rotate
  and the JPEG loader.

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
