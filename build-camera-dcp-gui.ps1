<#
.SYNOPSIS
    Universal Windows GUI Tool for Building Custom .DCP Camera Profiles
    for Any Camera (Nikon, Canon, Sony, Fujifilm, OM/Olympus, Panasonic, Leica, DNG, etc.)
    using dcraw, ArgyllCMS (scanin), and DCamProf, with lossless 16-bit rotation
    and cropping, visual stage verification, and optional Greycard installation.

.DESCRIPTION
    Run from PowerShell:
        .\build-camera-dcp-gui-v2.ps1
#>

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName PresentationCore

[System.Windows.Forms.Application]::EnableVisualStyles()

# --- Default Paths ---
$DefaultBaseDir = "C:\profiling"
$DefaultWorkDir = "C:\profiling\work"
$DefaultDcrawPath = "C:\profiling\dcraw-windows\dcraw.exe"
$DefaultScaninPath = "C:\profiling\Argyll_V3.5.0\bin\scanin.exe"
$DefaultRefDir = "C:\profiling\Argyll_V3.5.0\ref"
$DefaultDcamprofPath = "C:\profiling\dcamprof-1.0.6-win64\dcamprof.exe"
$DefaultGreycardDir = Join-Path $env:APPDATA "greycard\profiles"

# --- Helper: Auto-locate executables if folder names have version numbers ---
function Resolve-ToolPath {
    param([string]$Preferred, [string]$BaseSearch, [string]$ExeName)
    if (-not [string]::IsNullOrWhiteSpace($Preferred) -and (Test-Path $Preferred)) { return $Preferred }
    if (-not [string]::IsNullOrWhiteSpace($BaseSearch) -and (Test-Path $BaseSearch)) {
        $found = Get-ChildItem -Path $BaseSearch -Filter $ExeName -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($found) { return $found.FullName }
    }
    return $Preferred
}

$DefaultDcrawPath = Resolve-ToolPath $DefaultDcrawPath $DefaultBaseDir "dcraw*.exe"
$DefaultScaninPath = Resolve-ToolPath $DefaultScaninPath $DefaultBaseDir "scanin.exe"
$DefaultDcamprofPath = Resolve-ToolPath $DefaultDcamprofPath $DefaultBaseDir "dcamprof.exe"
if (-not (Test-Path $DefaultRefDir) -and (Test-Path $DefaultBaseDir)) {
    $foundCht = Get-ChildItem -Path $DefaultBaseDir -Filter "SpyderChecker.cht" -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($foundCht) { $DefaultRefDir = $foundCht.DirectoryName }
}

# --- Build Main Form (DPI-Safe & Properly Proportioned on Launch) ---
$form = New-Object System.Windows.Forms.Form
$form.Text = "Universal Camera DCP Profile Builder (SpyderCheckr / ColorChecker -> Greycard)"
$form.AutoScaleMode = [System.Windows.Forms.AutoScaleMode]::None
$form.ClientSize = New-Object System.Drawing.Size(1240, 880)
$form.MinimumSize = New-Object System.Drawing.Size(1120, 760)
$form.StartPosition = "CenterScreen"
$form.Font = New-Object System.Drawing.Font("Segoe UI", 9)

$split = New-Object System.Windows.Forms.SplitContainer
$split.Dock = "Fill"
$split.FixedPanel = "Panel1"
$form.Controls.Add($split)

# Set MinSizes and SplitterDistance only after form layout initializes (zero startup error)
$form.Add_Shown({
        $split.Panel1MinSize = 550
        $split.Panel2MinSize = 480
        $split.SplitterDistance = 565
    })

# ================= LEFT PANEL =================
$leftPanel = $split.Panel1
$leftPanel.AutoScroll = $true
$leftPanel.Padding = New-Object System.Windows.Forms.Padding(10)

$y = 10

function Add-SectionLabel($parent, $text, $yPos) {
    $lbl = New-Object System.Windows.Forms.Label
    $lbl.Text = $text
    $lbl.Font = New-Object System.Drawing.Font("Segoe UI", 9.5, [System.Drawing.FontStyle]::Bold)
    $lbl.ForeColor = [System.Drawing.Color]::FromArgb(25, 75, 140)
    $lbl.Location = New-Object System.Drawing.Point(10, $yPos)
    $lbl.AutoSize = $true
    $parent.Controls.Add($lbl)
    return ($yPos + 22)
}

function Add-FileRow($parent, $labelText, $defaultVal, $yPos, $isFolder = $false, $filter = "All files (*.*)|*.*", $onFileSelected = $null) {
    $lbl = New-Object System.Windows.Forms.Label
    $lbl.Text = $labelText
    $lbl.Location = New-Object System.Drawing.Point(10, ($yPos + 3))
    $lbl.Size = New-Object System.Drawing.Size(130, 20)
    $parent.Controls.Add($lbl)

    $txt = New-Object System.Windows.Forms.TextBox
    $txt.Text = $defaultVal
    $txt.Location = New-Object System.Drawing.Point(142, $yPos)
    $txt.Size = New-Object System.Drawing.Size(314, 23)
    $parent.Controls.Add($txt)

    $btn = New-Object System.Windows.Forms.Button
    $btn.Text = "Browse..."
    $btn.Location = New-Object System.Drawing.Point(462, ($yPos - 1))
    $btn.Size = New-Object System.Drawing.Size(70, 25)
    $btn.Add_Click({
            $currentVal = $txt.Text.Trim()
            if ($isFolder) {
                $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
                if (-not [string]::IsNullOrWhiteSpace($currentVal) -and (Test-Path $currentVal)) {
                    $dlg.SelectedPath = $currentVal
                }
                if ($dlg.ShowDialog() -eq "OK") { $txt.Text = $dlg.SelectedPath }
            }
            else {
                $dlg = New-Object System.Windows.Forms.OpenFileDialog
                $dlg.Filter = $filter
                if (-not [string]::IsNullOrWhiteSpace($currentVal) -and (Test-Path $currentVal)) {
                    $dlg.InitialDirectory = Split-Path $currentVal
                }
                elseif (Test-Path $DefaultWorkDir) {
                    $dlg.InitialDirectory = $DefaultWorkDir
                }
                if ($dlg.ShowDialog() -eq "OK") {
                    $txt.Text = $dlg.FileName
                    if ($onFileSelected) { & $onFileSelected $dlg.FileName }
                }
            }
        }.GetNewClosure())
    $parent.Controls.Add($btn)

    return @{ TextBox = $txt; NextY = ($yPos + 28) }
}

