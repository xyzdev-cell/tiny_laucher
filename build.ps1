[CmdletBinding()]
param([switch] $Test, [string] $Compiler = 'gcc', [string] $CompilerPrefix)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$root = $PSScriptRoot
$build = Join-Path $root 'build'
$dist = Join-Path $root 'dist'
$null = New-Item -ItemType Directory -Path $build, $dist -Force
$compilerCommand = Get-Command $Compiler -ErrorAction Stop
$gcc = $compilerCommand.Source
$windres = Join-Path (Split-Path -Parent $gcc) 'windres.exe'
if (-not (Test-Path -LiteralPath $windres)) { throw "Cannot find windres.exe next to $gcc" }

function Invoke-Native([string] $Executable, [string[]] $NativeArgs) {
    $previousPath = $env:PATH
    try {
        # GCC's cc1/collect2 live outside bin and need its DLLs on PATH.
        $env:PATH = (Split-Path -Parent $gcc) + ';' + $previousPath
        & $Executable @NativeArgs
        $code = $LASTEXITCODE
        if ($code -ne 0) { throw "$Executable failed with exit code $code" }
    } finally { $env:PATH = $previousPath }
}

$resource = Join-Path $build 'resources.o'
$prefix = @()
$resourcePrefix = @()
if ($CompilerPrefix) {
    $prefix = @('-B' + ([IO.Path]::GetFullPath($CompilerPrefix).Replace('\', '/').TrimEnd('/') + '/'))
    $resourcePrefix = @('--preprocessor-arg=' + $prefix[0])
}
Invoke-Native $windres ($resourcePrefix + @('--use-temp-file', '-I', (Join-Path $root 'src'), '-i', (Join-Path $root 'src\resources.rc'), '-o', $resource))
$common = @('-std=c11', '-DUNICODE', '-D_UNICODE', '-DWIN32_LEAN_AND_MEAN', '-D_WIN32_WINNT=0x0601',
    '-Wall', '-Wextra', '-Wpedantic', '-Werror', '-Os', '-ffunction-sections', '-fdata-sections', '-municode', '-static-libgcc') + $prefix
$launcher = Join-Path $dist 'tiny-forward.exe'
Invoke-Native $gcc ($common + @('-mwindows', '-s', (Join-Path $root 'src\main.c'),
    (Join-Path $root 'src\command_line.c'), $resource, '-lshell32', '-luser32',
    '-Wl,--gc-sections', '-Wl,--dynamicbase', '-Wl,--nxcompat', '-o', $launcher))
Get-Item -LiteralPath $launcher | Select-Object FullName, Length
if ($Test) {
    Invoke-Native $gcc ($common + @((Join-Path $root 'tests\command_line_test.c'),
        (Join-Path $root 'src\command_line.c'), '-lshell32', '-o', (Join-Path $build 'command-line-test.exe')))
    Invoke-Native (Join-Path $build 'command-line-test.exe') @()
    Invoke-Native $gcc ($common + @('-mwindows', (Join-Path $root 'tests\capture.c'), '-lshell32', '-o', (Join-Path $build 'capture.exe')))
    & (Join-Path $root 'tests\forwarding.ps1') -Launcher $launcher -Capture (Join-Path $build 'capture.exe')
    & (Join-Path $root 'tests\registry.ps1')
}
