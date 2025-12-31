<#
.SYNOPSIS
    Sets Foxit PDF Editor as the default application for PDF files using DISM.

.DESCRIPTION
    This script replicates the Group Policy "Default Associations Configuration"
    behavior for non-domain-joined devices managed by Microsoft Intune.

    It uses DISM (Deployment Image Servicing and Management) to import a
    default application associations XML file, which is the same method
    used by Group Policy internally.

    The script:
    1. Checks if Foxit PDF Editor is installed
    2. If not installed, exits cleanly (exit code 0)
    3. If installed, imports the default associations XML via DISM
    4. Associations apply to all users on next login

    This approach is the Microsoft-supported method for setting default
    applications programmatically in Windows 10/11.

.PARAMETER Force
    Force re-application of associations even if Foxit is already the default.

.NOTES
    Version:        2.0.0
    Author:         Layer27 Consulting
    Creation Date:  2025-12-31
    Purpose:        Intune Deployment - Set Foxit PDF Editor as Default

    Deployment via Intune:
        Method 1: PowerShell Script
        - Devices > Scripts > Add > Windows 10 and later
        - Run script in 64-bit PowerShell: Yes
        - Run script as logged on user: No (Run as SYSTEM)

        Method 2: Win32 App (Recommended for reliability)
        - Package script and XML together
        - Install command: powershell.exe -ExecutionPolicy Bypass -File Set-FoxitAsDefault.ps1
        - Detection: Registry check or custom script

    IMPORTANT:
    - Script must run as SYSTEM (not user context) for DISM to work
    - Users need to log off/on for associations to apply
    - Works on Windows 10 1803+ and Windows 11

.EXAMPLE
    .\Set-FoxitAsDefault.ps1
    Checks for Foxit and imports default associations if found.

.EXAMPLE
    .\Set-FoxitAsDefault.ps1 -Force
    Forces re-import of associations even if Foxit appears to be default.

.LINK
    https://learn.microsoft.com/en-us/windows-hardware/manufacture/desktop/export-or-import-default-application-associations
#>

#Requires -Version 5.1
#Requires -RunAsAdministrator

[CmdletBinding()]
param (
    [Parameter(Mandatory = $false)]
    [switch]$Force
)

#region ============== CONFIGURATION ==============

# Log file location (Intune-friendly path)
$LogPath = "$env:ProgramData\Layer27\Logs\Set-FoxitAsDefault.log"

# Foxit PDF Editor installation paths to check
$FoxitEditorPaths = @(
    "${env:ProgramFiles}\Foxit Software\Foxit PDF Editor\FoxitPDFEditor.exe",
    "${env:ProgramFiles(x86)}\Foxit Software\Foxit PDF Editor\FoxitPDFEditor.exe",
    "${env:ProgramFiles}\Foxit Software\Foxit PDF Editor Pro\FoxitPDFEditor.exe"
)

# Registry paths to check for Foxit PDF Editor installation
$FoxitRegistryPaths = @(
    "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*",
    "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*"
)

# Foxit PDF Editor ProgID - This is the key identifier
# Common ProgIDs for Foxit PDF Editor across versions:
$FoxitProgIDs = @(
    "FoxitPDFEditor.Document",
    "FoxitPhantomPDF.Document",
    "Foxit.FoxitPDFEditor"
)

#endregion

#region ============== LOGGING ==============

function Write-Log {
    param (
        [string]$Message,
        [ValidateSet("INFO", "WARNING", "ERROR", "SUCCESS")]
        [string]$Level = "INFO"
    )

    $timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    $logEntry = "[$timestamp] [$Level] $Message"

    # Ensure log directory exists
    $logDir = Split-Path -Parent $LogPath
    if (-not (Test-Path $logDir)) {
        New-Item -ItemType Directory -Path $logDir -Force | Out-Null
    }

    # Write to log file
    Add-Content -Path $LogPath -Value $logEntry -ErrorAction SilentlyContinue

    # Write to console/transcript
    switch ($Level) {
        "ERROR"   { Write-Error $Message }
        "WARNING" { Write-Warning $Message }
        default   { Write-Output $logEntry }
    }
}

