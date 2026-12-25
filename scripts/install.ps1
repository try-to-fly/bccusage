[CmdletBinding()]
param(
    [string]$Version = $env:BCCUSAGE_VERSION,
    [string]$InstallDir = "",
    [switch]$NoPathUpdate
)

$ErrorActionPreference = "Stop"
$Repo = "try-to-fly/bccusage"

# 兼容 PowerShell 5.1 的 TLS 1.2 设置
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

if ([string]::IsNullOrWhiteSpace($InstallDir)) {
    if (-not [string]::IsNullOrWhiteSpace($env:BCCUSAGE_INSTALL_DIR)) {
        $InstallDir = $env:BCCUSAGE_INSTALL_DIR
    } else {
        if ([string]::IsNullOrWhiteSpace($env:LOCALAPPDATA)) {
            throw "无法确定默认安装目录（LOCALAPPDATA 为空），请使用 -InstallDir 指定路径。"
        }
        $InstallDir = Join-Path $env:LOCALAPPDATA "bccusage\bin"
    }
}

$Arch = $env:PROCESSOR_ARCHITECTURE
if ([string]::IsNullOrWhiteSpace($Arch)) {
    try {
        $Arch = [System.Runtime.InteropServices.RuntimeInformation]::OSArchitecture.ToString()
    } catch {
        $Arch = ""
    }
}
if ($Arch -notin @("AMD64", "X64", "x86_64")) {
    throw "暂不支持当前 Windows 架构 '$Arch'（目前仅提供实验性 windows-x86_64 预编译包）。"
}

$Headers = @{ "User-Agent" = "bccusage-installer" }

if ([string]::IsNullOrWhiteSpace($Version)) {
    Write-Host "正在解析 $Repo 最新版本..."
    $Latest = Invoke-RestMethod -Uri "https://api.github.com/repos/$Repo/releases/latest" -Headers $Headers
    $Tag = $Latest.tag_name
    if ([string]::IsNullOrWhiteSpace($Tag)) {
        throw "无法获取最新版本，请使用 -Version 指定版本。"
    }
} else {
    if ($Version.StartsWith("v")) {
        $Tag = $Version
    } else {
        $Tag = "v$Version"
    }
}

$Archive = "bccusage-$Tag-windows-x86_64.zip"
$BaseUrl = "https://github.com/$Repo/releases/download/$Tag"
$TempDir = Join-Path ([System.IO.Path]::GetTempPath()) ("bccusage-install-" + [Guid]::NewGuid().ToString("N"))

New-Item -ItemType Directory -Path $TempDir -Force | Out-Null
try {
    $ArchivePath = Join-Path $TempDir $Archive
    $SumsPath = Join-Path $TempDir "SHA256SUMS.txt"

    Write-Host "正在下载 $Archive ($Tag)..."
    try {
        Invoke-WebRequest -Uri "$BaseUrl/$Archive" -OutFile $ArchivePath -Headers $Headers -UseBasicParsing
    } catch {
        $StatusCode = $null
        if ($_.Exception.Response -and $_.Exception.Response.StatusCode) {
            $StatusCode = [int]$_.Exception.Response.StatusCode
        }
        if ($StatusCode -eq 404) {
            throw "未找到 $Archive (404)。注意：Windows 为 Blood 实验性平台，版本 $Tag 可能未附带 Windows 预编译产物。"
        }
        throw
    }

    Write-Host "正在下载 SHA256SUMS.txt..."
    Invoke-WebRequest -Uri "$BaseUrl/SHA256SUMS.txt" -OutFile $SumsPath -Headers $Headers -UseBasicParsing

    $ExpectedHash = $null
    foreach ($Line in Get-Content -Path $SumsPath) {
        if ($Line -match '^\s*([0-9a-fA-F]{64})\s+\*?(.+?)\s*$') {
            if ($Matches[2] -eq $Archive) {
                $ExpectedHash = $Matches[1].ToLowerInvariant()
                break
            }
        }
    }
    if ([string]::IsNullOrWhiteSpace($ExpectedHash)) {
        throw "SHA256SUMS.txt 中未找到 $Archive 的校验条目。"
    }

    $ActualHash = (Get-FileHash -Path $ArchivePath -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($ActualHash -ne $ExpectedHash) {
        throw "SHA256 校验失败（期望 $ExpectedHash，实际 $ActualHash）。"
    }
    Write-Host "SHA256 校验通过。"

    $ExtractDir = Join-Path $TempDir "extract"
    Expand-Archive -Path $ArchivePath -DestinationPath $ExtractDir -Force

    $ExeSrc = Join-Path $ExtractDir "bccusage.exe"
    if (-not (Test-Path -Path $ExeSrc -PathType Leaf)) {
        $Found = Get-ChildItem -Path $ExtractDir -Filter "bccusage.exe" -Recurse -File | Select-Object -First 1
        if ($null -eq $Found) {
            throw "压缩包中未找到 bccusage.exe。"
        }
        $ExeSrc = $Found.FullName
    }

    New-Item -ItemType Directory -Path $InstallDir -Force | Out-Null
    $DestExe = Join-Path $InstallDir "bccusage.exe"
    Copy-Item -Path $ExeSrc -Destination $DestExe -Force
    Write-Host "已安装到 $DestExe"

    if (-not $NoPathUpdate) {
        $NormTarget = $InstallDir.TrimEnd('\').ToLowerInvariant()
        $UserPath = [Environment]::GetEnvironmentVariable("Path", "User")
        $Entries = @()
        if (-not [string]::IsNullOrWhiteSpace($UserPath)) {
            $Entries = $UserPath -split ';' | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }
        }
        $AlreadyInUserPath = $false
        foreach ($Entry in $Entries) {
            if ($Entry.Trim().TrimEnd('\').ToLowerInvariant() -eq $NormTarget) {
                $AlreadyInUserPath = $true
                break
            }
        }
        if (-not $AlreadyInUserPath) {
            $NewUserPath = if ([string]::IsNullOrWhiteSpace($UserPath)) {
                $InstallDir
            } else {
                ($UserPath.TrimEnd(';')) + ";" + $InstallDir
            }
            [Environment]::SetEnvironmentVariable("Path", $NewUserPath, "User")
            Write-Host "已将 $InstallDir 添加到用户级 PATH（重新打开终端后生效）。"
        }

        $SessionHas = $false
        foreach ($Entry in ($env:PATH -split ';')) {
            if (-not [string]::IsNullOrWhiteSpace($Entry) -and $Entry.Trim().TrimEnd('\').ToLowerInvariant() -eq $NormTarget) {
                $SessionHas = $true
                break
            }
        }
        if (-not $SessionHas) {
            $env:PATH = $env:PATH.TrimEnd(';') + ";" + $InstallDir
        }
    }

    & $DestExe --version
    if ($LASTEXITCODE -ne 0) {
        throw "验证执行 $DestExe --version 失败（退出码 $LASTEXITCODE）。"
    }
} finally {
    if (Test-Path -Path $TempDir) {
        Remove-Item -Path $TempDir -Recurse -Force -ErrorAction SilentlyContinue
    }
}
