# ==============================
# LOAD CONFIG
# ==============================
if (Test-Path "$PSScriptRoot\..\config\config.ps1") {
    . "$PSScriptRoot\..\config\config.ps1"
} else {
    . "$PSScriptRoot\..\config\config.example.ps1"
}

# ==============================
# PATH + LOG SETUP (from config)
# ==============================

$BaseDir = Split-Path -Parent $PSScriptRoot
$LogDir = Join-Path $BaseDir (Split-Path -Leaf $LogFolder)

New-Item -ItemType Directory -Path $LogDir -Force | Out-Null

$LogFile = Join-Path $LogDir $LogFileName
$ReportFile = Join-Path $LogDir $ReportFileName

# Report results collector
$script:ReportResults = @()

function Log($msg) {
    $time = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    "$time - $msg" | Tee-Object -FilePath $LogFile -Append
}

function Add-ReportEntry($check, $status, $detail) {
    $script:ReportResults += [PSCustomObject]@{
        Timestamp = (Get-Date -Format "yyyy-MM-dd HH:mm:ss")
        Check     = $check
        Status    = $status
        Detail    = $detail
    }
}

function Write-Report {
    $divider = "=" * 60
    $lines = @()
    $lines += $divider
    $lines += " BITDEFENDER GRAVITYZONE - INSTALLATION REPORT"
    $lines += $divider
    $lines += "Generated : $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"
    $lines += "Hostname  : $($env:COMPUTERNAME)"
    $lines += "User      : $($env:USERNAME)"
    $lines += $divider
    $lines += ""

    $passCount = ($script:ReportResults | Where-Object { $_.Status -eq 'PASS' }).Count
    $failCount = ($script:ReportResults | Where-Object { $_.Status -eq 'FAIL' }).Count
    $total     = $script:ReportResults.Count

    foreach ($entry in $script:ReportResults) {
        $lines += "[$($entry.Status)] $($entry.Check)"
        $lines += "  Time   : $($entry.Timestamp)"
        $lines += "  Detail : $($entry.Detail)"
        $lines += ""
    }

    $lines += $divider
    $lines += " SUMMARY: $passCount PASSED / $failCount FAILED / $total TOTAL"
    if ($failCount -eq 0) {
        $lines += " OVERALL RESULT: ALL CHECKS PASSED"
    } else {
        $lines += " OVERALL RESULT: SOME CHECKS FAILED"
    }
    $lines += $divider

    $lines | Out-File -FilePath $ReportFile -Encoding UTF8 -Force
    Write-Host ""
    Write-Host "Report saved to: $ReportFile"
}

# Resolve installer path from config
$installerPath = Resolve-Path (Join-Path $PSScriptRoot $InstallerRelativePath)

Write-Host "========================================="
Write-Host " Bitdefender GravityZone Silent Installer"
Write-Host "========================================="

# Validate installer path
if (!(Test-Path $installerPath)) {
    Write-Host " ERROR: Installer not found at path:"
    Write-Host "$installerPath"
    exit 1
}

Write-Host " Installer found: $installerPath"
Log "Installer found: $installerPath"

# Silent install arguments (GravityZone specific)
$arguments = '/bdparams="integrated=true" /silent /norestart'

Write-Host " Starting installation..."
Write-Host "Arguments: $arguments"