#endregion

#region ============== DETECTION FUNCTIONS ==============

function Find-FoxitPDFEditor {
    <#
    .SYNOPSIS
        Checks if Foxit PDF Editor is installed on the system.
    #>

    Write-Log "Searching for Foxit PDF Editor installation..." -Level "INFO"

    # Check standard file paths
    foreach ($path in $FoxitEditorPaths) {
        if (Test-Path $path) {
            $version = (Get-Item $path).VersionInfo.ProductVersion
            Write-Log "Found Foxit PDF Editor at: $path (v$version)" -Level "SUCCESS"
            return @{
                Installed = $true
                Path = $path
                Version = $version
            }
        }
    }

    # Check registry for installation
    foreach ($regPath in $FoxitRegistryPaths) {
        $foxitEntry = Get-ItemProperty -Path $regPath -ErrorAction SilentlyContinue |
            Where-Object { $_.DisplayName -like "*Foxit PDF Editor*" -or $_.DisplayName -like "*Foxit PhantomPDF*" } |
            Select-Object -First 1

        if ($foxitEntry) {
            Write-Log "Found Foxit PDF Editor in registry: $($foxitEntry.DisplayName) v$($foxitEntry.DisplayVersion)" -Level "SUCCESS"
            return @{
                Installed = $true
                Path = $foxitEntry.InstallLocation
                Version = $foxitEntry.DisplayVersion
                DisplayName = $foxitEntry.DisplayName
            }
        }
    }

    Write-Log "Foxit PDF Editor is not installed on this system." -Level "WARNING"
    return @{ Installed = $false }
}

function Get-FoxitProgID {
    <#
    .SYNOPSIS
        Determines the correct ProgID for the installed Foxit PDF Editor.
    #>

    Write-Log "Detecting Foxit PDF Editor ProgID..." -Level "INFO"

    # Check which ProgID is registered
    foreach ($progId in $FoxitProgIDs) {
        $regPath = "HKLM:\SOFTWARE\Classes\$progId"
        if (Test-Path $regPath) {
            Write-Log "Found registered ProgID: $progId" -Level "SUCCESS"
            return $progId
        }
    }

    # Default to most common ProgID
    Write-Log "Using default ProgID: FoxitPDFEditor.Document" -Level "INFO"
    return "FoxitPDFEditor.Document"
}

#endregion

#region ============== MAIN LOGIC ==============

function New-DefaultAssociationsXml {
    <#
    .SYNOPSIS
        Creates the Default Associations XML file for Foxit PDF Editor.
    #>
    param (
        [string]$ProgID,
        [string]$OutputPath
    )

    Write-Log "Creating Default Associations XML with ProgID: $ProgID" -Level "INFO"

    $xmlContent = @"
<?xml version="1.0" encoding="UTF-8"?>
<!--
    Default Application Associations for Foxit PDF Editor
    Generated: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
    Machine: $env:COMPUTERNAME
-->
<DefaultAssociations>
    <Association Identifier=".pdf" ProgId="$ProgID" ApplicationName="Foxit PDF Editor" />
    <Association Identifier=".fdf" ProgId="$ProgID" ApplicationName="Foxit PDF Editor" />
    <Association Identifier=".xfdf" ProgId="$ProgID" ApplicationName="Foxit PDF Editor" />
    <Association Identifier=".xdp" ProgId="$ProgID" ApplicationName="Foxit PDF Editor" />
</DefaultAssociations>
"@

    # Ensure directory exists
    $xmlDir = Split-Path -Parent $OutputPath
    if (-not (Test-Path $xmlDir)) {
        New-Item -ItemType Directory -Path $xmlDir -Force | Out-Null
    }

    # Write XML file with UTF-8 encoding (no BOM for DISM compatibility)
    $utf8NoBom = New-Object System.Text.UTF8Encoding $false
    [System.IO.File]::WriteAllText($OutputPath, $xmlContent, $utf8NoBom)

    Write-Log "XML file created: $OutputPath" -Level "SUCCESS"
    return $OutputPath
}

