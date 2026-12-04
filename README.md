# Xee Classic

Xee Classic is a streamlined image viewer and browser for macOS. Like Preview it shows images,
but it lets you step through every image in a folder or archive, move and copy image
files quickly, and reads many more image formats.

It is a maintained version of the open source Xee 2 for current macOS, and it is not
Xee³, the commercial successor by Dag Ågren. Its version numbers start again at 0.1;
version 0.1.0 builds on Xee 2.3.

## Requirements

macOS 12 Monterey or later, on Apple silicon or Intel.

## Installation

With [Homebrew](https://brew.sh):

```
brew tap metal-snake/tap
brew trust metal-snake/tap      # Homebrew 7 or later asks for this once
brew install --cask xee-classic
```

Or download `Xee-Classic-<version>.zip` from the
[releases](https://github.com/Metal-Snake/xee-classic/releases), unpack it and move `Xee Classic.app` to
your Applications folder.

Xee Classic is not notarized by Apple. The Homebrew cask removes the quarantine flag so macOS
opens it. If you download the zip yourself, run this once after moving the app:

```
xattr -dr com.apple.quarantine "/Applications/Xee Classic.app"
```

Xee Classic keeps its settings under the same name as earlier versions of Xee 2
(`cx.c3.xee`), so your preferences and keyboard shortcuts carry over.

## Building

Open `Xee.xcodeproj` in Xcode and build the `Xee` scheme, or on the command line:

```
xcodebuild -scheme Xee -configuration Release -derivedDataPath build -destination 'generic/platform=macOS'
```

libjpeg-turbo comes prebuilt in `Vendor/libjpeg-turbo`, XADMaster and UniversalDetector as
frameworks in the project folder. To rebuild or update them, run
`scripts/build-libjpeg-turbo.sh` (needs `cmake` and `nasm`, for example from Homebrew) and
`scripts/build-xadmaster.sh`.

## Changes

See [CHANGELOG.md](CHANGELOG.md).

## Credits

Xee was written by Dag Ågren from 2005 to 2010 and released into the public domain.
Later versions came from CocoaBob (Retina support), vit9696 and MaddTheSane.

## Licence

The changes of Xee Classic are under the MIT License; the original Xee stays in the
public domain. The bundled libraries keep their own licences. See [LICENSE](LICENSE) and
[Licenses/THIRD-PARTY-LICENSES.md](Licenses/THIRD-PARTY-LICENSES.md).
