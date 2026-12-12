# What stops roomie on this PC whichever drive is chosen.
function Get-PcBlockers {
    if (-not (Test-Uefi)) {
        'This PC starts in the old "Legacy BIOS" mode. roomie only works on UEFI PCs.'
        return
    }
    if ((Get-CimInstance Win32_Processor | Select-Object -First 1).Architecture -eq 12) {
        'This PC has an ARM processor. The systems roomie installs are built for Intel and AMD processors.'
        return
    }
}

# What makes roomie refuse to use C:, or to run at all, with the reason in plain words.
function Get-Blockers {
    $pc = @(Get-PcBlockers)
    if ($pc.Count) { return $pc }
    $c = Get-WindowsPartition
    Get-DriveBlocker (Get-Disk -Number $c.DiskNumber) $c -Windows
}

function Test-Uefi { [Roomie.Firmware]::IsUefi() }

# A problem with C: only stops roomie when there's no other drive to use.
function Test-System {
    $blockers = @(Get-Blockers)
    if (-not $blockers.Count) { return }
    if (@(Get-PcBlockers).Count) { throw $blockers[0] }
    if (-not @(Get-DriveTargets | Where-Object { -not $_.Blocker -and $_.Kind -ne 'disk' }).Count) { throw $blockers[0] }
}

# A drive behind one of these can report itself as plain NVMe, so its bus type doesn't give it away.
function Test-RaidController([string[]]$Names) {
    @($Names | Where-Object { $_ -match 'Intel.*(RST|Rapid Storage|VMD|Volume Management|Optane|VROC|RAID)|AMD.*RAID|MegaRAID|Smart Array|PERC|Adaptec|Broadcom.*RAID|LSI.*RAID' }).Count -gt 0
}

function Get-StorageControllers {
    try { @(Get-CimInstance Win32_SCSIController -ErrorAction SilentlyContinue) + @(Get-CimInstance Win32_IDEController -ErrorAction SilentlyContinue) | ForEach-Object { $_.Name } } catch { @() }
}

