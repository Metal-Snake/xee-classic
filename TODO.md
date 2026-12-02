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

- Colour management with the embedded profiles. The display is colour-managed already:
  `convertRows:toBGRA:` in `XeeTileImage.m` converts every image through CoreGraphics
  from its colour space to sRGB when it uploads the Metal tiles. But the loaders always
  report Device RGB (shown as sRGB), so the profiles are lost before that:
  1. `XeeBitmapImage` gets a colour space that loaders can set; `createColorSpaceForCGImage`
     returns it instead of Device RGB/Grey.
  2. PNG loader: the ICC profile (`png_get_iCCP`, `CGColorSpaceCreateWithICCData`), else
     the sRGB chunk, else gamma and chromaticities (`png_get_gAMA`, `png_get_cHRM`,
     `CGColorSpaceCreateCalibratedRGB`/`Gray`). PngSuite's gamma images (`g03...` to
     `g25...`) will then look different, as they should: check them by eye and make
     `pngsuite-reference.txt` again.
  3. JPEG loader: the ICC profile from the APP2 markers (`jpeg_read_icc_profile` of
     libjpeg-turbo; the loader sees these markers already but only lists them).
  4. CMYK JPEGs: let CoreGraphics convert with the embedded CMYK profile (else Generic
     CMYK) instead of Xee's own rough formula in `XeeJPEGLoader.m`.
  Steps 1 to 3 are small, since the conversion itself exists; step 4 is more work.

- Wide colour: the display pipeline ends in sRGB, so pictures in a wider colour space,
  such as Display P3 (every iPhone photo) or Adobe RGB, are shown clipped to sRGB even
  on P3 screens - correct hues once the profiles are used (item above), but not their
  full saturation. Showing them fully needs the Metal tiles and the layer in Display P3
  or an extended colour space (texture pixel format, `CAMetalLayer colorspace`, and
  `convertRows:toBGRA:` converting to that space instead of sRGB). Do it after the item
  above.

- Translate the EXIF labels of the Image Info panel (`XeeEXIFProperties.m`, English only)
  into the languages of the app's Localizable.strings files.

- Xee's own loaders for PSD, PICT, ILBM, PCX, Maya IFF, Dreamcast, PNM, XBM, XPM and SWF
  parse files from anywhere without a maintained library. Find out which of these ImageIO
  reads as well as Xee does (PSD, PICT on older macOS, PNM?); give the others tests with
  broken files, as PNG, GIF, JPEG, EXIF and archives have now.