# Raw file filter supporting major camera brands + DNG
$RawFilter = "Camera RAW & DNG (*.NEF;*.NRW;*.CR2;*.CR3;*.ARW;*.SRF;*.SR2;*.RAF;*.ORF;*.RW2;*.PEF;*.DNG;*.RWL;*.3FR;*.IIQ)|*.NEF;*.NRW;*.CR2;*.CR3;*.ARW;*.SRF;*.SR2;*.RAF;*.ORF;*.RW2;*.PEF;*.DNG;*.RWL;*.3FR;*.IIQ|All files (*.*)|*.*"

# Section 1: Input RAW Files
$y = Add-SectionLabel $leftPanel "1. Input Target Shots (Any Camera RAW or DNG)" $y

# Forward-declare textboxes so auto-detect callback can populate Camera Model & Base Name
$txtCameraModel = $null
$txtBaseName = $null
$cmbChartTarget = $null

$onDaylightChosen = {
    param($filePath)
    if ($script:AutoDetectCameraModel) {
        & $script:AutoDetectCameraModel $filePath
    }
}

$rDay = Add-FileRow $leftPanel "Daylight RAW (Req):" "" $y $false $RawFilter $onDaylightChosen
$txtDaylight = $rDay.TextBox; $y = $rDay.NextY

$rTun = Add-FileRow $leftPanel "Tungsten RAW (Opt):" "" $y $false $RawFilter $null
$txtTungsten = $rTun.TextBox; $y = $rTun.NextY

# Section 2: Camera Identity & Target Chart
$y += 2
$y = Add-SectionLabel $leftPanel "2. Camera Identity & Color Target" $y

$lblCam = New-Object System.Windows.Forms.Label
$lblCam.Text = "EXIF Camera Model:"
$lblCam.Location = New-Object System.Drawing.Point(10, ($y + 3))
$lblCam.Size = New-Object System.Drawing.Size(130, 20)
$leftPanel.Controls.Add($lblCam)

$txtCameraModel = New-Object System.Windows.Forms.TextBox
$txtCameraModel.Text = "NIKON Z 6"
$txtCameraModel.Location = New-Object System.Drawing.Point(142, $y)
$txtCameraModel.Size = New-Object System.Drawing.Size(314, 23)
$leftPanel.Controls.Add($txtCameraModel)

$btnDetectCam = New-Object System.Windows.Forms.Button
$btnDetectCam.Text = "Detect"
$btnDetectCam.Location = New-Object System.Drawing.Point(462, ($y - 1))
$btnDetectCam.Size = New-Object System.Drawing.Size(70, 25)
$leftPanel.Controls.Add($btnDetectCam)
$y += 28

$lblChart = New-Object System.Windows.Forms.Label
$lblChart.Text = "Reference Target:"
$lblChart.Location = New-Object System.Drawing.Point(10, ($y + 3))
$lblChart.Size = New-Object System.Drawing.Size(130, 20)
$leftPanel.Controls.Add($lblChart)

$cmbChartTarget = New-Object System.Windows.Forms.ComboBox
$cmbChartTarget.DropDownStyle = "DropDownList"
$cmbChartTarget.Location = New-Object System.Drawing.Point(142, $y)
$cmbChartTarget.Size = New-Object System.Drawing.Size(390, 24)
[void]$cmbChartTarget.Items.Add("SpyderCheckr 48 (SpyderChecker.cht / .cie)")
[void]$cmbChartTarget.Items.Add("SpyderCheckr 24 (SpyderChecker24.cht / .cie)")
[void]$cmbChartTarget.Items.Add("X-Rite / Calibrite ColorChecker 24 (ColorChecker.cht / .cie)")
[void]$cmbChartTarget.Items.Add("X-Rite ColorChecker Passport (ColorCheckerPassport.cht / .cie)")
$cmbChartTarget.SelectedIndex = 0
$leftPanel.Controls.Add($cmbChartTarget)
$y += 28

# Section 3: Tool & Output Paths
$y += 2
$y = Add-SectionLabel $leftPanel "3. Tool Executables & Greycard Folder" $y

$rWork = Add-FileRow $leftPanel "Work Directory:" $DefaultWorkDir $y $true
$txtWork = $rWork.TextBox; $y = $rWork.NextY

$rDcraw = Add-FileRow $leftPanel "dcraw.exe:" $DefaultDcrawPath $y $false "Executables (*.exe)|*.exe"
$txtDcraw = $rDcraw.TextBox; $y = $rDcraw.NextY

$rScanin = Add-FileRow $leftPanel "scanin.exe:" $DefaultScaninPath $y $false "Executables (*.exe)|*.exe"
$txtScanin = $rScanin.TextBox; $y = $rScanin.NextY

$rRef = Add-FileRow $leftPanel "Argyll ref folder:" $DefaultRefDir $y $true
$txtRef = $rRef.TextBox; $y = $rRef.NextY

$rDcam = Add-FileRow $leftPanel "dcamprof.exe:" $DefaultDcamprofPath $y $false "Executables (*.exe)|*.exe"
$txtDcamprof = $rDcam.TextBox; $y = $rDcam.NextY

$rGrey = Add-FileRow $leftPanel "Greycard Profiles:" $DefaultGreycardDir $y $true
$txtGreycard = $rGrey.TextBox; $y = $rGrey.NextY

# Section 4: Lossless 16-bit Rotate & Crop
$y += 2
$y = Add-SectionLabel $leftPanel "4. Lossless 16-Bit Rotate & Crop (Applied After Rotation)" $y

$lblRot = New-Object System.Windows.Forms.Label
$lblRot.Text = "Chart Rotation:"
$lblRot.Location = New-Object System.Drawing.Point(10, ($y + 3))
$lblRot.Size = New-Object System.Drawing.Size(130, 20)
$leftPanel.Controls.Add($lblRot)

