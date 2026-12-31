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

# Khong dat StartWhenAvailable: neu lo gio (may dang tat/ngu) thi bo qua, khong Hibernate bu luc vua mo may
function Register-Hibernate([string]$Name, $Trigger) {
    $a = New-ScheduledTaskAction -Execute "$env:SystemRoot\System32\shutdown.exe" -Argument '/h'
    $s = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries
    Register-ScheduledTask -TaskName $Name -Action $a -Trigger $Trigger -Settings $s -User 'SYSTEM' -RunLevel Highest -Force | Out-Null
}

# Tra ve $null neu bam Enter ma khong co gio mac dinh
function Read-Time([string]$Prompt, [string]$Default) {
    $time = [datetime]::MinValue
    do {
        $text = Read-Host $Prompt
        if (-not $text) { $text = $Default }
        if (-not $text) { return $null }
        $ok = [datetime]::TryParseExact($text.Trim(), 'H:mm', [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::None, [ref]$time)
        if (-not $ok) { Write-Host '  Sai dang gio. Vi du dung: 08:30' -ForegroundColor Yellow }
    } until ($ok)
    return $time
}

function Install-Wake {
    $time = Read-Time 'Gio bat may, dang 24h (Enter = 08:30)' '08:30'
    do {
        $off = Read-Time 'Gio tu Hibernate, dang 24h, vi du 18:30 (Enter = khong hen)' ''
        $same = ($null -ne $off) -and ($off -eq $time)
        if ($same) { Write-Host '  Gio Hibernate phai khac gio bat may.' -ForegroundColor Yellow }
    } while ($same)
    $days = Read-Host 'Ngay ap dung: 1 = Thu 2 den Thu 6, 2 = Moi ngay (Enter = 1)'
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

    if ($null -ne $off) {
        if ($days -eq '2') {
            $offTrigger = New-ScheduledTaskTrigger -Daily -At $off
        } elseif ($off -lt $time) {
            # Gio Hibernate sau nua dem: tinh sang ngay hom sau
            $offTrigger = New-ScheduledTaskTrigger -Weekly -DaysOfWeek Tuesday,Wednesday,Thursday,Friday,Saturday -At $off
        } else {
            $offTrigger = New-ScheduledTaskTrigger -Weekly -DaysOfWeek Monday,Tuesday,Wednesday,Thursday,Friday -At $off
        }
        Register-Hibernate "$TaskName-Hibernate" $offTrigger
    } else {
        Unregister-ScheduledTask -TaskName "$TaskName-Hibernate" -Confirm:$false -ErrorAction SilentlyContinue
    }

    Write-Host ''
    Write-Host ("XONG: may se tu bat luc {0:HH:mm}, {1}." -f $time, $label) -ForegroundColor Green
    if ($null -ne $off) {
        Write-Host ("May se tu Hibernate luc {0:HH:mm}, KHONG bao truoc." -f $off) -ForegroundColor Green
        Write-Host 'Ve som hon: bam nhe nut nguon (Hibernate). KHONG chon Shutdown.'
    } else {
        Write-Host 'Khi ve: bam nhe nut nguon (Hibernate). KHONG chon Shutdown.'
    }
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
    foreach ($n in $TaskName, "$TaskName-Test", "$TaskName-Hibernate") {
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
    Write-Host '=== WakePC: hen gio tu bat may va tu Hibernate ==='
    Write-Host '1. Cai dat / doi gio'
    Write-Host '2. Thu ngay (Hibernate roi tu bat sau 4 phut)'
    Write-Host '3. Go bo'
    Write-Host '4. Xem lich dang hen'
    switch (Read-Host 'Chon 1-4') {
        '1' { Install-Wake }
        '2' { Test-Wake }
        '3' { Uninstall-Wake }
        '4' {
            Get-ScheduledTask -TaskName "$TaskName*" | Get-ScheduledTaskInfo | Format-Table TaskName, NextRunTime -AutoSize | Out-Host
            powercfg /waketimers
        }
        default { Write-Host 'Khong chon gi, thoat.' }
    }
} catch {
    Write-Host "LOI: $($_.Exception.Message)" -ForegroundColor Red
}