function Import-DefaultAssociations {
    <#
    .SYNOPSIS
        Imports the Default Associations XML using DISM.
    #>
    param (
        [string]$XmlPath
    )

    Write-Log "Importing default associations via DISM..." -Level "INFO"

    if (-not (Test-Path $XmlPath)) {
        Write-Log "XML file not found: $XmlPath" -Level "ERROR"
        return $false
    }

    try {
        # Run DISM to import associations
        $dismArgs = "/online /Import-DefaultAppAssociations:`"$XmlPath`""
        Write-Log "Executing: dism.exe $dismArgs" -Level "INFO"

        $process = Start-Process -FilePath "dism.exe" -ArgumentList $dismArgs -Wait -PassThru -NoNewWindow -RedirectStandardOutput "$env:TEMP\dism_output.txt" -RedirectStandardError "$env:TEMP\dism_error.txt"

        $dismOutput = Get-Content "$env:TEMP\dism_output.txt" -Raw -ErrorAction SilentlyContinue
        $dismError = Get-Content "$env:TEMP\dism_error.txt" -Raw -ErrorAction SilentlyContinue

        if ($process.ExitCode -eq 0) {
            Write-Log "DISM import completed successfully." -Level "SUCCESS"
            Write-Log "DISM Output: $dismOutput" -Level "INFO"
            return $true
        }
        else {
            Write-Log "DISM import failed with exit code: $($process.ExitCode)" -Level "ERROR"
            Write-Log "DISM Error: $dismError" -Level "ERROR"
            return $false
        }
    }
    catch {
        Write-Log "Error running DISM: $_" -Level "ERROR"
        return $false
    }
    finally {
        # Cleanup temp files
        Remove-Item "$env:TEMP\dism_output.txt" -Force -ErrorAction SilentlyContinue
        Remove-Item "$env:TEMP\dism_error.txt" -Force -ErrorAction SilentlyContinue
    }
}

#endregion

#region ============== MAIN EXECUTION ==============

Write-Log "========================================" -Level "INFO"
Write-Log "Set Foxit PDF Editor as Default - v2.0.0" -Level "INFO"
Write-Log "========================================" -Level "INFO"
Write-Log "Running as: $env:USERNAME" -Level "INFO"
Write-Log "Computer: $env:COMPUTERNAME" -Level "INFO"

# Step 1: Check if Foxit PDF Editor is installed
Write-Log "STEP 1: Checking for Foxit PDF Editor installation..." -Level "INFO"
$foxitInfo = Find-FoxitPDFEditor

if (-not $foxitInfo.Installed) {
    Write-Log "Foxit PDF Editor is not installed. Exiting." -Level "WARNING"
    Write-Log "Exit Code: 0 (Success - No action required)" -Level "INFO"
    exit 0
}

# Step 2: Get the correct ProgID
Write-Log "STEP 2: Determining ProgID..." -Level "INFO"
$progId = Get-FoxitProgID

# Step 3: Create the XML file
Write-Log "STEP 3: Creating Default Associations XML..." -Level "INFO"
$xmlPath = "$env:ProgramData\Layer27\DefaultAssociations\FoxitPDFEditor.xml"
New-DefaultAssociationsXml -ProgID $progId -OutputPath $xmlPath

# Step 4: Import associations via DISM
Write-Log "STEP 4: Importing associations via DISM..." -Level "INFO"
$importResult = Import-DefaultAssociations -XmlPath $xmlPath

if ($importResult) {
    Write-Log "========================================" -Level "INFO"
    Write-Log "SUCCESS: Foxit PDF Editor set as default" -Level "SUCCESS"
    Write-Log "========================================" -Level "INFO"
    Write-Log "NOTE: Users must log off and back on for changes to take effect." -Level "INFO"
    Write-Log "Exit Code: 0 (Success)" -Level "INFO"
    exit 0
}
else {
    Write-Log "========================================" -Level "INFO"
    Write-Log "FAILED: Could not set default associations" -Level "ERROR"
    Write-Log "========================================" -Level "INFO"
    Write-Log "Exit Code: 1 (Failure)" -Level "INFO"
    exit 1
}

#endregion