$cmbRotation = New-Object System.Windows.Forms.ComboBox
$cmbRotation.DropDownStyle = "DropDownList"
$cmbRotation.Location = New-Object System.Drawing.Point(142, $y)
$cmbRotation.Size = New-Object System.Drawing.Size(390, 24)
[void]$cmbRotation.Items.Add("180 degrees (Fixes upside-down A1/H6 scanin lock)")
[void]$cmbRotation.Items.Add("0 degrees (No rotation)")
[void]$cmbRotation.Items.Add("90 degrees clockwise")
[void]$cmbRotation.Items.Add("270 degrees clockwise (90 CCW)")
$cmbRotation.SelectedIndex = 0
$leftPanel.Controls.Add($cmbRotation)
$y += 28

function Add-CropSpinner($parent, $label, $xPos, $yPos) {
    $lbl = New-Object System.Windows.Forms.Label
    $lbl.Text = $label
    $lbl.Location = New-Object System.Drawing.Point($xPos, ($yPos + 3))
    $lbl.Size = New-Object System.Drawing.Size(50, 20)
    $parent.Controls.Add($lbl)

    $num = New-Object System.Windows.Forms.NumericUpDown
    $num.Minimum = 0
    $num.Maximum = 45
    $num.Value = 0
    $num.Increment = 1
    $num.Location = New-Object System.Drawing.Point(($xPos + 52), $yPos)
    $num.Size = New-Object System.Drawing.Size(52, 23)
    $parent.Controls.Add($num)
    return $num
}

$lblCrop = New-Object System.Windows.Forms.Label
$lblCrop.Text = "Trim Edges (%):"
$lblCrop.Location = New-Object System.Drawing.Point(10, ($y + 3))
$lblCrop.Size = New-Object System.Drawing.Size(130, 20)
$leftPanel.Controls.Add($lblCrop)

$numCropLeft = Add-CropSpinner $leftPanel "Left:"   142 $y
$numCropRight = Add-CropSpinner $leftPanel "Right:"  256 $y
$y += 27
$numCropTop = Add-CropSpinner $leftPanel "Top:"    142 $y
$numCropBottom = Add-CropSpinner $leftPanel "Bottom:" 256 $y

$btnApplyCrop = New-Object System.Windows.Forms.Button
$btnApplyCrop.Text = "Re-Apply Rotate && Crop"
$btnApplyCrop.Location = New-Object System.Drawing.Point(374, ($y - 27))
$btnApplyCrop.Size = New-Object System.Drawing.Size(158, 50)
$btnApplyCrop.BackColor = [System.Drawing.Color]::FromArgb(245, 245, 225)
$leftPanel.Controls.Add($btnApplyCrop)
$y += 30

# Section 5: Tone Curve & Output Options
$y += 2
$y = Add-SectionLabel $leftPanel "5. Profile Name & Tone Curve Options" $y

$lblBase = New-Object System.Windows.Forms.Label
$lblBase.Text = "Profile Base Name:"
$lblBase.Location = New-Object System.Drawing.Point(10, ($y + 3))
$lblBase.Size = New-Object System.Drawing.Size(130, 20)
$leftPanel.Controls.Add($lblBase)

$txtBaseName = New-Object System.Windows.Forms.TextBox
$txtBaseName.Text = "NIKON_Z_6_SpyderCheckr48"
$txtBaseName.Location = New-Object System.Drawing.Point(142, $y)
$txtBaseName.Size = New-Object System.Drawing.Size(390, 23)
$leftPanel.Controls.Add($txtBaseName)
$y += 28

$chkBuildAcr = New-Object System.Windows.Forms.CheckBox
$chkBuildAcr.Text = "Build ACR Tone Curve profile (-t acr)"
$chkBuildAcr.Checked = $true
$chkBuildAcr.Location = New-Object System.Drawing.Point(142, $y)
$chkBuildAcr.AutoSize = $true
$leftPanel.Controls.Add($chkBuildAcr)
$y += 22

$chkBuildNeutral = New-Object System.Windows.Forms.CheckBox
$chkBuildNeutral.Text = "Build Neutral default curve profile (no -t flag)"
$chkBuildNeutral.Checked = $true
$chkBuildNeutral.Location = New-Object System.Drawing.Point(142, $y)
$chkBuildNeutral.AutoSize = $true
$leftPanel.Controls.Add($chkBuildNeutral)
$y += 22

$chkCopyGreycard = New-Object System.Windows.Forms.CheckBox
$chkCopyGreycard.Text = "Copy compiled .DCP file(s) to Greycard Profiles folder"
$chkCopyGreycard.Checked = $true
$chkCopyGreycard.Location = New-Object System.Drawing.Point(142, $y)
$chkCopyGreycard.AutoSize = $true
$leftPanel.Controls.Add($chkCopyGreycard)
$y += 22

$chkCleanTemp = New-Object System.Windows.Forms.CheckBox
$chkCleanTemp.Text = "Clean up temporary .tiff / .ti3 / .json files after build"
$chkCleanTemp.Checked = $false
$chkCleanTemp.Location = New-Object System.Drawing.Point(142, $y)
$chkCleanTemp.AutoSize = $true
$leftPanel.Controls.Add($chkCleanTemp)
$y += 28

# Section 6: Step-by-Step Action Buttons
$y = Add-SectionLabel $leftPanel "6. Step-by-Step Execution (Verify Each Stage on Right)" $y

$btnStep1 = New-Object System.Windows.Forms.Button
$btnStep1.Text = "Step 1: Decode, Rotate && Crop"
$btnStep1.Location = New-Object System.Drawing.Point(10, $y)
$btnStep1.Size = New-Object System.Drawing.Size(256, 32)
$btnStep1.BackColor = [System.Drawing.Color]::FromArgb(230, 240, 255)
$leftPanel.Controls.Add($btnStep1)

$btnStep2 = New-Object System.Windows.Forms.Button
$btnStep2.Text = "Step 2: Measure Patches (scanin)"
$btnStep2.Location = New-Object System.Drawing.Point(276, $y)
$btnStep2.Size = New-Object System.Drawing.Size(256, 32)
$btnStep2.BackColor = [System.Drawing.Color]::FromArgb(230, 240, 255)
$leftPanel.Controls.Add($btnStep2)
$y += 38

