[CmdletBinding()]
param(
    [Parameter(Mandatory)][string] $TargetPath,
    [string] $LauncherPath = (Join-Path $PSScriptRoot '..\dist\tiny-forward.exe'),
    [string[]] $TargetArgument = @(),
    [string[]] $FileArgument = @(),
    [switch] $Wait,
    [switch] $Replace
)
. (Join-Path $PSScriptRoot 'Registry.ps1')
Assert-Administrator
$launcher = (Get-Item -LiteralPath $LauncherPath -ErrorAction Stop)
$target = (Get-Item -LiteralPath $TargetPath -ErrorAction Stop)
if ($launcher.PSIsContainer -or $target.PSIsContainer -or
    $launcher.Extension -ine '.exe' -or $target.Extension -ine '.exe' -or
    $launcher.FullName -ieq $target.FullName -or $target.Name -ieq 'notepad.exe') {
    throw 'Launcher and target must be distinct EXE files; target cannot be notepad.exe.'
}
$arguments = [Collections.Generic.List[string]]::new()
foreach ($value in @($launcher.FullName, '--target', $target.FullName, '--ifeo', 'notepad.exe', '--notepad')) {
    $arguments.Add($value)
}
if ($Wait) { $arguments.Add('--wait') }
foreach ($value in $TargetArgument) { $arguments.Add('--arg'); $arguments.Add($value) }
foreach ($value in $FileArgument) { $arguments.Add('--file-arg'); $arguments.Add($value) }
$arguments.Add('--')
$debugger = ($arguments | ForEach-Object { ConvertTo-WindowsArgument $_ }) -join ' '
if ($debugger.Length -gt 16000) { throw 'Debugger command is too long; leave room for the original command line.' }
Write-Host "Machine-wide notepad.exe replacement: $($target.FullName)"
Write-Host 'The launcher and target must remain available to every affected user.'
$base = [Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::LocalMachine, [Microsoft.Win32.RegistryView]::Registry64)
try {
    $paths = Get-BridgePaths
    Install-Bridge $base $paths.Ifeo $paths.State $debugger -Replace:$Replace
} finally { $base.Dispose() }
