# TODO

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

- Beyond Display P3 (optional): the display works in Display P3 with 8 bits per channel,
  so colours outside P3 (the most saturated greens and cyans of Adobe RGB, Rec. 2020) are
  clipped to P3, and HDR pictures to SDR. Showing them needs an extended-range texture
  format (`MTLPixelFormatRGBA16Float`, twice the GPU memory), an extended colour space
  for the layer and `convertRows:toBGRA:`, and `wantsExtendedDynamicRangeContent`.
  Only worth it once Xee loads such pictures with more than 8 bits (HEIC, AVIF, 16-bit
  PNG with "Strip 16-bit data" off).

- Optional setting "Recognise pictures by their content" (default off, today's
  behaviour): when browsing folders, also show files without an extension or with an
  unknown one if their first bytes are a picture Xee reads (for example from browser
  caches or old Macs). Read only those files, skip extensions macOS maps to other types
  (movies, text, PDF, apps), and remember the result per file so a re-read of the folder
  does not read them again. Needs a content check for the ImageIO formats (its loader
  accepts everything); the own loaders have one in `canOpenFile:firstBlock:`. Not for
  archives: looking inside would mean unpacking. Costs one small read per such file,
  which shows on large folders and network drives, hence the setting.

- Quick Look extension (thumbnail and preview): the Finder shows pictures as thumbnails
  and with the space bar only for formats macOS reads itself. For the formats only Xee
  reads (PCX, ILBM, Maya IFF, Dreamcast, PNM, XBM, XPM, PICT on newer macOS, ...) it
  shows a plain document icon. A QLThumbnailProvider and a QLPreviewingController would
  use Xee's loaders in a sandboxed extension process; the loaders and their libraries
  must then build as a framework both targets share. The modern stand-in for the old
  `.xeeicons` icon sets, which changed the document icons inside the app bundle and
  broke its signature.

- Xee's own loaders for PSD, PICT, ILBM, PCX, Maya IFF, Dreamcast, PNM, XBM, XPM and SWF
  parse files from anywhere without a maintained library. Find out which of these ImageIO
  reads as well as Xee does (PSD, PICT on older macOS, PNM?); give the others tests with
  broken files, as PNG, GIF, JPEG, EXIF and archives have now.

## Findings of the code review of 0.4.0 (2026-12-24)

"Reproduced" means shown with a crafted file in a build with AddressSanitizer; the rest was
found by reading the code. Each fix gets a test in `XeeTests/`.

### 1. Data loss

- Copy and move to a destination (`XeeFileSource.m`) remove the file at the destination
  before they copy. If the copy fails, that file is gone. Whether source and destination
  are the same file is only checked by comparing the path strings: through a symbolic link,
  or a path that differs in upper and lower case, "Replace" deletes the original
  (reproduced).
- Saving a JPEG losslessly (`XeeJPEGLosslessSaving.m`) writes straight into the
  destination. When writing fails, for example on a full disk, the original is left cut off
  (reproduced). The results of `fflush` and `fclose` are not checked.

### 2. Memory errors a file can trigger

- Maya IFF: tile coordinates are not checked against the image size; writes outside the
  buffer (reproduced).
- PNM: a huge width overflows the row size; writes outside the buffer (reproduced). The
  row size in `XeeBitmapImage allocWithType:` is an `int`, and `setData:` checks it
  against the old `width`, so this can hit other loaders too.
- Photoshop PICT: rectangles, rows and run lengths are not checked against the image size
  (reproduced); a variable-length array on the stack takes its size from the file; the
  palette is stored at the wrong index.
- ILBM: transparent colour index over 255, a DRNG range that starts with an empty colour,
  and a second BMHD chunk after the picture all access memory out of bounds (reproduced).
- `CSParseDSStore`: offsets and lengths from the file overflow; a broken `.DS_Store` in the
  parent folder crashes Xee when a folder is opened (reproduced). Strings ("ustr") are read
  two bytes too early.
- PSD: `XeePackbitsHandle` reads past its row table for indexed pictures whose depth is not
  8 bits; Dreamcast: a small VQ palette takes its size from the file and lies on the stack.
- JPEG: the handle of the embedded thumbnail points into memory libjpeg frees at the end of
  loading; saving the thumbnail losslessly may read it.

### 3. Crashes and endless loops

- JPEG: pictures with 4:2:0 or 4:2:2 sampling wider than about 41,000 pixels crash, valid
  ones too: the row buffers do not fit on the 1 MB stack of a coroutine (reproduced).
- JPEG metadata: a negative length in a Photoshop resource block loops for ever (PSD too),
  a bad length in a "Ducky" marker crashes or loops (both reproduced).
- PCX: the line buffer on the stack can be up to 16 MB (reproduced); 0 bits per pixel
  divides by zero; the check in `canOpenFile` uses `||` where `&&` is meant.
- PNM: a broken header throws an NSString, which no handler catches (reproduced); a maximum
  value of 0 divides by zero.
- Endless loops: PDF with a page tree that contains itself, SWF with a negative tag length,
  ILBM with a colour cycling interval of 0 (all reproduced), PSD annotations of length 0.
- XBM, XPM and Dreamcast ignore a failed allocation of the picture; XPM with 0 characters
  per pixel divides by zero.
- Images from PDF and SWF files: an exception in `produceImage` has no visible handler.
- `XeeXMPParser` tests an `NSError` that was never initialised.
- `XeeImageIOLoader` passes a colour model that can be NULL to `CFEqual`.

### 4. Wrong results

- PSD: Xee's loader fails for every picture with more than one channel (RGB, CMYK, Lab),
  because XADMaster no longer has `initWithName:` (`XeeInterleavingHandle.m`); ImageIO
  takes over without a word and the layers are missing (reproduced). To be fixed together
  with the integer overflow in `transpose8/16/32` behind it, which crashes from about
  26,750 pixels in width with 3 channels and 23,170 with 4 (reproduced on its own).
  A missing channel in one layer makes the whole file fail
  (`handleForNumberOfChannels:` in the layer parser checks `!handle` instead of `!fh`).
- PNM: P1 pictures are inverted, 16-bit P5 and P6 pictures have their bytes swapped
  (reproduced for P1 and P5); 16-bit pictures in PDF files probably too. Values of 16-bit
  P2 and P3 pictures overflow an `int`.
- JPEG: a broken reference to the EXIF thumbnail makes the loader give up; ImageIO shows
  the picture, but it cannot be saved losslessly (reproduced).
- PCX version 3: the arguments of `memcpy` are swapped, the default palette is never used.
- ILBM with an aspect ratio of 0:0 gets a height of 0 (reproduced).
- `XeeRawImage`: `||` instead of `|` when swapping the last 16-bit sample.
- PICT without the 512-byte header is read at the wrong offset, ImageIO has to take over.
- XPM: comments are not skipped properly.
- IPTC: repeated tags can land under the wrong heading; Latin-1 text is dropped.
- Renaming a file so that only upper and lower case change is refused as "already exists".

### 5. Threads and memory management

- `XeeSavePanel saveTask` opens the saved file and shows its alert on a background thread.
  `formats` and `view` are autoreleased and released again in `dealloc` (to be checked).
- `XeeKQueue`: the event thread can use an event the main thread has just released.
- Extracting archives has no size limit.

### Not reviewed yet

- The inside of XADMaster, the view and renderer, the crop tool, the properties panel.
- Whether releases should use the hardened runtime and leave out `get-task-allow`.
