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

- XADMaster, to be corrected in our fork (found in the fork check of 2026-12-24; each was
  reproduced with the current framework):
  - ZIP with the old method Shrink: files fail to unpack once the table is cleared, as the
    clear code must only remove the leaves. Example: `MAXI161.ZIP` from
    [textfiles.com](http://cd.textfiles.com/garbo/PC/FORMAT/), 3 of 5 files fail. Source:
    chasonr, MacPaw/XADMaster pull request #180.
  - ARC archives by SEA ARC 7 are not recognised, and their method Trim is missing. Examples:
    the `.ARC` files in [hof91/LANT](http://cd.textfiles.com/hof91/LANT/). Source: chasonr,
    pull request #181.
  - A TAR that contains a RAR 5 archive near its start is opened as that RAR archive, and the
    other files in it are missing. Source: aonez, pull request #170.
  - ZIP files by old MS-DOS programs can have garbage in the Unix part of the attributes.
    Pictures that then look like symbolic links are left out. Source: sesse, pull request
    #183.

- A folder source can outlive its window: `-[XeeController dismantle]` does not clear the
  source's delegate, and `XeeDirectorySource` keeps watching the folder after `stop`. A change
  in the folder could then crash Xee (not reproduced yet). Source: kahlil88mph/xee, commit
  dd1d3f6.

- Review the new fork kahlil88mph/xee (branch `main`, 30 commits, December 2026; no licence
  file). Ideas that may be worth taking: animations through ImageIO, a thumbnail strip, undo
  for file operations, renaming all files of a folder from a pattern, lossless rotation of
  PNG and TIFF. Not of interest: its ARC migration.
