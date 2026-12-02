#!/bin/bash
# Builds ./build/focal-lite with the Swift compiler that ships with Xcode or the Command Line Tools. No dependencies.
set -e; cd "$(dirname "$0")"; mkdir -p build
swiftc -O Sources/Core.swift Sources/Icon.swift Sources/App/main.swift -o build/focal-lite
echo "built build/focal-lite"