$btnStep3 = New-Object System.Windows.Forms.Button
$btnStep3.Text = "Step 3: Compile && Build .DCP (dcamprof)"
$btnStep3.Location = New-Object System.Drawing.Point(10, $y)
$btnStep3.Size = New-Object System.Drawing.Size(522, 36)
$btnStep3.Font = New-Object System.Drawing.Font("Segoe UI", 9.5, [System.Drawing.FontStyle]::Bold)
$btnStep3.BackColor = [System.Drawing.Color]::FromArgb(210, 240, 220)
$leftPanel.Controls.Add($btnStep3)
$y += 42

# Console Log Box
$lblLog = New-Object System.Windows.Forms.Label
$lblLog.Text = "Execution Log (Live Output):"
$lblLog.Location = New-Object System.Drawing.Point(10, $y)
$lblLog.AutoSize = $true
$leftPanel.Controls.Add($lblLog)
$y += 18

$txtLog = New-Object System.Windows.Forms.TextBox
$txtLog.Multiline = $true
$txtLog.ScrollBars = "Vertical"
$txtLog.ReadOnly = $true
$txtLog.BackColor = [System.Drawing.Color]::FromArgb(24, 24, 28)
$txtLog.ForeColor = [System.Drawing.Color]::FromArgb(220, 230, 220)
$txtLog.Font = New-Object System.Drawing.Font("Consolas", 8.5)
$txtLog.Location = New-Object System.Drawing.Point(10, $y)
$txtLog.Size = New-Object System.Drawing.Size(522, 130)
$leftPanel.Controls.Add($txtLog)

# ================= RIGHT PANEL (VISUAL VERIFICATION) =================
$rightPanel = $split.Panel2
$rightPanel.Padding = New-Object System.Windows.Forms.Padding(10)

$lblStageTitle = New-Object System.Windows.Forms.Label
$lblStageTitle.Text = "Stage Visual Preview: Ready"
$lblStageTitle.Font = New-Object System.Drawing.Font("Segoe UI", 11, [System.Drawing.FontStyle]::Bold)
$lblStageTitle.Dock = "Top"
$lblStageTitle.Height = 28
$rightPanel.Controls.Add($lblStageTitle)

$lblStageHint = New-Object System.Windows.Forms.Label
$lblStageHint.Text = "Select your Daylight RAW file (auto-detects Camera Model), run Step 1, trim edges if needed, verify yellow patch alignment in Step 2, then compile in Step 3."
$lblStageHint.ForeColor = [System.Drawing.Color]::FromArgb(60, 60, 60)
$lblStageHint.Dock = "Top"
$lblStageHint.Height = 40
$rightPanel.Controls.Add($lblStageHint)

$previewBar = New-Object System.Windows.Forms.Panel
$previewBar.Dock = "Bottom"
$previewBar.Height = 38
$rightPanel.Controls.Add($previewBar)

$btnViewDayTiff = New-Object System.Windows.Forms.Button
$btnViewDayTiff.Text = "Daylight TIFF"
$btnViewDayTiff.Location = New-Object System.Drawing.Point(0, 5)
$btnViewDayTiff.Size = New-Object System.Drawing.Size(110, 28)
$previewBar.Controls.Add($btnViewDayTiff)

$btnViewDayDiag = New-Object System.Windows.Forms.Button
$btnViewDayDiag.Text = "Daylight Diag"
$btnViewDayDiag.Location = New-Object System.Drawing.Point(116, 5)
$btnViewDayDiag.Size = New-Object System.Drawing.Size(110, 28)
$previewBar.Controls.Add($btnViewDayDiag)

$btnViewTunTiff = New-Object System.Windows.Forms.Button
$btnViewTunTiff.Text = "Tungsten TIFF"
$btnViewTunTiff.Location = New-Object System.Drawing.Point(232, 5)
$btnViewTunTiff.Size = New-Object System.Drawing.Size(110, 28)
$previewBar.Controls.Add($btnViewTunTiff)

$btnViewTunDiag = New-Object System.Windows.Forms.Button
$btnViewTunDiag.Text = "Tungsten Diag"
$btnViewTunDiag.Location = New-Object System.Drawing.Point(348, 5)
$btnViewTunDiag.Size = New-Object System.Drawing.Size(110, 28)
$previewBar.Controls.Add($btnViewTunDiag)

$btnOpenExternal = New-Object System.Windows.Forms.Button
$btnOpenExternal.Text = "Open Full Size"
$btnOpenExternal.Location = New-Object System.Drawing.Point(468, 5)
$btnOpenExternal.Size = New-Object System.Drawing.Size(110, 28)
$previewBar.Controls.Add($btnOpenExternal)

$picFrame = New-Object System.Windows.Forms.Panel
$picFrame.Dock = "Fill"
$picFrame.BackColor = [System.Drawing.Color]::FromArgb(30, 30, 34)
$picFrame.BorderStyle = "FixedSingle"
$rightPanel.Controls.Add($picFrame)
$picFrame.BringToFront()

$picBox = New-Object System.Windows.Forms.PictureBox
$picBox.Dock = "Fill"
$picBox.SizeMode = "Zoom"
$picFrame.Controls.Add($picBox)

$script:CurrentPreviewPath = ""

# --- Helper Functions ---
function Write-Log($msg) {
    $stamp = (Get-Date).ToString("HH:mm:ss")
    $txtLog.AppendText("[$stamp] $msg`r`n")
    $txtLog.SelectionStart = $txtLog.Text.Length
    $txtLog.ScrollToCaret()
    [System.Windows.Forms.Application]::DoEvents()
}

function Get-ChartFiles {
    switch ($cmbChartTarget.SelectedIndex) {
        0 { return @{ Cht = "SpyderChecker.cht"; Cie = "SpyderChecker.cie"; Short = "SpyderCheckr48" } }
        1 { return @{ Cht = "SpyderChecker24.cht"; Cie = "SpyderChecker24.cie"; Short = "SpyderCheckr24" } }
        2 { return @{ Cht = "ColorChecker.cht"; Cie = "ColorChecker.cie"; Short = "ColorChecker24" } }
        3 { return @{ Cht = "ColorCheckerPassport.cht"; Cie = "ColorCheckerPassport.cie"; Short = "ColorCheckerPassport" } }
        default { return @{ Cht = "SpyderChecker.cht"; Cie = "SpyderChecker.cie"; Short = "SpyderCheckr48" } }
    }
}

