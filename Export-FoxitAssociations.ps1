<#
.SYNOPSIS
    Exports default application associations for Foxit PDF Editor.

.DESCRIPTION
    This script exports the current default application associations from a
    reference machine where Foxit PDF Editor is already set as the default.

    The exported XML can then be used with Group Policy or Intune to deploy
    the same associations to all managed devices.

    Run this script on a "reference" machine where:
    1. Foxit PDF Editor is installed
    2. Foxit is manually set as the default PDF application
    3. User has logged in and confirmed associations work

.PARAMETER OutputPath
    Path for the exported XML file. Defaults to current directory.

.PARAMETER PDFOnly
    Switch to export only PDF-related associations (smaller file).

.NOTES
    Version:        1.0.0
    Author:         Layer27 Consulting
    Creation Date:  2025-12-31
    Purpose:        Generate Default App Associations XML for GPO/Intune

.EXAMPLE
    .\Export-FoxitAssociations.ps1
    Exports all associations to FoxitAssociations_<date>.xml

.EXAMPLE
    .\Export-FoxitAssociations.ps1 -PDFOnly -OutputPath "C:\GPO\FoxitDefaults.xml"
    Exports only PDF-related associations to specified path.

.LINK
    https://learn.microsoft.com/en-us/windows-hardware/manufacture/desktop/export-or-import-default-application-associations
#>

#Requires -Version 5.1

[CmdletBinding()]
param (
    [Parameter(Mandatory = $false)]
    [string]$OutputPath = ".\FoxitAssociations_$(Get-Date -Format 'yyyyMMdd').xml",

    [Parameter(Mandatory = $false)]
    [switch]$PDFOnly
)

Write-Host ""
Write-Host "============================================================" -ForegroundColor Cyan
Write-Host "  Export Foxit PDF Editor Associations                      " -ForegroundColor Cyan
Write-Host "============================================================" -ForegroundColor Cyan
Write-Host ""

# Step 1: Check if Foxit is installed and is the current default
Write-Host "[1/4] Checking Foxit installation and current defaults..." -ForegroundColor Yellow

$foxitPaths = @(
    "${env:ProgramFiles}\Foxit Software\Foxit PDF Editor\FoxitPDFEditor.exe",
    "${env:ProgramFiles(x86)}\Foxit Software\Foxit PDF Editor\FoxitPDFEditor.exe"
)

$foxitInstalled = $false
foreach ($path in $foxitPaths) {
    if (Test-Path $path) {
        $foxitInstalled = $true
        $foxitVersion = (Get-Item $path).VersionInfo.ProductVersion
        Write-Host "  Foxit PDF Editor found: v$foxitVersion" -ForegroundColor Green
        break
    }
}

if (-not $foxitInstalled) {
    Write-Host "  WARNING: Foxit PDF Editor not found in standard locations." -ForegroundColor Yellow
    Write-Host "  Continuing with export anyway..." -ForegroundColor Yellow
}

# Check current PDF default
try {
    $userChoice = Get-ItemProperty -Path "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\FileExts\.pdf\UserChoice" -ErrorAction Stop
    $currentDefault = $userChoice.ProgId
    Write-Host "  Current PDF default: $currentDefault" -ForegroundColor Cyan

    if ($currentDefault -notlike "*Foxit*") {
        Write-Host ""
        Write-Host "  WARNING: Foxit is NOT the current default for PDF files!" -ForegroundColor Red
        Write-Host "  Please set Foxit as the default PDF application manually first," -ForegroundColor Red
        Write-Host "  then run this script again to export the correct associations." -ForegroundColor Red
        Write-Host ""
        Write-Host "  To set manually: Settings > Apps > Default Apps > Choose defaults by file type" -ForegroundColor Yellow
        Write-Host ""

        $continue = Read-Host "Continue anyway? (Y/N)"
        if ($continue -ne 'Y' -and $continue -ne 'y') {
            exit 0
        }
    }
}
catch {
    Write-Host "  Could not determine current PDF default." -ForegroundColor Yellow
}

# Step 2: Export current associations using DISM
Write-Host ""
Write-Host "[2/4] Exporting current associations via DISM..." -ForegroundColor Yellow

$tempExport = "$env:TEMP\DefaultAppAssociations_Full.xml"

try {
    $dismResult = & dism.exe /online /Export-DefaultAppAssociations:"$tempExport" 2>&1

    if (Test-Path $tempExport) {
        Write-Host "  Full associations exported to temp file." -ForegroundColor Green
    }
    else {
        throw "DISM export failed: $dismResult"
    }
}
catch {
    Write-Host "  ERROR: Failed to export associations: $_" -ForegroundColor Red
    exit 1
}

# Step 3: Parse and filter the XML
Write-Host ""
Write-Host "[3/4] Processing exported associations..." -ForegroundColor Yellow

