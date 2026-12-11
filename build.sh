#!/bin/sh
# Builds dist/mibulb-plasmoid.plasmoid: the package folder as a zip, which kpackagetool6 and Plasma install.
set -e
cd "$(dirname "$0")"
rm -rf dist && mkdir dist
(cd package && zip -qr -X ../dist/mibulb-plasmoid.plasmoid . -x '*__pycache__*')