# Things roomie can go ahead with, but that are worth checking first. ** marks emphasis.
function Get-Warnings([string]$Target) {
    $battery = Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($battery -and $battery.BatteryStatus -eq 1) {
        "**Plug in the charger.** This PC is on battery ($($battery.EstimatedChargeRemaining)%), and losing power while the disk is changing could stop Windows starting."
    }
    if (-not (Test-BootNextSticks)) {
        "**This PC's firmware refused a test change to its startup menu.** roomie can still set up the installer, but you may need to start it yourself with $(Get-BootMenuKey) as the PC powers on."
    }
    if ((Get-Disk -Number (Get-WindowsPartition).DiskNumber).BusType -eq 'RAID' -or (Test-RaidController @(Get-StorageControllers))) {
        '**The drive is in RAID or Intel RST mode.** Most Linux installers can''t see a drive set up this way. Windows also needs care to switch to AHCI in the BIOS, so look up the steps for this PC before continuing.'
    }
    foreach ($other in @(Get-OtherInstallers)) {
        if ($other.Usb) { "**Unplug $($other.Name).** It holds a Linux installer, and the PC could start that one instead of the one roomie makes." }
        else { "**$($other.Name) also holds a Linux installer.** The PC could start that one instead. Delete it in Disk Management if you don't need it." }
    }
    if (Test-RestartPending) {
        '**Windows is waiting to restart for an update.** Restart and let it finish first. Otherwise it could be interrupted when the PC starts the installer.'
    }
    if (Test-BitLockerOn) {
        "**Drive $env:SystemDrive is encrypted with BitLocker.** roomie pauses it for three restarts, and asks you to save its recovery key before anything changes."
    }
    if ($Target) {
        $place = Resolve-Target $Target
        if ($place.Disk.Number -ne (Get-WindowsPartition).DiskNumber) {
            '**Linux goes on a second drive.** If the PC stops at a **grub>** prompt when it restarts, turn off **Fast Boot** in the BIOS, because it can hide a second drive. Hold the power button to get back to Windows.'
        }
        if ($place.Kind -eq 'volume' -and (Get-PartitionSignature $place.Partition) -eq 'bitlocker') {
            "**Drive $(Get-LetterOf $place.Partition): is encrypted with BitLocker.** roomie can shrink it while it's unlocked, and Linux won't be able to read it. Make sure you have its recovery key first."
        }
    }
    $memory = (Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory
    if ($memory -and $memory -lt 4GB) {
        '**This PC has under 4 GB of memory.** The Linux installer may run slowly or fail. Lubuntu and Xubuntu need the least.'
    }
    # Last, because it's only shown once, and a failure above would lose it.
    Get-RoomGaveUpWarning
}

function Test-RestartPending {
    (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending') -or
        (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired')
}

function Test-BitLockerOn {
    $volume = Get-CimInstance -Namespace 'root/CIMV2/Security/MicrosoftVolumeEncryption' -ClassName Win32_EncryptableVolume `
        -Filter "DriveLetter='$env:SystemDrive'" -ErrorAction SilentlyContinue
    [bool]($volume -and $volume.ProtectionStatus -eq 1)
}

# --- The BitLocker recovery key ------------------------------------------
# Changing the startup menu can make BitLocker ask for the recovery key, and the worst way to find
# that out is at a blue screen with no key. So it's saved, or found, before the disk changes.

# Where Windows backed the key up, so the advice points somewhere that has it. A work or school PC's
# key isn't in a personal Microsoft account, which is where the usual advice sends everyone.
function Get-RecoveryKeyHome {
    $entra = try { [bool](@(& dsregcmd.exe /status 2>$null) -match '^\s*AzureAdJoined\s*:\s*YES') } catch { $false }
    if ($entra) {
        return [pscustomobject]@{ Kind = 'work'; Where = 'your work or school account, at aka.ms/aadrecoverykey' }
    }
    $domain = try { [bool](Get-CimInstance Win32_ComputerSystem).PartOfDomain } catch { $false }
    if ($domain) {
        return [pscustomobject]@{ Kind = 'domain'; Where = 'your organization''s IT team, who keep it for this PC' }
    }
    [pscustomobject]@{ Kind = 'personal'; Where = 'your Microsoft account, at aka.ms/myrecoverykey' }
}

function Get-EncryptableVolume {
    Get-CimInstance -Namespace 'root/CIMV2/Security/MicrosoftVolumeEncryption' -ClassName Win32_EncryptableVolume `
        -Filter "DriveLetter='$env:SystemDrive'" -ErrorAction SilentlyContinue
}

# The 48-digit recovery passwords on the Windows drive, with the ID BitLocker shows when it asks for one.
function Get-RecoveryKeys {
    $volume = Get-EncryptableVolume
    if (-not $volume) { return }
    # 3 is a numerical password: the recovery key people type in.
    $ids = (Invoke-CimMethod -InputObject $volume -MethodName GetKeyProtectors -Arguments @{ KeyProtectorType = [uint32]3 }).VolumeKeyProtectorID
    foreach ($id in @($ids | Where-Object { $_ })) {
        $password = (Invoke-CimMethod -InputObject $volume -MethodName GetKeyProtectorNumericalPassword -Arguments @{ VolumeKeyProtectorID = $id }).NumericalPassword
        if ($password) { [pscustomobject]@{ Id = $id; Password = $password } }
    }
}

# What the key screen needs: nothing when BitLocker is off.
function Get-RecoveryKeyPrompt {
    if (-not (Test-BitLockerOn)) { return }
    $home_ = Get-RecoveryKeyHome
    [pscustomobject]@{ Where = $home_.Where; Kind = $home_.Kind; Keys = @(Get-RecoveryKeys).Count; Drive = $env:SystemDrive }
}

function Get-RecoveryKeyText($Keys, [string]$Computer, [datetime]$When) {
    $lines = @(
        "BitLocker recovery key for drive $env:SystemDrive on $Computer"
        "Saved by roomie on $($When.ToString('yyyy-MM-dd HH:mm'))"
        ''
        'If this PC asks for a BitLocker recovery key, check that the key ID it shows starts the'
        'same as the identifier below, then type the recovery key.'
    )
    foreach ($key in $Keys) {
        $lines += ''
        $lines += "Identifier:   $($key.Id.Trim('{}'))"
        $lines += "Recovery key: $($key.Password)"
    }
    $lines += ''
    $lines += 'Keep this somewhere safe and off this PC. Anyone with it can unlock the drive.'
    $lines -join "`r`n"
}

# Never onto the drive it unlocks: locked out, that copy is locked in too.
function Save-RecoveryKey([string]$Path) {
    $full = [IO.Path]::GetFullPath($Path)
    if ([IO.Path]::GetPathRoot($full).TrimEnd('\').Equals($env:SystemDrive, [StringComparison]::OrdinalIgnoreCase)) {
        throw "Save it somewhere other than drive $env:SystemDrive`: that's the drive this key unlocks, so a copy there can't help. A USB stick works, or a drive that isn't encrypted with this key."
    }
    $keys = @(Get-RecoveryKeys)
    if (-not $keys.Count) {
        throw "Windows has no recovery key for drive $env:SystemDrive that roomie can read. Look for it with $((Get-RecoveryKeyHome).Where) before you continue."
    }
    [IO.File]::WriteAllText($full, (Get-RecoveryKeyText $keys $env:COMPUTERNAME (Get-Date)), (New-Object Text.UTF8Encoding($false)))
    # Where, never what: the log goes into bug reports.
    Write-Log "Saved the BitLocker recovery key ($($keys.Count)) to a file the user chose."
    $keys.Count
}

# The key that opens the one-time boot menu, by maker.
function Get-BootMenuKey {
    $maker = try { (Get-CimInstance Win32_ComputerSystem).Manufacturer } catch { '' }
    switch -Regex ($maker) {
        'Micro-Star|MSI' { return 'F11' }
        'ASUS' { return 'F8' }
        'Hewlett|HP' { return 'F9' }
        'Acer|Dell|Lenovo|Gigabyte|Toshiba|Razer|Dynabook' { return 'F12' }
    }
    'F12, F11, F9 or Esc'
}

function Suspend-BitLockerForSetup {
    if (Test-BitLockerOn) {
        # Changing boot entries can make BitLocker ask for the recovery key; pause it for a few restarts.
        Write-Log 'BitLocker is on; pausing it for the next 3 restarts.'
        & manage-bde.exe -protectors -disable $env:SystemDrive -RebootCount 3 | Out-Null
        if ($LASTEXITCODE -ne 0) { throw 'Could not pause BitLocker. Turn off "Device encryption" in Settings and try again.' }
        return $true
    }
    $false
}

# roomie can restart many times, and turning off Secure Boot makes BitLocker ask for the
# recovery key unless it's paused at that moment. So each restart starts a fresh count.
function Suspend-BitLockerForRestart($State) {
    if (Test-BitLockerOn) {
        [void](Suspend-BitLockerForSetup)
        $State | Add-Member -NotePropertyName BitLockerPaused -NotePropertyValue $true -Force
    } elseif ($State.BitLockerPaused) {
        & manage-bde.exe -protectors -disable $env:SystemDrive -RebootCount 3 | Out-Null
        if ($LASTEXITCODE -ne 0) { Write-Log 'Could not extend the BitLocker pause.' }
    }
}

function Resume-BitLockerAfterUndo {
    & manage-bde.exe -protectors -enable $env:SystemDrive | Out-Null
    if ($LASTEXITCODE -eq 0) { Write-Log 'Turned BitLocker back on.'; return $true }
    Write-Log 'Could not turn BitLocker back on; Windows does so itself after a few restarts.'
    $false
}

$PowerKey = 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power'

function Get-FastStartup {
    (Get-ItemProperty -Path $PowerKey -Name HiberbootEnabled -ErrorAction SilentlyContinue).HiberbootEnabled
}

function Disable-FastStartup {
    # Fast Startup leaves Windows half-asleep, which confuses Linux installers.
    Set-ItemProperty -Path $PowerKey -Name HiberbootEnabled -Value 0 -Type DWord
    Write-Log 'Turned off Windows Fast Startup.'
}

function Restore-FastStartup {
    Set-ItemProperty -Path $PowerKey -Name HiberbootEnabled -Value 1 -Type DWord
    Write-Log 'Turned Windows Fast Startup back on.'
}
