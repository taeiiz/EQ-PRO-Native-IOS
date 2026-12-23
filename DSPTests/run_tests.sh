#!/bin/sh
# Linux only (Swift 5.9+). Compiles the real DSP + renderer + preset-validation sources from EQPro/
# against small stand-ins for AudioToolbox/os (Shim.swift) and runs 11 rounds with 10 seeds.
# Renderer.swift/Models.swift/Sanitize.swift are extracts of StereoDSPUnit.swift,
# AudioEngineManager.swift and PresetSharing.swift: regenerate them if those files change.
# ref_presets.json comes from running the APK's own JavaScript (ref_presets.js with node).
set -e
cd "$(dirname "$0")"
swiftc -O -o dsptest ../EQPro/DSP/*.swift ../EQPro/FactoryPresets.swift Shim.swift Renderer.swift Models.swift Sanitize.swift main.swift
for s in 1 2 3 4 5 6 7 8 9 10; do ./dsptest $s | grep -E "FAIL|checks=|✗"; done
