<#
.SYNOPSIS
    录制「智宿联动 DormLink」的功能演示视频（按控件文字定位，含逐段字幕）。

.DESCRIPTION
    按时间轴自动操作 App：每一步通过 `uitest dumpLayout` 找到目标控件的实际坐标再点击，
    因此换分辨率/改版式后不必手改坐标；同时用 hdc 逐帧截屏，再用 System.Drawing 叠字幕，
    最后 ffmpeg 编码 MP4。

    为什么不用 screenrecord：当前模拟器镜像没有该命令，且模拟器窗口仅 309×529，
    直接录屏字会糊；逐帧截屏拿的是 1260×2720 原生分辨率。

.EXAMPLE
    .\record-demo.ps1 -FreshInstall -Hap "C:\build\entry-default-unsigned.hap"
#>
param(
    [string]$Hdc = 'C:\yidongruanjian\DevEco Studio\sdk\default\openharmony\toolchains\hdc.exe',
    [string]$Ffmpeg = 'C:\Program Files (x86)\qn\qnbin\ffmpeg.exe',
    [string]$Hap = '',
    [string]$Out = '',
    [switch]$FreshInstall,
    [switch]$NoCaptions,
    [int]$Fps = 25,
    [int]$Width = 720
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
$bundle = 'com.example.dormlink'
$ability = 'EntryAbility'
$tag = 'dormlink_demo_' + [guid]::NewGuid().ToString('N').Substring(0, 6)

if (-not (Test-Path $Hdc)) { throw "找不到 hdc：$Hdc" }
if (-not (Test-Path $Ffmpeg)) { throw "找不到 ffmpeg：$Ffmpeg" }

$repo = Split-Path -Parent $PSScriptRoot
if ([string]::IsNullOrEmpty($Out)) { $Out = Join-Path $repo 'docs\screenshots\10_demo.mp4' }
$outDir = Split-Path -Parent $Out
if (-not (Test-Path $outDir)) { New-Item -ItemType Directory -Force -Path $outDir | Out-Null }

$targets = & $Hdc list targets
if ($targets -match '\[Empty\]' -or [string]::IsNullOrWhiteSpace($targets)) {
    throw "没有检测到设备/模拟器，请先启动模拟器（Emulator.exe -hvd Huawei_Phone -path C:/huawei -imageRoot C:/huawei）"
}
"设备：$targets"

# ---------------------------------------------------------------- 控件定位
function Get-UiNodes {
    & $Hdc shell "uitest dumpLayout -p /data/local/tmp/dormlink_ui.json" 2>&1 | Out-Null
    $local = Join-Path ([System.IO.Path]::GetTempPath()) ($script:tag + '_ui.json')
    & $Hdc file recv /data/local/tmp/dormlink_ui.json $local 2>&1 | Out-Null
    $root = Get-Content $local -Raw -Encoding UTF8 | ConvertFrom-Json
    Remove-Item $local -Force -ErrorAction SilentlyContinue

    $list = New-Object System.Collections.ArrayList
    $stack = New-Object System.Collections.Stack
    $stack.Push($root)
    while ($stack.Count -gt 0) {
        $node = $stack.Pop()
        $a = $node.attributes
        if ($null -ne $a -and $a.bounds -match '^\[(\d+),(\d+)\]\[(\d+),(\d+)\]$') {
            [void]$list.Add([pscustomobject]@{
                text = [string]$a.text
                x1 = [int]$Matches[1]; y1 = [int]$Matches[2]
                x2 = [int]$Matches[3]; y2 = [int]$Matches[4]
            })
        }
        if ($null -ne $node.children) {
            foreach ($c in $node.children) { $stack.Push($c) }
        }
    }
    return $list
}

function Invoke-Tap([int]$x, [int]$y) {
    & $Hdc shell "uitest uiInput click $x $y" 2>&1 | Out-Null
}

# 按文字找控件并点击；多个同名时取最靠上的那个（用于筛选标签）
function Tap-Text([string]$label, [string]$unit = 'center') {
    $nodes = Get-UiNodes
    $hit = $nodes | Where-Object { $_.text -eq $label } | Sort-Object y1 | Select-Object -First 1
    if ($null -eq $hit) {
        $hit = $nodes | Where-Object { $_.text -like "*$label*" } | Sort-Object y1 | Select-Object -First 1
    }
    if ($null -eq $hit) { "  [跳过] 未找到控件：$label"; return }
    Invoke-Tap ([int](($hit.x1 + $hit.x2) / 2)) ([int](($hit.y1 + $hit.y2) / 2))
}

# 在某台设备卡片内找一行文字并点击（例如「空调」卡片里的「在线」）
function Tap-InCard([string]$anchor, [string]$label) {
    $nodes = Get-UiNodes
    $card = $nodes | Where-Object { $_.text -eq $anchor } | Sort-Object y1 | Select-Object -First 1
    if ($null -eq $card) { "  [跳过] 未找到设备：$anchor"; return }
    $target = $nodes | Where-Object {
        $_.text -like "$label*" -and $_.y1 -gt $card.y1 -and
        [math]::Abs($_.x1 - $card.x1) -lt 400
    } | Sort-Object y1 | Select-Object -First 1
    if ($null -eq $target) { "  [跳过] 卡片 $anchor 内未找到：$label"; return }
    Invoke-Tap ([int](($target.x1 + $target.x2) / 2)) ([int](($target.y1 + $target.y2) / 2))
}

# ---------------------------------------------------------------- 时间轴
# act = @{ text='...' }        按文字点
#     = @{ card='空调'; in='在线' }  在设备卡片内点
#     = @{ cmd='restart' }     重启应用
$timeline = @(
    @{ t = 0.0;  cap = '智宿联动 DormLink —— 功能演示'; act = $null },
    @{ t = 2.5;  cap = '默认 Mock 环境 26℃ / 55% / 500lx，4 台设备在线'; act = $null },
    @{ t = 5.0;  cap = '① 切换环境场景：潮湿闷热 31℃ / 85% / 300lx'; act = @{ text = '潮湿闷热' } },
    @{ t = 9.0;  cap = '② 运行规则：命中 2 条，同设备冲突按优先级裁决'; act = @{ text = '运行一次规则' } },
    @{ t = 12.5; cap = '结果：执行 1 条、冲突被覆盖 1 条，空调开 24℃'; act = $null },
    @{ t = 15.5; cap = '③ 日志页：历史条数、各状态统计、按状态筛选'; act = @{ text = '日志' } },
    @{ t = 19.0; cap = '筛选「被覆盖」：只剩冲突未执行的记录'; act = @{ text = '被覆盖' } },
    @{ t = 22.5; cap = '④ 回到面板，把空调置为「离线」'; act = @{ text = '面板' } },
    @{ t = 26.0; cap = '空调已离线，卡片变灰'; act = @{ card = '空调'; in = '在线' } },
    @{ t = 29.5; cap = '⑤ 再次运行：命中的空调规则记「设备离线」'; act = @{ text = '运行一次规则' } },
    @{ t = 33.0; cap = '结果：执行 0 条，失败 2 条'; act = $null },
    @{ t = 35.5; cap = '日志里出现「设备离线 / 动作未下发」'; act = @{ text = '日志' } },
    @{ t = 39.0; cap = '⑥ 自动演练：每 3 秒切换一组场景并自动执行'; act = @{ text = '面板' } },
    @{ t = 42.0; cap = '演练中：场景循环、设备与日志同步变化'; act = @{ text = '自动演练' } },
    @{ t = 48.5; cap = '⑦ 规则页：5 条规则、优先级徽章、启停开关'; act = @{ text = '停止演练' } },
    @{ t = 51.5; cap = '打开规则编辑器：条件、设备、动作、优先级'; act = @{ text = '规则' } },
    @{ t = 55.0; cap = '取消返回，规则列表不变'; act = @{ text = '新建规则' } },
    @{ t = 58.5; cap = '⑧ 结束进程并重启…'; act = @{ cmd = 'restart' } },
    @{ t = 64.0; cap = '重启完成：「已恢复存档」，环境与设备状态回填'; act = $null },
    @{ t = 66.5; cap = '日志页：历史仍在，说明来自 RDB 而非内存'; act = @{ text = '日志' } },
    @{ t = 70.0; cap = '演示结束'; act = $null }
)
$duration = 72.0

if ($FreshInstall) {
    if ([string]::IsNullOrEmpty($Hap) -or -not (Test-Path $Hap)) { throw "-FreshInstall 需要有效的 -Hap 路径" }
    "卸载旧版本..."
    & $Hdc uninstall $bundle 2>&1 | Out-Null
    "安装 HAP..."
    & $Hdc install -r $Hap 2>&1 | Out-Null
}

"清理设备上的旧帧..."
& $Hdc shell "cd /data/local/tmp && rm -f demo_*.jpeg demo_frames.tar dormlink_ui.json" 2>&1 | Out-Null

"启动应用..."
& $Hdc shell "aa force-stop $bundle" 2>&1 | Out-Null
Start-Sleep -Seconds 1
& $Hdc shell "aa start -a $ability -b $bundle" 2>&1 | Out-Null
Start-Sleep -Seconds 6

$sw = [System.Diagnostics.Stopwatch]::StartNew()
$done = @{}
$n = 0
$frameTimes = New-Object System.Collections.ArrayList
"开始录制（$duration 秒）..."
while ($sw.Elapsed.TotalSeconds -lt $duration) {
    $n++
    $remote = '/data/local/tmp/demo_{0:D3}.jpeg' -f $n
    & $Hdc shell "snapshot_display -f $remote" 2>&1 | Out-Null
    [void]$frameTimes.Add($sw.Elapsed.TotalSeconds)
    $t = $sw.Elapsed.TotalSeconds
    for ($i = 0; $i -lt $timeline.Count; $i++) {
        if (-not $done.ContainsKey($i) -and $t -ge $timeline[$i].t) {
            $act = $timeline[$i].act
            if ($null -ne $act) {
                if ($act.ContainsKey('cmd') -and $act.cmd -eq 'restart') {
                    & $Hdc shell "aa force-stop $bundle" 2>&1 | Out-Null
                    Start-Sleep -Seconds 1
                    & $Hdc shell "aa start -a $ability -b $bundle" 2>&1 | Out-Null
                    Start-Sleep -Seconds 4
                } elseif ($act.ContainsKey('card')) {
                    Tap-InCard $act.card $act.in
                } elseif ($act.ContainsKey('text')) {
                    Tap-Text $act.text
                }
            }
            $done[$i] = $true
        }
    }
}
$elapsed = $sw.Elapsed.TotalSeconds
"采集完成：$n 帧 / $([math]::Round($elapsed,1)) 秒"

$tmp = Join-Path ([System.IO.Path]::GetTempPath()) $tag
New-Item -ItemType Directory -Force -Path $tmp | Out-Null
try {
    "打包并取回帧..."
    & $Hdc shell "cd /data/local/tmp && tar -cf demo_frames.tar demo_*.jpeg" 2>&1 | Out-Null
    & $Hdc file recv /data/local/tmp/demo_frames.tar (Join-Path $tmp 'frames.tar') 2>&1 | Out-Null
    Push-Location $tmp
    tar -xf frames.tar
    Pop-Location

    $files = Get-ChildItem $tmp -Filter 'demo_*.jpeg' | Sort-Object Name
    if ($files.Count -eq 0) { throw "没有取到任何帧" }

    if (-not $NoCaptions) {
        "给 $($files.Count) 帧叠字幕..."
        $font = New-Object System.Drawing.Font('Microsoft YaHei', 26, [System.Drawing.FontStyle]::Bold)
        for ($k = 0; $k -lt $files.Count; $k++) {
            $time = $frameTimes[$k]
            $cap = $timeline[0].cap
            foreach ($item in $timeline) {
                # 按文字定位要在点击前先 dumpLayout（约 1 秒），字幕相应延后，避免"字幕先到、画面后到"
                $capT = $item.t
                if ($null -ne $item.act -and ($item.act.ContainsKey('text') -or $item.act.ContainsKey('card'))) {
                    $capT = $item.t + 1.2
                }
                if ($time -ge $capT) { $cap = $item.cap }
            }
            $src = $files[$k].FullName
            $dst = Join-Path $tmp ('cap_' + $files[$k].Name)
            $img = [System.Drawing.Image]::FromFile($src)
            $bmp = New-Object System.Drawing.Bitmap($img.Width, $img.Height)
            $g = [System.Drawing.Graphics]::FromImage($bmp)
            $g.DrawImage($img, 0, 0, $img.Width, $img.Height)
            $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
            $g.TextRenderingHint = [System.Drawing.Text.TextRenderingHint]::AntiAliasGridFit
            $barH = 86
            $brush = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(200, 17, 24, 39))
            $g.FillRectangle($brush, 0, ($img.Height - $barH), $img.Width, $barH)
            $white = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::White)
            $fmt = New-Object System.Drawing.StringFormat
            $fmt.Alignment = [System.Drawing.StringAlignment]::Center
            $fmt.LineAlignment = [System.Drawing.StringAlignment]::Center
            $rect = New-Object System.Drawing.RectangleF(20, ($img.Height - $barH), ($img.Width - 40), $barH)
            $g.DrawString($cap, $font, $white, $rect, $fmt)
            $g.Dispose()
            $bmp.Save($dst, [System.Drawing.Imaging.ImageFormat]::Jpeg)
            $bmp.Dispose()
            $img.Dispose()
        }
    }

    # 帧间隔不均匀（定位控件会额外耗时），用 concat + 每帧时长还原真实节奏
    $listLines = @()
    for ($k = 0; $k -lt $files.Count; $k++) {
        $name = if ($NoCaptions) { $files[$k].Name } else { 'cap_' + $files[$k].Name }
        $dur = 0.5
        if ($k -lt ($files.Count - 1)) { $dur = $frameTimes[$k + 1] - $frameTimes[$k] }
        if ($dur -le 0) { $dur = 0.05 }
        $listLines += "file '$name'"
        $listLines += ("duration " + ([math]::Round($dur, 3)).ToString([System.Globalization.CultureInfo]::InvariantCulture))
    }
    $lastName = if ($NoCaptions) { $files[-1].Name } else { 'cap_' + $files[-1].Name }
    $listLines += "file '$lastName'"
    $listPath = Join-Path $tmp 'frames.txt'
    Set-Content -Path $listPath -Value $listLines -Encoding ASCII

    "编码：$($files.Count) 帧（按真实时长）-> $Out"
    $prevEap = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    Push-Location $tmp
    & $Ffmpeg -loglevel error -y -f concat -safe 0 -i 'frames.txt' `
        -vf "scale=${Width}:-2" -c:v libx264 -preset slow -crf 22 -pix_fmt yuv420p `
        -r $Fps -movflags +faststart $Out 2>&1 | Out-Null
    Pop-Location
    $ErrorActionPreference = $prevEap
    if (-not (Test-Path $Out)) { throw "ffmpeg 没有生成输出文件：$Out" }
}
finally {
    & $Hdc shell "cd /data/local/tmp && rm -f demo_*.jpeg demo_frames.tar dormlink_ui.json" 2>&1 | Out-Null
    if (Test-Path $tmp) { Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue }
}

$size = [math]::Round((Get-Item $Out).Length / 1KB)
"完成：$Out（$size KB）"
