param([Parameter(Mandatory)][string] $Launcher, [Parameter(Mandatory)][string] $Capture)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$output = Join-Path $PSScriptRoot '..\build\capture.bin'
$testDirectory = Join-Path $PSScriptRoot '..\build\中文 目录'
$null = New-Item -ItemType Directory -Path $testDirectory -Force
$testDirectory = (Get-Item -LiteralPath $testDirectory).FullName

function Assert-Equal($Actual, $Expected, [string] $Label) {
    $a = ConvertTo-Json -InputObject @($Actual) -Compress
    $b = ConvertTo-Json -InputObject @($Expected) -Compress
    if ($a -cne $b) { throw "${Label}: expected $b; got $a" }
}

function Invoke-Capture([string[]] $ForwardArguments, [int] $Delay = 0) {
    if (Test-Path -LiteralPath $output) { Remove-Item -LiteralPath $output }
    $info = [Diagnostics.ProcessStartInfo]::new()
    $info.FileName = $Launcher
    $info.UseShellExecute = $false
    $info.WorkingDirectory = $testDirectory
    $info.Environment['TF_CAPTURE_PATH'] = [IO.Path]::GetFullPath($output)
    $info.Environment['TF_TEST_DELAY'] = [string]$Delay
    foreach ($value in $ForwardArguments) { $info.ArgumentList.Add($value) }
    $timer = [Diagnostics.Stopwatch]::StartNew()
    $process = [Diagnostics.Process]::Start($info)
    try {
        if (-not $process.WaitForExit(10000)) { $process.Kill(); throw 'Launcher timed out.' }
        $timer.Stop()
        $exitCode = $process.ExitCode
    } finally { $process.Dispose() }
    if (-not (Test-Path -LiteralPath $output)) { throw 'Child produced no output.' }
    $reader = [IO.BinaryReader]::new([IO.File]::OpenRead($output))
    try {
        $count = $reader.ReadInt32()
        $values = @()
        for ($i = 0; $i -le $count; ++$i) {
            $length = $reader.ReadInt32()
            $values += [Text.Encoding]::Unicode.GetString($reader.ReadBytes(2 * $length))
        }
        return @{ Exit = $exitCode; Elapsed = $timer.ElapsedMilliseconds; Cwd = $values[0]; Args = @($values | Select-Object -Skip 2) }
    } finally { $reader.Dispose() }
}

$base = @('--target', $Capture, '--wait')
$edge = @('', 'hello world', '中文', 'a"b', 'C:\space dir\', '\\"', '--install')
$result = Invoke-Capture ($base + @('--') + $edge)
Assert-Equal $result.Args $edge 'Generic arguments'
Assert-Equal $result.Cwd $testDirectory 'Working directory'
Assert-Equal $result.Exit 37 'Exit code propagation'

$base = @('--target', $Capture, '--wait', '--ifeo', 'notepad.exe', '--notepad', '--arg', 'fixed', '--file-arg', '--wait', '--')
$result = Invoke-Capture ($base + @('C:\Windows\notepad.exe', '.\新 文件.txt')) 250
Assert-Equal $result.Args @('fixed', '--wait', (Join-Path $testDirectory '新 文件.txt')) 'IFEO file forwarding'
if ($result.Elapsed -lt 220) { throw 'Launcher returned before child exited.' }
$result = Invoke-Capture ($base + @('C:\Windows\System32\notepad.exe'))
Assert-Equal $result.Args @('fixed') 'No file omits file arguments'
$result = Invoke-Capture ($base + @('notepad.exe', '-example.txt'))
Assert-Equal $result.Args @('fixed', '--wait', (Join-Path $testDirectory '-example.txt')) 'Option-like filename'

# Read and close error dialogs automatically; no user interaction is needed.
Add-Type -Namespace TinyForwardTests -Name Dialog -MemberDefinition @'
[DllImport("user32.dll", SetLastError=true)]
public static extern System.IntPtr SendMessageW(System.IntPtr window, uint message, System.IntPtr wparam, System.IntPtr lparam);
'@
function Assert-LauncherError([string[]] $ForwardArguments, [int] $Expected) {
    $info = [Diagnostics.ProcessStartInfo]::new()
    $info.FileName = $Launcher
    $info.UseShellExecute = $false
    foreach ($value in $ForwardArguments) { $info.ArgumentList.Add($value) }
    $process = [Diagnostics.Process]::Start($info)
    try {
        $deadline = [DateTime]::UtcNow.AddSeconds(5)
        $closed = $false
        while (-not $process.HasExited -and [DateTime]::UtcNow -lt $deadline) {
            $process.Refresh()
            if ($process.MainWindowHandle -ne [IntPtr]::Zero) {
                [void][TinyForwardTests.Dialog]::SendMessageW($process.MainWindowHandle, 0x0010, [IntPtr]::Zero, [IntPtr]::Zero)
                $closed = $true
                break
            }
            Start-Sleep -Milliseconds 20
        }
        if (-not $process.WaitForExit(3000)) { $process.Kill(); throw 'Error path timed out.' }
        Assert-Equal $process.ExitCode $Expected 'Error exit code'
        if (-not $closed) { throw 'Expected an error dialog.' }
    } finally { $process.Dispose() }
}
Assert-LauncherError ($base + @('notepad.exe', '/p', 'file.txt')) 2
Assert-LauncherError ($base + @('notepad.exe', 'unquoted', 'path.txt')) 2
Assert-LauncherError ($base + @('wrong.exe', 'file.txt')) 2
Assert-LauncherError @('--target', $Launcher, '--') 3
Assert-LauncherError @('--target', (Join-Path $testDirectory 'missing.exe'), '--') 3
$invalidExe = Join-Path $testDirectory 'invalid.exe'
Set-Content -LiteralPath $invalidExe -Value 'Not an executable' -Encoding utf8
Assert-LauncherError @('--target', $invalidExe, '--') 4
Write-Host 'Forwarding: arguments, Unicode, IFEO stripping, cwd, conditional arguments, wait, exit codes and six error paths passed.'
