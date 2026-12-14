#!/bin/bash

#set -x
set -o errexit

PLATFORM_DIR=".gotmp/bin/$(go env GOHOSTOS)_$(go env GOHOSTARCH)"
BIN_DIR="$PWD/${PLATFORM_DIR}"
# If this is executed in a ddev repo, link to that repo
if [ -f "${BIN_DIR}/ddev" ]; then
  echo "Linking to ddev in ${BIN_DIR}"
else
  BIN_DIR="${HOME}/workspace/ddev/${PLATFORM_DIR}"
  echo "Linking to ddev in ${BIN_DIR}"
fi

# The GUI app is DDEV.app on macOS; the ddev-gui beside it there is only a
# single-arch build step. Elsewhere it's ddev-gui (ddev-gui.exe on Windows).
# Git Bash finds ddev-gui.exe when asked for ddev-gui, so name only the .exe.
case "$OSTYPE" in
  darwin*) gui_items="DDEV.app" ;;
  msys | cygwin) gui_items="ddev-gui.exe" ;;
  *) gui_items="ddev-gui" ;;
esac
rm -f ~/bin/ddev-gui ~/bin/ddev-gui.exe ~/bin/DDEV.app

# -n replaces an existing link to the DDEV.app directory instead of
# creating a link inside it.
for item in ddev ddev-hostname ${gui_items}; do
  if [ -e "${BIN_DIR}/${item}" ]; then
    ln -sfn "${BIN_DIR}/${item}" ~/bin/"${item}"
  else
    rm -f ~/bin/"${item}"
  fi
done
