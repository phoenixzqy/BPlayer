param(
    [Parameter(Mandatory = $true)][string]$ReleaseDirectory,
    [Parameter(Mandatory = $true)][string]$OutputDirectory,
    [string]$CertificateThumbprint,
    [switch]$CreateCertificate,
    [string]$PfxPath,
    [string]$PfxPassword
)

$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest
$signingSources = @(@(
    [bool]$CreateCertificate,
    -not [string]::IsNullOrWhiteSpace($CertificateThumbprint),
    -not [string]::IsNullOrWhiteSpace($PfxPath)
) | Where-Object { $_ })
if ($signingSources.Count -ne 1) {
    throw "Choose exactly one of -CreateCertificate, -CertificateThumbprint, or -PfxPath."
}
if ([string]::IsNullOrWhiteSpace($PfxPath) -ne
    [string]::IsNullOrWhiteSpace($PfxPassword)) {
    throw "-PfxPath and -PfxPassword must be supplied together."
}
$source = (Get-Item -LiteralPath $ReleaseDirectory).FullName.TrimEnd('\')
$repository = (Get-Item -LiteralPath (Join-Path $PSScriptRoot "..\..")).FullName.TrimEnd('\')
if (-not [IO.Path]::IsPathRooted($OutputDirectory)) {
    throw "OutputDirectory must be absolute and outside the source checkout."
}
$output = [IO.Path]::GetFullPath($OutputDirectory).TrimEnd('\')
foreach ($root in @($source, $repository)) {
    if ($output.Equals($root, [StringComparison]::OrdinalIgnoreCase) -or
        $output.StartsWith("$root\", [StringComparison]::OrdinalIgnoreCase)) {
        throw "Do not sign inside the checkout or original release directory."
    }
}
if (Test-Path -LiteralPath $output) { throw "Refusing to overwrite an existing output." }
foreach ($required in @("bplayer.exe", "flutter_windows.dll", "data\icudtl.dat", "data\flutter_assets")) {
    if (-not (Test-Path -LiteralPath (Join-Path $source $required))) {
        throw "Incomplete release: $required is missing."
    }
}
if ((Get-AuthenticodeSignature -LiteralPath "$source\bplayer.exe").Status -ne "NotSigned") {
    throw "The input EXE must be unsigned; do not replace an existing publisher's signature."
}
$signTool = Get-ChildItem "${env:ProgramFiles(x86)}\Windows Kits\10\bin\*\x64\signtool.exe" |
    Sort-Object { [version]$_.Directory.Parent.Name } -Descending |
    Select-Object -First 1
if ($null -eq $signTool) { throw "Windows SDK x64 SignTool is required." }

$certificate = $null
$removeCertificate = $false
if ($CreateCertificate) {
    $certificate = New-SelfSignedCertificate -Type CodeSigningCert `
        -Subject "CN=BPlayer Development" -FriendlyName "BPlayer development only" `
        -CertStoreLocation "Cert:\CurrentUser\My" `
        -KeyAlgorithm RSA -KeyLength 3072 -HashAlgorithm SHA256 `
        -KeyExportPolicy NonExportable -NotAfter (Get-Date).AddYears(1)
} elseif ($PfxPath) {
    if (-not [IO.Path]::IsPathRooted($PfxPath) -or
        -not (Test-Path -LiteralPath $PfxPath -PathType Leaf)) {
        throw "PfxPath must be an existing absolute file path."
    }
    $existingThumbprints = @(
        Get-ChildItem -LiteralPath "Cert:\CurrentUser\My" |
            ForEach-Object { $_.Thumbprint }
    )
    $securePassword = ConvertTo-SecureString $PfxPassword -AsPlainText -Force
    $certificate = Import-PfxCertificate -FilePath $PfxPath `
        -CertStoreLocation "Cert:\CurrentUser\My" `
        -Password $securePassword `
        -Exportable:$false
    $removeCertificate = $certificate.Thumbprint -notin $existingThumbprints
} else {
    if ($CertificateThumbprint -notmatch '^[0-9a-fA-F]{40}$') {
        throw "Expected an exact certificate thumbprint."
    }
    $certificate = Get-Item -LiteralPath "Cert:\CurrentUser\My\$CertificateThumbprint"
}
if (-not $certificate.HasPrivateKey -or
    $certificate.Subject -ne "CN=BPlayer Development" -or
    $certificate.Issuer -ne $certificate.Subject -or
    $certificate.NotBefore -gt (Get-Date) -or
    $certificate.NotAfter -le (Get-Date) -or
    "1.3.6.1.5.5.7.3.3" -notin @($certificate.EnhancedKeyUsageList.ObjectId)) {
    throw "An unexpired BPlayer Development self-signed code-signing key is required."
}

try {
    New-Item -ItemType Directory -Path $output | Out-Null
    foreach ($item in Get-ChildItem -LiteralPath $source -Force) {
        Copy-Item -LiteralPath $item.FullName -Destination $output -Recurse
    }
    $exe = Join-Path $output "bplayer.exe"
    & $signTool.FullName sign /s My /sha1 $certificate.Thumbprint /fd SHA256 /d "BPlayer development build" $exe
    if ($LASTEXITCODE -ne 0) { throw "SignTool failed with exit code $LASTEXITCODE." }
    $signature = Get-AuthenticodeSignature -LiteralPath $exe
    if ($null -eq $signature.SignerCertificate -or
        $signature.SignerCertificate.Thumbprint -ne $certificate.Thumbprint -or
        $signature.Status -in @("NotSigned", "HashMismatch", "NotSupported")) {
        throw "The expected Authenticode signature was not found: $($signature.Status)."
    }
    # Export only the public certificate, never a PFX/private key or new trust anchor.
    Export-Certificate -Cert $certificate -FilePath "$output\BPlayer-Development.cer" | Out-Null
    $report = [ordered]@{
        purpose = "development-only; not publicly trusted"
        subject = $certificate.Subject
        thumbprint = $certificate.Thumbprint
        expiresUtc = $certificate.NotAfter.ToUniversalTime().ToString("o")
        signatureStatus = $signature.Status.ToString()
        signatureMessage = $signature.StatusMessage
        timestamped = $false
        trustStoresModified = $false
        executableSha256 = (Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash.ToLowerInvariant()
    }
    $report | ConvertTo-Json | Set-Content -LiteralPath "$output\development-signing.json" -Encoding UTF8
    Write-Output "Signed copy: $output"
    Write-Output "Reuse certificate: $($certificate.Thumbprint)"
    Write-Output "Windows signature status: $($signature.Status)"
    Write-Warning "Self-signing is not Windows trust or Defender approval. No trust roots or security policies were changed."
} finally {
    if ($removeCertificate -and $null -ne $certificate) {
        Remove-Item -LiteralPath "Cert:\CurrentUser\My\$($certificate.Thumbprint)" -Force
    }
}
