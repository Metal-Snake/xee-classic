# TODO

- Play animated PNGs (APNG). Today the PNG loader shows only the first frame. Idea from
  MaddTheSane/xee-1 branch `aniPNGs` (2018, unfinished: it counts the frames and sets
  the format to "APNG", but decodes no frames). Instead of patching libpng as that branch
  does, decoding the frames with ImageIO (which reads APNG and its frame delays) is
  likely simpler; the GIF loader shows how frames are handed to the viewer.
- Update the bundled libpng (`Vendor/libpng`, version 1.2.56 from 2015). It parses files
  from anywhere and has had security fixes since; a current 1.6.x release, or ImageIO for
  PNG altogether, would replace it. Found during the first fork check.
