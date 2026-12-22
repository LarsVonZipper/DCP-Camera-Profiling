# Universal Camera DCP Profile Builder (Windows GUI)

A (vibe coded) PowerShell Windows Forms GUI tool that automates creating custom **Adobe DNG Camera Profiles (`.dcp`)** from color target shots (SpyderCheckr / ColorChecker) for **Greycard RAW Editor** (and any `.dcp`-compatible raw developer) using **`dcraw`**, **ArgyllCMS (`scanin`)**, and **`DCamProf`**.

---

## Features

* **Multi-Camera & Multi-Format Support:** Works with Nikon (`.NEF`), Canon (`.CR2`/`.CR3` via DNG), Sony (`.ARW`), Fujifilm (`.RAF`), OM System/Olympus (`.ORF`), Panasonic (`.RW2`), Pentax (`.PEF`), Leica (`.RWL`/`.DNG`), and universal `.DNG` files.
* **Automatic EXIF Camera Model Detection:** Queries `dcraw -i -v` when you select a target RAW file to auto-fill the exact EXIF camera model name (`-n`) and output filename.
* **Built-in Color Target Presets:**
  * Datacolor **SpyderCheckr 48** (`SpyderChecker.cht` / `.cie`)
  * Datacolor **SpyderCheckr 24** (`SpyderChecker24.cht` / `.cie`)
  * X-Rite / Calibrite **ColorChecker 24** (`ColorChecker.cht` / `.cie`)
  * X-Rite **ColorChecker Passport** (`ColorCheckerPassport.cht` / `.cie`)
* **Lossless 16-Bit Rotate & Edge Crop:** Uses Windows Presentation Foundation's (`PresentationCore`) `PreservePixelFormat` pipeline to rotate (`0°`, `90°`, `180°`, `270°`) and trim cluttered backgrounds (`Left`, `Right`, `Top`, `Bottom` %) without 8-bit truncation, gamma alteration, or compression artifacts.
* **Interactive Stage-by-Stage Visual Verification:** Displays live previews of decoded linear TIFFs and Argyll `scanin` patch-overlay diagnostics inside the window so you can confirm patch alignment before compiling.
* **Single- or Dual-Illuminant Profiling:** Supports daylight-only (`D50`) profiles or combined daylight + tungsten (`D50` + `StdA`) profiles for smooth auto-white-balance interpolation.
* **Tone Curve Variants & Direct Greycard Installation:** Generates both **ACR Tone Curve (`-t acr`)** and **Neutral default curve** `.dcp` profiles and optionally installs them straight into `%APPDATA%\greycard\profiles`.

---

## Prerequisites & Directory Setup

