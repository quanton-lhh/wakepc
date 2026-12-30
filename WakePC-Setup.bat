@echo off
title WakePC Setup
set "SELF=%~f0"
fltmc >nul 2>&1
if errorlevel 1 (
  powershell -NoProfile -Command "Start-Process -FilePath $env:SELF -Verb RunAs"
  exit /b
)
powershell -NoProfile -ExecutionPolicy Bypass -Command "$c=[IO.File]::ReadAllText($env:SELF); Invoke-Expression $c.Substring($c.LastIndexOf('#PS#')+4)"
echo.
pause
exit /b
#PS#
$ErrorActionPreference = 'Stop'
$TaskName = 'WakePC'
$AuKey = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU'

function Set-Power([string]$Mode, [string]$Group, [string]$Setting, [int]$Value) {
    powercfg "/set${Mode}valueindex" scheme_current $Group $Setting $Value
    if ($LASTEXITCODE -ne 0) { Write-Host "  [!] Khong dat duoc: $Setting" -ForegroundColor Yellow }
}

function Register-Wake([string]$Name, $Trigger) {
    $a = New-ScheduledTaskAction -Execute 'cmd.exe' -Argument '/c exit'
    $s = New-ScheduledTaskSettingsSet -WakeToRun -AllowStartIfOnBatteries
    Register-ScheduledTask -TaskName $Name -Action $a -Trigger $Trigger -Settings $s -User 'SYSTEM' -RunLevel Highest -Force | Out-Null
}

function Install-Wake {
    $time = [datetime]::MinValue
    do {
        $text = Read-Host 'Gio bat may, dang 24h (Enter = 08:30)'
        if (-not $text) { $text = '08:30' }
        $ok = [datetime]::TryParseExact($text.Trim(), 'H:mm', [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::None, [ref]$time)
        if (-not $ok) { Write-Host '  Sai dang gio. Vi du dung: 08:30' -ForegroundColor Yellow }
    } until ($ok)
    $days = Read-Host 'Ngay bat: 1 = Thu 2 den Thu 6, 2 = Moi ngay (Enter = 1)'
    $noLock = Read-Host 'Bo mat khau khi may thuc day? Ai ngoi vao may cung dung duoc. (y/N)'

    powercfg /h on
    if ($LASTEXITCODE -ne 0) { throw 'May nay khong bat duoc Hibernate.' }

    Set-Power ac sub_sleep rtcwake 1
    Set-Power ac sub_sleep unattendsleep 0
    Set-Power ac sub_buttons pbuttonaction 2
    if ($noLock -match '^[yY]') {
        Set-Power ac sub_none consolelock 0
        Set-Power dc sub_none consolelock 0
    }
    powercfg /setactive scheme_current

    # Khong cho Windows Update danh thuc may
    if (-not (Test-Path $AuKey)) { New-Item -Path $AuKey -Force | Out-Null }
    New-ItemProperty -Path $AuKey -Name AUPowerManagement -PropertyType DWord -Value 0 -Force | Out-Null

    if ($days -eq '2') {
        $trigger = New-ScheduledTaskTrigger -Daily -At $time
        $label = 'moi ngay'
    } else {
        $trigger = New-ScheduledTaskTrigger -Weekly -DaysOfWeek Monday,Tuesday,Wednesday,Thursday,Friday -At $time
        $label = 'Thu 2 den Thu 6'
    }
    Register-Wake $TaskName $trigger

    Write-Host ''
    Write-Host ("XONG: may se tu bat luc {0:HH:mm}, {1}." -f $time, $label) -ForegroundColor Green
    Write-Host 'Khi ve: bam nhe nut nguon (Hibernate). KHONG chon Shutdown.'
    Write-Host 'Nen chay lai file nay va chon 2 de thu.'
}

function Test-Wake {
    Write-Host 'May se Hibernate ngay, roi tu bat lai sau khoang 4 phut.'
    $go = Read-Host 'Da luu het cong viec chua? (y/N)'
    if ($go -notmatch '^[yY]') { return }
    $at = (Get-Date).AddMinutes(4)
    Register-Wake "$TaskName-Test" (New-ScheduledTaskTrigger -Once -At $at)
    Write-Host ("Gio hen: {0:HH:mm:ss}. Dung cham vao may." -f $at)
    Start-Sleep -Seconds 3
    shutdown /h
}

function Uninstall-Wake {
    foreach ($n in $TaskName, "$TaskName-Test") {
        Unregister-ScheduledTask -TaskName $n -Confirm:$false -ErrorAction SilentlyContinue
    }
    Set-Power ac sub_sleep unattendsleep 120
    Set-Power ac sub_buttons pbuttonaction 3
    Set-Power ac sub_none consolelock 1
    Set-Power dc sub_none consolelock 1
    powercfg /setactive scheme_current
    Remove-ItemProperty -Path $AuKey -Name AUPowerManagement -ErrorAction SilentlyContinue
    Write-Host 'Da go. Nut nguon = Shutdown, thuc day co hoi mat khau.' -ForegroundColor Green
}

try {
    Write-Host '=== WakePC: hen gio tu bat may ==='
    Write-Host '1. Cai dat / doi gio'
    Write-Host '2. Thu ngay (Hibernate roi tu bat sau 4 phut)'
    Write-Host '3. Go bo'
    Write-Host '4. Xem lich dang hen'
    switch (Read-Host 'Chon 1-4') {
        '1' { Install-Wake }
        '2' { Test-Wake }
        '3' { Uninstall-Wake }
        '4' { powercfg /waketimers }
        default { Write-Host 'Khong chon gi, thoat.' }
    }
} catch {
    Write-Host "LOI: $($_.Exception.Message)" -ForegroundColor Red
}