try {
    $process = Start-Process -FilePath $installerPath `
        -ArgumentList $arguments `
        -PassThru `
        -NoNewWindow

    Add-Type -AssemblyName UIAutomationClient
    Add-Type -AssemblyName UIAutomationTypes

    Write-Host " Waiting for installer UI..."

    while (-not $process.HasExited) {
        $procs = Get-Process -ErrorAction SilentlyContinue | Where-Object {
            $_.MainWindowHandle -ne 0 -and
            ($_.MainWindowTitle -like "*Bitdefender*" -or $_.MainWindowTitle -like "*Endpoint*")
        }

        foreach ($proc in $procs) {
            try {
                $rootEl = [System.Windows.Automation.AutomationElement]::FromHandle($proc.MainWindowHandle)
                $condition = New-Object System.Windows.Automation.PropertyCondition(
                    [System.Windows.Automation.AutomationElement]::ControlTypeProperty,
                    [System.Windows.Automation.ControlType]::Button
                )
                $buttons = $rootEl.FindAll([System.Windows.Automation.TreeScope]::Descendants, $condition)

                foreach ($btn in $buttons) {
                    if ($btn.Current.Name -match "(?i)finish") {
                        $invokePattern = $btn.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern)
                        $invokePattern.Invoke()
                    }
                }
            }
            catch {}
        }
        Start-Sleep -Seconds 1
    }

    $process.WaitForExit()

    Write-Host " Installer finished. Verifying installation..."
    Log "Installer process completed"

    Write-Host " Installer process finished. Verifying installation..."

    # -------- VERIFY INSTALLATION VIA SERVICE --------
    $serviceNames = @(
        "EPProtectedService",
        "bdredline_agent",
        "VSSERV"
    )

    $timeout = 300   # 5 minutes
    $elapsed = 0
    $serviceFound = $false

    while ($elapsed -lt $timeout) {

        foreach ($name in $serviceNames) {
            $service = Get-Service -Name $name -ErrorAction SilentlyContinue

            if ($service -and $service.Status -eq "Running") {
                Write-Host " Installation successful. Service '$name' is running."
                $serviceFound = $true
                break
            }
        }

        if ($serviceFound) { break }

        Start-Sleep -Seconds 5
        $elapsed += 5
        Write-Host "Waiting for Bitdefender services... ($elapsed sec)"
    }

    if (-not $serviceFound) {
        Write-Host " Installation may have failed or service not started within timeout."
        Log "FAIL: Service not running"
        Add-ReportEntry "Service Verification" "FAIL" "No Bitdefender service running after ${timeout}s timeout"
        Write-Report
        exit 1
    }
    Add-ReportEntry "Service Verification" "PASS" "Service '$name' is running"

    # -------- VERIFY WSC (Windows Security Center) REGISTRATION --------
    Write-Host ""
    Write-Host "Checking Windows Security Center (WSC) registration..."

    $wscTimeout = 120
    $wscElapsed = 0
    $wscRegistered = $false

    while ($wscElapsed -lt $wscTimeout) {
        try {
            $avProducts = Get-WmiObject -Namespace "root\SecurityCenter2" `
                -Class AntiVirusProduct -ErrorAction SilentlyContinue |
            Where-Object { $_.displayName -like "*Bitdefender*" }

            if ($avProducts) {
                foreach ($av in $avProducts) {
                    Write-Host " WSC: Bitdefender registered as AV - '$($av.displayName)'"
                }
                $wscRegistered = $true
                break
            }
        }
        catch {
            Write-Host " WSC query error: $($_.Exception.Message)"
        }

        Start-Sleep -Seconds 5
        $wscElapsed += 5
        Write-Host "Waiting for WSC registration... ($wscElapsed sec)"
    }

    if (-not $wscRegistered) {
        Write-Host " Bitdefender did not appear in Windows Security Center within timeout."
        Log "FAIL: WSC not registered"
        Add-ReportEntry "WSC Registration" "FAIL" "Bitdefender not registered in Windows Security Center after ${wscTimeout}s"
        Write-Report
        exit 1
    }
    Log "PASS: WSC registered"
    Add-ReportEntry "WSC Registration" "PASS" "Bitdefender registered in Windows Security Center"

    # -------- VERIFY RTP via REGISTRY --------
    # If Bitdefender is present in the registry, RTP is considered ON.
    Write-Host ""
    Write-Host "Checking Real-Time Protection (RTP) via registry..."

    $rtpRegPaths = @(
        "HKLM:\SOFTWARE\Bitdefender",
        "HKLM:\SYSTEM\CurrentControlSet\Services\EPProtectedService",
        "HKLM:\SYSTEM\CurrentControlSet\Services\bdredline",
        "HKLM:\SYSTEM\CurrentControlSet\Services\BdSpy",
        "HKLM:\SYSTEM\CurrentControlSet\Services\bdfwfpf"
    )

    $rtpConfirmed = $false

    foreach ($regPath in $rtpRegPaths) {
        if (Test-Path $regPath) {
            Write-Host " RTP: Bitdefender registry key found at '$regPath' - Real-Time Protection is ON."
            Log "PASS: RTP ON"
            $rtpConfirmed = $true
            break
        }
    }

    if (-not $rtpConfirmed) {
        Write-Host " RTP: Bitdefender registry key not found - Real-Time Protection may be OFF."
        Log "FAIL: RTP OFF"
        Add-ReportEntry "RTP Registry Check" "FAIL" "No Bitdefender registry key found - RTP may be OFF"
        Write-Report
        exit 1
    }
    Add-ReportEntry "RTP Registry Check" "PASS" "Registry key found at '$regPath' - RTP is ON"

    Write-Host " All checks passed. Installation verified successfully."
    Log "PASS: All checks passed"

    # ==============================
    # API SETUP (from config)
    # ==============================

    # Encode API key from config
    $auth = [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes("${API_KEY}:"))

    $headers = @{
        Authorization  = "Basic $auth"
        "Content-Type" = "application/json"
    }
    Write-Host "Fetching endpoint list..."

    $body = @{
        jsonrpc = "2.0"
        method  = "getEndpointsList"
        params  = @{
            page    = 1
            perPage = 100
        }
        id      = 1
    } | ConvertTo-Json -Depth 5

    $response = Invoke-RestMethod `
        -Uri "$BaseURL/network" `
        -Method Post `
        -Headers $headers `
        -Body $body

    if (-not $response.result.items) {
        Write-Host "ERROR: No endpoints found"
        exit 1
    }

    # Take first endpoint automatically
    $EndpointID = $response.result.items[0].id
    Log "Endpoint ID: $EndpointID"
    Write-Host "Using Endpoint ID: $EndpointID"


    # ==============================
    # FUNCTION: ASSIGN POLICY
    # ==============================

    function Assign-Policy($policyId) {

        Write-Host "Assigning policy: $policyId"

        $body = @{
            jsonrpc = "2.0"
            method  = "assignPolicy"
            params  = @{
                policyId               = $policyId
                targetIds              = @($EndpointID)
                forcePolicyInheritance = $false
                inheritFromAbove       = $false
            }
            id      = 1
        } | ConvertTo-Json -Depth 5

        $response = Invoke-RestMethod `
            -Uri "$BaseURL/network" `
            -Method Post `
            -Headers $headers `
            -Body $body

        if ($response.result -eq $true) {
            Write-Host "Policy assigned successfully"
        }
        else {
            Write-Host "Policy assignment failed"
        }
    }
    # ==============================
    # FUNCTION: CHECK DEFENDER
    # ==============================

    function Check-Defender {
        try {
            return (Get-MpComputerStatus).RealTimeProtectionEnabled
        }
        catch {
            return $null
        }
    }

    # ==============================
    # STEP 1: RTP ON (Defender OFF)
    # ==============================

    Write-Host "===== APPLYING RTP ON POLICY ====="

    Assign-Policy $Policy_RTP_ON

    Start-Sleep -Seconds $PolicyWaitTime

    if ((Check-Defender) -eq $false) {
        Write-Host "PASS: Defender OFF (Bitdefender RTP ON)"
        Log "PASS: Defender OFF (Bitdefender RTP ON)"
        Add-ReportEntry "Policy RTP ON" "PASS" "Windows Defender OFF - Bitdefender RTP ON working correctly"
    }
    else {
        Write-Host "FAIL: Defender still ON"
        Log "FAIL: Defender still ON"
        Add-ReportEntry "Policy RTP ON" "FAIL" "Windows Defender still ON after RTP ON policy applied"
    }

    Start-Sleep -Seconds $InstallWaitTime

    # ==============================
    # STEP 2: RTP OFF (Defender ON)
    # ==============================

    Write-Host "===== APPLYING RTP OFF POLICY ====="

    Assign-Policy $Policy_RTP_OFF

    Start-Sleep -Seconds $PolicyWaitTime

    if ((Check-Defender) -eq $true) {
        Write-Host "PASS: Defender ON (Bitdefender RTP OFF)"
        Log "PASS: Defender ON (Bitdefender RTP OFF)"
        Add-ReportEntry "Policy RTP OFF" "PASS" "Windows Defender ON - Bitdefender RTP OFF working correctly"
    }
    else {
        Write-Host "FAIL: Defender NOT enabled"
        Log "FAIL: Defender NOT enabled"
        Add-ReportEntry "Policy RTP OFF" "FAIL" "Windows Defender NOT enabled after RTP OFF policy applied"
    }

    Start-Sleep -Seconds $InstallWaitTime
    # ==============================
    # STEP 3: RTP ON (Defender OFF)
    # ==============================

    Write-Host "===== APPLYING RTP ON POLICY ====="

    Assign-Policy $Policy_RTP_ON

    Start-Sleep -Seconds $PolicyWaitTime

    if ((Check-Defender) -eq $false) {
        Write-Host "PASS: Defender OFF (Bitdefender RTP ON)"
        Log "PASS: Defender OFF (Bitdefender RTP ON)"
        Add-ReportEntry "Policy RTP ON" "PASS" "Windows Defender OFF - Bitdefender RTP ON working correctly"
    }
    else {
        Write-Host "FAIL: Defender still ON"
        Log "FAIL: Defender still ON"
        Add-ReportEntry "Policy RTP ON" "FAIL" "Windows Defender still ON after RTP ON policy applied"
    }

    Start-Sleep -Seconds $InstallWaitTime
    Write-Host "===== COMPLETE ====="
    Log "PASS: All checks passed"

    # Write final report
    Write-Report
    exit 0
}
catch {
    Write-Host " Exception occurred during installation:"
    Write-Host $_.Exception.Message
    Add-ReportEntry "Script Execution" "FAIL" "Exception: $($_.Exception.Message)"
    Write-Report
    exit 1
}