# USB Doctor - core engine (no user interface)
# FieldBuilt · by Ahmed Hassan · https://github.com/ahassan22
#
# Every function here works on ONE removable disk chosen by number, and refuses
# to touch a disk that is the system/boot disk or is not on a USB/SD bus.
# Results are returned as "findings": @{ Key; Status; Args } so the window can
# show them in Arabic or English. Status is one of: ok, fixed, info, warn, bad.

$script:AllowedBus  = @('USB', 'SD', 'MMC')
$script:CarMaxMB    = 32000          # largest FAT32 partition Windows will format, and what most car units accept
$script:CarLabel    = 'FIELDBUILT'   # FAT32 labels: 11 characters at most
$script:DataLabel   = 'AhmedHassanData'
$script:PartLabel   = 'AhmedHassan'   # parts made by the Split window: AhmedHassan1, AhmedHassan2, ...
$script:TestMagic   = 'FBUSBDOC'
$script:LogFile     = Join-Path $env:APPDATA 'USBDoctor\log.txt'
$script:ChkScanMaxSec = 1200        # 20 min: an error scan longer than this is stopped and skipped
$script:ChkFixMaxSec  = 2400        # 40 min for a repair pass

if (-not ('FBIO' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;

// Reads a file straight from the flash drive, bypassing Windows' memory cache,
// so a write test sees what the flash really stored (no dismount needed).
public sealed class FBReader : IDisposable {
    [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    static extern SafeFileHandle CreateFileW(string name, uint access, uint share, IntPtr sa, uint disp, uint flags, IntPtr tmpl);
    [DllImport("kernel32.dll", SetLastError = true)]
    static extern bool ReadFile(SafeFileHandle h, IntPtr buf, uint toRead, out uint read, IntPtr ov);
    [DllImport("kernel32.dll", SetLastError = true)]
    static extern IntPtr VirtualAlloc(IntPtr addr, UIntPtr size, uint type, uint protect);
    [DllImport("kernel32.dll", SetLastError = true)]
    static extern bool VirtualFree(IntPtr addr, UIntPtr size, uint type);

    SafeFileHandle h; IntPtr mem = IntPtr.Zero; int cap;
    public FBReader(string path) {
        cap = 1048576;
        // GENERIC_READ, FILE_SHARE_READ, OPEN_EXISTING, FILE_FLAG_NO_BUFFERING | FILE_FLAG_SEQUENTIAL_SCAN
        h = CreateFileW(path, 0x80000000, 1, IntPtr.Zero, 3, 0x20000000 | 0x08000000, IntPtr.Zero);
        if (h.IsInvalid) throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error());
        mem = VirtualAlloc(IntPtr.Zero, (UIntPtr)(uint)cap, 0x3000, 4);   // page-aligned, as unbuffered reads require
        if (mem == IntPtr.Zero) { h.Dispose(); throw new OutOfMemoryException(); }
    }
    // dest.Length must be a multiple of 4096
    public int Read(byte[] dest) {
        int total = 0;
        while (total < dest.Length) {
            uint want = (uint)Math.Min(cap, dest.Length - total);
            uint got;
            if (!ReadFile(h, mem, want, out got, IntPtr.Zero)) throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error());
            if (got == 0) break;
            Marshal.Copy(mem, dest, total, (int)got);
            total += (int)got;
        }
        return total;
    }
    public void Dispose() {
        if (mem != IntPtr.Zero) { VirtualFree(mem, UIntPtr.Zero, 0x8000); mem = IntPtr.Zero; }
        if (h != null) h.Dispose();
    }
}

public static class FBIO {
    // Opens a file for writing that goes straight to the flash (no delayed write cache).
    // Done in C# because PowerShell 5.1 cannot pick between FileStream's 6-argument constructors.
    public static System.IO.FileStream OpenWriteThrough(string path) {
        return new System.IO.FileStream(path, System.IO.FileMode.Create, System.IO.FileAccess.Write,
            System.IO.FileShare.None, 1048576, System.IO.FileOptions.WriteThrough);
    }
}

public static class FBBlock {
    // Fills a 1 MB block with data unique to (file, block), so a fake drive that
    // wraps around and overwrites earlier data is caught on read-back.
    public static void Fill(byte[] b, int file, int block) {
        ulong s = ((ulong)(uint)file << 32) ^ (uint)block ^ 0x9E3779B97F4A7C15UL;
        for (int i = 0; i < b.Length; i += 8) {
            s ^= s << 13; s ^= s >> 7; s ^= s << 17;
            for (int k = 0; k < 8 && i + k < b.Length; k++) b[i + k] = (byte)(s >> (8 * k));
        }
        byte[] m = System.Text.Encoding.ASCII.GetBytes("FBUSBDOC");
        Array.Copy(m, 0, b, 0, 8);
        Array.Copy(BitConverter.GetBytes(file), 0, b, 8, 4);
        Array.Copy(BitConverter.GetBytes(block), 0, b, 12, 4);
    }
    public static bool Check(byte[] got, byte[] scratch, int file, int block) {
        Fill(scratch, file, block);
        for (int i = 0; i < got.Length; i++) if (got[i] != scratch[i]) return false;
        return true;
    }
}
'@
}

function New-Finding([string]$Key, [string]$Status, [object[]]$FArgs = @()) {
    Write-FBLog ("finding " + $Status + " " + $Key + $(if ($FArgs.Count) { ' [' + ($FArgs -join ' | ') + ']' } else { '' }))
    return @{ Key = $Key; Status = $Status; Args = $FArgs }
}

