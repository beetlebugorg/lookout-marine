# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
#
# Checks the signed Windows zip of a release against the zip of its build,
# and stops the release when one file is wrong:
#
#   pwsh scripts/check-windows-signatures.ps1 -Built BUILT.zip -Signed SIGNED.zip
#        -Name NAME [-TrialCertificate TRIAL.cer] [-List LIST.txt]
#
# - Both zips hold the same files, and each file that is no program is the same.
# - A program (.exe or .dll) that has no signature in the build is ours. In the
#   signed zip it has a good signature, with NAME as the name of the
#   certificate, and a time stamp.
# - A program that came with a signature, as the DLLs of Microsoft, is the
#   same file as in the build.
# - A trial run of release.yml signs with a certificate that it makes itself,
#   and Windows trusts no such certificate. With -TrialCertificate, a
#   signature with that certificate counts as good.
#
# LIST gets a line for each program that we signed: its path in the zip, its
# SHA-256, the name in the certificate, and the time of the check. The same
# line comes first for the signed zip itself.
param(
    [Parameter(Mandatory)] [string] $Built,
    [Parameter(Mandatory)] [string] $Signed,
    [Parameter(Mandatory)] [string] $Name,
    [string] $TrialCertificate,
    [string] $List
)
$ErrorActionPreference = 'Stop'

$work = Join-Path ([IO.Path]::GetTempPath()) "signatures-$([guid]::NewGuid())"
Expand-Archive -LiteralPath $Built -DestinationPath "$work/built"
Expand-Archive -LiteralPath $Signed -DestinationPath "$work/signed"

$trial = $null
if ($TrialCertificate) {
    $trial = [Security.Cryptography.X509Certificates.X509Certificate2]::new((Resolve-Path $TrialCertificate).Path)
}
$time = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')

function Get-Files([string] $root) {
    $full = (Resolve-Path $root).Path
    Get-ChildItem -LiteralPath $full -Recurse -File |
        ForEach-Object { $_.FullName.Substring($full.Length + 1).Replace('\', '/') } |
        Sort-Object
}

$faults = [Collections.Generic.List[string]]::new()
$lines = [Collections.Generic.List[string]]::new()
$lines.Add("$(Split-Path -Leaf $Signed)`t$((Get-FileHash -LiteralPath $Signed -Algorithm SHA256).Hash.ToLower())`t-`t$time")

$before = @(Get-Files "$work/built")
$after = @(Get-Files "$work/signed")
foreach ($d in Compare-Object $before $after) {
    $where = if ($d.SideIndicator -eq '<=') { 'only in the build' } else { 'only in the signed zip' }
    $faults.Add("$($d.InputObject): $where")
}

$signedByUs = 0
foreach ($f in $before) {
    if ($after -notcontains $f) { continue }
    $a = "$work/built/$f"
    $b = "$work/signed/$f"
    $hashA = (Get-FileHash -LiteralPath $a -Algorithm SHA256).Hash
    $hashB = (Get-FileHash -LiteralPath $b -Algorithm SHA256).Hash
    $program = $f -match '\.(exe|dll)$'
    $ours = $program -and (Get-AuthenticodeSignature -LiteralPath $a).Status -eq 'NotSigned'
    if (-not $ours) {
        if ($hashA -ne $hashB) { $faults.Add("${f}: changed by the signing, and it is no program of ours") }
        continue
    }
    $signedByUs++
    $s = Get-AuthenticodeSignature -LiteralPath $b
    $cert = $s.SignerCertificate
    $good = $s.Status -eq 'Valid'
    if (-not $good -and $trial -and $cert -and $cert.Thumbprint -eq $trial.Thumbprint) {
        # Only the root is unknown to Windows: the file and its signature agree.
        $good = $s.Status -eq 'UnknownError' -and $s.StatusMessage -match 'root'
    }
    if ($s.Status -eq 'NotSigned') { $faults.Add("${f}: no signature"); continue }
    if (-not $good) { $faults.Add("${f}: the signature is $($s.Status): $($s.StatusMessage)"); continue }
    $cn = $cert.GetNameInfo([Security.Cryptography.X509Certificates.X509NameType]::SimpleName, $false)
    if ($cn -ne $Name) { $faults.Add("${f}: signed by '$cn', and the release wants '$Name'"); continue }
    if (-not $s.TimeStamperCertificate) { $faults.Add("${f}: the signature has no time stamp"); continue }
    $lines.Add("$f`t$($hashB.ToLower())`t$cn`t$time")
}
if ($signedByUs -eq 0) { $faults.Add('the build has no program of ours, so no signature was checked') }

Remove-Item -LiteralPath $work -Recurse -Force
if ($faults.Count) {
    $faults | ForEach-Object { Write-Output "fault: $_" }
    Write-Output "$($faults.Count) faults: the release stops."
    exit 1
}
if ($List) { [IO.File]::WriteAllLines($List, $lines) }
Write-Output "good: $signedByUs programs of ours signed by '$Name' with a time stamp, and $($before.Count - $signedByUs) other files the same as in the build."
