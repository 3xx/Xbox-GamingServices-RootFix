param(
    [switch]$SkipDismSfc
)

$ErrorActionPreference = "Continue"
$LogPath = Join-Path $PSScriptRoot "Xbox-GamingServices-RootFix.log"

function Write-Step {
    param([string]$Message)
    $line = "[{0}] {1}" -f (Get-Date -Format "yyyy-MM-dd HH:mm:ss"), $Message
    Write-Host ""
    Write-Host $line -ForegroundColor Cyan
    Add-Content -Path $LogPath -Value $line
}

function Write-Result {
    param(
        [string]$Message,
        [ValidateSet("OK","WARN","FAIL")] [string]$Level = "OK"
    )

    $color = switch ($Level) {
        "OK" { "Green" }
        "WARN" { "Yellow" }
        "FAIL" { "Red" }
    }

    $line = "[{0}] {1}: {2}" -f (Get-Date -Format "yyyy-MM-dd HH:mm:ss"), $Level, $Message
    Write-Host $line -ForegroundColor $color
    Add-Content -Path $LogPath -Value $line
}

function Test-Admin {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = [Security.Principal.WindowsPrincipal]::new($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Invoke-CommandWithLog {
    param(
        [string]$FilePath,
        [string[]]$Arguments,
        [int]$TimeoutSeconds = 0
    )

    try {
        $process = Start-Process -FilePath $FilePath -ArgumentList $Arguments -NoNewWindow -PassThru
        if ($TimeoutSeconds -gt 0) {
            if (-not $process.WaitForExit($TimeoutSeconds * 1000)) {
                Stop-Process -Id $process.Id -Force -ErrorAction SilentlyContinue
                Write-Result "$FilePath timed out after $TimeoutSeconds seconds." "WARN"
                return $false
            }
        } else {
            $process.WaitForExit()
        }

        return ($process.ExitCode -eq 0)
    } catch {
        Write-Result "$FilePath failed: $($_.Exception.Message)" "WARN"
        return $false
    }
}

function Stop-RelatedProcesses {
    Write-Step "Stopping Xbox, Store, and Gaming Services processes"
    $names = @(
        "XboxPcApp",
        "GameBar",
        "GameBarFTServer",
        "GamingServices",
        "GamingServicesNet",
        "WinStore.App",
        "Microsoft.StorePurchaseApp"
    )

    foreach ($name in $names) {
        Get-Process -Name $name -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    }
}

function Enable-RequiredServices {
    Write-Step "Enabling required Windows Update and Store services"

    $services = @(
        @{ Name = "wuauserv"; Start = "demand" },
        @{ Name = "bits"; Start = "demand" },
        @{ Name = "cryptsvc"; Start = "auto" },
        @{ Name = "msiserver"; Start = "demand" },
        @{ Name = "InstallService"; Start = "demand" },
        @{ Name = "ClipSVC"; Start = "demand" },
        @{ Name = "AppXSvc"; Start = "demand" }
    )

    foreach ($svc in $services) {
        & sc.exe config $svc.Name start= $svc.Start | Out-Null
    }

    foreach ($name in @("cryptsvc", "bits", "wuauserv", "msiserver", "InstallService")) {
        try {
            Start-Service -Name $name -ErrorAction SilentlyContinue
        } catch {
            Write-Result "Could not start ${name}: $($_.Exception.Message)" "WARN"
        }
    }
}

function Reset-UpdateStoreCache {
    Write-Step "Resetting Windows Update and Microsoft Store cache"

    foreach ($name in @("wuauserv", "bits", "cryptsvc", "msiserver", "InstallService")) {
        Stop-Service -Name $name -Force -ErrorAction SilentlyContinue
    }

    $softwareDistribution = Join-Path $env:windir "SoftwareDistribution"
    $catroot2 = Join-Path $env:windir "System32\catroot2"
    $suffix = Get-Date -Format "yyyyMMddHHmmss"

    if (Test-Path $softwareDistribution) {
        Rename-Item -Path $softwareDistribution -NewName "SoftwareDistribution.old.$suffix" -Force -ErrorAction SilentlyContinue
    }

    if (Test-Path $catroot2) {
        Rename-Item -Path $catroot2 -NewName "catroot2.old.$suffix" -Force -ErrorAction SilentlyContinue
    }

    foreach ($name in @("cryptsvc", "bits", "wuauserv", "msiserver", "InstallService")) {
        Start-Service -Name $name -ErrorAction SilentlyContinue
    }

    Invoke-CommandWithLog -FilePath "wsreset.exe" -Arguments @("-i") -TimeoutSeconds 120 | Out-Null
}

function Remove-GamingServicesForce {
    Write-Step "Force removing Gaming Services package and service entries"

    Get-Process -Name "GamingServices", "GamingServicesNet" -ErrorAction SilentlyContinue |
        Stop-Process -Force -ErrorAction SilentlyContinue

    $job = Start-Job -ScriptBlock {
        Get-AppxPackage Microsoft.GamingServices -AllUsers |
            ForEach-Object {
                Remove-AppxPackage -Package $_.PackageFullName -AllUsers -ErrorAction Continue
            }
    }

    if (Wait-Job $job -Timeout 180) {
        Receive-Job $job | Out-String | Add-Content -Path $LogPath
    } else {
        Stop-Job $job -Force -ErrorAction SilentlyContinue
        Write-Result "Remove-AppxPackage timed out. Continuing with deeper cleanup." "WARN"
    }

    Remove-Job $job -Force -ErrorAction SilentlyContinue

    Get-AppxProvisionedPackage -Online |
        Where-Object { $_.DisplayName -eq "Microsoft.GamingServices" } |
        ForEach-Object {
            Remove-AppxProvisionedPackage -Online -PackageName $_.PackageName -ErrorAction Continue | Out-String | Add-Content -Path $LogPath
        }

    foreach ($path in @(
        "HKLM:\SYSTEM\CurrentControlSet\Services\GamingServices",
        "HKLM:\SYSTEM\CurrentControlSet\Services\GamingServicesNet"
    )) {
        Remove-Item -Path $path -Recurse -Force -ErrorAction SilentlyContinue
    }
}

function Repair-WindowsIfRequested {
    if ($SkipDismSfc) {
        Write-Result "Skipped DISM/SFC because -SkipDismSfc was used." "WARN"
        return
    }

    Write-Step "Repairing Windows component store with DISM"
    Invoke-CommandWithLog -FilePath "dism.exe" -Arguments @("/online", "/cleanup-image", "/restorehealth") | Out-Null

    Write-Step "Checking Windows system files with SFC"
    Invoke-CommandWithLog -FilePath "sfc.exe" -Arguments @("/scannow") | Out-Null
}

function Register-StoreXboxPackages {
    Write-Step "Re-registering Microsoft Store and Xbox packages"

    $packages = @(
        "Microsoft.WindowsStore",
        "Microsoft.StorePurchaseApp",
        "Microsoft.DesktopAppInstaller",
        "Microsoft.XboxIdentityProvider",
        "Microsoft.XboxGamingOverlay",
        "Microsoft.GamingApp"
    )

    foreach ($packageName in $packages) {
        Get-AppxPackage -AllUsers $packageName |
            ForEach-Object {
                $manifest = Join-Path $_.InstallLocation "AppXManifest.xml"
                if (Test-Path $manifest) {
                    Add-AppxPackage -DisableDevelopmentMode -Register $manifest -ErrorAction SilentlyContinue
                }
            }
    }
}

function Repair-AppxInstallInfrastructure {
    Write-Step "Repairing AppX and Microsoft Store install infrastructure"

    foreach ($path in @(
        (Join-Path $env:windir "AppReadiness"),
        (Join-Path $env:windir "AUInstallAgent")
    )) {
        New-Item -Path $path -ItemType Directory -Force -ErrorAction SilentlyContinue | Out-Null
    }

    foreach ($svc in @(
        @{ Name = "AppReadiness"; Start = "demand" },
        @{ Name = "LicenseManager"; Start = "demand" },
        @{ Name = "TokenBroker"; Start = "demand" },
        @{ Name = "StateRepository"; Start = "auto" },
        @{ Name = "AppXSvc"; Start = "auto" },
        @{ Name = "InstallService"; Start = "demand" },
        @{ Name = "ClipSVC"; Start = "demand" }
    )) {
        & sc.exe config $svc.Name start= $svc.Start | Out-Null
        Start-Service -Name $svc.Name -ErrorAction SilentlyContinue
    }

    Write-Result "Clearing current user Microsoft Store local cache."
    $cacheRoots = @(
        "Microsoft.WindowsStore_*",
        "Microsoft.StorePurchaseApp_*",
        "Microsoft.DesktopAppInstaller_*"
    )

    foreach ($pattern in $cacheRoots) {
        Get-ChildItem -Path (Join-Path $env:LOCALAPPDATA "Packages") -Directory -Filter $pattern -ErrorAction SilentlyContinue |
            ForEach-Object {
                foreach ($cacheName in @("LocalCache", "TempState")) {
                    $cachePath = Join-Path $_.FullName $cacheName
                    if (Test-Path $cachePath) {
                        Remove-Item -Path (Join-Path $cachePath "*") -Recurse -Force -ErrorAction SilentlyContinue
                    }
                }
            }
    }

    $winget = Get-Command winget.exe -ErrorAction SilentlyContinue
    if ($winget) {
        Write-Result "Resetting and updating winget sources."
        Invoke-CommandWithLog -FilePath "winget.exe" -Arguments @("source", "reset", "--force") -TimeoutSeconds 180 | Out-Null
        Invoke-CommandWithLog -FilePath "winget.exe" -Arguments @("source", "update") -TimeoutSeconds 180 | Out-Null
    }
}

function Install-GamingServices {
    Write-Step "Trying to install Gaming Services"

    $winget = Get-Command winget.exe -ErrorAction SilentlyContinue
    if ($winget) {
        Write-Result "Trying Microsoft Store install through winget."
        Invoke-CommandWithLog -FilePath "winget.exe" -Arguments @(
            "install",
            "--id", "9MWPM2CQNLHN",
            "--source", "msstore",
            "--accept-package-agreements",
            "--accept-source-agreements"
        ) -TimeoutSeconds 600 | Out-Null
    } else {
        Write-Result "winget is not available. Microsoft Store will be opened instead." "WARN"
    }

    Start-Process "ms-windows-store://pdp/?productid=9MWPM2CQNLHN"
}

function Test-GamingServicesFixed {
    Write-Step "Verifying Gaming Services status"

    $package = Get-AppxPackage Microsoft.GamingServices -AllUsers | Select-Object -First 1
    $service = Get-Service GamingServices -ErrorAction SilentlyContinue
    $netService = Get-Service GamingServicesNet -ErrorAction SilentlyContinue

    if ($package) {
        Write-Result "Gaming Services package exists: $($package.PackageFullName)"
    } else {
        Write-Result "Gaming Services package is not installed yet." "FAIL"
    }

    if ($service) {
        Write-Result "GamingServices service status: $($service.Status), startup: $($service.StartType)"
    } else {
        Write-Result "GamingServices service is missing." "FAIL"
    }

    if ($netService) {
        Write-Result "GamingServicesNet service status: $($netService.Status), startup: $($netService.StartType)"
    } else {
        Write-Result "GamingServicesNet service is missing." "FAIL"
    }

    if ($package -and $service -and $netService) {
        foreach ($name in @("GamingServices", "GamingServicesNet")) {
            if ((Get-Service -Name $name -ErrorAction SilentlyContinue).Status -eq "Running") {
                continue
            }

            $startJob = Start-Job -ArgumentList $name -ScriptBlock {
                param([string]$ServiceName)
                Start-Service -Name $ServiceName -ErrorAction SilentlyContinue
            }

            if (Wait-Job $startJob -Timeout 30) {
                Receive-Job $startJob | Out-Null
            } else {
                Stop-Job $startJob -ErrorAction SilentlyContinue
                Write-Result "Starting ${name} timed out. A restart is required to finish service initialization." "WARN"
            }

            Remove-Job $startJob -Force -ErrorAction SilentlyContinue
        }

        Start-Sleep -Seconds 5
        $service = Get-Service GamingServices -ErrorAction SilentlyContinue
        $netService = Get-Service GamingServicesNet -ErrorAction SilentlyContinue

        if ($service.Status -eq "Running" -and $netService.Status -eq "Running") {
            Write-Result "Gaming Services appears fixed. Restart the PC, then open Xbox." "OK"
            return $true
        }

        Write-Result "Package exists, but one or more services are not running. Restart the PC and run this once more if needed." "WARN"
        return $false
    }

    Write-Result "Not fully fixed yet. Install Gaming Services from the Store window, restart, then run this again to verify." "FAIL"
    return $false
}

Clear-Host
"Xbox/Gaming Services Root Fix log started at $(Get-Date)" | Set-Content -Path $LogPath

if (-not (Test-Admin)) {
    Write-Host "This script must run as Administrator." -ForegroundColor Red
    Write-Host "Use Run-Xbox-GamingServices-RootFix.bat." -ForegroundColor Yellow
    pause
    exit 1
}

Write-Step "Starting root repair"
Stop-RelatedProcesses
Enable-RequiredServices
Reset-UpdateStoreCache
Remove-GamingServicesForce
Repair-WindowsIfRequested
Enable-RequiredServices
Register-StoreXboxPackages
Repair-AppxInstallInfrastructure
Install-GamingServices
$fixed = Test-GamingServicesFixed

Write-Host ""
Write-Host "Log file: $LogPath" -ForegroundColor Cyan
if ($fixed) {
    Write-Host "RESULT: FIXED or ready after restart." -ForegroundColor Green
} else {
    Write-Host "RESULT: Not fully verified yet. Follow the message above." -ForegroundColor Yellow
}

Write-Host ""
Write-Host "Press any key to exit..."
$null = $Host.UI.RawUI.ReadKey("NoEcho,IncludeKeyDown")
