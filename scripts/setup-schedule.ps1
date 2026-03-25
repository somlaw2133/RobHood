<#
.SYNOPSIS
    Sets up Windows Task Scheduler to run the trading pipeline twice daily.
.DESCRIPTION
    Creates two scheduled tasks:
      1. "RH-PreMarket" — Runs at 8:00 AM ET (pre-market scan)
      2. "RH-MidDay"    — Runs at 12:00 PM ET (mid-day review)

    Run this script ONCE as Administrator to register the tasks.
.NOTES
    Requires: Administrator privileges
    To remove:  Unregister-ScheduledTask -TaskName "RH-PreMarket" -Confirm:$false
                Unregister-ScheduledTask -TaskName "RH-MidDay" -Confirm:$false
#>

# --- Configuration ---
$ScriptPath = Join-Path $PSScriptRoot "trading-pipeline.ps1"
$TaskFolder = "RobinhoodTrading"
$TaskPath = "\$TaskFolder\"

# Verify the pipeline script exists
if (-not (Test-Path $ScriptPath)) {
    Write-Error "trading-pipeline.ps1 not found at: $ScriptPath"
    exit 1
}

# Check for admin rights
$isAdmin = ([Security.Principal.WindowsPrincipal] [Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    Write-Warning "This script should be run as Administrator for Task Scheduler access."
    Write-Warning "Attempting anyway..."
}

# Ensure Task Scheduler folder exists
try {
    $scheduleService = New-Object -ComObject "Schedule.Service"
    $scheduleService.Connect()
    $rootFolder = $scheduleService.GetFolder("\\")
    try {
        $null = $scheduleService.GetFolder($TaskPath)
    }
    catch {
        $null = $rootFolder.CreateFolder($TaskFolder)
        Write-Host "Created task folder: $TaskPath" -ForegroundColor Green
    }
}
catch {
    Write-Error "Failed to ensure task folder $TaskPath : $_"
    exit 1
}

# --- Task 1: Pre-Market Scan (8:00 AM ET) ---
Write-Host "`n[1/2] Creating Pre-Market scan task (8:00 AM ET, weekdays)..." -ForegroundColor Yellow

$preMarketAction = New-ScheduledTaskAction `
    -Execute "powershell.exe" `
    -Argument "-NoProfile -ExecutionPolicy Bypass -File `"$ScriptPath`" -Mode premarket" `
    -WorkingDirectory $PSScriptRoot

$preMarketTrigger = New-ScheduledTaskTrigger `
    -Weekly `
    -DaysOfWeek Monday, Tuesday, Wednesday, Thursday, Friday `
    -At "08:00"

$preMarketSettings = New-ScheduledTaskSettingsSet `
    -AllowStartIfOnBatteries `
    -DontStopIfGoingOnBatteries `
    -StartWhenAvailable `
    -RunOnlyIfNetworkAvailable `
    -ExecutionTimeLimit (New-TimeSpan -Minutes 30)

try {
    Register-ScheduledTask `
        -TaskName "RH-PreMarket" `
        -TaskPath $TaskPath `
        -Action $preMarketAction `
        -Trigger $preMarketTrigger `
        -Settings $preMarketSettings `
        -Description "Robinhood pre-market scan - gaps, news, watchlist generation" `
        -Force

    Write-Host "  [OK] RH-PreMarket task created successfully" -ForegroundColor Green
}
catch {
    Write-Error "  Failed to create pre-market task: $_"
}

# --- Task 2: Mid-Day Review (12:00 PM ET) ---
Write-Host "`n[2/2] Creating Mid-Day review task (12:00 PM ET, weekdays)..." -ForegroundColor Yellow

$midDayAction = New-ScheduledTaskAction `
    -Execute "powershell.exe" `
    -Argument "-NoProfile -ExecutionPolicy Bypass -File `"$ScriptPath`" -Mode midday" `
    -WorkingDirectory $PSScriptRoot

$midDayTrigger = New-ScheduledTaskTrigger `
    -Weekly `
    -DaysOfWeek Monday, Tuesday, Wednesday, Thursday, Friday `
    -At "12:00"

$midDaySettings = New-ScheduledTaskSettingsSet `
    -AllowStartIfOnBatteries `
    -DontStopIfGoingOnBatteries `
    -StartWhenAvailable `
    -RunOnlyIfNetworkAvailable `
    -ExecutionTimeLimit (New-TimeSpan -Minutes 30)

try {
    Register-ScheduledTask `
        -TaskName "RH-MidDay" `
        -TaskPath $TaskPath `
        -Action $midDayAction `
        -Trigger $midDayTrigger `
        -Settings $midDaySettings `
        -Description "Robinhood mid-day review - P&L, positions, afternoon setups" `
        -Force

    Write-Host "  [OK] RH-MidDay task created successfully" -ForegroundColor Green
}
catch {
    Write-Error "  Failed to create mid-day task: $_"
}

# --- Summary ---
Write-Host "`n========================================" -ForegroundColor Cyan
Write-Host "  SCHEDULED TASKS SUMMARY" -ForegroundColor Cyan
Write-Host "========================================" -ForegroundColor Cyan
Write-Host ""
Write-Host "  Task 1: RH-PreMarket"
Write-Host "    Time:  8:00 AM (Mon-Fri)"
Write-Host "    Mode:  Pre-market scan"
Write-Host ""
Write-Host "  Task 2: RH-MidDay"
Write-Host "    Time:  12:00 PM (Mon-Fri)"
Write-Host "    Mode:  Mid-day review"
Write-Host ""
Write-Host "  Manual commands:" -ForegroundColor Gray
Write-Host "    Run pre-market:  .\trading-pipeline.ps1 -Mode premarket" -ForegroundColor Gray
Write-Host "    Run mid-day:     .\trading-pipeline.ps1 -Mode midday" -ForegroundColor Gray
Write-Host "    Run journal:     .\trading-pipeline.ps1 -Mode journal" -ForegroundColor Gray
Write-Host "    Run weekly:      .\trading-pipeline.ps1 -Mode weekly" -ForegroundColor Gray
Write-Host "    Run everything:  .\trading-pipeline.ps1 -Mode full" -ForegroundColor Gray
Write-Host ""
Write-Host "  To view tasks: Get-ScheduledTask -TaskPath '\RobinhoodTrading\'" -ForegroundColor Gray
Write-Host "  To remove all: Get-ScheduledTask -TaskPath '\RobinhoodTrading\' | Unregister-ScheduledTask" -ForegroundColor Gray
Write-Host ""
