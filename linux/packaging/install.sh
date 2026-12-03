#!/bin/sh
# Adds Butterflix to your app menu, running it from this folder.
# Run it again if you move the folder. Nothing outside ~/.local is touched.
set -e
here=$(cd "$(dirname "$0")" && pwd)

if ! ldconfig -p 2>/dev/null | grep -q 'libmpv\.so\.2'; then
  echo "Butterflix plays video through libmpv, which isn't installed yet:"
  echo "  Fedora:          sudo dnf install mpv-libs libsecret"
  echo "  Ubuntu / Debian: sudo apt install libmpv2 libsecret-1-0"
  echo "  Arch:            sudo pacman -S mpv libsecret"
  echo
fi

apps="$HOME/.local/share/applications"
icons="$HOME/.local/share/icons/hicolor/scalable/apps"
mkdir -p "$apps" "$icons"
cp "$here/butterflix.svg" "$icons/butterflix.svg"
sed "s#@BUNDLE@#$here#g" "$here/butterflix.desktop" > "$apps/butterflix.desktop"
command -v update-desktop-database >/dev/null && update-desktop-database "$apps" 2>/dev/null || true
echo "Butterflix is in your app menu. To remove it: rm $apps/butterflix.desktop $icons/butterflix.svg"
