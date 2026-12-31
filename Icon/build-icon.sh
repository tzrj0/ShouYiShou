#!/bin/sh
set -eu
cd "$(dirname "$0")"
mkdir -p AppIcon.iconset
xcrun swift DrawIcon.swift
iconutil --convert icns -o AppIcon.icns AppIcon.iconset
cp AppIcon.iconset/icon_512x512@2x.png AppIcon.png
