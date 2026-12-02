#!/bin/bash
# Builds ./build/focal-lite (universal: Apple silicon + Intel, macOS 13+) with the Swift compiler that ships with Xcode or the Command Line Tools. No dependencies.
set -e; cd "$(dirname "$0")"; mkdir -p build
for A in arm64 x86_64; do swiftc -O -swift-version 5 -target $A-apple-macos13.0 Sources/Core.swift Sources/Icon.swift Sources/App/main.swift -o build/focal-lite-$A; done
lipo -create build/focal-lite-arm64 build/focal-lite-x86_64 -output build/focal-lite
echo "built build/focal-lite"
