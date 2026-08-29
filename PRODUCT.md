# Product

<!-- impeccable:product-schema 1 -->

## Platform

macos

## Users

[Inference from repository evidence] Mac users who use Codex or another voice-enabled input app and want to operate it with a Xiaomi Bluetooth voice remote; a secondary audience uses DJI Mic 2 as a system audio-input research path.

## Product Purpose

Codex 魔杖 is a macOS menu bar app that turns supported Xiaomi Bluetooth voice remotes into a physical controller for Codex and other Mac workflows. It bridges remote buttons to Codex actions, shortcuts, system actions, applications, and custom key combinations, and routes decoded remote speech to a user-selected CoreAudio device. Success means a person can connect a supported device, understand its real verified state, configure the few permissions and audio choices they need, and operate Codex without repeatedly debugging invisible bridge state.

## Positioning

The product combines device-specific BLE / HID / ATVV handling with transparent macOS input, permission, and audio-path diagnostics. It is a local bridge: voice is not uploaded or persisted, and the UI must not claim that a third-party input method received or submitted audio when the system cannot verify that outcome.

## Operating Context

[Inference from repository evidence] The app runs primarily from the menu bar and opens a resizable settings window. Common workflows are connecting or reconnecting a remote, choosing a voice output loopback device such as BlackHole, checking permissions, mapping remote keys to Codex actions, testing a selected mapping, toggling or diagnosing the bridge, and importing or exporting configuration.

## Capabilities and Constraints

- Supported and implemented: Xiaomi Bluetooth Remote 2 Pro / RC003 and Xiaomi Bluetooth voice remote / ARN9; RC003 supports BLE ATVV voice and HID buttons, ARN9 shares the voice path without a TV key.
- DJI Mic 2 is a research-only system audio-input path and must not be presented as having remote-button mapping.
- The current Swift package targets macOS 12 Monterey or newer and supports Apple Silicon and Intel builds.
- Permissions include Bluetooth, Input Monitoring, Accessibility, and optionally Microphone for Mac Fn compatibility.
- The app can show verified connection, HID, bridge, decoded-audio, queued-audio, and playback states; it cannot verify whether a third-party input method consumed or committed the audio.
- The production SwiftUI settings window uses the Voice Control Room design system while preserving existing product behavior, terminology, and verified-state boundaries.
- [Open decision] Whether a production redesign may raise the minimum OS target to adopt macOS 26 Liquid Glass APIs, or must preserve macOS 12 compatibility with a visually compatible fallback.

## Brand Commitments

The user-facing product name is “Codex 魔杖”. The repository contains the app icon, menu bar status icons, device photos, and product copy under `Resources/` and `README.md`. The first design pass should remain calm, precise, and honest about device state; it should not invent cloud, transcription, or compatibility claims.

## Evidence on Hand

- `README.md` — product purpose, supported devices, workflows, permissions, and troubleshooting.
- `Sources/XiaomiRemoteBridgeMac/SettingsView.swift` — current SwiftUI settings information architecture and state labels.
- `Sources/XiaomiRemoteBridgeMac/XiaomiRemoteBridgeMacApp.swift` — menu bar entry points and runtime status vocabulary.
- `docs/design/xrbm-043/reference-audit/` — existing visual reference screenshots for mapping and guidance flows.
- `Resources/RC003-remote-photo.png`, `Resources/ARN9-remote-photo.png`, and `Resources/CodexWand-AppIcon.png` — existing product assets.
- No user-provided brand guide or approved visual system was found.

## Product Principles

- Show verified state, not optimistic state.
- Make the next recovery action obvious when something is disconnected or blocked by permission.
- Keep the frequent path — connect, speak, map — close to the surface.
- Prefer native macOS behaviors, keyboard access, resizable windows, and system personalization.
- Keep local privacy boundaries visible without making the interface feel anxious.

## Accessibility & Inclusion

[Inference from platform request] Use macOS system typography and controls, support keyboard navigation and visible focus, preserve sufficient contrast, avoid relying on color alone for connection or permission state, and keep labels readable at the macOS accessibility text settings that the production app supports.
