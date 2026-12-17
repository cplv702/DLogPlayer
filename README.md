# D-Log Player (iOS / SwiftUI)

An iPhone app for playing **DJI D-Log / D-Log M** and **Sony S-Log2 / S-Log3 (S-Gamut3 & S-Gamut3.Cine)** 10-bit H.265 / ProRes footage with real-time **Rec.709 conversion**, **creative `.cube` 3D LUTs**, **S-Curve** tone shaping, **color controls**, **before/after split-screen wipe**, and **10-bit Rec.709 export**.

## Features

- **10-bit Metal + CoreImage Pipeline (`RGBAh` half-float)**
  - Preserves 10-bit H.265 (HEVC) and ProRes precision without premature 8-bit quantization or unwanted color-space linearization prior to Log conversion.
  - Live `MTKView` playback via `AVPlayerItemVideoOutput` so sliders, LUTs, S-Curves, and the split-screen wipe update instantaneously even while paused.
- **DJI & Sony Log → Rec.709 Conversions**
  - Built-in **DJI D-Log → Rec.709** preset (official DJI D-Log inverse OETF + D-Gamut-to-Rec.709 3×3 matrix + highlight roll-off + ITU-R BT.709 OETF).
  - Built-in **DJI D-Log M → Rec.709** preset tuned for 10-bit Mavic, Air, Mini, and Osmo Pocket/Action footage.
  - Built-in **Sony S-Log3 / S-Gamut3.Cine → Rec.709** preset (official S-Log3 inverse OETF + S-Gamut3.Cine primaries matrix for FX3 / FX6 / A7S III / Alpha).
  - Built-in **Sony S-Log3 / S-Gamut3 → Rec.709** preset (wide archive gamut).
  - Built-in **Sony S-Log2 / S-Gamut → Rec.709** preset (official S-Log2 inverse OETF + S-Gamut primaries matrix).
  - Import custom **`.cube`** 3D/1D LUTs into either the **709 Conversion** or **Creative LUT** slot, with independent **0–100% intensity** sliders.
- **Color Grading & Interactive S-Curve**
  - Exposure (linearized EV stops), Contrast, Saturation, Temperature, and Tint (double-tap any label/readout to reset).
  - Touch-draggable 5-point **S-Curve** editor with `Linear`, `Soft S`, `Medium S`, `Punchy S`, and `Filmic Matte` presets.
- **Before / After Comparison**
  - Interactive draggable **Split-Screen Wipe** (`Original` vs. `Graded`) and instant **Bypass** toggle.
- **Export**
  - Render graded video in **HEVC 10-bit (Main10)**, **H.264 8-bit**, or **ProRes 422**, tagged with ITU-R BT.709 color metadata, and save directly to Photos or share via Files/AirDrop.

## Building on macOS (XcodeGen)

Because Xcode requires macOS, this repository is packaged with an XcodeGen `project.yml` specification.

1. Copy the `DLogPlayer` folder to your Mac.
2. Install XcodeGen (if not already installed):
   ```bash
   brew install xcodegen
   ```
3. Generate the Xcode project and open it:
   ```bash
   cd DLogPlayer
   xcodegen generate
   open DLogPlayer.xcodeproj
   ```
4. In Xcode:
   - Select the **DLogPlayer** target → **Signing & Capabilities** → select your **Team** (Apple Developer account / Personal Team).
   - Select your connected **iPhone** as the run destination (Metal video playback and hardware HEVC Main10 encoding work best on a physical iPhone).
   - Press **Cmd + R** to build and run.

## Building from Windows (GitHub Actions + Sideload)

If you do not have a Mac, this project includes [build-ipa.yml](.github/workflows/build-ipa.yml) to compile an unsigned `.ipa` on GitHub's macOS runner:

1. Push this `DLogPlayer` folder to a GitHub repository (`main` or `master` branch).
2. Open the **Actions** tab on GitHub, wait for **Build Unsigned iOS IPA** to finish, and download the `DLogPlayer-iOS-IPA` artifact zip (extract `DLogPlayer.ipa`).
3. On Windows, install **Sideloadly** or **AltStore** (with iTunes / Apple Devices installed), connect your iPhone via USB, sign `DLogPlayer.ipa` with your Apple ID, and trust your developer certificate under **Settings → General → VPN & Device Management**.
