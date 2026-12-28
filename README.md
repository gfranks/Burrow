<img src="Icon/logo.png" width="128" alt="Burrow logo: a rabbit looking out of its burrow under a night sky">

# Burrow

Native Apple Silicon live wallpaper for the Mac, run from the menu bar. Sibling of [WindowHop](https://github.com/gfranks/WindowHop) and [Thump](https://github.com/gfranks/Thump).

<img src="Icon/waves.png" width="860" alt="The Waves scene: a low sun over layers of rolling purple waves">

- Three scenes drawn live on the GPU: Gradient, Starfield and Waves.
- Or your own videos (MP4, M4V, MOV), looped without sound, and pictures (JPEG, PNG, HEIC, TIFF, WebP, AVIF, BMP). On each display, choose whether they fill it or fit inside it.
- A library with previews of everything. Point at one to see it move, click it to switch.
- The same wallpaper everywhere, or a different one on each display.
- Pauses by itself on any display that is covered, asleep or locked.

## Install

Needs an Apple Silicon Mac on macOS 14 or later.

1. Download `Burrow.zip` from the [latest release](https://github.com/gfranks/Burrow/releases/latest), unzip it and move the app to Applications.
2. Open it. The app isn't notarized by Apple, so macOS blocks it the first time: go to System Settings → Privacy & Security and click **Open Anyway**.
3. Click the rabbit ears in the menu bar to change scenes or open Settings…

## Your own videos and pictures

Settings… shows everything in one folder, `~/Movies/Burrow` unless you change it. Add to it in either of two ways:

- Click **Add…**, or drag files into the window. Burrow copies them and leaves the originals alone.
- Put files in the folder yourself. They appear within a couple of seconds.

Right-click one to show it in Finder or move it to the Trash. Changing the folder doesn't move any files.

### When the shape doesn't match

Under **General** in Settings…, each display has its own choice:

- **Fill** covers the display and cuts off what doesn't fit. It keeps the middle, or choose **Fill from the top** or **Fill from the bottom**.
- **Fit** shows the whole picture, with a blurred, darkened copy of it around the edges. For a video, that copy is a still.

## Privacy

It needs no special permissions and makes no network requests.
macOS may ask before Burrow opens files kept in Desktop, Documents or Downloads.

## Screen saver and lock screen

Both are off until you turn them on in Settings….

- **Use as screen saver** installs a Burrow screen saver that plays whatever you've picked in the app. Choose it once in System Settings.
- **Match the lock screen** sets your macOS wallpaper to a still of the wallpaper, because macOS only animates its own wallpapers there.
  Turning it off puts your old wallpaper back, on each Space as you visit it. Apple's moving wallpapers can't be read by other apps, so pick those again yourself.

The frame rate setting applies to scenes; videos play at their own rate.

## Development

- `./build.sh` builds and installs to `~/Applications/Burrow.app`. `--build-only` skips the install.
- `./test.sh` runs the tests and briefly shows test wallpapers on each display. Pass a folder to save pictures of the scenes there.
  The animation check is skipped on displays that are covered or asleep.
- Scenes live in `Sources/Shaders.swift`. To add one, write a fragment function there and add a case with the same name to `Scene`.
- The logo is drawn by `Icon/make.swift`. To regenerate it:
  `swift Icon/make.swift build/AppIcon.iconset && iconutil -c icns build/AppIcon.iconset -o Icon/AppIcon.icns`

## License

[MIT](LICENSE)
