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

### giflib (done for now)

`Vendor/giflib`, giflib 6.1.3 (replaced libungif 4.1 on 2026-12-02; only the decoder
files). Stays for GIF: tested pixel-exact by `XeeGIFLoaderTests` against
peterdn/gif-test-suite (in `XeeTests/gif/suite/`) and a hand-made edge-case GIF.

Findings about ImageIO and GIF, for an ImageIO animation loader (APNG, animated WebP),
tested 2026-12-02 on macOS 27.2:

- Comments: exposed as the undocumented key "Comment 0", "Comment 1", ... in the
  container's GIF dictionary (CGImageSourceCopyProperties).
- Delays: 0 and 10 ms become 100 ms, 20 ms and more stay - the same rule as Xee. The raw
  value is in UnclampedDelayTime. (The SDK header claims everything under 100 ms is
  raised; that is not what happens.)
- Frames: every frame comes composited to the full canvas as RGBA, 4 bytes per pixel;
  Xee keeps GIF frames as 1 byte per pixel of their own rectangle.
- Disposal "restore to background" where the background index is the transparent index,
  in a GIF whose first frame has no transparency: ImageIO fills the area with opaque
  black and drops the alpha channel. Otherwise it matches every frame of the test suite.
- To research: memory and speed for long animations when frames are decoded on demand
  (CGImageSourceCreateImageAtIndex) - with the large GIFs of
  [sampletestfiles.com](https://www.sampletestfiles.com/formats/gif/) (CC0, 1 KB to
  100 MB, up to 568 frames; download once, their terms ask not to fetch at test time).
  The same files would show how Xee's own GIF loader copes with long animations.

### libjpeg-turbo (done for now)

`Vendor/libjpeg-turbo`, libjpeg-turbo 3.2.1, a prebuilt universal static library with
SIMD code for arm64 (NEON) and x86_64 (SSE2/AVX2), made by
`scripts/build-libjpeg-turbo.sh` (needs cmake and nasm). Replaced IJG libjpeg 9b on
2026-12-02; tested by `XeeJPEGLoaderTests`, also under Rosetta for the x86_64 code.

- Stays: the lossless rotate, flip and crop (`XeeJPEGLosslessSaving.m`, using `transupp`,
  which the script adds to the library) has no ImageIO equivalent.
- Updating: change VERSION and SHA256 in the script, run it and the tests.
- Measured 2026-12-02 (Apple M6 in a VM, median of 7 loads, 3 rounds, both builds
  with -Os): a detailed 24-megapixel photo loads in about 105 ms instead of 220 ms, a
  smooth 36-megapixel picture in 65 instead of 155 ms (both about twice as fast); a
  progressive JPEG gains only about a quarter (160 instead of 210 ms), since its
  decoding is mostly entropy decoding, which SIMD helps little. Lossless rotation of the
  24-megapixel photo takes about 200 instead of 450 ms. The VM made single runs vary by
  up to 40 %.
- Displaying JPEGs could still move to ImageIO for colour management (Xee ignores ICC
  profiles; Xee's own CMYK conversion is rough), keeping libjpeg-turbo for lossless
  saving.

### exiftags (replace?)

`Vendor/exiftags`, about 2007, no longer developed. Reads EXIF data including maker notes
(Canon, Nikon, Olympus, ...).

- For exiftags: maker notes in detail, which ImageIO covers only partly.
- For ImageIO: EXIF, GPS, IPTC and XMP from one maintained parser
  (CGImageSourceCopyPropertiesAtIndex).
- To research: which fields the properties panel shows today that ImageIO does not
  give; how JPEG orientation (auto-rotate) is read today; whether that loss matters.
- Tests: `XeeJPEGLoaderTests` (since 2026-12-02) compares decoding with ImageIO, checks
  all eight EXIF orientations and the lossless rotate, flip and crop, with files from
  `XeeTests/jpeg/make_test_jpegs.swift` and libjpeg-turbo's test images.
- More test files: [sampletestfiles.com media edge cases](https://www.sampletestfiles.com/media-edge-cases/)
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
