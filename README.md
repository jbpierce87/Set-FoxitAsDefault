# Set Foxit PDF Editor as Default Application

PowerShell scripts to set Foxit PDF Editor as the default PDF application on Windows 10/11 systems managed by Microsoft Intune. Uses the same DISM-based method as Group Policy Default App Associations.

## Background

When deploying Foxit PDF Editor via Microsoft Intune Company Portal as a replacement for Adobe Acrobat, the default PDF application often remains set to Adobe or Microsoft Edge. This solution automates setting Foxit as the default using Microsoft's supported DISM method.

### How It Works

This solution replicates Group Policy's "Default Associations Configuration" behavior:

1. **Creates an XML file** defining file type associations for Foxit PDF Editor
2. **Uses DISM** (Deployment Image Servicing and Management) to import the associations
3. **Applies to all users** on the device at their next login

This is the same method used by:
- Group Policy: `Computer Configuration > Admin Templates > Windows Components > File Explorer > Set a default associations configuration file`
- Intune Configuration Profiles: Settings Catalog > Default Associations Configuration File

## Files Included

| File | Purpose |
|------|---------|
| `Set-FoxitAsDefault.ps1` | Main remediation script - sets Foxit as default via DISM |
| `Detect-FoxitDefault.ps1` | Detection script for Intune remediation |
| `Export-FoxitAssociations.ps1` | Helper to export associations from a reference machine |
| `FoxitPDFEditor_DefaultAssociations.xml` | Sample XML template |
| `README.md` | This documentation |

## Intune Deployment

### Option 1: Remediation Script (Recommended)

Deploy as an Intune Remediation (Proactive Remediation) for ongoing enforcement.

1. **Navigate to**: Devices > Remediations > Create script package

2. **Configure**:
   | Setting | Value |
   |---------|-------|
   | Name | Set Foxit PDF Editor as Default |
   | Detection script | `Detect-FoxitDefault.ps1` |
   | Remediation script | `Set-FoxitAsDefault.ps1` |
   | Run script in 64-bit | Yes |
   | Run as logged-on user | **No** (Run as SYSTEM) |

3. **Schedule**: Run once, or set to run daily for ongoing enforcement

4. **Assign**: Target device groups where Foxit is deployed

### Option 2: PowerShell Script Deployment

Deploy as a one-time PowerShell script.

1. **Navigate to**: Devices > Scripts > Add > Windows 10 and later

2. **Configure**:
   | Setting | Value |
   |---------|-------|
   | Script | `Set-FoxitAsDefault.ps1` |
   | Run script in 64-bit | Yes |
   | Run as logged-on user | **No** (Run as SYSTEM) |

3. **Assign**: Target device groups

### Option 3: Win32 App Dependency

Package as a Win32 app that runs after Foxit installation.

1. **Create IntuneWin package** with:
   - `Set-FoxitAsDefault.ps1`

2. **Install command**:
   ```
   powershell.exe -ExecutionPolicy Bypass -File Set-FoxitAsDefault.ps1
   ```

3. **Detection rule**: Use `Detect-FoxitDefault.ps1` as custom detection

4. **Dependencies**: Set Foxit PDF Editor as a dependency

## Script Behavior

### Detection Script (`Detect-FoxitDefault.ps1`)

| Condition | Exit Code | Result |
|-----------|-----------|--------|
| Foxit not installed | 0 | Compliant - nothing to do |
| Foxit installed AND is default | 0 | Compliant |
| Foxit installed but NOT default | 1 | Non-compliant - run remediation |

### Remediation Script (`Set-FoxitAsDefault.ps1`)

1. **Checks for Foxit PDF Editor installation**
   - Searches standard install paths
   - Checks Windows Registry

2. **If not installed**: Exits cleanly (exit code 0)

3. **Detects correct ProgID** for installed version

4. **Creates Default Associations XML** with Foxit ProgID

5. **Imports via DISM**: `dism.exe /online /Import-DefaultAppAssociations`

6. **Logs results** to `C:\ProgramData\Layer27\Logs\Set-FoxitAsDefault.log`

## File Associations Configured

| Extension | Description |
|-----------|-------------|
| `.pdf` | PDF Documents |
| `.fdf` | Forms Data Format |
| `.xfdf` | XML Forms Data Format |
| `.xdp` | XML Data Package |

## Important Notes

### SYSTEM Context Required
The script must run as **SYSTEM** (not logged-on user) because:
- DISM requires administrative privileges
- Intune runs remediation scripts as SYSTEM by default

### User Login Required
Changes apply on the **user's next login**. The DISM import sets the default associations for new user sessions.

### ProgID Detection
The script automatically detects the correct ProgID based on:
- `FoxitPDFEditor.Document` (Foxit PDF Editor 2024+)
- `FoxitPhantomPDF.Document` (Older Foxit PhantomPDF)

## Logging

Logs are written to:
```
C:\ProgramData\Layer27\Logs\Set-FoxitAsDefault.log
```

Example log output:
```
[2025-12-31 15:30:00] [INFO] Set Foxit PDF Editor as Default - v2.0.0
[2025-12-31 15:30:00] [SUCCESS] Found Foxit PDF Editor at: C:\Program Files\Foxit Software\Foxit PDF Editor\FoxitPDFEditor.exe (v2024.1.0)
[2025-12-31 15:30:00] [SUCCESS] Found registered ProgID: FoxitPDFEditor.Document
[2025-12-31 15:30:01] [SUCCESS] XML file created: C:\ProgramData\Layer27\DefaultAssociations\FoxitPDFEditor.xml
[2025-12-31 15:30:02] [SUCCESS] DISM import completed successfully.
[2025-12-31 15:30:02] [SUCCESS] SUCCESS: Foxit PDF Editor set as default
```

## Troubleshooting

### "DISM import failed"
- Ensure script is running as SYSTEM/Administrator
- Check Windows version (requires Windows 10 1803+)
- Review DISM output in log file

### "Foxit PDF Editor not found"
- Verify Foxit is installed on the device
- Check installation path matches expected locations
- Ensure Foxit deployment completed before this script runs

### Associations not applying
- User must log off and back on
- Check if user manually changed default after DISM import
- Re-run remediation to re-apply

### Finding the correct ProgID
If associations aren't working, run `Export-FoxitAssociations.ps1` on a reference machine where Foxit is correctly set as default to get the exact ProgID.

## Manual Testing

Test locally before Intune deployment:

```powershell
# Run as Administrator
.\Set-FoxitAsDefault.ps1

# Check the log
Get-Content "C:\ProgramData\Layer27\Logs\Set-FoxitAsDefault.log"

# Verify XML was created
Get-Content "C:\ProgramData\Layer27\DefaultAssociations\FoxitPDFEditor.xml"

# Log off and back on, then check default
# Settings > Apps > Default Apps > .pdf
```

## Version History

| Version | Date | Changes |
|---------|------|---------|
| 2.0.0 | 2025-12-31 | Switched to DISM-based method (GPO equivalent) |
| 1.0.0 | 2025-12-31 | Initial release with SetUserFTA |

## References

- [Microsoft Docs: Export or Import Default App Associations](https://learn.microsoft.com/en-us/windows-hardware/manufacture/desktop/export-or-import-default-application-associations)
- [Foxit KB: Set Foxit as Default with GPO](https://kb.foxit.com/s/articles/How-to-set-Foxit-PDF-Editor-Reader-as-Default-App-on-windows11-with-GPO)
- [Windows 10 Default File Association GPO](https://rdr-it.com/en/gpo-configure-default-programs/)

## License

This project is provided as-is for use in enterprise environments.
