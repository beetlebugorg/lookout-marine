# build-core.ps1 — build the Zig chart core for the Windows shell.
#
# Analog of linux/build-core.sh. Runs `zig build lib -Dbackend=d3d12` for the
# platform the vcxproj is being built for (MSVC ABI) and normalizes the artifact
# names MSVC link wants: the core installs as lookout_marine.lib, but tile57
# rides along as libtile57.a (a COFF archive despite the .a name), which link
# wants as tile57.lib.
#
# A DEBUG CORE DOES NOT RUN. -Configuration Debug builds the core with
# -Doptimize=debug, and the app then dies at startup with a stack overflow
# (0xC00000FD): Zig's Debug frames are far larger than fast's and the
# app's default 1 MB stack does not hold them. The same shell relinked against
# a fast core starts and runs normally, so it is the core's frames, not
# the shell's. Debug is still worth building — it is what CI compiles, and it
# catches what a Release build's inlining hides — but to RUN the app, build the
# core Release even when building the shell Debug.
#
# Usage:  pwsh windows/build-core.ps1 [-Configuration Debug|Release] [-Platform ARM64|x64]
param(
    [ValidateSet('Debug', 'Release')]
    [string]$Configuration = 'Release',
    [ValidateSet('ARM64', 'x64')]
    [string]$Platform = 'ARM64'
)
$ErrorActionPreference = 'Stop'

$repo = (Resolve-Path "$PSScriptRoot\..").Path
# The core chases 60 fps; fast unless developing the engine itself.
$opt = if ($Configuration -eq 'Debug') { 'debug' } else { 'fast' }
$zigTarget = if ($Platform -eq 'x64') { 'x86_64-windows-msvc' } else { 'aarch64-windows-msvc' }

Push-Location $repo
try {
    # No -Dbackend option exists in build.zig: the D3D12 backend is selected by
    # the windows target itself (charttable's build). Passing one fails the build.
    $args = @('lib', "-Dtarget=$zigTarget", "-Doptimize=$opt")

    Write-Host "zig build $($args -join ' ')"
    & zig build @args
    if ($LASTEXITCODE -ne 0) { throw "zig build failed ($LASTEXITCODE)" }

    # The shipped plugin set into zig-out\plugins-bundled, which the vcxproj's
    # LkCopyBundledPlugins target copies beside the exe. The modules are wasm,
    # so this takes no -Dtarget and builds nothing native.
    Write-Host "zig build plugins"
    & zig build plugins
    if ($LASTEXITCODE -ne 0) { throw "zig build plugins failed ($LASTEXITCODE)" }
}
finally {
    Pop-Location
}

$lib = Join-Path $repo 'zig-out\lib'
Copy-Item (Join-Path $lib 'libtile57.a') (Join-Path $lib 'tile57.lib') -Force
Write-Host "core ready: $lib\lookout_marine.lib, $lib\tile57.lib"