function Update-DefaultBaseName($camModel) {
    $cleanCam = ($camModel.Trim() -replace '[^A-Za-z0-9\-]+', '_') -replace '^_+|_+$', ''
    if (-not $cleanCam) { $cleanCam = "Camera" }
    $chart = Get-ChartFiles
    $txtBaseName.Text = "${cleanCam}_$($chart.Short)"
}

# Auto-detect EXIF Camera Model using dcraw -i -v
$script:AutoDetectCameraModel = {
    param($rawPath)
    $dcraw = $txtDcraw.Text.Trim()
    if ([string]::IsNullOrWhiteSpace($rawPath) -or -not (Test-Path $rawPath)) { return }
    if ([string]::IsNullOrWhiteSpace($dcraw) -or -not (Test-Path $dcraw)) {
        Write-Log "Cannot auto-detect camera model: dcraw.exe not found."
        return
    }
    try {
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = $dcraw
        $psi.Arguments = "-i -v `"$rawPath`""
        $psi.UseShellExecute = $false
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $psi.CreateNoWindow = $true
        $p = [System.Diagnostics.Process]::Start($psi)
        $out = $p.StandardOutput.ReadToEnd() + "`n" + $p.StandardError.ReadToEnd()
        $p.WaitForExit()

        if ($out -match '(?m)^Camera:\s*(.+)$') {
            $detected = $Matches[1].Trim()
            $txtCameraModel.Text = $detected
            Update-DefaultBaseName $detected
            Write-Log "Auto-detected EXIF Camera Model: '$detected' -> Base Name: '$($txtBaseName.Text)'"
        }
        else {
            Write-Log "Could not parse 'Camera:' line from dcraw -i -v. You can enter EXIF Camera Model manually."
        }
    }
    catch {
        Write-Log "Camera detection error: $_"
    }
}

$btnDetectCam.Add_Click({
        $dayRaw = $txtDaylight.Text.Trim()
        if ([string]::IsNullOrWhiteSpace($dayRaw) -or -not (Test-Path $dayRaw)) {
            [System.Windows.Forms.MessageBox]::Show("Select a valid Daylight RAW file first so its EXIF Camera Model can be read.", "No RAW Selected")
            return
        }
        & $script:AutoDetectCameraModel $dayRaw
    })

$cmbChartTarget.Add_SelectedIndexChanged({
        Update-DefaultBaseName $txtCameraModel.Text
    })

function Show-ImagePreview($imagePath, $titleText, $hintText) {
    if ([string]::IsNullOrWhiteSpace($imagePath) -or -not (Test-Path $imagePath)) {
        Write-Log "Preview image not found: $imagePath"
        return
    }
    try {
        if ($picBox.Image) {
            $old = $picBox.Image
            $picBox.Image = $null
            $old.Dispose()
        }
        $stream = [System.IO.File]::OpenRead($imagePath)
        $decoder = [System.Windows.Media.Imaging.BitmapDecoder]::Create(
            $stream,
            [System.Windows.Media.Imaging.BitmapCreateOptions]::PreservePixelFormat,
            [System.Windows.Media.Imaging.BitmapCacheOption]::OnLoad
        )
        $frame = $decoder.Frames[0]
        $converted = New-Object System.Windows.Media.Imaging.FormatConvertedBitmap($frame, [System.Windows.Media.PixelFormats]::Bgr24, $null, 0)
        $encoder = New-Object System.Windows.Media.Imaging.PngBitmapEncoder
        $encoder.Frames.Add([System.Windows.Media.Imaging.BitmapFrame]::Create($converted))
        $memStream = New-Object System.IO.MemoryStream
        $encoder.Save($memStream)
        $stream.Dispose()

        $memStream.Position = 0
        $bmp = New-Object System.Drawing.Bitmap($memStream)
        $picBox.Image = $bmp
        $script:CurrentPreviewPath = $imagePath
        $lblStageTitle.Text = $titleText
        $lblStageHint.Text = $hintText
    }
    catch {
        Write-Log "Could not render preview for $imagePath : $_"
    }
}

function Transform-TiffLossless($inPath, $outPath, $angle, $leftPct, $rightPct, $topPct, $bottomPct) {
    $inStream = [System.IO.File]::OpenRead($inPath)
    try {
        $dec = New-Object System.Windows.Media.Imaging.TiffBitmapDecoder($inStream, "PreservePixelFormat", "OnLoad")
        [System.Windows.Media.Imaging.BitmapSource]$src = $dec.Frames[0]

        if ($angle -ne 0) {
            $src = New-Object System.Windows.Media.Imaging.TransformedBitmap($src, (New-Object System.Windows.Media.RotateTransform($angle)))
        }

        $w = $src.PixelWidth
        $h = $src.PixelHeight

        $x = [int][Math]::Round($w * ($leftPct / 100.0))
        $y = [int][Math]::Round($h * ($topPct / 100.0))
        $cw = [int][Math]::Round($w * ((100.0 - $leftPct - $rightPct) / 100.0))
        $ch = [int][Math]::Round($h * ((100.0 - $topPct - $bottomPct) / 100.0))

        if ($cw -lt 200 -or $ch -lt 200) {
            throw "Crop percentages leave too small an image (${cw}x${ch} px). Reduce trim percentages."
        }

        if ($x -gt 0 -or $y -gt 0 -or $cw -lt $w -or $ch -lt $h) {
            $rect = New-Object System.Windows.Int32Rect($x, $y, $cw, $ch)
            $src = New-Object System.Windows.Media.Imaging.CroppedBitmap($src, $rect)
        }

        $enc = New-Object System.Windows.Media.Imaging.TiffBitmapEncoder
        $enc.Compression = [System.Windows.Media.Imaging.TiffCompressOption]::None
        $enc.Frames.Add([System.Windows.Media.Imaging.BitmapFrame]::Create($src))

        $outStream = [System.IO.File]::Create($outPath)
        try {
            $enc.Save($outStream)
        }
        finally {
            $outStream.Dispose()
        }

        $sizeMB = [Math]::Round((Get-Item $outPath).Length / 1MB, 1)
        Write-Log "Saved lossless 16-bit TIFF: $(Split-Path $outPath -Leaf) (${cw}x${ch} px, $sizeMB MB, format: $($src.Format))"
    }
    finally {
        $inStream.Dispose()
    }
}

