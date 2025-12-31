<#
.SYNOPSIS
    Intune Detection Script - Checks if Foxit PDF Editor is the default PDF application.

.DESCRIPTION
    This detection script is designed for use with Microsoft Intune as either:
    - A Remediation detection script
    - A Win32 app detection script

    Logic:
    1. Check if Foxit PDF Editor is installed
    2. If NOT installed -> Exit 0 (Compliant - nothing to do)
    3. If installed, check if it's the default for .pdf files
    4. If Foxit IS default -> Exit 0 (Compliant)
    5. If Foxit is NOT default -> Exit 1 (Non-compliant - needs remediation)

.NOTES
    Version:        2.0.0
    Author:         Layer27 Consulting
    Creation Date:  2025-12-31
    Purpose:        Intune Detection Script for Foxit Default App Remediation

    Exit Codes:
    - 0: Compliant (Foxit not installed OR Foxit is already default)
    - 1: Non-compliant (Foxit installed but not default)

    Pair with: Set-FoxitAsDefault.ps1 (Remediation script)
#>

#Requires -Version 5.1

# Foxit PDF Editor installation paths
$FoxitEditorPaths = @(
    "${env:ProgramFiles}\Foxit Software\Foxit PDF Editor\FoxitPDFEditor.exe",
    "${env:ProgramFiles(x86)}\Foxit Software\Foxit PDF Editor\FoxitPDFEditor.exe",
    "${env:ProgramFiles}\Foxit Software\Foxit PDF Editor Pro\FoxitPDFEditor.exe"
)

# Foxit PDF Editor ProgIDs
$FoxitProgIDs = @(
    "FoxitPDFEditor.Document",
    "FoxitPhantomPDF.Document",
    "Foxit.FoxitPDFEditor"
)

# Check if Foxit PDF Editor is installed
$foxitInstalled = $false

# Check file paths
foreach ($path in $FoxitEditorPaths) {
    if (Test-Path $path) {
        $foxitInstalled = $true
        Write-Output "Foxit PDF Editor found: $path"
        break
    }
}

# Check registry if not found in paths
if (-not $foxitInstalled) {
    $regPaths = @(
        "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*",
        "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*"
    )

    foreach ($regPath in $regPaths) {
        $foxitEntry = Get-ItemProperty -Path $regPath -ErrorAction SilentlyContinue |
            Where-Object { $_.DisplayName -like "*Foxit PDF Editor*" } |
            Select-Object -First 1

        if ($foxitEntry) {
            $foxitInstalled = $true
            Write-Output "Foxit PDF Editor found in registry: $($foxitEntry.DisplayName)"
            break
        }
    }
}

# If Foxit is not installed, exit compliant (nothing to do)
if (-not $foxitInstalled) {
    Write-Output "Foxit PDF Editor is not installed. Compliant."
    exit 0
}

# Foxit is installed - check if it's the default for .pdf
Write-Output "Foxit PDF Editor is installed. Checking default application..."

# Method 1: Check DISM exported associations (most reliable for DISM-imported settings)
try {
    $tempExport = "$env:TEMP\DetectAssoc_$(Get-Random).xml"
    $dismResult = & dism.exe /online /Export-DefaultAppAssociations:"$tempExport" 2>&1

    if (Test-Path $tempExport) {
        [xml]$assocXml = Get-Content $tempExport -Encoding UTF8
        $pdfAssoc = $assocXml.DefaultAssociations.Association | Where-Object { $_.Identifier -eq ".pdf" }

        Remove-Item $tempExport -Force -ErrorAction SilentlyContinue

        if ($pdfAssoc) {
            $currentProgId = $pdfAssoc.ProgId
            Write-Output "Current .pdf association: $currentProgId"

            # Check if current ProgID is a Foxit ProgID
            foreach ($foxitProgId in $FoxitProgIDs) {
                if ($currentProgId -eq $foxitProgId) {
                    Write-Output "Foxit PDF Editor IS the default PDF application. Compliant."
                    exit 0
                }
            }

            # Also check if it contains "Foxit" (catch variations)
            if ($currentProgId -like "*Foxit*") {
                Write-Output "Foxit PDF Editor IS the default PDF application. Compliant."
                exit 0
            }
        }
    }
}
catch {
    Write-Output "DISM check failed, trying registry method..."
}

# Method 2: Fallback - Check user's current registry setting
# Note: This checks the logged-on user's preference, may not reflect DISM import
try {
    $userChoice = Get-ItemProperty -Path "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\FileExts\.pdf\UserChoice" -ErrorAction SilentlyContinue

    if ($userChoice.ProgId) {
        $currentProgId = $userChoice.ProgId
        Write-Output "User's current .pdf association: $currentProgId"

        foreach ($foxitProgId in $FoxitProgIDs) {
            if ($currentProgId -eq $foxitProgId) {
                Write-Output "Foxit PDF Editor IS the default PDF application. Compliant."
                exit 0
            }
        }

        if ($currentProgId -like "*Foxit*") {
            Write-Output "Foxit PDF Editor IS the default PDF application. Compliant."
            exit 0
        }
    }
}
catch {
    Write-Output "Registry check failed."
}

# If we get here, Foxit is installed but is not the default
Write-Output "Foxit PDF Editor is installed but is NOT the default PDF application."
Write-Output "Current default: $currentProgId"
Write-Output "Non-compliant - remediation required."
exit 1
