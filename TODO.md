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
  parse files from anywhere without a maintained library. `XeeBrokenFileTests` covers the known errors; find out which of
  these ImageIO reads as well as Xee does (PSD, PICT on older macOS, PNM?), and fuzz the
  others with AddressSanitizer.

- Hardened runtime for releases: with today's ad-hoc signature the app does not start with
  it, because macOS then refuses the embedded frameworks (tested 2026-12-24). It needs a
  Developer ID, which would also allow notarisation. `get-task-allow` is already left out.

Archive formats XADMaster cannot read yet, in the order to do them. The work belongs in our
fork Metal-Snake/XADMaster, branch `xee`; each needs a test in `XeeArchiveTests`.

- Zstandard with the official zstd library (BSD licence, decoder only): ZIP method 93,
  `.tar.zst`, and the unofficial Zstandard method of 7z. Today such a ZIP opens, but its
  pictures cannot be read.

- XZ in ZIP (method 95). XADMaster already has the decoder (`XADXZHandle`); `XADZipParser`
  only has to use it.

- ACE 2.0 (the "blocked" compression with its EXE, DELTA, PIC and SOUND modes) and ACE with a
  password; `libxad/clients/Ace.c` only knows ACE 1. [acefile](https://github.com/droe/acefile)
  (Python, BSD licence) can serve as the model for a decoder in C. Needs test archives first.

- Rare for pictures: RAR 7 (`XADRAR5Parser` ignores the version of the compression, so it reads
  the dictionary size wrongly; do not use code of UnRAR, its licence is not free), the ARM64
  filter of 7z, WIM, `.tar.lz4` and `.tar.lz`.

Other work on archives:

- Run XADMaster in a helper process (XPC service), so that a damaged archive can crash or hang
  only the helper and not Xee, and the helper can be sandboxed. Find out first: how to pass the
  pictures without slowing down browsing (shared memory or a file handle), how to ask for
  passwords, and how to restart the helper after a crash. Xee's loaders also use XADMaster's
  file handles (`CSHandle`) and its PDF and SWF parsers directly; these stay in the app or have
  to move as well.

Ideas from the fork [kahlil88mph/xee](https://github.com/kahlil88mph/xee), in the order
to do them. Its code can serve as a start (commits in brackets).

- Rename all files of a folder from a pattern (`22ee349`), as one step for undo
  (`XeeFileOperations`).

- Save turned and flipped PNG, TIFF and HEIC files without loss by setting the orientation
  in the file, as already done for JPEG (`6fe20ab`).

- "Open With" also lists programs that can only view the picture; today only those that can
  edit it (`f7b3b35`).