function Get-SelectedAngle {
    switch ($cmbRotation.SelectedIndex) {
        0 { return 180 }
        1 { return 0 }
        2 { return 90 }
        3 { return 270 }
        default { return 180 }
    }
}

function Invoke-ExternalTool($exe, $argList, $workDir) {
    Write-Log "Running: `"$exe`" $($argList -join ' ')"
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $exe
    $psi.Arguments = ($argList -join ' ')
    $psi.WorkingDirectory = $workDir
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true

    $proc = New-Object System.Diagnostics.Process
    $proc.StartInfo = $psi
    [void]$proc.Start()

    $outTask = $proc.StandardOutput.ReadToEndAsync()
    $errTask = $proc.StandardError.ReadToEndAsync()

    while (-not $proc.WaitForExit(100)) {
        [System.Windows.Forms.Application]::DoEvents()
    }
    while (-not ($outTask.IsCompleted -and $errTask.IsCompleted)) {
        [System.Windows.Forms.Application]::DoEvents()
        Start-Sleep -Milliseconds 25
    }

    $stdout = $outTask.Result
    $stderr = $errTask.Result

    if ($stdout -and $stdout.Trim()) { Write-Log $stdout.Trim() }
    if ($stderr -and $stderr.Trim()) { Write-Log $stderr.Trim() }
    return $proc.ExitCode
}

function Set-ButtonsEnabled([bool]$state) {
    $btnStep1.Enabled = $state
    $btnApplyCrop.Enabled = $state
    $btnStep2.Enabled = $state
    $btnStep3.Enabled = $state
    $btnDetectCam.Enabled = $state
    [System.Windows.Forms.Application]::DoEvents()
}

function Run-TransformStage($work) {
    $angle = Get-SelectedAngle
    $l = [double]$numCropLeft.Value
    $r = [double]$numCropRight.Value
    $t = [double]$numCropTop.Value
    $b = [double]$numCropBottom.Value

    $rawDayTiff = Join-Path $work "daylight_src.tiff"
    $readyDayTiff = Join-Path $work "daylight_ready.tiff"
    if (-not (Test-Path $rawDayTiff)) {
        throw "daylight_src.tiff not found in $work. Run Step 1 first."
    }

    Write-Log "Transforming daylight_src.tiff (Rotate: $angle deg | Trim L:$l% R:$r% T:$t% B:$b%)..."
    Transform-TiffLossless $rawDayTiff $readyDayTiff $angle $l $r $t $b

    $rawTunTiff = Join-Path $work "tungsten_src.tiff"
    if (Test-Path $rawTunTiff) {
        $readyTunTiff = Join-Path $work "tungsten_ready.tiff"
        Write-Log "Transforming tungsten_src.tiff (Rotate: $angle deg | Trim L:$l% R:$r% T:$t% B:$b%)..."
        Transform-TiffLossless $rawTunTiff $readyTunTiff $angle $l $r $t $b
    }

    Show-ImagePreview $readyDayTiff "Stage 1 Output: Lossless 16-Bit TIFF ($angle deg, Cropped)" "16-bit linear pixel values preserved! Leave a small margin outside the 4 corner registration dots, then click Step 2."
}

# --- Preview Button Events ---
$btnViewDayTiff.Add_Click({
        $p = Join-Path $txtWork.Text "daylight_ready.tiff"
        Show-ImagePreview $p "Preview: Daylight Linear TIFF (Rotated & Cropped)" "Dark/green appearance is normal for un-white-balanced linear raw data."
    })
$btnViewDayDiag.Add_Click({
        $p = Join-Path $txtWork.Text "daylight_diag.tif"
        Show-ImagePreview $p "Preview: Daylight scanin Diagnostic" "VERIFY: Yellow patch labels must match physical target orientation and sit centered inside every patch."
    })
$btnViewTunTiff.Add_Click({
        $p = Join-Path $txtWork.Text "tungsten_ready.tiff"
        Show-ImagePreview $p "Preview: Tungsten Linear TIFF (Rotated & Cropped)" "Dark/green appearance is normal for un-white-balanced linear raw data."
    })
$btnViewTunDiag.Add_Click({
        $p = Join-Path $txtWork.Text "tungsten_diag.tif"
        Show-ImagePreview $p "Preview: Tungsten scanin Diagnostic" "VERIFY: Yellow patch labels must match physical target orientation."
    })
$btnOpenExternal.Add_Click({
        if (-not [string]::IsNullOrWhiteSpace($script:CurrentPreviewPath) -and (Test-Path $script:CurrentPreviewPath)) {
            Start-Process $script:CurrentPreviewPath
        }
    })

# ================= STEP 1: DCRAW DECODE, ROTATE & CROP =================
$btnStep1.Add_Click({
        $work = $txtWork.Text.Trim()
        $dcraw = $txtDcraw.Text.Trim()
        $dayRaw = $txtDaylight.Text.Trim()
        $tunRaw = $txtTungsten.Text.Trim()

        if ([string]::IsNullOrWhiteSpace($dcraw) -or -not (Test-Path $dcraw)) { [System.Windows.Forms.MessageBox]::Show("dcraw.exe not found at:`n$dcraw", "Missing Tool"); return }
        if ([string]::IsNullOrWhiteSpace($dayRaw) -or -not (Test-Path $dayRaw)) { [System.Windows.Forms.MessageBox]::Show("Daylight RAW file not found at:`n$dayRaw", "Missing Input"); return }
        if (-not (Test-Path $work)) { New-Item -ItemType Directory -Path $work -Force | Out-Null }

        Set-ButtonsEnabled $false
        try {
            # Clean stale source TIFFs from previous camera runs so old tungsten/daylight files never mix
            Remove-Item (Join-Path $work "daylight_src.*"), (Join-Path $work "tungsten_src.*"), (Join-Path $work "daylight_ready.*"), (Join-Path $work "tungsten_ready.*") -Force -ErrorAction SilentlyContinue

            Write-Log "=== STEP 1: Decoding RAW to 16-bit linear TIFF ==="
            $localDayRaw = Join-Path $work "daylight_src$([System.IO.Path]::GetExtension($dayRaw))"
            Copy-Item $dayRaw $localDayRaw -Force

            $code = Invoke-ExternalTool $dcraw @("-v", "-r", "1", "1", "1", "1", "-o", "0", "-H", "0", "-T", "-6", "-W", "-g", "1", "1", "`"$localDayRaw`"") $work
            if ($code -ne 0) {
                throw "dcraw failed on daylight image (exit code $code). Note: If this is a newer camera format (e.g. CR3, compressed RAF/ARW, or Nikon HE-RAW), convert the RAW to DNG via Adobe DNG Converter first and select the .DNG here."
            }

            if (-not [string]::IsNullOrWhiteSpace($tunRaw) -and (Test-Path $tunRaw)) {
                $localTunRaw = Join-Path $work "tungsten_src$([System.IO.Path]::GetExtension($tunRaw))"
                Copy-Item $tunRaw $localTunRaw -Force
                $code2 = Invoke-ExternalTool $dcraw @("-v", "-r", "1", "1", "1", "1", "-o", "0", "-H", "0", "-T", "-6", "-W", "-g", "1", "1", "`"$localTunRaw`"") $work
                if ($code2 -ne 0) { throw "dcraw failed on tungsten image (exit code $code2)." }
            }

            Run-TransformStage $work
            Write-Log "Step 1 complete. Adjust Trim Edges (%) + click 'Re-Apply Rotate & Crop' if needed, or click Step 2."
        }
        catch {
            Write-Log "ERROR in Step 1: $_"
            [System.Windows.Forms.MessageBox]::Show("$_", "Step 1 Error")
        }
        finally {
            Set-ButtonsEnabled $true
        }
    })

