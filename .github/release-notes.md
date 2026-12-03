Butterflix plays your Plex, Jellyfin and Emby libraries in one app, on every platform. Mediafy is now called Butterflix. It installs as a new app, so sign in again and then remove Mediafy.

## Install

**Android phones and tablets:** download `butterflix-android-arm64.apk` and open it. Android will ask you to allow installs from your browser; say yes.
**Android TV, Fire TV and older devices:** use `butterflix-android-universal.apk`.

**Windows 10 and 11:** unzip `butterflix-windows-x64.zip` and run `butterflix.exe` in the Butterflix folder. The app isn't code-signed, so Windows may say it protected your PC. Click **More info → Run anyway**.

**macOS 12 or later (Apple silicon and Intel):** unzip `butterflix-macos.zip` and drag **Butterflix** to Applications. The app isn't notarized by Apple, so the first time you open it macOS blocks it. Go to **System Settings → Privacy & Security** and click **Open Anyway**. Or run this in Terminal:
```
xattr -dr com.apple.quarantine /Applications/Butterflix.app
```

**Linux (x64):** Butterflix plays video through libmpv, so install that first:
- Fedora: `sudo dnf install mpv-libs libsecret`
- Ubuntu and Debian: `sudo apt install libmpv2 libsecret-1-0`

Then extract `butterflix-linux-x64.tar.gz` and run `Butterflix/butterflix`. Run `Butterflix/install.sh` to add it to your app menu.

**iPhone and iPad (iOS 15 or later):** Apple only installs apps that are signed. Sign and install `butterflix-ios-unsigned.ipa` with your own Apple ID using [Sideloadly](https://sideloadly.io) or [AltStore](https://altstore.io). With a free Apple ID, the app has to be refreshed every 7 days.

Each build was checked by playing a real video in the app on Windows, macOS, Linux, an Android emulator and an iPhone simulator. That check covered resume, skip intro, Up Next and offline playback.
