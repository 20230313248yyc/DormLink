<#
.SYNOPSIS
    把 DormLink 初始化为 Git 仓库并按报告的 6 次提交分组提交。

.DESCRIPTION
    运行前请确认：
      1) 已安装 Git（git --version 能输出版本）；
      2) 已配置身份（git config --global user.name / user.email）；
      3) 目录在英文路径下（hvigor 不接受中文路径）。

    脚本只做本地提交，不会推送；推送请按 docs/建仓与提交说明.md 第 5 步。

.EXAMPLE
    .\init-git.ps1
#>
param(
    [string]$Repo = ''
)

$ErrorActionPreference = 'Stop'

if ([string]::IsNullOrEmpty($Repo)) { $Repo = Split-Path -Parent $PSScriptRoot }
if (-not (Test-Path (Join-Path $Repo 'oh-package.json5'))) { throw "看起来不是工程根目录：$Repo" }
Set-Location $Repo

if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
    throw "未找到 git，请先安装：winget install --id Git.Git -e"
}
if (Test-Path (Join-Path $Repo '.git')) {
    throw "该目录已经是 Git 仓库，如需重来请先删除 .git 目录"
}

$name = git config --global user.name
$email = git config --global user.email
if ([string]::IsNullOrEmpty($name) -or [string]::IsNullOrEmpty($email)) {
    throw "请先配置身份：git config --global user.name ""你的名字""; git config --global user.email ""你的邮箱"""
}

"初始化仓库：$Repo"
git init | Out-Null
git branch -M main | Out-Null

$commits = @(
    @{
        msg   = 'chore: 初始化 DormLink 工程（API17 / Stage）'
        paths = @(
            'AppScope', 'build-profile.json5', 'hvigorfile.ts', 'hvigor',
            'oh-package.json5', 'oh-package-lock.json5', 'code-linter.json5',
            '.gitignore', '.clang-format',
            'entry/build-profile.json5', 'entry/hvigorfile.ts', 'entry/oh-package.json5',
            'entry/obfuscation-rules.txt', 'entry/.gitignore', 'entry/src/main/module.json5',
            'entry/src/main/resources', 'entry/src/main/ets/entryability',
            'entry/src/main/ets/entrybackupability', 'entry/src/mock'
        )
    },
    @{
        msg   = 'feat: 规则引擎（优先级、冲突裁决、离线失败）'
        paths = @('entry/src/main/ets/model/Models.ets', 'entry/src/main/ets/logic/RuleEngine.ets')
    },
    @{
        msg   = 'feat: 事件总线与三 Tab 页面'
        paths = @('entry/src/main/ets/logic/EventBus.ets', 'entry/src/main/ets/pages/Index.ets')
    },
    @{
        msg   = 'feat: Preferences 配置 + RDB 日志仓储与统计'
        paths = @('entry/src/main/ets/logic/RuleStore.ets', 'entry/src/main/ets/logic/LogRepository.ets')
    },
    @{
        msg   = 'test: 13 条用例（冲突/离线/事件/序列化）'
        paths = @('entry/src/ohosTest', 'entry/src/test')
    },
    @{
        msg   = 'docs: README、需求说明书、截图与录屏'
        paths = @('README.md', 'docs', 'tools')
    }
)

$i = 0
foreach ($c in $commits) {
    $i++
    foreach ($p in $c.paths) {
        if (Test-Path (Join-Path $Repo $p)) { git add -- $p }
    }
    git commit -m $c.msg | Out-Null
    "  [$i/6] $($c.msg)"
}

""
"提交记录（把这些短哈希抄进报告表 4.1）："
git log --oneline
""
"下一步："
"  git remote add origin https://github.com/<你的用户名>/DormLink.git"
"  git push -u origin main"
