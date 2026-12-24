# Archive test files

- `good/images.zip`, `images.cbz` (the same ZIP), `images.7z`, `images.iso` (made with
  `hdiutil makehybrid -iso -joliet`) and the split 7z
  `split.7z.001`/`.002` were made for these tests from the test images of this project:
  three pictures in a folder `comics` (one in `comics/sub`) and a text file, which Xee
  must skip.
- The other files come from the test suite of libarchive
  (https://github.com/libarchive/libarchive, `libarchive/test/test_read_format_*`,
  December 2026), decoded from their `.uu` form. libarchive is copyright Tim Kientzle and
  others under the 2-clause BSD licence. `good/` holds normal RAR 4, RAR 5, LHA
  and 7z archives; `broken/` holds malformed ones that once crashed or hung archive
  readers.
- `good/password-1234567.sit.bin` is a MacBinary-wrapped StuffIt archive with the password
  "1234567", from the tests of XADMaster (https://github.com/MacPaw/XADMaster,
  `XADMasterTests/Stuffit/StuffitFixtures/1234567.sit.bin`), LGPL 2.1.
- `broken/rar5_offset_outside.rar` and `broken/7z_huge_count.7z` are randomly damaged
  copies of files from `good/`; both made XADMaster hang before
  they were corrected in our fork (`14aad29`).
- `broken/xee_*` are made by `make-broken.py`. Each contains one error on purpose that made
  XADMaster crash, hang or read outside of its memory before
  the audit of December 2026, corrected in our fork; the script says which.
- `good/xee_*` are made by `make-good.py`: archives in rare formats, or with a rare detail,
  that XADMaster could not read before our fork was corrected in December 2026.
