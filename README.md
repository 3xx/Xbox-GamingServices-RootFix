# Xbox Gaming Services Root Fix

A simple Windows repair tool for fixing **Xbox App** and **Microsoft Gaming Services** issues, especially when Gaming Services is missing, broken, stuck, or preventing Xbox / Game Pass games from launching.

The project includes a PowerShell repair script and a Batch launcher that requests administrator permissions automatically.

## Files

- `Xbox-GamingServices-RootFix.ps1`: The main PowerShell repair script.
- `Run-Xbox-GamingServices-RootFix.bat`: A simple launcher that runs the script as Administrator.
- `Xbox-GamingServices-RootFix.log`: A log file created automatically after running the tool.

## What This Tool Does

The script attempts a full repair by performing these steps:

- Stops Xbox, Microsoft Store, and Gaming Services related processes.
- Enables and starts required Windows Update and Microsoft Store services.
- Resets the Windows Update and Microsoft Store cache.
- Force removes the Microsoft Gaming Services package if it is corrupted.
- Removes old Gaming Services service registry entries.
- Runs Windows repair commands using `DISM` and `SFC`.
- Re-registers important Microsoft Store and Xbox packages.
- Repairs AppX / Microsoft Store installation infrastructure.
- Attempts to install Gaming Services from Microsoft Store using `winget` when available.
- Opens the Gaming Services page in Microsoft Store if manual installation is needed.
- Verifies that `GamingServices` and `GamingServicesNet` exist and are running.

## Requirements

- Windows 10 or Windows 11.
- Administrator permissions.
- Internet connection.
- Microsoft Store and `winget` are recommended.

## How to Use

1. Download the project files.
2. Right-click this file:

   ```bat
   Run-Xbox-GamingServices-RootFix.bat
   ```

3. Choose **Run as administrator** if prompted.
4. Wait for the repair process to finish.
5. If Microsoft Store opens, install or update **Gaming Services**.
6. Restart your PC.
7. Open the Xbox app and try launching your game again.

## Run with PowerShell

You can also run the script directly from an Administrator PowerShell window:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\Xbox-GamingServices-RootFix.ps1
```

To skip the `DISM` and `SFC` repair steps:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\Xbox-GamingServices-RootFix.ps1 -SkipDismSfc
```

## Log File

After running the tool, a log file will be created:

```text
Xbox-GamingServices-RootFix.log
```

You can open this file to review the completed steps and any warnings reported during the repair.

## Important Notes

- This tool must be run as Administrator because it changes Windows services and system-level entries.
- `DISM` and `SFC` may take a long time to complete.
- Restarting your PC after the repair is strongly recommended.
- If Gaming Services is not installed automatically, finish the installation from the Microsoft Store window opened by the script.

## Disclaimer

Use this tool at your own risk. It is designed to repair Gaming Services issues, but it performs system-level changes involving Windows services, Microsoft Store cache, AppX packages, and Gaming Services registry entries.

## License

Add a license file, such as the MIT License, if you want to publish this project as open source on GitHub.
