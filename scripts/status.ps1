[CmdletBinding()]
param()
. (Join-Path $PSScriptRoot 'Registry.ps1')
$base = [Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::LocalMachine, [Microsoft.Win32.RegistryView]::Registry64)
try {
    $paths = Get-BridgePaths
    $state = Get-BridgeState $base $paths.State
    $key = $base.OpenSubKey($paths.Ifeo)
    try {
        $debugger = Get-RegistrySnapshot $key 'Debugger'
        $filter = Get-RegistrySnapshot $key 'UseFilter'
        [pscustomobject]@{
            Debugger = $debugger.Data
            UseFilter = $filter.Data
            BackupExists = ($null -ne $state)
            MatchesInstalled = ($null -ne $state -and
                (Test-SnapshotEqual $debugger $state.InstalledDebugger) -and
                (Test-SnapshotEqual $filter $state.InstalledFilter))
        }
    } finally { if ($null -ne $key) { $key.Dispose() } }
} finally { $base.Dispose() }