# One line per event, with the time, so a stuck or slow step can be found later.
function Write-FBLog([string]$Message) {
    try {
        $dir = Split-Path -Parent $script:LogFile
        if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
        if ((Test-Path $script:LogFile) -and (Get-Item $script:LogFile).Length -gt 1MB) { Remove-Item $script:LogFile -Force }
        Add-Content -Path $script:LogFile -Value ((Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + '  ' + $Message) -Encoding UTF8
    } catch { }
}

# Sets the step shown in the window, and stops the work here if the user pressed Stop.
function Set-Step([string]$Key, $Sync) {
    if ($Sync) {
        if ($Sync.Cancel) { Write-FBLog 'stopped by user'; throw 'FB_CANCEL' }
        $Sync.Step = $Key
    }
    Write-FBLog ('step ' + $Key)
}

function Test-HasLetter($Partition) {
    try { return ([int][char]$Partition.DriveLetter -gt 0) } catch { return $false }
}

function Format-Size([double]$bytes) {
    if ($bytes -ge 1GB) { return ('{0:N1} GB' -f ($bytes / 1GB)) }
    if ($bytes -ge 1MB) { return ('{0:N0} MB' -f ($bytes / 1MB)) }
    return ('{0:N0} KB' -f ($bytes / 1KB))
}

# ---------------------------------------------------------------- listing
function Get-UsbDrives {
    $out = @()
    $disks = @(Get-Disk -ErrorAction SilentlyContinue | Where-Object {
        ($script:AllowedBus -contains [string]$_.BusType) -and -not $_.IsSystem -and -not $_.IsBoot })
    $wmi = @{}
    try { Get-CimInstance Win32_DiskDrive -ErrorAction Stop | ForEach-Object { $wmi[[int]$_.Index] = $_ } } catch { }
    foreach ($d in $disks) {
        $letters = @(); $fs = @()
        try {
            foreach ($p in @(Get-Partition -DiskNumber $d.Number -ErrorAction Stop)) {
                if (Test-HasLetter $p) { $letters += ([string]$p.DriveLetter + ':') }
                try { $v = Get-Volume -Partition $p -ErrorAction Stop; if ($v.FileSystem) { $fs += $v.FileSystem } } catch { }
            }
        } catch { }
        $arrival = [datetime]::MinValue
        if ($wmi.ContainsKey([int]$d.Number)) {
            try {
                $p = Get-PnpDeviceProperty -InstanceId $wmi[[int]$d.Number].PNPDeviceID -KeyName 'DEVPKEY_Device_LastArrivalDate' -ErrorAction Stop
                if ($p.Data) { $arrival = [datetime]$p.Data }
            } catch { }
        }
        $out += [pscustomobject]@{
            Number = [int]$d.Number; Model = ([string]$d.FriendlyName).Trim(); Size = [double]$d.Size
            Serial = ([string]$d.SerialNumber).Trim(); UniqueId = [string]$d.UniqueId; Bus = [string]$d.BusType
            Letters = ($letters -join ' '); FileSystems = (($fs | Select-Object -Unique) -join ', '); Arrival = $arrival
        }
    }
    return $out
}

# Cheap signature used by the window to notice a flash being plugged in or pulled out.
function Get-UsbSignature {
    try {
        $ids = @(Get-CimInstance Win32_DiskDrive -ErrorAction Stop | ForEach-Object { [string]$_.PNPDeviceID + '|' + [string]$_.Size })
        $vols = @([System.IO.DriveInfo]::GetDrives() | ForEach-Object { $_.Name })
        return (($ids | Sort-Object) -join ';') + '#' + (($vols | Sort-Object) -join ';')
    } catch { return '' }
}

function Get-SafeDisk([int]$Number, [string]$UniqueId) {
    $d = Get-Disk -Number $Number -ErrorAction SilentlyContinue
    if (-not $d) { return $null }
    if ($d.IsSystem -or $d.IsBoot) { throw "Refused: disk $Number is a system disk." }
    if ($script:AllowedBus -notcontains [string]$d.BusType) { throw "Refused: disk $Number is not a removable USB/SD disk." }
    if ($UniqueId -and $d.UniqueId -and ($d.UniqueId -ne $UniqueId)) { throw "Refused: the selected flash drive changed. Please choose it again." }
    return $d
}

function Get-LetteredVolumes([int]$Number) {
    $vols = @()
    foreach ($p in @(Get-Partition -DiskNumber $Number -ErrorAction SilentlyContinue)) {
        if (-not (Test-HasLetter $p)) { continue }
        $v = $null; try { $v = Get-Volume -Partition $p -ErrorAction Stop } catch { }
        $vols += [pscustomobject]@{ Letter = [string]$p.DriveLetter; Partition = $p; Volume = $v }
    }
    return $vols
}

# ---------------------------------------------------------------- small helpers
# Was this error caused by the flash drive (I/O, device, disk full), or by USB Doctor itself?
# Only device errors may ever lead to a "needs formatting" verdict.
function Test-DeviceError($ErrorRecord) {
    $ex = $ErrorRecord.Exception
    while ($ex -and $ex.InnerException -and -not ($ex -is [System.IO.IOException]) -and -not ($ex -is [System.ComponentModel.Win32Exception])) { $ex = $ex.InnerException }
    # "invalid parameter" from Windows means USB Doctor asked wrongly, not that the flash failed
    if (($ex -is [System.ComponentModel.Win32Exception]) -and $ex.NativeErrorCode -eq 87) { return $false }
    return (($ex -is [System.IO.IOException]) -or ($ex -is [System.ComponentModel.Win32Exception]) -or ($ex -is [System.UnauthorizedAccessException]))
}

function Test-QuickWrite([string]$Letter) {
    # Writes 16 MB straight to the flash, then reads it back without Windows' cache.
    # Returns 'ok', 'mismatch', 'ioerror' (the flash failed), 'nospace', or 'testerror' (USB Doctor's own fault).
    $root = $Letter + ':\'
    try {
        $free = (Get-Volume -DriveLetter $Letter -ErrorAction Stop).SizeRemaining
        if ($free -lt 20MB) { return 'nospace' }
    } catch { Write-FBLog ('write test: cannot read free space: ' + $_.Exception.Message); return 'testerror' }
    $path = Join-Path $root 'FB_QUICKTEST.tmp'
    $buf = New-Object byte[] (1MB); $chk = New-Object byte[] (1MB)
    $fs = $null
    try {
        $fs = [FBIO]::OpenWriteThrough($path)
        for ($i = 0; $i -lt 16; $i++) { [FBBlock]::Fill($buf, -1, $i); $fs.Write($buf, 0, $buf.Length) }
        $fs.Flush(); $fs.Close(); $fs = $null
    } catch {
        $kind = $(if (Test-DeviceError $_) { 'ioerror' } else { 'testerror' })
        Write-FBLog ('write test: write failed (' + $kind + '): ' + $_.Exception.Message)
        if ($fs) { try { $fs.Close() } catch { } }
        Remove-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
        return $kind
    }
    $result = 'ok'
    $r = $null
    try {
        $r = [FBReader]::new($path)
        for ($i = 0; $i -lt 16; $i++) {
            $n = $r.Read($buf)
            if ($n -ne $buf.Length -or -not [FBBlock]::Check($buf, $chk, -1, $i)) { $result = 'mismatch'; break }
        }
    } catch {
        $result = $(if (Test-DeviceError $_) { 'ioerror' } else { 'testerror' })
        Write-FBLog ('write test: read failed (' + $result + '): ' + $_.Exception.Message)
    }
    finally { if ($r) { $r.Dispose() } }
    Remove-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
    Write-FBLog ('write test ' + $Letter + ': ' + $result)
    return $result
}

function Get-ShortcutTarget([string]$Path) {
    try {
        $sh = New-Object -ComObject WScript.Shell
        $l = $sh.CreateShortcut($Path)
        return @{ Target = [string]$l.TargetPath; Args = [string]$l.Arguments }
    } catch { return @{ Target = ''; Args = '' } }
}

# Removes the common "files turned into shortcuts" infection on one volume.
# Only acts when a malicious shortcut or autorun.inf is actually found.
function Repair-ShortcutVirus([string]$Letter) {
    $root = $Letter + ':\'
    $bad = 0; $restored = 0
    $launchers = 'cmd\.exe|wscript\.exe|cscript\.exe|rundll32\.exe|powershell\.exe|mshta\.exe|regsvr32\.exe'
    $items = @(Get-ChildItem -LiteralPath $root -Force -ErrorAction SilentlyContinue)
    $scripts = @()
    $infected = $false
    foreach ($i in $items) {
        if ($i.PSIsContainer) { continue }
        if ($i.Name -ieq 'autorun.inf') { $infected = $true; continue }
        if ($i.Extension -ieq '.lnk') {
            $t = Get-ShortcutTarget $i.FullName
            if ($t.Target -match $launchers -or $t.Args -match '\.(vbs|vbe|js|jse|wsf|bat|cmd|exe|dll)\b') {
                $infected = $true
                foreach ($m in [regex]::Matches($t.Args, '[^\s"]+\.(vbs|vbe|js|jse|wsf|bat|cmd|exe|dll)', 'IgnoreCase')) {
                    $scripts += $m.Value
                }
            }
        }
    }
    if (-not $infected) { return $null }
    foreach ($i in $items) {
        if ($i.PSIsContainer) { continue }
        if ($i.Name -ieq 'autorun.inf') { Remove-Item -LiteralPath $i.FullName -Force -ErrorAction SilentlyContinue; $bad++; continue }
        if ($i.Extension -ieq '.lnk') {
            $t = Get-ShortcutTarget $i.FullName
            if ($t.Target -match $launchers -or $t.Args -match '\.(vbs|vbe|js|jse|wsf|bat|cmd|exe|dll)\b') {
                Remove-Item -LiteralPath $i.FullName -Force -ErrorAction SilentlyContinue; $bad++
            }
        }
    }
    # delete only the script files the bad shortcuts pointed to, and only on this flash
    foreach ($s in ($scripts | Select-Object -Unique)) {
        $p = $s.Trim('"')
        if (-not [System.IO.Path]::IsPathRooted($p)) { $p = Join-Path $root $p }
        if ($p.ToUpper().StartsWith($root.ToUpper()) -and (Test-Path -LiteralPath $p)) {
            Remove-Item -LiteralPath $p -Force -ErrorAction SilentlyContinue; $bad++
        }
    }
    # bring back the user's hidden files and folders
    $skip = @('System Volume Information', '$RECYCLE.BIN')
    foreach ($i in @(Get-ChildItem -LiteralPath $root -Force -ErrorAction SilentlyContinue)) {
        if ($skip -contains $i.Name) { continue }
        $all = @($i)
        if ($i.PSIsContainer) { $all += @(Get-ChildItem -LiteralPath $i.FullName -Force -Recurse -ErrorAction SilentlyContinue) }
        foreach ($x in $all) {
            $a = $x.Attributes
            if (($a -band [IO.FileAttributes]::Hidden) -or ($a -band [IO.FileAttributes]::System)) {
                try {
                    $x.Attributes = ($a -band (-bnot ([IO.FileAttributes]::Hidden -bor [IO.FileAttributes]::System)))
                    $restored++
                } catch { }
            }
        }
    }
    return @{ Removed = $bad; Restored = $restored }
}

function Invoke-Chkdsk([string]$Letter, [switch]$Fix, $Sync) {
    # Exit codes: 0 = no errors, 1 = errors fixed, 2 = cleanup done / needs /f, 3 = errors not fixed or could not check
    # Returns -1 when it ran too long and was stopped.
    $argList = @(($Letter + ':'))
    if ($Fix) { $argList += '/f'; $argList += '/x' }
    $inFile = Join-Path $env:TEMP 'fb_chkdsk_in.txt'
    Set-Content -Path $inFile -Value @('Y', 'Y', 'Y', 'Y', 'Y') -Encoding ASCII      # answers chkdsk's yes/no questions with yes
    $p = Start-Process -FilePath 'chkdsk.exe' -ArgumentList $argList -NoNewWindow -PassThru `
        -RedirectStandardOutput (Join-Path $env:TEMP 'fb_chkdsk.txt') -RedirectStandardInput $inFile
    $null = $p.Handle                                   # keeps the exit code readable after it ends
    $max = $(if ($Fix) { $script:ChkFixMaxSec } else { $script:ChkScanMaxSec })
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    while (-not $p.WaitForExit(500)) {
        # a scan only reads, so it can be stopped at once; a repair is left to finish
        if (-not $Fix -and $Sync -and $Sync.Cancel) { try { $p.Kill() } catch { }; Write-FBLog 'stopped by user'; throw 'FB_CANCEL' }
        if ($sw.Elapsed.TotalSeconds -gt $max) { try { $p.Kill() } catch { }; Write-FBLog ("chkdsk $Letter timed out"); return -1 }
    }
    Write-FBLog ("chkdsk $Letter" + $(if ($Fix) { ' /f' } else { '' }) + " exit " + $p.ExitCode + " after " + [int]$sw.Elapsed.TotalSeconds + "s")
    return $p.ExitCode
}

# ---------------------------------------------------------------- phase 1: check and repair without erasing
function Invoke-CheckAndRepair([int]$Number, [string]$UniqueId, [string]$Mode, $Sync) {
    $f = New-Object System.Collections.ArrayList
    $state = @{ NeedsFormat = $false; FormatReason = ''; Hardware = $false; HardwareReason = ''; Readable = $false }
    function Step($k) { Set-Step $k $Sync }

    Step 'st_reading'
    $d = Get-SafeDisk $Number $UniqueId
    if (-not $d) { [void]$f.Add((New-Finding 'hw_gone' 'bad')); $state.Hardware = $true; $state.HardwareReason = 'gone'; return @{ Findings = $f; State = $state } }
    [void]$f.Add((New-Finding 'info_drive' 'info' @($d.FriendlyName, (Format-Size $d.Size))))

    # 1. no media / zero size: the controller answers but the memory chip does not
    if ([double]$d.Size -le 0 -or [string]$d.OperationalStatus -match 'No Media') {
        [void]$f.Add((New-Finding 'hw_nomedia' 'bad')); $state.Hardware = $true; $state.HardwareReason = 'nomedia'
        return @{ Findings = $f; State = $state }
    }
    if ([double]$d.Size -lt 64MB) {
        [void]$f.Add((New-Finding 'hw_tiny' 'bad' @((Format-Size $d.Size)))); $state.Hardware = $true; $state.HardwareReason = 'tiny'
        return @{ Findings = $f; State = $state }
    }

    # 2. offline
    if ($d.IsOffline) {
        try { Set-Disk -Number $Number -IsOffline $false -ErrorAction Stop | Out-Null; [void]$f.Add((New-Finding 'fix_online' 'fixed')) }
        catch { [void]$f.Add((New-Finding 'bad_online' 'bad')) }
    }

    # 3. write protection
    Step 'st_protect'
    $polKey = 'HKLM:\SYSTEM\CurrentControlSet\Control\StorageDevicePolicies'
    try {
        $wp = (Get-ItemProperty -Path $polKey -Name WriteProtect -ErrorAction Stop).WriteProtect
        if ($wp -eq 1) {
            Set-ItemProperty -Path $polKey -Name WriteProtect -Value 0 | Out-Null
            [void]$f.Add((New-Finding 'fix_policy' 'fixed'))
        }
    } catch { }
    $d = Get-SafeDisk $Number $UniqueId
    if ($d.IsReadOnly) {
        try { Set-Disk -Number $Number -IsReadOnly $false -ErrorAction Stop | Out-Null } catch { Write-FBLog ('Set-Disk readonly: ' + $_.Exception.Message) }
        $d = Get-SafeDisk $Number $UniqueId
        if ($d.IsReadOnly) {
            # second way, the one diskpart uses; it changes only the read-only flag, nothing else
            [void](Invoke-Diskpart @("select disk $Number", 'attributes disk clear readonly', 'exit') 60)
            Start-Sleep -Seconds 1
            $d = Get-SafeDisk $Number $UniqueId
        }
        if ($d.IsReadOnly) {
            [void]$f.Add((New-Finding 'hw_readonly' 'bad')); $state.Hardware = $true; $state.HardwareReason = 'readonly'
            return @{ Findings = $f; State = $state }
        }
        [void]$f.Add((New-Finding 'fix_readonly' 'fixed'))
    } else { [void]$f.Add((New-Finding 'ok_writable' 'ok')) }

    # 4. partition table
    Step 'st_layout'
    if ([string]$d.PartitionStyle -eq 'RAW') {
        [void]$f.Add((New-Finding 'need_uninit' 'warn')); $state.NeedsFormat = $true; $state.FormatReason = 'uninit'
        return @{ Findings = $f; State = $state }
    }
    $parts = @(Get-Partition -DiskNumber $Number -ErrorAction SilentlyContinue | Where-Object { $_.Type -notmatch 'Reserved' })
    if ($parts.Count -eq 0) {
        [void]$f.Add((New-Finding 'need_nopart' 'warn')); $state.NeedsFormat = $true; $state.FormatReason = 'nopart'
        return @{ Findings = $f; State = $state }
    }

    # 5. drive letters
    foreach ($p in $parts) {
        if (-not (Test-HasLetter $p)) {
            try { Add-PartitionAccessPath -DiskNumber $Number -PartitionNumber $p.PartitionNumber -AssignDriveLetter -ErrorAction Stop | Out-Null
                  [void]$f.Add((New-Finding 'fix_letter' 'fixed')) } catch { }
        }
    }
    Start-Sleep -Milliseconds 800
    $vols = @(Get-LetteredVolumes $Number)

    # 6. file systems
    Step 'st_fs'
    $rawCount = 0
    foreach ($v in $vols) {
        $fsName = if ($v.Volume) { [string]$v.Volume.FileSystem } else { '' }
        if (-not $fsName -or $fsName -eq 'RAW' -or $fsName -eq 'Unknown') { $rawCount++ }
    }
    if ($vols.Count -eq 0 -or $rawCount -eq $vols.Count) {
        [void]$f.Add((New-Finding 'need_raw' 'warn')); $state.NeedsFormat = $true; $state.FormatReason = 'raw'
        return @{ Findings = $f; State = $state }
    }
    $state.Readable = $true

    # 7. does the layout fit where it will be used? This is quick, and if the answer is
    #    "needs formatting" anyway, the slow checks below are pointless and are skipped.
    Step 'st_usage'
    $p1 = $parts | Sort-Object Offset | Select-Object -First 1
    $v1 = $null; try { $v1 = Get-Volume -Partition $p1 -ErrorAction Stop } catch { }
    $fs1 = if ($v1) { [string]$v1.FileSystem } else { '' }
    $used = ($parts | Measure-Object -Property Size -Sum).Sum
    if ($Mode -eq 'car') {
        # car units need FAT32 on an MBR-style drive; many cannot read GPT-style drives at all
        if ($fs1 -ne 'FAT32' -or [string]$d.PartitionStyle -eq 'GPT') {
            [void]$f.Add((New-Finding 'need_car_fs' 'warn' @($fs1))); if (-not $state.NeedsFormat) { $state.NeedsFormat = $true; $state.FormatReason = 'car_fs' }
        } elseif ([double]$p1.Size -gt ($script:CarMaxMB * 1MB + 64MB)) {
            [void]$f.Add((New-Finding 'need_car_size' 'warn' @((Format-Size $p1.Size)))); if (-not $state.NeedsFormat) { $state.NeedsFormat = $true; $state.FormatReason = 'car_size' }
        } else {
            [void]$f.Add((New-Finding 'ok_car' 'ok'))
            # a car layout made by an older USB Doctor: give its data part the current name (nothing is erased)
            $sorted = @($parts | Sort-Object Offset)
            if ($sorted.Count -eq 2 -and $v1 -and [string]$v1.FileSystemLabel -eq 'FIELDBUILT') {
                $v2 = $null; try { $v2 = Get-Volume -Partition $sorted[1] -ErrorAction Stop } catch { }
                if ($v2 -and [string]$v2.FileSystemLabel -eq 'FieldBuilt Data') {
                    try {
                        Set-Volume -Path $v2.Path -NewFileSystemLabel $script:DataLabel -ErrorAction Stop | Out-Null
                        [void]$f.Add((New-Finding 'fix_rename' 'fixed' @($script:DataLabel)))
                    } catch { Write-FBLog ('rename data part: ' + $_.Exception.Message) }
                }
            }
        }
    } else {
        if ($parts.Count -gt 1) {
            # for a computer, one part with all the space is simpler; offer to merge
            [void]$f.Add((New-Finding 'need_merge' 'warn' @($parts.Count))); if (-not $state.NeedsFormat) { $state.NeedsFormat = $true; $state.FormatReason = 'merge' }
        } elseif (([double]$d.Size - [double]$used) -gt 1GB) {
            [void]$f.Add((New-Finding 'need_capacity' 'warn' @((Format-Size $used), (Format-Size $d.Size)))); if (-not $state.NeedsFormat) { $state.NeedsFormat = $true; $state.FormatReason = 'capacity' }
        } else { [void]$f.Add((New-Finding 'ok_pc' 'ok')) }
    }
    if ($state.NeedsFormat) {
        Write-FBLog 'format needed for this use: skipping the error scan and write test'
        return @{ Findings = $f; State = $state }
    }

    # 8. file system errors (check first without changing anything, repair only when needed)
    Step 'st_errors'
    foreach ($v in $vols) {
        if (-not $v.Volume -or -not $v.Volume.FileSystem -or $v.Volume.FileSystem -eq 'RAW') { continue }
        $code = Invoke-Chkdsk $v.Letter -Sync $Sync
        if ($code -eq 0) { [void]$f.Add((New-Finding 'ok_fs' 'ok' @(($v.Letter + ':')))); continue }
        if ($code -eq -1) { [void]$f.Add((New-Finding 'chk_timeout' 'info' @(($v.Letter + ':')))); continue }
        Step 'st_fixing'
        $code2 = Invoke-Chkdsk $v.Letter -Fix -Sync $Sync
        if ($code2 -ge 0 -and $code2 -le 2) { [void]$f.Add((New-Finding 'fix_fs' 'fixed' @(($v.Letter + ':')))) }
        else { [void]$f.Add((New-Finding 'need_fs' 'warn' @(($v.Letter + ':')))); $state.NeedsFormat = $true; $state.FormatReason = 'fserrors' }
        Step 'st_errors'
    }

    # 9. shortcut virus
    Step 'st_virus'
    $anyVirus = $false
    foreach ($v in $vols) {
        $r = Repair-ShortcutVirus $v.Letter
        if ($r) { $anyVirus = $true; [void]$f.Add((New-Finding 'fix_virus' 'fixed' @(($v.Letter + ':'), $r.Removed, $r.Restored))) }
    }
    if (-not $anyVirus) { [void]$f.Add((New-Finding 'ok_virus' 'ok')) }

    # 10. quick write test
    Step 'st_write'
    $first = $vols[0]
    $wt = Test-QuickWrite $first.Letter
    switch ($wt) {
        'ok'       { [void]$f.Add((New-Finding 'ok_write' 'ok')) }
        'nospace'  { [void]$f.Add((New-Finding 'info_full' 'info')) }
        'mismatch' { [void]$f.Add((New-Finding 'hw_mismatch' 'bad')); $state.Hardware = $true; $state.HardwareReason = 'mismatch' }
        'ioerror'  { [void]$f.Add((New-Finding 'need_io' 'warn')); $state.NeedsFormat = $true; $state.FormatReason = 'io' }
        default    { [void]$f.Add((New-Finding 'test_error' 'info')) }      # USB Doctor's own fault: never a reason to format
    }
    return @{ Findings = $f; State = $state }
}

# ---------------------------------------------------------------- separate button: copy the files to the computer
# Copies every readable file to $Dest, with live progress in $Sync (CopyDone / CopyTotal bytes).
# Never changes anything on the flash drive.
function Copy-DriveFiles([int]$Number, [string]$UniqueId, [string]$Dest, $Sync) {
    $f = New-Object System.Collections.ArrayList
    $d = Get-SafeDisk $Number $UniqueId
    if (-not $d) { [void]$f.Add((New-Finding 'hw_gone' 'bad')); return @{ Findings = $f; Copied = 0; Dest = $Dest } }
    $vols = @(Get-LetteredVolumes $Number | Where-Object { $_.Volume -and $_.Volume.FileSystem -and $_.Volume.FileSystem -ne 'RAW' })
    Set-Step 'st_copy_scan' $Sync

    $skip = @('System Volume Information', '$RECYCLE.BIN')
    $list = New-Object System.Collections.ArrayList
    $total = [double]0
    foreach ($v in $vols) {
        $root = $v.Letter + ':\'
        $stack = New-Object System.Collections.Stack
        $stack.Push($root)
        while ($stack.Count -gt 0) {
            if ($Sync -and $Sync.Cancel) { break }
            $dir = [string]$stack.Pop()
            try {
                foreach ($sub in [System.IO.Directory]::GetDirectories($dir)) {
                    if ($dir -eq $root -and ($skip -contains [System.IO.Path]::GetFileName($sub))) { continue }
                    $stack.Push($sub)
                }
            } catch { }
            try {
                foreach ($fp in [System.IO.Directory]::GetFiles($dir)) {
                    $len = [double](New-Object System.IO.FileInfo($fp)).Length
                    [void]$list.Add(@{ Src = $fp; Root = $root; Letter = $v.Letter; Len = $len }); $total += $len
                }
            } catch { }
        }
    }
    Write-FBLog ("copy: " + $list.Count + " files, " + (Format-Size $total) + " -> " + $Dest)
    if ($Sync -and $Sync.Cancel) { return @{ Findings = $f; Copied = 0; Dest = $Dest; Cancelled = $true } }
    if ($list.Count -eq 0) { [void]$f.Add((New-Finding 'copy_empty' 'info')); return @{ Findings = $f; Copied = 0; Dest = $Dest } }

    # enough room on the computer? (check before copying anything)
    $freePc = [double]-1
    try { $freePc = [double](New-Object System.IO.DriveInfo([System.IO.Path]::GetPathRoot($Dest))).AvailableFreeSpace } catch { }
    Write-FBLog ('computer free space: ' + (Format-Size $freePc))
    if ($freePc -ge 0 -and $freePc -lt ($total + 200MB)) {
        [void]$f.Add((New-Finding 'copy_nospace' 'bad' @((Format-Size $total), (Format-Size ([Math]::Max(0, $freePc))))))
        return @{ Findings = $f; Copied = 0; Dest = $Dest; NoSpace = $true }
    }

    if ($Sync) { $Sync.CopyTotal = $total; $Sync.CopyDone = [double]0 }
    Set-Step 'st_copy' $Sync
    $diskFull = $false
    $multi = ($vols.Count -gt 1)
    $buf = New-Object byte[] (4MB)
    $doneB = [double]0; $ok = 0; $fail = 0; $cancel = $false
    foreach ($it in $list) {
        if ($Sync -and $Sync.Cancel) { $cancel = $true; break }
        $base = $Dest; if ($multi) { $base = Join-Path $Dest ('Drive_' + $it.Letter) }
        $dst = Join-Path $base $it.Src.Substring($it.Root.Length)
        $in = $null; $out = $null
        try {
            [void][System.IO.Directory]::CreateDirectory([System.IO.Path]::GetDirectoryName($dst))
            $in = [System.IO.File]::Open($it.Src, 'Open', 'Read', 'ReadWrite')
            $out = [System.IO.File]::Open($dst, 'Create', 'Write', 'None')
            while (($n = $in.Read($buf, 0, $buf.Length)) -gt 0) {
                $out.Write($buf, 0, $n); $doneB += $n
                if ($Sync) { $Sync.CopyDone = $doneB; if ($Sync.Cancel) { $cancel = $true; break } }
            }
            $out.Close(); $out = $null; $in.Close(); $in = $null
            if ($cancel) { Remove-Item -LiteralPath $dst -Force -ErrorAction SilentlyContinue; break }
            try { [System.IO.File]::SetLastWriteTime($dst, [System.IO.File]::GetLastWriteTime($it.Src)) } catch { }
            $ok++
        } catch {
            $fail++; Write-FBLog ('copy failed: ' + $it.Src + ' - ' + $_.Exception.Message)
            # the computer's disk is full: stop at once instead of failing on every file
            $ex = $_.Exception; while ($ex.InnerException) { $ex = $ex.InnerException }
            if ($ex.HResult -eq -2147024784 -or $ex.HResult -eq -2147024857) { $diskFull = $true }
        } finally {
            if ($out) { try { $out.Close() } catch { } }
            if ($in) { try { $in.Close() } catch { } }
        }
        if ($diskFull) { Remove-Item -LiteralPath $dst -Force -ErrorAction SilentlyContinue; break }
    }
    if ($diskFull) {
        $freeNow = [double]0
        try { $freeNow = [double](New-Object System.IO.DriveInfo([System.IO.Path]::GetPathRoot($Dest))).AvailableFreeSpace } catch { }
        Write-FBLog 'copy stopped: the computer disk is full'
        [void]$f.Add((New-Finding 'copy_nospace' 'bad' @((Format-Size $total), (Format-Size $freeNow))))
        return @{ Findings = $f; Copied = $ok; Dest = $Dest; NoSpace = $true }
    }
    Write-FBLog ("copy done: ok $ok, failed $fail, stopped $cancel")
    if ($cancel) { [void]$f.Add((New-Finding 'copy_cancel' 'warn' @($Dest))) }
    elseif ($fail -gt 0) { [void]$f.Add((New-Finding 'warn_copy' 'warn' @($ok, $fail, $Dest))) }
    else { [void]$f.Add((New-Finding 'ok_copy' 'ok' @($ok, $Dest))) }
    return @{ Findings = $f; Copied = $ok; Dest = $Dest; Cancelled = $cancel }
}

# ---------------------------------------------------------------- phase 2: wipe and rebuild
# Everything is done by one diskpart script: it is the tool Windows itself trusts with
# flash drives, and it handles drives the Storage cmdlets refuse to initialize.
function Get-RebuildPlan([string]$Mode, [double]$Size) {
    $cap = [double]$script:CarMaxMB * 1MB
    if ($Mode -eq 'car') {
        if ($Size -gt ($cap + 1GB)) {
            return @(@{ SizeMB = $script:CarMaxMB; Fs = 'fat32'; Label = $script:CarLabel }, @{ SizeMB = 0; Fs = 'ntfs'; Label = $script:DataLabel })
        } elseif ($Size -gt $cap) {
            return @(@{ SizeMB = $script:CarMaxMB; Fs = 'fat32'; Label = $script:CarLabel })   # FAT32 cannot be larger
        } else {
            return @(@{ SizeMB = 0; Fs = 'fat32'; Label = $script:CarLabel })
        }
    }
    return @(@{ SizeMB = 0; Fs = 'exfat'; Label = 'FieldBuilt' })
}

function Get-DiskpartScript([int]$Number, $Plan) {
    $lines = @("select disk $Number", 'attributes disk clear readonly noerr', 'online disk noerr', 'clean', 'convert mbr noerr')
    foreach ($p in $Plan) {
        if ($p.SizeMB -gt 0) { $lines += ('create partition primary size=' + $p.SizeMB) } else { $lines += 'create partition primary' }
        $lines += ('format fs=' + $p.Fs + ' quick label="' + $p.Label + '"')
        $lines += 'assign'
    }
    $lines += 'exit'
    return $lines
}

# Runs diskpart with a script; returns @{ Code; Output } and never waits forever.
function Invoke-Diskpart([string[]]$Lines, [int]$TimeoutSec = 900) {
    $scriptFile = Join-Path $env:TEMP 'fb_diskpart.txt'
    $outFile = Join-Path $env:TEMP 'fb_diskpart_out.txt'
    Set-Content -Path $scriptFile -Value $Lines -Encoding ASCII
    Remove-Item -LiteralPath $outFile -Force -ErrorAction SilentlyContinue
    Write-FBLog ('diskpart: ' + ($Lines -join ' ; '))
    $p = Start-Process -FilePath 'diskpart.exe' -ArgumentList @('/s', ('"' + $scriptFile + '"')) -NoNewWindow -PassThru -RedirectStandardOutput $outFile
    $null = $p.Handle
    $code = -1
    if ($p.WaitForExit($TimeoutSec * 1000)) { $code = $p.ExitCode } else { try { $p.Kill() } catch { }; Write-FBLog 'diskpart timed out' }
    $out = ''
    try { $out = (Get-Content -LiteralPath $outFile -ErrorAction Stop | Where-Object { $_.Trim() } | ForEach-Object { $_.Trim() }) -join ' | ' } catch { }
    Write-FBLog ('diskpart exit ' + $code + ': ' + $out)
    Remove-Item -LiteralPath $scriptFile -Force -ErrorAction SilentlyContinue
    return @{ Code = $code; Output = $out }
}

# The last meaningful line of diskpart's output, to show the user what went wrong.
function Get-DiskpartError([string]$Output) {
    $lines = @($Output -split ' \| ')
    for ($i = $lines.Count - 1; $i -ge 0; $i--) {
        if ($lines[$i] -match 'error|cannot|not |fail|denied|incorrect|protected|خطأ|تعذ') {
            # "...service error:" is followed by the real reason on the next line
            if ($lines[$i].TrimEnd().EndsWith(':') -and $i + 1 -lt $lines.Count) { return ($lines[$i] + ' ' + $lines[$i + 1]) }
            return $lines[$i]
        }
    }
    return 'diskpart'
}

# Partitions on the disk as Windows sees them now (fresh, not cached).
function Get-DiskParts([int]$Number) {
    try { Update-HostStorageCache -ErrorAction SilentlyContinue } catch { }
    return @(Get-Partition -DiskNumber $Number -ErrorAction SilentlyContinue | Where-Object { $_.Type -notmatch 'Reserved' } | Sort-Object Offset)
}

# Wipe and rebuild step by step, the way a person does it by hand in diskpart:
# release the drive letters, clean, then each part on its own (create, wait, format, assign),
# with up to 3 tries per step when Windows says the device is not ready yet.
# Returns '' on success, otherwise the reason.
function Invoke-StagedRebuild([int]$Number, $Plan) {
    $lastOut = ''
    # 1. release the letters (a mounted, open volume is what makes "clean" say "device not ready"), 2. clean
    $cleaned = $false
    for ($try = 1; $try -le 3 -and -not $cleaned; $try++) {
        # read the letters again on every try: the previous try may already have removed them
        $letters = @(Get-DiskParts $Number | Where-Object { Test-HasLetter $_ } | ForEach-Object { [string]$_.DriveLetter })
        $lines = @("select disk $Number", 'attributes disk clear readonly noerr', 'online disk noerr')
        foreach ($l in $letters) { $lines += "select volume $l"; $lines += 'remove all dismount noerr' }
        $lines += @("select disk $Number", 'clean', 'convert mbr noerr', 'exit')
        $r = Invoke-Diskpart $lines; $lastOut = $r.Output
        Start-Sleep -Seconds 2
        $left = @(Get-DiskParts $Number)
        if ($left.Count -eq 0) { $cleaned = $true } else { Write-FBLog ("clean try $try failed, " + $left.Count + ' parts left'); Start-Sleep -Seconds 3 }
    }
    if (-not $cleaned) {
        # second way to wipe, the one Windows' own Storage tools use
        try { Clear-Disk -Number $Number -RemoveData -RemoveOEM -Confirm:$false -ErrorAction Stop | Out-Null } catch { Write-FBLog ('Clear-Disk: ' + $_.Exception.Message) }
        Start-Sleep -Seconds 2
        [void](Invoke-Diskpart @("select disk $Number", 'convert mbr noerr', 'exit'))
        if (@(Get-DiskParts $Number).Count -ne 0) { return (Get-DiskpartError $lastOut) }
    }
    Start-Sleep -Seconds 2

    # 3. each part on its own
    for ($i = 0; $i -lt $Plan.Count; $i++) {
        $p = $Plan[$i]; $num = $i + 1
        $created = $false
        for ($try = 1; $try -le 3 -and -not $created; $try++) {
            if (@(Get-DiskParts $Number).Count -ge $num) { $created = $true; break }     # it was made after all: never make it twice
            $mk = $(if ([double]$p.SizeMB -gt 0) { 'create partition primary size=' + [int64]$p.SizeMB } else { 'create partition primary' })
            $r = Invoke-Diskpart @("select disk $Number", $mk, 'exit'); $lastOut = $r.Output
            Start-Sleep -Seconds 2
            if (@(Get-DiskParts $Number).Count -ge $num) { $created = $true } else { Start-Sleep -Seconds 3 }
        }
        if (-not $created) { return (Get-DiskpartError $lastOut) }

        $formatted = $false
        for ($try = 1; $try -le 3 -and -not $formatted; $try++) {
            $r = Invoke-Diskpart @("select disk $Number", "select partition $num", ('format fs=' + $p.Fs + ' quick label="' + $p.Label + '"'), 'assign noerr', 'exit'); $lastOut = $r.Output
            Start-Sleep -Seconds 2
            $part = @(Get-DiskParts $Number)[$i]
            $v = $null; if ($part) { try { $v = Get-Volume -Partition $part -ErrorAction Stop } catch { } }
            if ($v -and [string]$v.FileSystem -eq $p.Fs) { $formatted = $true } else { Start-Sleep -Seconds 3 }
        }
        if (-not $formatted) { return (Get-DiskpartError $lastOut) }
        $part = @(Get-DiskParts $Number)[$i]
        if ($part -and -not (Test-HasLetter $part)) {
            try { Add-PartitionAccessPath -DiskNumber $Number -PartitionNumber $part.PartitionNumber -AssignDriveLetter -ErrorAction Stop | Out-Null } catch { Write-FBLog ('assign letter: ' + $_.Exception.Message) }
        }
    }
    return ''
}

# Builds the parts for the Split window. Equal sizes unless $CustomMB gives the size of every
# part except the last (which takes the rest). Car part: FAT32 'FIELDBUILT', at most 32000 MB.
# Data parts: AhmedHassan1, AhmedHassan2, ... in order. ShowMB is the size to display.
function Get-SplitPlan([double]$TotalMB, [int]$Count, [bool]$Car, [string]$DataFs, $CustomMB = $null) {
    $Count = [Math]::Max(1, [Math]::Min(4, $Count))
    $usable = [Math]::Floor($TotalMB) - 8                    # a few MB stay free for the partition table and alignment
    $plan = @(); $k = 1
    for ($i = 0; $i -lt $Count; $i++) {
        if ($i -eq 0 -and $Car) { $plan += @{ Fs = 'fat32'; Label = $script:CarLabel } }
        else { $plan += @{ Fs = $DataFs; Label = ($script:PartLabel + $k) }; $k++ }
    }
    $sizes = @()
    if ($CustomMB -and @($CustomMB).Count -eq ($Count - 1)) { $sizes = @($CustomMB | ForEach-Object { [double][Math]::Floor($_) }) }
    elseif ($Count -gt 1) {
        $eq = [Math]::Floor($usable / $Count)
        if ($Car -and $eq -gt $script:CarMaxMB) {
            $sizes = @([double]$script:CarMaxMB)
            $eq2 = [Math]::Floor(($usable - $script:CarMaxMB) / ($Count - 1))
            for ($i = 1; $i -lt $Count - 1; $i++) { $sizes += [double]$eq2 }
        } else { for ($i = 0; $i -lt $Count - 1; $i++) { $sizes += [double]$eq } }
    }
    $sum = 0
    for ($i = 0; $i -lt $Count - 1; $i++) { $plan[$i].SizeMB = $sizes[$i]; $plan[$i].ShowMB = $sizes[$i]; $sum += $sizes[$i] }
    $last = $plan[$Count - 1]
    $rest = $usable - $sum
    if ($last.Fs -eq 'fat32' -and $rest -gt $script:CarMaxMB) { $last.SizeMB = [double]$script:CarMaxMB; $last.ShowMB = [double]$script:CarMaxMB }   # FAT32 cannot be larger
    else { $last.SizeMB = 0; $last.ShowMB = $rest }
    return $plan
}

# '' when the plan can be made, otherwise the key of the message to show.
function Test-SplitPlan($Plan, [double]$TotalMB) {
    $sum = 0
    foreach ($p in $Plan) { $sum += $p.ShowMB; if ($p.ShowMB -lt 0) { return 'split_too_big' } }
    if ($sum -gt [Math]::Floor($TotalMB) - 8) { return 'split_too_big' }
    $sum = 0
    foreach ($p in $Plan) {
        if ($p.ShowMB -lt 100) { return 'split_too_small' }
        if ($p.Fs -eq 'fat32' -and $p.ShowMB -gt $script:CarMaxMB) { return 'split_car_max' }
        $sum += $p.ShowMB
    }
    if ($sum -gt [Math]::Floor($TotalMB) - 8) { return 'split_too_big' }
    return ''
}

# $Plan (optional) comes from the Split window: a list of @{ SizeMB; Fs; Label }, the last part taking the rest.
function Invoke-Rebuild([int]$Number, [string]$UniqueId, [string]$Mode, $Sync, [object[]]$Plan = $null) {
    $f = New-Object System.Collections.ArrayList
    $state = @{ Hardware = $false; HardwareReason = '' }
    $d = Get-SafeDisk $Number $UniqueId
    if (-not $d) { [void]$f.Add((New-Finding 'hw_gone' 'bad')); $state.Hardware = $true; return @{ Findings = $f; State = $state } }

    # Decide the layout BEFORE erasing anything. A split request with a broken plan is refused:
    # it must never fall back to some other layout.
    if ($Mode -eq 'split') {
        $plan = @($Plan | Where-Object { $_ -is [hashtable] -and $_.Fs -and $_.Label })
        if ($plan.Count -eq 0 -or $plan.Count -ne @($Plan).Count) { throw 'Refused: the split plan is invalid. Nothing was erased.' }
    } else { $plan = @(Get-RebuildPlan $Mode ([double]$d.Size)) }
    if ($plan.Count -gt 4) { throw 'Refused: at most 4 parts. Nothing was erased.' }
    foreach ($p in $plan) { if (@('fat32', 'ntfs', 'exfat') -notcontains [string]$p.Fs -or [string]$p.Label -match '["]') { throw 'Refused: bad part settings. Nothing was erased.' } }
    Write-FBLog ('layout: ' + (($plan | ForEach-Object { $_.Label + '/' + $_.Fs + '/' + $_.SizeMB }) -join ', '))

    # Last chance to stop: after this line the flash is erased and the steps cannot be interrupted.
    Set-Step 'st_wipe' $Sync
    $d = Get-SafeDisk $Number $UniqueId          # same disk, still removable, still not the system disk
    if ($Sync) { $Sync.Step = 'st_format' }; Write-FBLog 'step st_format'
    $why = Invoke-StagedRebuild $Number $plan
    if ($why) { Write-FBLog ('rebuild failed: ' + $why) }
    Start-Sleep -Milliseconds 800
    $made = @()
    foreach ($p in @(Get-Partition -DiskNumber $Number -ErrorAction SilentlyContinue | Where-Object { $_.Type -notmatch 'Reserved' } | Sort-Object Offset)) {
        $v = $null; try { $v = Get-Volume -Partition $p -ErrorAction Stop } catch { }
        $made += [pscustomobject]@{ Letter = $(if (Test-HasLetter $p) { [string]$p.DriveLetter } else { '' }); Size = [double]$p.Size; Fs = $(if ($v) { [string]$v.FileSystem } else { '' }); Label = $(if ($v) { [string]$v.FileSystemLabel } else { '' }) }
    }
    Write-FBLog ('after format: ' + (($made | ForEach-Object { $_.Letter + ':' + $_.Fs + ':' + (Format-Size $_.Size) }) -join ', '))

    $okLayout = ($made.Count -eq $plan.Count)
    if ($okLayout) {
        for ($i = 0; $i -lt $plan.Count; $i++) { if ($made[$i].Fs -ne $plan[$i].Fs -or -not $made[$i].Letter) { $okLayout = $false } }
    }
    if (-not $okLayout) {
        # Not a hardware verdict: the flash may be fine and only the preparation failed.
        [void]$f.Add((New-Finding 'bad_prepare' 'bad' @($(if ($why) { $why } else { 'diskpart' }))))
        $state.Failed = $true
        return @{ Findings = $f; State = $state }
    }
    if ($Plan -and $Plan.Count -gt 0) {
        # made by the Split window: list every part
        if ($plan.Count -eq 1) { [void]$f.Add((New-Finding 'fix_merge' 'fixed')) } else { [void]$f.Add((New-Finding 'fix_split' 'fixed' @($plan.Count))) }
        foreach ($m in $made) { [void]$f.Add((New-Finding 'fix_part' 'fixed' @(($m.Letter + ':'), $m.Label, $m.Fs, (Format-Size $m.Size)))) }
    } elseif ($plan.Count -eq 2) {
        [void]$f.Add((New-Finding 'fix_car_split' 'fixed' @(($made[0].Letter + ':'), (Format-Size $made[0].Size), ($made[1].Letter + ':'), (Format-Size $made[1].Size))))
    } elseif ($Mode -eq 'car') {
        [void]$f.Add((New-Finding 'fix_car_single' 'fixed' @(($made[0].Letter + ':'), (Format-Size $made[0].Size))))
    } else {
        [void]$f.Add((New-Finding 'fix_pc' 'fixed' @(($made[0].Letter + ':'), (Format-Size $made[0].Size))))
    }

    # Only a real failed write AFTER a clean format means the flash itself is damaged.
    if ($Sync) { $Sync.Step = 'st_write' }; Write-FBLog 'step st_write (after format)'
    foreach ($m in $made) {
        $wt = Test-QuickWrite $m.Letter
        switch ($wt) {
            'ok'        { [void]$f.Add((New-Finding 'ok_write_after' 'ok' @(($m.Letter + ':')))) }
            'testerror' { [void]$f.Add((New-Finding 'test_error' 'info')) }
            'nospace'   { }
            default     { [void]$f.Add((New-Finding 'hw_after' 'bad' @(($m.Letter + ':')))); $state.Hardware = $true; $state.HardwareReason = 'after' }
        }
    }
    return @{ Findings = $f; State = $state; Letters = @($made | ForEach-Object { $_.Letter }) }
}

# Optional small text file with FieldBuilt contact details (only when the user ticks the box)
function Write-FieldBuiltInfo([int]$Number) {
    $v = @(Get-LetteredVolumes $Number | Where-Object { $_.Volume -and $_.Volume.FileSystem -and $_.Volume.FileSystem -ne 'RAW' }) | Select-Object -First 1
    if (-not $v) { return $false }
    $txt = @(
        '  ___ _     _    _ ___       _ _ _',
        ' | __(_)___| |__| | _ )_  _ (_) | |_',
        ' | _|| / -_) / _` | _ \ || || | |  _|',
        ' |_| |_\___|_\__,_|___/\_,_||_|_|\__|',
        '',
        'This flash drive was checked with USB Doctor by FieldBuilt.',
        'فُحصت هذه الفلاشة باستخدام USB Doctor من FieldBuilt.',
        '',
        'FieldBuilt · by Ahmed Hassan',
        'Email:    ahassanccna@gmail.com',
        'GitHub:   https://github.com/ahassan22',
        'LinkedIn: https://www.linkedin.com/in/ahmedhassan30/'
    )
    try { [System.IO.File]::WriteAllLines(($v.Letter + ':\FieldBuilt.txt'), $txt, (New-Object System.Text.UTF8Encoding($true))); return $true }
    catch { return $false }
}