# ================= RE-APPLY ROTATE & CROP ONLY (FAST) =================
$btnApplyCrop.Add_Click({
        $work = $txtWork.Text.Trim()
        Set-ButtonsEnabled $false
        try {
            Run-TransformStage $work
        }
        catch {
            Write-Log "ERROR re-applying rotate/crop: $_"
            [System.Windows.Forms.MessageBox]::Show("$_", "Rotate & Crop Error")
        }
        finally {
            Set-ButtonsEnabled $true
        }
    })

# ================= STEP 2: ARGYLL SCANIN =================
$btnStep2.Add_Click({
        $work = $txtWork.Text.Trim()
        $scanin = $txtScanin.Text.Trim()
        $refDir = $txtRef.Text.Trim()
        $chart = Get-ChartFiles
        $cht = Join-Path $refDir $chart.Cht
        $cie = Join-Path $refDir $chart.Cie
        $readyDayTiff = Join-Path $work "daylight_ready.tiff"

        if ([string]::IsNullOrWhiteSpace($scanin) -or -not (Test-Path $scanin)) { [System.Windows.Forms.MessageBox]::Show("scanin.exe not found at:`n$scanin", "Missing Tool"); return }
        if (-not (Test-Path $cht) -or -not (Test-Path $cie)) { [System.Windows.Forms.MessageBox]::Show("$($chart.Cht) / $($chart.Cie) not found in:`n$refDir", "Missing Reference"); return }
        if (-not (Test-Path $readyDayTiff)) { [System.Windows.Forms.MessageBox]::Show("Run Step 1 first to generate daylight_ready.tiff.", "Missing TIFF"); return }

        Set-ButtonsEnabled $false
        try {
            Write-Log "=== STEP 2: Measuring patches with ArgyllCMS scanin ($($chart.Short)) ==="
            $dayDiag = Join-Path $work "daylight_diag.tif"
            $code = Invoke-ExternalTool $scanin @("-v", "-p", "-dipn", "-G", "1.0", "`"$readyDayTiff`"", "`"$cht`"", "`"$cie`"", "`"$dayDiag`"") $work
            if ($code -ne 0) { throw "scanin failed on daylight_ready.tiff (exit code $code)." }

            $readyTunTiff = Join-Path $work "tungsten_ready.tiff"
            if (Test-Path $readyTunTiff) {
                $tunDiag = Join-Path $work "tungsten_diag.tif"
                $code2 = Invoke-ExternalTool $scanin @("-v", "-p", "-dipn", "-G", "1.0", "`"$readyTunTiff`"", "`"$cht`"", "`"$cie`"", "`"$tunDiag`"") $work
                if ($code2 -ne 0) { throw "scanin failed on tungsten_ready.tiff (exit code $code2)." }
            }

            Write-Log "Step 2 complete. VERIFY yellow patch boxes in the preview before clicking Step 3!"
            Show-ImagePreview $dayDiag "Stage 2 Output: Daylight Patch Diagnostic ($($chart.Short))" "CHECK CAREFULLY: Yellow patch labels must match physical target orientation and sit centered inside every swatch."
        }
        catch {
            Write-Log "ERROR in Step 2: $_"
            [System.Windows.Forms.MessageBox]::Show("$_", "Step 2 Error")
        }
        finally {
            Set-ButtonsEnabled $true
        }
    })

