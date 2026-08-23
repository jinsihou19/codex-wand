# Third-party notices

## Remote Mic menu-bar status icons

- Project: `HD838A/remote-mic-app`
- Source: <https://github.com/HD838A/remote-mic-app>
- Reference revision: `85b62185f0fd745e415367331b7c781ead4ada21`
- License: GNU General Public License v3.0 only (`GPL-3.0-only`)

The four `StatusIcon*Template.png` menu-bar resources are copied unchanged from Remote Mic. That project's separate proprietary logo license explicitly excludes menu-bar status icons from its protected brand-asset list. These template icons are used only as monochrome macOS menu-bar status artwork and are not used as the Codex 魔杖 app icon or logo. The pinned BlackHole patch, side-by-side driver packaging, and installer safety checks were also adapted from that GPL-3.0-only project, with independent CodexWand product identifiers and universal macOS 12 build settings.

## Sparkle 2

- Project: Sparkle
- Source: <https://github.com/sparkle-project/Sparkle>
- Bundled version: `2.9.2` (`6276ba2b404829d139c45ff98427cf90e2efc59b`)
- Upstream package SHA-256: `b83e37436774556ed055e0244b297ef2c790e0737393bf65bf495fcbba6eed65`
- License: permissive Sparkle license; the complete text is bundled as `Resources/Sparkle-LICENSE.txt`

The macOS application embeds the official universal Sparkle framework so signed and notarized releases can check the public project appcast and offer user-confirmed upgrades. The release process re-signs Sparkle's nested helpers with the same Developer ID team as the host application. Automatic installation is disabled, system profiling is disabled, and the Sparkle private EdDSA key remains in the maintainer's login Keychain; only the public verification key is committed.

## remote-bridge-hub

- Project: `xxb26553663-star/remote-bridge-hub`
- Source: <https://github.com/xxb26553663-star/remote-bridge-hub>
- Reference revision: `8a93f321ac71a602300c6cd77f7256fa4b63068e`
- License: GNU General Public License v3.0 only (`GPL-3.0-only`)

The Xiaomi RC003 ATVV UUIDs, microphone command behavior, IMA/DVI ADPCM decoding order, capability parsing, and HID usage mapping in the first Codex 魔杖 adapter were adapted from this project. The macOS implementation uses Apple public frameworks and does not include the upstream Windows injection, VB-CABLE packaging, commercial branding, or customer systems. Other future device profiles do not inherit this attribution unless they actually use the upstream work.

## BlackHole

- Project: `ExistentialAudio/BlackHole`
- Source: <https://github.com/ExistentialAudio/BlackHole>
- Pinned source revision: `v0.7.1` / `e2b22aaaba4e507a097131704bf96dabc004d9cf`
- License: GNU General Public License v3.0 (`GPL-3.0`)

The application can send decoded PCM to any user-selected CoreAudio output device. Releases also include a dedicated installer for `CodexWandBlackHole2ch.driver`, built from the pinned BlackHole source by `scripts/build-codexwand-blackhole-driver.sh` and `third_party/blackhole/blackhole-device-usb.patch`. The derived device reports USB transport so applications that exclude Virtual transport devices can enumerate it. It uses an independent bundle identifier, device UID, driver path, and CFPlugIn factory UUID, and does not modify an installed `BlackHole2ch.driver` or `MiRemoteV2ch.driver`.

## RC003 product photo

The RC003 product photo bundled as `RC003-remote-photo.png` was supplied by the user on 2026-07-17 for the physical-button mapping interface. It is preserved at its original 508 x 1030 aspect ratio. Copyright and trademark rights in the photo and depicted products remain with their respective owners; the GPL-3.0-only license for the program does not grant additional rights to this image or the Xiaomi marks.
