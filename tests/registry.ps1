# This test uses an isolated HKCU key. It never opens the real IFEO path.
. (Join-Path $PSScriptRoot '..\scripts\Registry.ps1')
$base = [Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::CurrentUser, [Microsoft.Win32.RegistryView]::Registry64)
$testRoot = 'SOFTWARE\TinyForwardTests\' + [Guid]::NewGuid().ToString('N')
$ifeo = $testRoot + '\FakeIfeo'
$statePath = $testRoot + '\Backup'
$desired = '"C:\Tools\tiny-forward.exe" --target "C:\Apps\editor.exe" --ifeo notepad.exe --'
function Assert-Test([bool] $Condition, [string] $Message) {
    if (-not $Condition) { throw $Message }
}
function Assert-Throws([scriptblock] $Action, [string] $Message) {
    $threw = $false
    try { & $Action | Out-Null } catch { $threw = $true }
    Assert-Test $threw $Message
}
try {
    Install-Bridge $base $ifeo $statePath $desired | Out-Null
    Install-Bridge $base $ifeo $statePath $desired | Out-Null
    $saved = Get-BridgeState $base $statePath
    Assert-Test (-not $saved.OriginalDebugger.Exists) 'Original absence not saved.'
    Uninstall-Bridge $base $ifeo $statePath | Out-Null
    Uninstall-Bridge $base $ifeo $statePath | Out-Null
    Assert-Test ($null -eq (Get-BridgeState $base $statePath)) 'Backup was not cleared.'

    $key = $base.OpenSubKey($ifeo, $true)
    $key.SetValue('Debugger', '%OLD_EDITOR% /x', [Microsoft.Win32.RegistryValueKind]::ExpandString)
    $key.SetValue('UseFilter', 1, [Microsoft.Win32.RegistryValueKind]::DWord)
    $child = $key.CreateSubKey('0')
    $child.SetValue('FilterFullPath', 'preserve-me')
    $child.Dispose()
    $key.Dispose()
    Assert-Throws { Install-Bridge $base $ifeo $statePath $desired } 'Existing debugger was overwritten without -Replace.'
    Install-Bridge $base $ifeo $statePath $desired -Replace | Out-Null
    Assert-Throws { Install-Bridge $base $ifeo $statePath ($desired + ' changed') } 'Backup could be overwritten by update.'
    $key = $base.OpenSubKey($ifeo, $true)
    $key.SetValue('Debugger', 'external-change')
    $key.Dispose()
    Assert-Throws { Uninstall-Bridge $base $ifeo $statePath } 'External change was overwritten.'
    Assert-Test ($null -ne (Get-BridgeState $base $statePath)) 'Conflict discarded backup.'
    $key = $base.OpenSubKey($ifeo, $true)
    $key.SetValue('Debugger', $desired)
    $key.Dispose()
    Uninstall-Bridge $base $ifeo $statePath | Out-Null
    $key = $base.OpenSubKey($ifeo, $true)
    Assert-Test ($key.GetValueKind('Debugger') -eq [Microsoft.Win32.RegistryValueKind]::ExpandString) 'Registry type changed.'
    Assert-Test ($key.GetValue('Debugger', $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames) -ceq '%OLD_EDITOR% /x') 'Original debugger changed.'
    Assert-Test ($key.GetValue('UseFilter') -eq 1) 'Original filter changed.'
    $child = $key.OpenSubKey('0')
    Assert-Test ($child.GetValue('FilterFullPath') -ceq 'preserve-me') 'Existing subkey changed.'
    $child.Dispose()
    $key.Dispose()

    # Interrupted installation: one installed value and one original value.
    Install-Bridge $base $ifeo $statePath $desired -Replace | Out-Null
    $state = Get-BridgeState $base $statePath
    $key = $base.OpenSubKey($ifeo, $true)
    Set-RegistrySnapshot $key 'Debugger' $state.OriginalDebugger
    $key.Dispose()
    Uninstall-Bridge $base $ifeo $statePath | Out-Null

    # Snapshot JSON round trips for all commonly used registry value types.
    $key = $base.OpenSubKey($ifeo, $true)
    foreach ($sample in @(
        @{ Exists = $true; Kind = 'Binary'; Data = [byte[]]@(0, 128, 255) },
        @{ Exists = $true; Kind = 'None'; Data = [byte[]]@(1, 2) },
        @{ Exists = $true; Kind = 'MultiString'; Data = [string[]]@('one', '中文') },
        @{ Exists = $true; Kind = 'DWord'; Data = '-1' },
        @{ Exists = $true; Kind = 'QWord'; Data = '9223372036854775807' }
    )) {
        Set-RegistrySnapshot $key 'Sample' $sample
        $before = Get-RegistrySnapshot $key 'Sample'
        $roundTrip = $before | ConvertTo-Json -Depth 10 | ConvertFrom-Json
        Set-RegistrySnapshot $key 'Sample' $roundTrip
        Assert-Test (Test-SnapshotEqual $before (Get-RegistrySnapshot $key 'Sample')) "Snapshot round trip failed: $($sample.Kind)"
    }
    $key.Dispose()
    Assert-Test ((ConvertTo-WindowsArgument 'C:\a b\') -ceq '"C:\a b\\"') 'Script quoting failed.'
    Write-Host 'Registry: first backup, idempotency, conflict protection, restore, interrupted state, subkey preservation and typed snapshots passed (temporary HKCU only).'
} finally {
    if ($testRoot -notmatch '^SOFTWARE\\TinyForwardTests\\[a-f0-9]{32}$') { throw 'Unexpected test cleanup path.' }
    $base.DeleteSubKeyTree($testRoot, $false)
    $base.Dispose()
}
