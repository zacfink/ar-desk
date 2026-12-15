#!/bin/sh
# Rebuild deskcast with a stable signature so macOS keeps its Screen Recording permission across rebuilds.
cd "$(dirname "$0")" && swiftc -O -o deskcast deskcast.swift && \
codesign -f -s "Apple Development" --identifier ca.zacfinkelstein.deskcast deskcast && \
launchctl kickstart -k gui/$(id -u)/com.zac.deskcast
