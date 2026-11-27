# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

- The print panel lets you choose between printing the whole image and only the part
  visible in the window. Both print from the image at full resolution, and Xee remembers
  the choice.

## [2.4.0] - 2026-11-27

### Added

- Runs natively on Apple silicon and Intel Macs (universal app) and builds with the
  macOS 27 SDK.
- Installable with Homebrew: `brew install --cask metal-snake/tap/xee-classic`.

### Changed

- Xee now needs macOS 12 Monterey or later.
- Images are drawn with Metal instead of OpenGL. Images without a colour profile are shown
  as sRGB.
- Printing prints the whole image at full resolution instead of the part visible in the
  window.
- The Copy/Move destination list opens as a panel next to the window instead of a drawer.

### Fixed

- Opening any image crashed on 64-bit Macs.
- On Retina screens the crop frame appeared at half the size and position of the mouse
  selection, and dragging moved the image only half as far as the pointer.
- Choosing Rename or Replace in the "file already exists" sheet did nothing.
- Background colours chosen in the preferences were saved in a format Xee could not read
  back. Colours saved this way are reset to the defaults once.

## [2.3]

### Changed

- Latest libpng (1.2.58) and jpeg (9b) with bug fixes.
- More recent exiftags with wider Exif support.
- Merged the Russian translation with CocoaBob's changes.
- Quitting the app after closing the last window is now optional.
- Added basic printing support.
- Dropped PowerPC support.

## [2.2.1]

By CocoaBob.

### Changed

- All toolbar and status bar icons have been redrawn to support Retina displays.
- The image view supports Retina displays too.
- Removed the automatic Open dialog at launch.
- Quit the app automatically when the last window is closed.
- Changed the default background colour from black to grey.
- Optimised the drawing of status bar icons.

[Unreleased]: https://github.com/Metal-Snake/xee/compare/v2.4.0...HEAD
[2.4.0]: https://github.com/Metal-Snake/xee/releases/tag/v2.4.0
