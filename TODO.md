# TODO

- Before the next push: wait for MacPaw's answer to the security report about the endless
  loop in XADMaster's ISO 9660 parser (sent 2026-12-02 to security@macpaw.com). Until
  they fix or publish it, the repository must stay private: it contains the patch
  (`scripts/xadmaster-patches/`), the test image (`XeeTests/archive/broken/`) and
  descriptions in commits and CHANGELOG. Afterwards offer the patch as a pull request to
  MacPaw/XADMaster, if they want it.

- Play animated images with ImageIO: APNG and animated WebP (and HEIC sequences). Today
  the PNG loader shows only the first frame. The idea comes from MaddTheSane/xee-1 branch
  `aniPNGs` (2018, unfinished: it patches libpng and only counts the frames). Still PNGs
  and GIFs stay with libpng and giflib. What ImageIO does with animations, tested
  2026-12-02 on macOS 27.2 with GIFs:
  - Delays: 0 and 10 ms become 100 ms, 20 ms and more stay (the raw value is in
    UnclampedDelayTime). The SDK header claims everything under 100 ms is raised; it is
    not.
  - Frames come composited to the full canvas as RGBA, 4 bytes per pixel; decode them on
    demand (CGImageSourceCreateImageAtIndex) rather than keeping all.
  - Disposal "restore to background" with the background index as transparent index, in
    a file whose first frame has no transparency: ImageIO fills the area with opaque black.
  - Comments come as the undocumented keys "Comment 0", "Comment 1", ... in the
    container's GIF dictionary.
  - To measure: memory and speed for long animations, for ImageIO and for Xee's own GIF
    loader, with the large GIFs of
    [sampletestfiles.com](https://www.sampletestfiles.com/formats/gif/) (CC0, up to 568
    frames; download once, their terms ask not to fetch at test time).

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

- Colour management: Xee ignores ICC profiles and gamma in PNG and JPEG, and converts
  CMYK roughly by itself. Showing still images through ImageIO, or applying the embedded
  profile when drawing, would fix that; libjpeg-turbo stays for the lossless JPEG
  rotate, flip and crop. The pixel tests then need tolerances (ImageIO's output can change
  between macOS versions).

- Translate the EXIF labels of the Image Info panel (`XeeEXIFProperties.m`, English only)
  into the languages of the app's Localizable.strings files.

- Xee's own loaders for PSD, PICT, ILBM, PCX, Maya IFF, Dreamcast, PNM, XBM, XPM and SWF
  parse files from anywhere without a maintained library. Find out which of these ImageIO
  reads as well as Xee does (PSD, PICT on older macOS, PNM?); give the others tests with
  broken files, as PNG, GIF, JPEG, EXIF and archives have now.