# ---------------------------------------------------------------- phase 3: deep test (real capacity and speed)
function Invoke-DeepTest([int]$Number, [string]$UniqueId, $Sync) {
    $f = New-Object System.Collections.ArrayList
    $d = Get-SafeDisk $Number $UniqueId
    if (-not $d) { [void]$f.Add((New-Finding 'hw_gone' 'bad')); return @{ Findings = $f } }
    $vols = @(Get-LetteredVolumes $Number | Where-Object { $_.Volume -and $_.Volume.FileSystem -and $_.Volume.FileSystem -ne 'RAW' })
    if ($vols.Count -eq 0) { [void]$f.Add((New-Finding 'deep_skip' 'info')); return @{ Findings = $f } }

    $plan = @()
    $totalBlocks = 0
    foreach ($v in $vols) {
        $free = [double](Get-Volume -DriveLetter $v.Letter).SizeRemaining - 16MB
        $blocks = [int][Math]::Floor($free / 1MB)
        if ($blocks -gt 0) { $plan += @{ Letter = $v.Letter; Blocks = $blocks }; $totalBlocks += $blocks }
    }
    if ($totalBlocks -le 0) { [void]$f.Add((New-Finding 'info_full' 'info')); return @{ Findings = $f } }

    $buf = New-Object byte[] (1MB); $chk = New-Object byte[] (1MB)
    $perFile = 1024                         # 1 GB files (fine for FAT32)
    $done = 0; $writeMB = 0; $writeSec = 0.0; $readMB = 0; $readSec = 0.0
    $good = 0; $bad = 0; $firstBad = -1; $cancel = $false
    $files = @()
    $fileNo = 0
    # write
    foreach ($pl in $plan) {
        $left = $pl.Blocks
        while ($left -gt 0 -and -not $cancel) {
            $n = [Math]::Min($perFile, $left)
            $path = $pl.Letter + (':\FB_DEEPTEST_{0:D3}.bin' -f $fileNo)
            $files += @{ Path = $path; File = $fileNo; Blocks = $n }
            try {
                $fs = [FBIO]::OpenWriteThrough($path)
                $sw = [System.Diagnostics.Stopwatch]::StartNew()
                for ($b = 0; $b -lt $n; $b++) {
                    [FBBlock]::Fill($buf, $fileNo, $b); $fs.Write($buf, 0, $buf.Length); $done++; $writeMB++
                    if ($Sync) {
                        $Sync.Progress = [int](50.0 * $done / $totalBlocks)
                        if ($Sync.Cancel) { $cancel = $true; break }
                    }
                }
                $fs.Flush(); $fs.Close(); $writeSec += $sw.Elapsed.TotalSeconds
            } catch {
                try { $fs.Close() } catch { }
                Write-FBLog ('deep test write failed: ' + $_.Exception.Message)
                $cancel = $true
                if (Test-DeviceError $_) { [void]$f.Add((New-Finding 'deep_ioerror' 'bad')) } else { [void]$f.Add((New-Finding 'test_error' 'info')) }
            }
            $left -= $n; $fileNo++
        }
    }
    # read back
    $done = 0
    if (-not $cancel) {
        foreach ($fl in $files) {
            $fs = $null
            try {
                $fs = [FBReader]::new($fl.Path)          # reads from the flash itself, not from Windows' cache
                $sw = [System.Diagnostics.Stopwatch]::StartNew()
                for ($b = 0; $b -lt $fl.Blocks; $b++) {
                    $r = $fs.Read($buf)
                    if ($r -eq $buf.Length -and [FBBlock]::Check($buf, $chk, $fl.File, $b)) { $good++ }
                    else { $bad++; if ($firstBad -lt 0) { $firstBad = $good + $bad - 1 } }
                    $done++; $readMB++
                    if ($Sync) {
                        $Sync.Progress = 50 + [int](50.0 * $done / $totalBlocks)
                        if ($Sync.Cancel) { $cancel = $true; break }
                    }
                }
                $fs.Dispose(); $fs = $null; $readSec += $sw.Elapsed.TotalSeconds
            } catch {
                if ($fs) { try { $fs.Dispose() } catch { } }
                Write-FBLog ('deep test read failed: ' + $_.Exception.Message)
                if (-not (Test-DeviceError $_)) {
                    # USB Doctor's own fault: give no verdict about the flash
                    foreach ($x in $files) { Remove-Item -LiteralPath $x.Path -Force -ErrorAction SilentlyContinue }
                    [void]$f.Add((New-Finding 'test_error' 'info')); return @{ Findings = $f }
                }
                $bad += $fl.Blocks; if ($firstBad -lt 0) { $firstBad = $good }
            }
            if ($cancel) { break }
        }
    }
    foreach ($fl in $files) { Remove-Item -LiteralPath $fl.Path -Force -ErrorAction SilentlyContinue }

    if ($writeSec -gt 0.5) { $ws = $writeMB / $writeSec } else { $ws = 0 }
    if ($readSec -gt 0.5) { $rs = $readMB / $readSec } else { $rs = 0 }
    if ($cancel) { [void]$f.Add((New-Finding 'deep_cancel' 'info')); return @{ Findings = $f } }
    [void]$f.Add((New-Finding 'deep_speed' $(if ($ws -lt 3) { 'warn' } else { 'ok' }) @(('{0:N1}' -f $ws), ('{0:N1}' -f $rs))))
    if ($bad -eq 0) {
        [void]$f.Add((New-Finding 'deep_ok' 'ok' @((Format-Size ($good * 1MB)))))
    } elseif ($firstBad -ge 0 -and $good -gt 0 -and ($bad -ge 0.9 * ($totalBlocks - $firstBad))) {
        # everything after a certain point is wrong: classic fake-capacity flash
        [void]$f.Add((New-Finding 'deep_fake' 'bad' @((Format-Size ($firstBad * 1MB)), (Format-Size $d.Size))))
    } else {
        [void]$f.Add((New-Finding 'deep_bad' 'bad' @((Format-Size ($bad * 1MB)))))
    }
    return @{ Findings = $f }
}
