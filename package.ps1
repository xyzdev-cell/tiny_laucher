[CmdletBinding()]
param([string] $Version = 'dev')
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

if ($Version.Length -gt 80 -or $Version -cnotmatch '^[A-Za-z0-9][A-Za-z0-9._-]*$') {
    throw 'Version must be 1-80 ASCII letters, digits, dots, underscores or hyphens, starting with a letter or digit.'
}
$name = "tiny-forward-$Version-windows-x64"
$launcher = Join-Path $PSScriptRoot 'dist\tiny-forward.exe'
if (-not (Test-Path -LiteralPath $launcher -PathType Leaf)) {
    throw 'Build dist\tiny-forward.exe before packaging.'
}

# A fresh staging directory prevents old files from entering a new package.
$staging = Join-Path $PSScriptRoot ('build\packages\' + [Guid]::NewGuid().ToString('N') + '\' + $name)
$null = New-Item -ItemType Directory -Path (Join-Path $staging 'dist'), (Join-Path $staging 'scripts') -Force
Copy-Item -LiteralPath $launcher -Destination (Join-Path $staging 'dist\tiny-forward.exe')
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'README.md') -Destination $staging
foreach ($script in @('install.ps1', 'uninstall.ps1', 'status.ps1', 'Registry.ps1')) {
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot "scripts\$script") -Destination (Join-Path $staging 'scripts')
}
$archive = Join-Path $PSScriptRoot "dist\$name.zip"
Compress-Archive -LiteralPath $staging -DestinationPath $archive -Force
$hash = (Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash.ToLowerInvariant()
Set-Content -LiteralPath ($archive + '.sha256') -Value "$hash  $name.zip" -Encoding ascii
Get-Item -LiteralPath $archive, ($archive + '.sha256') | Select-Object FullName, Length