1. **Windows 10 / 11** with Windows PowerShell 5.1+ (built-in).
2. Download and extract the three command-line profiling tools into a clean directory with **no spaces** (e.g., `C:\profiling\`):
   * **dcraw (Windows binary):** Place `dcraw.exe` in `C:\profiling\dcraw\`
   * **ArgyllCMS (v3.x Windows 64-bit):** Extract into `C:\profiling\argyll\` (contains `bin\scanin.exe` and `ref\SpyderChecker.cht` / `.cie`)
   * **DCamProf (v1.0.6+ Windows 64-bit):** Extract into `C:\profiling\dcamprof\` (contains `dcamprof.exe`)

```text
C:\profiling\
├── argyll\
│   ├── bin\scanin.exe
│   └── ref\SpyderChecker.cht (and .cie files)
├── dcamprof\
│   └── dcamprof.exe
├── dcraw\
│   └── dcraw.exe
└── work\
```

*(Note: The script automatically searches `C:\profiling` recursively on startup, so versioned folder names like `Argyll_V3.5.0` or `dcamprof-1.0.6-win64` are detected automatically.)*

---

## Target Capture Best Practices

1. **Camera Settings:** Shoot at base ISO (**ISO 100**), **Manual (M)** exposure, in **Uncompressed** or **Lossless Compressed RAW** (avoid lossy/high-efficiency compressed RAW modes, or convert them to `.DNG` via Adobe DNG Converter first).
2. **Lighting:** Illuminate the target evenly with diffuse light and zero specular glare on the swatches. Verify via histogram/zebras that the brightest white patch is well-exposed without clipping any RGB channel.
3. **Dual-Illuminant (Optional):** For superior color accuracy across mixed lighting, capture one frame under daylight/strobe (`D50`) and a second frame under tungsten/incandescent light (`StdA`, ~2850K).

---

## Usage

### 1. Launch the GUI
Open PowerShell in the folder containing `build-camera-dcp-gui.ps1` and run:

```text
.\build-camera-dcp-gui.ps1
```

*(If Windows blocks script execution, run `Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass` first.)*

### 2. Step-by-Step Workflow
1. **Select Input Target Shots:** Browse for your **Daylight RAW** file (and optional **Tungsten RAW** file). The tool will automatically detect the EXIF camera model and populate the profile base name.
2. **Verify Reference Target:** Confirm your target chart matches the dropdown selection (default: **SpyderCheckr 48**).
3. **Step 1 — Decode, Rotate & Crop:**
   * Click **Step 1: Decode, Rotate & Crop**.
   * `dcraw` decodes the RAW file using linear gamma (`-g 1 1`), raw sensor RGB (`-o 0`), and unity white balance (`-r 1 1 1 1`).
   * *Why does the preview look dark and green?* Un-white-balanced linear sensor data has roughly 2× more green photosites and no gamma curve—this is expected and required for accurate colorimetric math.
   * If background clutter surrounds your chart or the chart is rotated, adjust **Chart Rotation** or **Trim Edges (%)** and click **Re-Apply Rotate & Crop** (leave a ***small*** border around the chart's four corner registration dots).
4. **Step 2 — Measure Patches (`scanin`):**
   * Click **Step 2: Measure Patches (scanin)**.
   * **Mandatory Verification:** Inspect the diagnostic overlay in the right-hand preview pane. Confirm that yellow patch labels (e.g., `A1` through `H6` on SpyderCheckr 48) match the physical chart orientation and sit centered inside every swatch without touching black borders.
5. **Step 3 — Compile & Build `.DCP` (`dcamprof`):**
   * Choose whether to build the **ACR Tone Curve (`-t acr`)** profile, the **Neutral default curve** profile, or both.
   * Click **Step 3: Compile & Build .DCP (dcamprof)** to generate the `.dcp` files and copy them into Greycard's profiles folder.

---

## Using Your Profiles in Greycard

1. Open **Greycard RAW Editor** and load a RAW image from your profiled camera.
2. Select your new profile under **Camera Profile**.
   * **ACR Profile (`-t acr`):** Embeds Adobe's classic S-curve and curve-aware hue/saturation compensation.
   * **Neutral Profile (no `-t`):** Embeds DCamProf's gentler, lower-contrast neutral curve.
   * **Profile Tone Curve Toggle:** Turning **Profile tone curve** **ON** uses the curve embedded inside the `.dcp`; turning it **OFF** bypasses the embedded curve and uses Greycard's own default raw base curve while keeping your custom camera color matrix active.

---

## Troubleshooting

| Issue | Cause | Solution |
| :--- | :--- | :--- |
| `dcraw.exe` fails to decode a RAW file | Newer proprietary RAW format (e.g., `.CR3`, compressed `.RAF`/`.ARW`, Nikon HE-RAW) | Convert the target RAW file to `.DNG` using **Adobe DNG Converter** and load the `.DNG` into Step 1. |
| `scanin` places labels upside-down (`H6` over `A1`) | Chart orientation in frame is inverted | Change **Chart Rotation** (e.g., `180 degrees`), click **Re-Apply Rotate & Crop**, and re-run Step 2. |
| `scanin` fails to find the chart | Too much cluttered background or cropped corner dots | Adjust **Trim Edges (%)** so the chart fills most of the frame while keeping all four corner registration dots visible. |
| `.dcp` does not appear in Greycard | File placed in a subfolder or Greycard needs a refresh | Ensure `.dcp` files are placed directly in the root of `%APPDATA%\greycard\profiles` (no subfolders) and restart Greycard. |

---

## License & Maintenance

* **License:** Shared under [Creative Commons Attribution-NonCommercial 4.0 International (CC BY-NC 4.0)](LICENSE). You are free to use, share, and adapt this tool for personal, non-commercial use with attribution, but commercial use is not permitted.
* **As-Is / No Maintenance:** This project was built for personal photography workflows and is provided **as-is, without warranty or any commitment to ongoing maintenance, bug fixes, or feature updates**.