try {
    [xml]$fullXml = Get-Content $tempExport -Encoding UTF8

    # PDF-related extensions to look for
    $pdfExtensions = @('.pdf', '.fdf', '.xfdf', '.xdp', '.ppdf')

    # Create new XML document
    $newXml = New-Object System.Xml.XmlDocument
    $declaration = $newXml.CreateXmlDeclaration("1.0", "UTF-8", $null)
    $newXml.AppendChild($declaration) | Out-Null

    # Add comment
    $comment = $newXml.CreateComment(@"

    Default Application Associations for Foxit PDF Editor

    Exported from: $env:COMPUTERNAME
    Export Date: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
    Foxit Version: $foxitVersion

    Deploy via:
    - GPO: Computer Configuration > Admin Templates > Windows Components >
           File Explorer > "Set a default associations configuration file"
    - Intune: Configuration Profiles > Settings Catalog >
              "Default Associations Configuration File"

    Place this file on a network share accessible by domain computers.
    Example: \\domain.com\NETLOGON\DefaultApps\FoxitPDFEditor.xml

"@)
    $newXml.AppendChild($comment) | Out-Null

    # Create root element
    $root = $newXml.CreateElement("DefaultAssociations")
    $newXml.AppendChild($root) | Out-Null

    # Track what we found
    $foundAssociations = @()

    # Process associations
    foreach ($assoc in $fullXml.DefaultAssociations.Association) {
        $identifier = $assoc.Identifier
        $progId = $assoc.ProgId
        $appName = $assoc.ApplicationName

        # Filter for PDF-related or Foxit-related
        $isPdfRelated = $pdfExtensions -contains $identifier.ToLower()
        $isFoxitRelated = $progId -like "*Foxit*" -or $appName -like "*Foxit*"

        if ($PDFOnly) {
            # Only include PDF-related extensions
            if ($isPdfRelated) {
                $newAssoc = $newXml.CreateElement("Association")
                $newAssoc.SetAttribute("Identifier", $identifier)
                $newAssoc.SetAttribute("ProgId", $progId)
                $newAssoc.SetAttribute("ApplicationName", $appName)
                $root.AppendChild($newAssoc) | Out-Null

                $foundAssociations += [PSCustomObject]@{
                    Extension = $identifier
                    ProgId = $progId
                    Application = $appName
                }
            }
        }
        else {
            # Include all Foxit-related associations
            if ($isPdfRelated -or $isFoxitRelated) {
                $newAssoc = $newXml.CreateElement("Association")
                $newAssoc.SetAttribute("Identifier", $identifier)
                $newAssoc.SetAttribute("ProgId", $progId)
                $newAssoc.SetAttribute("ApplicationName", $appName)
                $root.AppendChild($newAssoc) | Out-Null

                $foundAssociations += [PSCustomObject]@{
                    Extension = $identifier
                    ProgId = $progId
                    Application = $appName
                }
            }
        }
    }

    Write-Host "  Found $($foundAssociations.Count) relevant associations." -ForegroundColor Green
}
catch {
    Write-Host "  ERROR: Failed to process XML: $_" -ForegroundColor Red
    exit 1
}

# Step 4: Save the filtered XML
Write-Host ""
Write-Host "[4/4] Saving filtered associations..." -ForegroundColor Yellow

try {
    # Ensure output directory exists
    $outputDir = Split-Path -Parent $OutputPath
    if ($outputDir -and -not (Test-Path $outputDir)) {
        New-Item -ItemType Directory -Path $outputDir -Force | Out-Null
    }

    # Save with proper formatting
    $settings = New-Object System.Xml.XmlWriterSettings
    $settings.Indent = $true
    $settings.IndentChars = "    "
    $settings.Encoding = [System.Text.Encoding]::UTF8

    $writer = [System.Xml.XmlWriter]::Create($OutputPath, $settings)
    $newXml.Save($writer)
    $writer.Close()

    Write-Host "  Saved to: $OutputPath" -ForegroundColor Green
}
catch {
    Write-Host "  ERROR: Failed to save XML: $_" -ForegroundColor Red
    exit 1
}

# Cleanup temp file
Remove-Item $tempExport -Force -ErrorAction SilentlyContinue

# Display summary
Write-Host ""
Write-Host "============================================================" -ForegroundColor Green
Write-Host "                    EXPORT COMPLETE                         " -ForegroundColor Green
Write-Host "============================================================" -ForegroundColor Green
Write-Host ""
Write-Host "  Associations exported:" -ForegroundColor White
Write-Host ""

foreach ($assoc in $foundAssociations) {
    Write-Host "    $($assoc.Extension.PadRight(8)) -> $($assoc.ProgId)" -ForegroundColor Cyan
}

Write-Host ""
Write-Host "  Output file: $OutputPath" -ForegroundColor White
Write-Host ""
Write-Host "  NEXT STEPS:" -ForegroundColor Yellow
Write-Host "  1. Copy XML to network share (e.g., \\domain\NETLOGON\DefaultApps\)" -ForegroundColor White
Write-Host "  2. Create GPO or Intune Configuration Profile" -ForegroundColor White
Write-Host "  3. Set policy to point to XML file location" -ForegroundColor White
Write-Host "  4. Users will get settings on next login" -ForegroundColor White
Write-Host ""
Write-Host "============================================================" -ForegroundColor Green

# Also display the ProgID for reference
Write-Host ""
Write-Host "  IMPORTANT - Copy this ProgId for your records:" -ForegroundColor Yellow
$pdfAssoc = $foundAssociations | Where-Object { $_.Extension -eq ".pdf" }
if ($pdfAssoc) {
    Write-Host "  PDF ProgId: $($pdfAssoc.ProgId)" -ForegroundColor Cyan
}
Write-Host ""
