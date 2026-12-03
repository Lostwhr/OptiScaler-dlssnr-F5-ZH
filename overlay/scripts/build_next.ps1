# 覆盖 scripts/build.ps1 —— 给构建脚本补两处「上游 nightly 包」兼容，其余逻辑原样执行。
#
# 为什么要这一层：
#   CI 的 workflow 只负责把上游 nightly 的 *.zip 下到 $RUNNER_TEMP\upstream-pkg，
#   既不传 -F5LowSourceZip，也不管包内条目名用的是反斜杠（OptiScaler\plugins\f5low.dll）。
#   build.ps1 里用 ZipFile.GetEntry('OptiScaler/plugins/f5low.dll') 按字节全等查条目，
#   碰上反斜杠布局必然返回 null，于是 throw「上游可能改了 F5Low 的打包布局」，
#   成品就缺 f5low.dll 与 libxess_fg 1.3.4.95（F5 帧生成整个功能没了）。
#
# 做法：
#   从 git 取出未改动的 scripts/build.ps1，打两处补丁写到临时文件再执行。
#   这样本仓库不用再维护第二份完整的构建脚本，补丁锚点失效时会明确报错而不是静默降级。

param(
    [Parameter(Mandatory = $true)][string]$SourceDir,
    [Parameter(Mandatory = $true)][string]$OutDir,
    [string]$MsbuildPath = "",
    [switch]$SkipStreamline,
    [switch]$AcceptNvidiaLicenses,
    [string]$F5LowSourceZip = ""
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
# 取原版必须显式指定解码。
#   直接写 `& git ... show ...` 的话，PowerShell 按 [Console]::OutputEncoding 解原生输出，
#   CI 上这套解码不保证是 UTF-8 —— 中文注释被按 ANSI 解出来会吃掉行尾换行，
#   打补丁后 param() 块整个散架（v0.1.41 Run #16 就是这么挂的：
#   "The assignment expression is not valid" at [string]$MsbuildPath = ""）。
#   用 .NET Process 并显式给 StandardOutputEncoding，解出来的文本才和 git 里的字节一一对应。
$psi = New-Object Diagnostics.ProcessStartInfo
$psi.FileName = 'git'
$psi.Arguments = '-C "' + $root + '" show HEAD:scripts/build.ps1'
$psi.UseShellExecute = $false
$psi.RedirectStandardOutput = $true
$psi.RedirectStandardError = $true
$psi.StandardOutputEncoding = New-Object Text.UTF8Encoding($false)
$proc = [Diagnostics.Process]::Start($psi)
$text = $proc.StandardOutput.ReadToEnd()
$err = $proc.StandardError.ReadToEnd()
$proc.WaitForExit()
if ($proc.ExitCode -ne 0 -or -not $text) {
    throw ("取原始 scripts/build.ps1 失败（git show HEAD:scripts/build.ps1）: " + $err)
}
# 中文断言：解出来不对就立刻报错，别把乱码写进补丁产物、再让 MSBuild 报莫名其妙的错。
if (-not $text.Contains('汉化版构建脚本')) {
    throw '原始 scripts/build.ps1 解码异常：没读到预期的中文注释'
}

# 补丁 1：条目名分隔符归一化成 '/' 再比对，正斜杠/反斜杠两种布局都能命中。
$old1 = '            $e = $zip.GetEntry($entry)'
$new1 = '            $e = $null; foreach ($fe in $zip.Entries) { if ($fe.FullName.Replace([char]92, [char]47) -eq $entry) { $e = $fe; break } }'
if (-not $text.Contains($old1)) { throw "补丁1 锚点没找到: $old1" }
$text = $text.Replace($old1, $new1)
# 补丁 2：没传 -F5LowSourceZip 时，自动从 $RUNNER_TEMP\upstream-pkg 里挑「含 f5low.dll」的那个包。
#        不能按体积挑 —— 源码归档 archive/refs/tags/nightly.zip 通常比发布包更大。
$old2 = 'if ($F5LowSourceZip) {'
$new2 = @'
if (-not $F5LowSourceZip -and $env:RUNNER_TEMP) {
    $pkgDir = Join-Path $env:RUNNER_TEMP 'upstream-pkg'
    if (Test-Path -LiteralPath $pkgDir) {
        foreach ($cand in Get-ChildItem -LiteralPath $pkgDir -Filter *.zip -ErrorAction SilentlyContinue) {
            $has = $false
            try {
                $probe = [IO.Compression.ZipFile]::OpenRead($cand.FullName)
                foreach ($pe in $probe.Entries) {
                    if ($pe.FullName.Replace([char]92, [char]47) -eq 'OptiScaler/plugins/f5low.dll') { $has = $true; break }
                }
                $probe.Dispose()
            } catch { $has = $false }
            if ($has) {
                $F5LowSourceZip = $cand.FullName
                Write-Host ("自动选用上游包: {0} ({1:N0} 字节)" -f $cand.Name, $cand.Length)
                break
            }
        }
    }
}
if ($F5LowSourceZip) {
'@
$i = $text.IndexOf($old2)
if ($i -lt 0) { throw "补丁2 锚点没找到: $old2" }
# 只替换第一处（5.6 节那个），后面的「自检」分支保持原样
$text = $text.Substring(0, $i) + $new2 + $text.Substring($i + $old2.Length)
$patched = Join-Path $env:TEMP 'build_zh_patched.ps1'
# 写带 BOM 的 UTF-8：Windows PowerShell 5.1 在没有 BOM 时按 ANSI 解 .ps1，
# 中文注释会被解成乱码，严重时连引号都会被吃掉导致语法错误。
[IO.File]::WriteAllText($patched, $text, (New-Object Text.UTF8Encoding($true)))
Write-Host "已对 scripts/build.ps1 打补丁 -> $patched"

$call = @{
    SourceDir            = $SourceDir
    OutDir               = $OutDir
    MsbuildPath          = $MsbuildPath
    SkipStreamline       = $SkipStreamline
    AcceptNvidiaLicenses = $AcceptNvidiaLicenses
    F5LowSourceZip       = $F5LowSourceZip
}
& $patched @call
