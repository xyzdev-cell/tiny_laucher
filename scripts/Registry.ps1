# Internal functions shared by the management scripts and isolated registry tests.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Assert-Administrator {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = [Security.Principal.WindowsPrincipal]::new($identity)
    if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        throw 'Run this script from an elevated PowerShell. The launcher itself never needs elevation.'
    }
}

function Get-BridgePaths {
    return @{
        Ifeo = 'SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\notepad.exe'
        State = 'SOFTWARE\TinyForward\Notepad'
    }
}

function Get-RegistrySnapshot($Key, [string] $Name) {
    if ($null -eq $Key -or $Name -notin $Key.GetValueNames()) {
        return @{ Exists = $false; Kind = $null; Data = $null }
    }
    $kind = $Key.GetValueKind($Name).ToString()
    $data = $Key.GetValue($Name, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
    # JSON numbers cannot safely represent every Int64; use text for numeric kinds.
    if ($kind -in @('DWord', 'QWord')) { $data = $data.ToString([Globalization.CultureInfo]::InvariantCulture) }
    return @{ Exists = $true; Kind = $kind; Data = $data }
}

function Set-RegistrySnapshot($Key, [string] $Name, $Snapshot) {
    if (-not $Snapshot.Exists) { $Key.DeleteValue($Name, $false); return }
    $kind = [Microsoft.Win32.RegistryValueKind][Enum]::Parse([Microsoft.Win32.RegistryValueKind], $Snapshot.Kind)
    $data = $Snapshot.Data
    switch ($Snapshot.Kind) {
        'DWord' { $data = [int]::Parse([string]$data, [Globalization.CultureInfo]::InvariantCulture) }
        'QWord' { $data = [long]::Parse([string]$data, [Globalization.CultureInfo]::InvariantCulture) }
        'Binary' { $data = [byte[]]$data }
        'None' { $data = [byte[]]$data }
        'MultiString' { $data = [string[]]$data }
        default { $data = [string]$data }
    }
    $Key.SetValue($Name, $data, $kind)
}

function Test-SnapshotEqual($Left, $Right) {
    if ([bool]$Left.Exists -ne [bool]$Right.Exists) { return $false }
    if (-not $Left.Exists) { return $true }
    if ($Left.Kind -cne $Right.Kind) { return $false }
    return (($Left.Data | ConvertTo-Json -Compress -Depth 5) -ceq ($Right.Data | ConvertTo-Json -Compress -Depth 5))
}

function Get-BridgeState($Base, [string] $StatePath) {
    $key = $Base.OpenSubKey($StatePath)
    if ($null -eq $key) { return $null }
    try {
        $json = $key.GetValue('StateJson', $null)
        if ($null -eq $json) { throw 'Backup key exists without StateJson; inspect it before proceeding.' }
        $state = $json | ConvertFrom-Json
        if ($state.Version -ne 1) { throw 'Unsupported backup format.' }
        return $state
    } finally { $key.Dispose() }
}

function Install-Bridge($Base, [string] $IfeoPath, [string] $StatePath, [string] $Debugger, [switch] $Replace) {
    $state = Get-BridgeState $Base $StatePath
    $key = $Base.OpenSubKey($IfeoPath, $true)
    try {
        $currentDebugger = Get-RegistrySnapshot $key 'Debugger'
        $currentFilter = Get-RegistrySnapshot $key 'UseFilter'
        $desiredDebugger = @{ Exists = $true; Kind = 'String'; Data = $Debugger }
        $desiredFilter = @{ Exists = $true; Kind = 'DWord'; Data = '0' }
        if ($null -ne $state) {
            if ((Test-SnapshotEqual $currentDebugger $state.InstalledDebugger) -and
                (Test-SnapshotEqual $currentFilter $state.InstalledFilter) -and
                (Test-SnapshotEqual $desiredDebugger $state.InstalledDebugger)) {
                return 'Already installed with this configuration.'
            }
            throw 'A backup already exists. Uninstall first to restore it before changing configuration.'
        }
        if ($currentDebugger.Exists -and -not $Replace) {
            throw 'An IFEO Debugger already exists. Inspect it, then use -Replace to take over explicitly.'
        }
        $state = @{
            Version = 1
            KeyExisted = ($null -ne $key)
            OriginalDebugger = $currentDebugger
            OriginalFilter = $currentFilter
            InstalledDebugger = $desiredDebugger
            InstalledFilter = $desiredFilter
        }
        $backup = $Base.CreateSubKey($StatePath)
        try {
            $backup.SetValue('StateJson', ($state | ConvertTo-Json -Depth 10 -Compress), [Microsoft.Win32.RegistryValueKind]::String)
            $backup.Flush()
        } finally { $backup.Dispose() }
        if ($null -eq $key) { $key = $Base.CreateSubKey($IfeoPath) }
        try {
            Set-RegistrySnapshot $key 'UseFilter' $desiredFilter
            Set-RegistrySnapshot $key 'Debugger' $desiredDebugger
            $key.Flush()
        } catch {
            $failure = $_
            try {
                Set-RegistrySnapshot $key 'Debugger' $currentDebugger
                Set-RegistrySnapshot $key 'UseFilter' $currentFilter
                $key.Flush()
            } catch { throw "Install failed and rollback failed. Keep the backup and run uninstall to recover. $failure; $_" }
            throw "Install failed; original values restored. Backup retained; run uninstall before retrying. $failure"
        }
        return 'Installed. Existing IFEO subkeys were preserved.'
    } finally { if ($null -ne $key) { $key.Dispose() } }
}

function Uninstall-Bridge($Base, [string] $IfeoPath, [string] $StatePath) {
    $state = Get-BridgeState $Base $StatePath
    if ($null -eq $state) { return 'No backup exists; nothing changed.' }
    $key = $Base.OpenSubKey($IfeoPath, $true)
    try {
        $currentDebugger = Get-RegistrySnapshot $key 'Debugger'
        $currentFilter = Get-RegistrySnapshot $key 'UseFilter'
        # Accept original/installed mixtures, so interrupted install/uninstall can be retried.
        if ((-not (Test-SnapshotEqual $currentDebugger $state.InstalledDebugger) -and
             -not (Test-SnapshotEqual $currentDebugger $state.OriginalDebugger)) -or
            (-not (Test-SnapshotEqual $currentFilter $state.InstalledFilter) -and
             -not (Test-SnapshotEqual $currentFilter $state.OriginalFilter))) {
            throw 'IFEO values were changed externally. Backup retained; refusing to overwrite them.'
        }
        if ($null -eq $key -and ($state.OriginalDebugger.Exists -or $state.OriginalFilter.Exists)) {
            $key = $Base.CreateSubKey($IfeoPath)
        }
        if ($null -ne $key) {
            Set-RegistrySnapshot $key 'Debugger' $state.OriginalDebugger
            Set-RegistrySnapshot $key 'UseFilter' $state.OriginalFilter
            $key.Flush()
        }
    } finally { if ($null -ne $key) { $key.Dispose() } }
    # Never remove the IFEO key, including when we originally created it.
    $backup = $Base.OpenSubKey($StatePath)
    try {
        if ($backup.SubKeyCount -ne 0 -or $backup.ValueCount -ne 1 -or 'StateJson' -notin $backup.GetValueNames()) {
            throw 'IFEO restored, but the backup key has unexpected contents. Backup retained for inspection.'
        }
    } finally { $backup.Dispose() }
    # Delete the owned leaf key in one operation, retaining StateJson if deletion fails.
    $Base.DeleteSubKey($StatePath)
    return 'Restored original values. Launcher files can now be removed.'
}

function ConvertTo-WindowsArgument([AllowEmptyString()][string] $Value) {
    $builder = [Text.StringBuilder]::new()
    [void]$builder.Append('"')
    $slashes = 0
    foreach ($character in $Value.ToCharArray()) {
        if ($character -eq '\') { ++$slashes; continue }
        if ($character -eq '"') {
            [void]$builder.Append('\', (2 * $slashes + 1))
        } else { [void]$builder.Append('\', $slashes) }
        [void]$builder.Append($character)
        $slashes = 0
    }
    [void]$builder.Append('\', (2 * $slashes))
    [void]$builder.Append('"')
    return $builder.ToString()
}
