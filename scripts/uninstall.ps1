[CmdletBinding()]
param()
. (Join-Path $PSScriptRoot 'Registry.ps1')
Assert-Administrator
$base = [Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::LocalMachine, [Microsoft.Win32.RegistryView]::Registry64)
try {
    $paths = Get-BridgePaths
    Uninstall-Bridge $base $paths.Ifeo $paths.State
} finally { $base.Dispose() }