# ================= STEP 3: DCAMPROF COMPILE & INSTALL =================
$btnStep3.Add_Click({
        $work = $txtWork.Text.Trim()
        $dcamprof = $txtDcamprof.Text.Trim()
        $greycardDir = $txtGreycard.Text.Trim()
        $camModel = $txtCameraModel.Text.Trim()
        $baseName = $txtBaseName.Text.Trim()
        $chart = Get-ChartFiles
        $dayTi3 = Join-Path $work "daylight_ready.ti3"
        $tunTi3 = Join-Path $work "tungsten_ready.ti3"

        if ([string]::IsNullOrWhiteSpace($dcamprof) -or -not (Test-Path $dcamprof)) { [System.Windows.Forms.MessageBox]::Show("dcamprof.exe not found at:`n$dcamprof", "Missing Tool"); return }
        if (-not (Test-Path $dayTi3)) { [System.Windows.Forms.MessageBox]::Show("Run Step 2 first to generate daylight_ready.ti3.", "Missing .ti3"); return }
        if (-not $camModel) { [System.Windows.Forms.MessageBox]::Show("Enter the EXIF Camera Model (e.g. NIKON Z 6, Canon EOS R5, ILCE-7M4).", "Missing Camera Model"); return }
        if (-not $chkBuildAcr.Checked -and -not $chkBuildNeutral.Checked) {
            [System.Windows.Forms.MessageBox]::Show("Select at least one tone curve option (ACR or Neutral).", "No Profile Selected"); return
        }

        Set-ButtonsEnabled $false
        try {
            Write-Log "=== STEP 3: Generating colorimetric profile JSON & compiling .DCP for '$camModel' ==="
            $d50Json = Join-Path $work "profile_d50.json"
            $c1 = Invoke-ExternalTool $dcamprof @("make-profile", "-i", "D50", "`"$dayTi3`"", "`"$d50Json`"") $work
            if ($c1 -ne 0) { throw "dcamprof make-profile (D50) failed (exit code $c1)." }

            $isDual = $false
            $stdaJson = Join-Path $work "profile_stda.json"
            if (Test-Path $tunTi3) {
                $c2 = Invoke-ExternalTool $dcamprof @("make-profile", "-i", "StdA", "`"$tunTi3`"", "`"$stdaJson`"") $work
                if ($c2 -ne 0) { throw "dcamprof make-profile (StdA) failed (exit code $c2)." }
                $isDual = $true
                Write-Log "Dual-illuminant mode active (D50 + StdA)."
            }

            $builtFiles = @()
            $suffix = if ($isDual) { "_Dual" } else { "" }
            $descSuffix = if ($isDual) { " Dual" } else { "" }

            if ($chkBuildAcr.Checked) {
                $acrFile = Join-Path $work "$baseName$suffix.dcp"
                $acrDesc = "$camModel $($chart.Short)$descSuffix"
                $dcpArgs = if ($isDual) {
                    @("make-dcp", "-n", "`"$camModel`"", "-d", "`"$acrDesc`"", "-t", "acr", "`"$d50Json`"", "`"$stdaJson`"", "`"$acrFile`"")
                }
                else {
                    @("make-dcp", "-n", "`"$camModel`"", "-d", "`"$acrDesc`"", "-t", "acr", "`"$d50Json`"", "`"$acrFile`"")
                }
                $cAcr = Invoke-ExternalTool $dcamprof $dcpArgs $work
                if ($cAcr -ne 0) { throw "dcamprof make-dcp (ACR) failed (exit code $cAcr)." }
                $builtFiles += $acrFile
            }

            if ($chkBuildNeutral.Checked) {
                $neuFile = Join-Path $work "${baseName}${suffix}_Neutral.dcp"
                $neuDesc = "$camModel $($chart.Short)$descSuffix Neutral"
                $dcpArgs = if ($isDual) {
                    @("make-dcp", "-n", "`"$camModel`"", "-d", "`"$neuDesc`"", "`"$d50Json`"", "`"$stdaJson`"", "`"$neuFile`"")
                }
                else {
                    @("make-dcp", "-n", "`"$camModel`"", "-d", "`"$neuDesc`"", "`"$d50Json`"", "`"$neuFile`"")
                }
                $cNeu = Invoke-ExternalTool $dcamprof $dcpArgs $work
                if ($cNeu -ne 0) { throw "dcamprof make-dcp (Neutral) failed (exit code $cNeu)." }
                $builtFiles += $neuFile
            }

            $installedToGreycard = $false
            if ($chkCopyGreycard.Checked -and -not [string]::IsNullOrWhiteSpace($greycardDir)) {
                if (-not (Test-Path $greycardDir)) { New-Item -ItemType Directory -Path $greycardDir -Force | Out-Null }
                foreach ($f in $builtFiles) {
                    Copy-Item $f $greycardDir -Force
                    Write-Log "Installed to Greycard: $(Join-Path $greycardDir (Split-Path $f -Leaf))"
                }
                $installedToGreycard = $true
            }
            else {
                Write-Log "Skipped copying to Greycard (checkbox unchecked). Saved in work directory only."
            }

            if ($chkCleanTemp.Checked) {
                Write-Log "Cleaning up temporary files..."
                Get-ChildItem -Path $work -Include "daylight_src.*", "tungsten_src.*", "daylight_ready.*", "tungsten_ready.*", "daylight_diag.tif", "tungsten_diag.tif", "profile_d50.json", "profile_stda.json" -File | Remove-Item -Force -ErrorAction SilentlyContinue
            }

            $summary = ($builtFiles | ForEach-Object { Split-Path $_ -Leaf }) -join "`n"
            if ($installedToGreycard) {
                Write-Log "=== ALL DONE! Built & installed to Greycard:`n$summary ==="
                $lblStageTitle.Text = "Stage 3 Complete: .DCP Profile(s) Built & Installed"
                $lblStageHint.Text = "Restart or open an image in Greycard 0.14.1 and select your new profile(s) under Camera Profile."
                [System.Windows.Forms.MessageBox]::Show("Successfully built and installed for $camModel`:`n`n$summary`n`nDestination: $greycardDir", "Build Complete")
            }
            else {
                Write-Log "=== ALL DONE! Built in Work Directory (not copied to Greycard):`n$summary ==="
                $lblStageTitle.Text = "Stage 3 Complete: .DCP Profile(s) Built in Work Folder"
                $lblStageHint.Text = "Profiles saved in $work (not copied to Greycard because 'Copy compiled .DCP file(s)...' was unchecked)."
                [System.Windows.Forms.MessageBox]::Show("Successfully built for $camModel`:`n`n$summary`n`nSaved in Work Directory:`n$work`n`n(Not copied to Greycard because the install checkbox was unchecked.)", "Build Complete")
            }
        }
        catch {
            Write-Log "ERROR in Step 3: $_"
            [System.Windows.Forms.MessageBox]::Show("$_", "Step 3 Error")
        }
        finally {
            Set-ButtonsEnabled $true
        }
    })

[void]$form.ShowDialog()
