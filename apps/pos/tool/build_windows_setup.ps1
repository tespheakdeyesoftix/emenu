[CmdletBinding()]
param(
    [switch]$SkipBuild,
    [switch]$RefreshPrerequisites,
    [string]$CompilerPath,
    [ValidatePattern('^\d+\.\d+\.\d+(-[0-9A-Za-z.-]+)?$')]
    [string]$BuildName,
    [ValidateRange(-1, 65535)]
    [int]$BuildNumber = -1
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
if (![Environment]::Is64BitProcess) { throw 'Run this build script in 64-bit PowerShell.' }
$posRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$cacheRoot = Join-Path $posRoot '.tools\windows-installer'
$prerequisiteRoot = Join-Path $cacheRoot 'prerequisites'
$outputRoot = Join-Path $posRoot 'build\windows\installer'
$releaseRoot = Join-Path $posRoot 'build\windows\x64\runner\Release'
$installerScript = Join-Path $posRoot 'windows\installer\epos.nsi'
$nsisVersion = '3.13'
New-Item -ItemType Directory -Path $prerequisiteRoot, $outputRoot -Force | Out-Null

function Get-Download([string]$Url, [string]$Destination) {
    $partial = "$Destination.download"
    Write-Host "Downloading $(Split-Path -Leaf $Destination)..."
    & curl.exe --fail --location --silent --show-error --retry 2 --connect-timeout 30 --output $partial $Url
    if ($LASTEXITCODE -ne 0) { throw "Download failed: $Url" }
    Move-Item -LiteralPath $partial -Destination $Destination -Force
}

function Get-MicrosoftPrerequisite([string]$Name, [string]$Url) {
    $path = Join-Path $prerequisiteRoot $Name
    if ($RefreshPrerequisites -or !(Test-Path -LiteralPath $path)) {
        Get-Download $Url $path
    }
    $signature = Get-AuthenticodeSignature -LiteralPath $path
    if ($signature.Status -ne 'Valid' -or
        $signature.SignerCertificate.Subject -notmatch '(^|,\s*)(CN|O)=Microsoft Corporation(,|$)') {
        throw "Invalid Microsoft signature for $Name. Remove the cached file and retry the download."
    }
    $info = (Get-Item -LiteralPath $path).VersionInfo
    $version = $info.ProductVersion
    if ($version -notmatch '^\d+\.\d+\.\d+\.\d+$') { $version = $info.FileVersion }
    if ($version -notmatch '^\d+\.\d+\.\d+\.\d+$') {
        throw "Cannot determine prerequisite version: $Name"
    }
    return [pscustomobject]@{
        name = $Name; path = $path; version = $version; url = $Url
        sha256 = (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant()
        bytes = (Get-Item -LiteralPath $path).Length
        publisher = $signature.SignerCertificate.Subject
    }
}

function ConvertTo-NsisString([string]$Value) {
    return $Value.Replace('$', '$$').Replace('"', '$\"')
}

function Assert-X64Image([string]$Path) {
    $stream = [IO.File]::OpenRead($Path)
    $reader = New-Object IO.BinaryReader($stream)
    try {
        if ($reader.ReadUInt16() -ne 0x5a4d) { throw "Not a Windows executable: $Path" }
        $stream.Position = 0x3c
        $offset = $reader.ReadUInt32()
        $stream.Position = $offset
        if ($reader.ReadUInt32() -ne 0x4550 -or $reader.ReadUInt16() -ne 0x8664) {
            throw "Expected a Windows x64 image: $Path"
        }
    } finally {
        $reader.Dispose()
    }
}

if (!$SkipBuild) {
    $flutterArguments = @('build', 'windows', '--release', '--dart-define-from-file=config/production.json')
    if ($BuildName) { $flutterArguments += "--build-name=$BuildName" }
    if ($BuildNumber -ge 0) { $flutterArguments += "--build-number=$BuildNumber" }
    Push-Location $posRoot
    try {
        & flutter @flutterArguments
        if ($LASTEXITCODE -ne 0) { throw 'Flutter Windows release build failed.' }
    } finally { Pop-Location }
} elseif ($BuildName -or $BuildNumber -ge 0) {
    throw 'BuildName and BuildNumber cannot be used with SkipBuild.'
}

$vc = Get-MicrosoftPrerequisite 'vc_redist.x64.exe' 'https://aka.ms/vc14/vc_redist.x64.exe'
$webview = Get-MicrosoftPrerequisite 'MicrosoftEdgeWebView2RuntimeInstallerX64.exe' 'https://go.microsoft.com/fwlink/?linkid=2124701'

if (!$CompilerPath) {
    $CompilerPath = Join-Path $cacheRoot "compiler\nsis-$nsisVersion\makensis.exe"
    if (!(Test-Path -LiteralPath $CompilerPath)) {
        $archive = Join-Path $cacheRoot "nsis-$nsisVersion.zip"
        if (!(Test-Path -LiteralPath $archive)) {
            Get-Download "https://downloads.sourceforge.net/project/nsis/NSIS%203/$nsisVersion/nsis-$nsisVersion.zip" $archive
        }
        Expand-Archive -LiteralPath $archive -DestinationPath (Join-Path $cacheRoot 'compiler') -Force
    }
}
$CompilerPath = (Resolve-Path -LiteralPath $CompilerPath).Path

$required = @(
    'emenu_pos.exe', 'flutter_windows.dll', 'WebView2Loader.dll', 'sqlite3.dll', 'pdfium.dll',
    'data\app.so', 'data\icudtl.dat', 'data\flutter_assets\AssetManifest.bin'
)
foreach ($file in $required) {
    if (!(Test-Path -LiteralPath (Join-Path $releaseRoot $file) -PathType Leaf)) {
        throw "Incomplete Windows release bundle: $file"
    }
}
$appInfo = (Get-Item -LiteralPath (Join-Path $releaseRoot 'emenu_pos.exe')).VersionInfo
$appVersion = '{0}.{1}.{2}.{3}' -f $appInfo.FileMajorPart, $appInfo.FileMinorPart, $appInfo.FileBuildPart, $appInfo.FilePrivatePart
$workRoot = Join-Path $outputRoot ('stage-' + [guid]::NewGuid().ToString('N'))
$payloadRoot = Join-Path $workRoot 'payload'
New-Item -ItemType Directory -Path $payloadRoot -Force | Out-Null

# Whitelist release content; never include old archives, debug symbols or local register data.
$rootFiles = Get-ChildItem -LiteralPath $releaseRoot -File | Where-Object {
    $_.Name -eq 'emenu_pos.exe' -or $_.Extension -eq '.dll' -or $_.Name -eq 'native_assets.json'
}
foreach ($file in $rootFiles) {
    if ($file.Extension -in @('.exe', '.dll')) { Assert-X64Image $file.FullName }
    Copy-Item -LiteralPath $file.FullName -Destination $payloadRoot
}
Copy-Item -LiteralPath (Join-Path $releaseRoot 'data') -Destination $payloadRoot -Recurse
$bundleFiles = @(Get-ChildItem -LiteralPath $payloadRoot -File -Recurse | Sort-Object FullName | ForEach-Object {
    [pscustomobject]@{
        path = $_.FullName.Substring($payloadRoot.Length + 1)
        bytes = $_.Length
        sha256 = (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
    }
})
foreach ($file in $bundleFiles) {
    $sourcePath = Join-Path $releaseRoot $file.path
    if ((Get-FileHash -LiteralPath $sourcePath -Algorithm SHA256).Hash.ToLowerInvariant() -ne $file.sha256) {
        throw 'The release output changed during staging. Wait for the other build to finish, then retry.'
    }
}
$manifest = [ordered]@{
    app = 'ePOS'; version = $appVersion; architecture = 'x64'
    created_utc = [DateTime]::UtcNow.ToString('o')
    prerequisites = @($vc, $webview) | Select-Object name, version, url, sha256, bytes, publisher
    files = $bundleFiles
}
$utf8 = New-Object Text.UTF8Encoding($false)
$manifestName = 'ePOS-bundle.json'
[IO.File]::WriteAllText((Join-Path $payloadRoot $manifestName), ($manifest | ConvertTo-Json -Depth 6), $utf8)

# Uninstall only files this setup owns, then remove empty directories. Never RMDir /r.
$uninstallInclude = Join-Path $workRoot 'uninstall-files.nsh'
$uninstallLines = @($bundleFiles | ForEach-Object { 'Delete "$INSTDIR\' + (ConvertTo-NsisString $_.path) + '"' })
$uninstallLines += 'Delete "$INSTDIR\ePOS-bundle.json"'
$directories = Get-ChildItem -LiteralPath $payloadRoot -Directory -Recurse | Sort-Object @{Expression={$_.FullName.Length};Descending=$true}
$uninstallLines += @($directories | ForEach-Object {
    'RMDir "$INSTDIR\' + (ConvertTo-NsisString $_.FullName.Substring($payloadRoot.Length + 1)) + '"'
})
[IO.File]::WriteAllLines($uninstallInclude, [string[]]$uninstallLines, $utf8)

$setupFile = Join-Path $outputRoot "ePOS-Setup-$appVersion-x64.exe"
$compilerArguments = @(
    '/V3', "/DAPP_VERSION=$appVersion", "/DVC_VERSION=$($vc.version)",
    "/DPREREQ_DIR=$prerequisiteRoot",
    "/DPAYLOAD_DIR=$payloadRoot", "/DUNINSTALL_INCLUDE=$uninstallInclude"
)
Write-Host 'Checking runtime detection without installing anything on this PC...'
$checkExe = Join-Path $workRoot 'requirements-check.exe'
$checkReport = Join-Path $workRoot 'requirements-check.ini'
& $CompilerPath @compilerArguments '/DCHECK_ONLY' "/DCHECK_REPORT=$checkReport" "/DSETUP_FILE=$checkExe" $installerScript
if ($LASTEXITCODE -ne 0) { throw 'Runtime detection checker did not compile.' }
$checkProcess = Start-Process -FilePath $checkExe -WindowStyle Hidden -Wait -PassThru
if ($checkProcess.ExitCode -ne 0 -or !(Test-Path -LiteralPath $checkReport)) {
    throw 'Runtime detection checker failed.'
}
$expectedVC = 0
foreach ($dll in @('msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll')) {
    $path = Join-Path $env:WINDIR "System32\$dll"
    if (!(Test-Path -LiteralPath $path) -or
        [version](Get-Item -LiteralPath $path).VersionInfo.FileVersion -lt [version]$vc.version) { $expectedVC = 1 }
}
$report = Get-Content -LiteralPath $checkReport -Raw
if ($report -notmatch "(?m)^VCRequired=$expectedVC\s*$" -or $report -notmatch '(?m)^WebViewRequired=[01]\s*$') {
    throw "Runtime checker disagrees with actual system DLL versions: $report"
}
Write-Host $report

Write-Host 'Compiling the offline setup package...'
& $CompilerPath @compilerArguments "/DSETUP_FILE=$setupFile" $installerScript
if ($LASTEXITCODE -ne 0) { throw 'Setup compilation failed.' }
$manifest.setup = [ordered]@{
    file = (Split-Path -Leaf $setupFile)
    bytes = (Get-Item -LiteralPath $setupFile).Length
    sha256 = (Get-FileHash -LiteralPath $setupFile -Algorithm SHA256).Hash.ToLowerInvariant()
    signed = $false
}
$manifestOutput = Join-Path $outputRoot "ePOS-Setup-$appVersion-x64.manifest.json"
[IO.File]::WriteAllText($manifestOutput, ($manifest | ConvertTo-Json -Depth 6), $utf8)
[IO.File]::WriteAllText("$setupFile.sha256", "$($manifest.setup.sha256)  $(Split-Path -Leaf $setupFile)`r`n", $utf8)

# Only temporary staging content created by this invocation can be recursively removed.
$resolvedWork = (Resolve-Path -LiteralPath $workRoot).Path
$resolvedOutput = (Resolve-Path -LiteralPath $outputRoot).Path.TrimEnd('\') + '\'
if (!$resolvedWork.StartsWith($resolvedOutput, [StringComparison]::OrdinalIgnoreCase) -or
    (Split-Path -Leaf $resolvedWork) -notmatch '^stage-[a-f0-9]{32}$') {
    throw "Refusing to remove unexpected staging path: $resolvedWork"
}
Remove-Item -LiteralPath $resolvedWork -Recurse -Force
Write-Host "Created $setupFile"
Write-Host "SHA256: $($manifest.setup.sha256)"
Write-Host 'Setup is unsigned; sign it with your publishing certificate before public distribution.'
