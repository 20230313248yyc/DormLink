# 智宿联动 DormLink —— 智能宿舍自动化规则编排 App

> 《鸿蒙高级应用开发工程师认证》期末大作业
> 指定主题：**主题三 联动实验室**
> 独立完成：叶宇宸（20230313248）

## 一、作品简介

宿舍里的灯、空调、窗帘、加湿器各自独立控制时，住的人要反复手动调整。**智宿联动**把这些设备放进一个可编排的规则系统里：用户写「满足什么条件就执行什么动作」的联动规则，App 用一套 Mock 的室内环境（温度、湿度、光照）驱动规则引擎，实时算出哪些规则命中、设备怎么变化、哪条规则因冲突被覆盖、哪台设备离线导致动作失败，并把全过程发布成事件、写入本地数据库。

一条完整路径：**新建规则 → 调整 Mock 环境（或自动演练）→ 运行引擎 → 看设备联动与执行日志 → 发现冲突/离线并调整 → 退出应用再打开，配置与历史日志原样恢复**。

## 二、功能清单

| 需求 | 实现情况 |
| --- | --- |
| ≥4 类可控设备 | 主灯（开关/亮度）、空调（开关/目标温度）、窗帘（开合度）、加湿器（开关/档位），每台可切「在线/离线」 |
| ≥3 项可调环境数据 | 温度 10~40℃、湿度 0~100%、光照 0~1000lx |
| ≥2 组场景演练 | 「回宿舍」「深夜」「潮湿闷热」3 组，另有**自动演练**：每 3 秒切换一组场景并自动执行，共 6 轮 |
| ≥4 条规则，含 1 条双条件 | 内置 5 条，其中「闷热除湿」= 湿度>70% **且** 温度>26℃ |
| 规则增删改启停 | 支持；保存前校验名称、阈值范围、设备存在、档位、优先级、重名 |
| 引擎按实际输入计算 | `runOnce()` 按优先级降序求值、执行，返回设备、日志、序号与计数 |
| 记录条件/变化/顺序 | 日志含序号、时间、规则名、条件文本、`设备 原值 → 新值`、状态 |
| 冲突有明确优先级 | 同一设备被多条命中时高优先级生效，其余记「被覆盖」 |
| **异常处理** | 目标设备离线时记「设备离线 / 动作未下发」，计入 failed |
| **事件通信** | 引擎通过 `RuleListener` 把结果交给 `EventBus`（`@ohos.events.emitter`）发布，页面订阅后更新界面并落库 |
| 保存设备/规则/记录 | 规则、设备、环境、序号存 **Preferences**；执行日志存 **RDB**（`exec_log` 表） |
| 退出重启恢复 | 结束进程后重开：配置回填、历史日志仍可查，标题显示「已恢复存档」 |
| 测试 ≥6 条 | **13 条** Hypium 用例，覆盖正常/边界/异常/冲突/离线/事件/序列化，模拟器实测 `Tests run: 14, Failure: 0, Error: 0, Pass: 14` |

## 三、开发环境

- DevEco Studio 5.0.13.230，HarmonyOS SDK API 17（5.0.5 Release）
- ArkTS / Stage 模型，运行于 HarmonyOS 5.0.5(17) 模拟器
- 测试框架 @ohos/hypium 1.0.21

## 四、目录结构

```
DormLink/
├─ AppScope/app.json5                 bundleName = com.example.dormlink
├─ entry/src/main/ets/
│  ├─ entryability/EntryAbility.ets   入口 Ability
│  ├─ model/Models.ets                数据模型、默认设备/规则/场景（DeviceState 含 offline）
│  ├─ logic/RuleEngine.ets            条件求值、校验、优先级执行、冲突裁决、离线失败
│  ├─ logic/EventBus.ets              emitter 发布/订阅（rule.result、drill.tick）
│  ├─ logic/RuleStore.ets             Preferences 配置持久化
│  ├─ logic/LogRepository.ets         RDB 日志仓储（建表、写入、倒序查询、状态统计）
│  └─ pages/Index.ets                 面板 / 规则 / 日志 三个 Tab，自动演练定时器
├─ entry/src/ohosTest/ets/test/       13 条单元测试
└─ docs/
   ├─ 需求说明书.md
   ├─ test-output.txt                 aa test 实跑输出
   └─ screenshots/                    截图、架构图、流程图、演示 GIF/MP4
```

## 五、运行方法

1. DevEco Studio 打开工程（**工程路径不要含中文**，hvigor 会拒绝非 ASCII 路径）；
2. 若提示依赖缺失，执行 `ohpm install` 安装 `@ohos/hypium`、`@ohos/hamock`；
3. 启动 API 17 的模拟器或真机，Run `entry`；
4. 底部三个 Tab：「面板」「规则」「日志」。

命令行编译：

```bash
hvigorw --mode module -p product=default -p buildMode=debug assembleHap --no-daemon
```

## 六、运行截图

| 面板（自动演练 / 运行规则） | 演练中的环境与设备 |
| --- | --- |
| ![面板](docs/screenshots/01_panel.jpg) | ![演练](docs/screenshots/02_drill.jpg) |

| RDB 日志与状态统计 | 设备离线导致的执行失败 |
| --- | --- |
| ![日志](docs/screenshots/03_logs.jpg) | ![离线](docs/screenshots/04_offline.jpg) |

| 规则列表 | 规则编辑 |
| --- | --- |
| ![规则](docs/screenshots/06_rules.jpg) | ![编辑](docs/screenshots/07_editor.jpg) |

| 结束进程后恢复 |
| --- |
| ![恢复](docs/screenshots/05_restore.jpg) |

**运行录屏**：`docs/screenshots/10_demo.mp4`（模拟器逐帧采集合成，非后期剪辑）

**运行演示（GIF 版）**：

![演示](docs/screenshots/10_demo.gif)

架构与流程：`docs/screenshots/08_arch.png`、`docs/screenshots/09_flow.png`

## 七、单元测试

`entry/src/ohosTest/ets/test/RuleEngine.test.ets`，13 条：

| 用例 | 类型 | 验证点 |
| --- | --- | --- |
| normal_single_condition_hit | 正常 | 30℃ 命中「温度>28」，27℃ 不命中 |
| normal_two_condition_and | 正常 | 双条件「且」逻辑 |
| boundary_equal_threshold | 边界 | 等于阈值时 `>` 不命中、`>=` 命中 |
| boundary_extreme_values | 边界 | 0lx、1000lx、100% 极值 |
| abnormal_empty_name | 异常 | 空名称被拦截 |
| abnormal_out_of_range | 异常 | 阈值越界、设备不存在 |
| offline_device_skipped | 异常 | 设备离线：动作不下发、failed=1、设备不变 |
| conflict_priority_wins | 冲突 | 同设备 P9 生效、P3 被覆盖 |
| disabled_rule_skipped | 停用 | 停用规则不参与求值 |
| listener_receives_results_in_order | 事件 | 回调顺序与执行顺序一致 |
| scene_index_cycles | 演练 | 场景下标循环 |
| event_bus_roundtrip | 事件 | 发布后订阅者收到（异步派发） |
| config_roundtrip | 持久化 | 配置 JSON 序列化/反序列化往返 |

执行：

```bash
hdc install -r entry/build/default/outputs/ohosTest/entry-ohosTest-unsigned.hap
hdc shell "aa test -b com.example.dormlink -m entry_test -s unittest OpenHarmonyTestRunner -s timeout 180000"
```

输出（见 `docs/test-output.txt`）：

```
Tests run: 14, Failure: 0, Error: 0, Pass: 14, Ignore: 0
TestFinished-ResultCode: 0
```

## 八、说明

- 运行环境、设备状态全部为 Mock，不连接真实硬件或云平台。
- 仓库推送后请在 README 顶部补充 GitHub 仓库地址与账号信息。

## 九、演示录制脚本

`tools/record-demo.ps1` 可在模拟器上自动完成一次 **72 秒、带字幕** 的功能演示录制：
按时间轴操作界面（坐标由 `uitest dumpLayout` 按控件文字实时解析，换分辨率不用改脚本），
同时用 `hdc snapshot_display` 逐帧截屏，再用 System.Drawing 给每帧叠字幕，最后用 ffmpeg 按
真实帧间隔编码成 MP4。

演示覆盖：场景切换 → 运行规则（冲突被覆盖）→ 日志统计 → 状态筛选 → 设备离线 →
再运行（失败）→ 离线日志 → 自动演练 → 规则页与编辑器 → 结束进程重启 → 已恢复存档。

```powershell
# 从默认环境开始，重新安装后录制（推荐）
.\tools\record-demo.ps1 -FreshInstall -Hap "<构建产物>\entry-default-unsigned.hap"

# 只录制，不重装
.\tools\record-demo.ps1

# 指定输出位置
.\tools\record-demo.ps1 -Out "D:\demo.mp4"
```

| 参数 | 说明 |
| --- | --- |
| `-Hdc` | hdc.exe 路径，默认取 DevEco Studio 自带 |
| `-Ffmpeg` | ffmpeg.exe 路径（本机为全能录屏助手自带的那份） |
| `-Hap` | 主 HAP 路径，配合 `-FreshInstall` 使用 |
| `-Out` | 输出 MP4，默认 `docs/screenshots/10_demo.mp4` |
| `-FreshInstall` | 录制前卸载重装，保证从默认环境开始 |
| `-NoCaptions` | 不叠字幕，输出原始画面 |
| `-Fps` / `-Width` | 输出帧率与宽度，默认 25 / 720 |

说明：

- 时间轴写在脚本 `$timeline` 里，每段含 `t`（秒）、`cap`（字幕）、`act`（按文字点 / 卡片内点 / 重启）；
- 点击目标由控件树解析，例如 `@{ text='运行一次规则' }`、`@{ card='空调'; in='在线' }`；
- `-NoCaptions` 可跳过字幕；帧间隔不均匀，脚本用 concat + 每帧时长还原真实节奏；
- 模拟器镜像没有 `screenrecord`，窗口也只有 309×529，因此采用逐帧截屏（约 1.6–2.6 fps）
  再补帧到 25 fps，画面是原生 1260×2720 下采样，文字清晰但动作是跳跃式的；
- 脚本文件需保存为 **UTF-8 with BOM**，否则 Windows PowerShell 5.1 会把中文读成乱码导致语法错误。

## 十、建仓与提交

推送到 GitHub 的完整步骤、6 次提交的分组、Token 认证和常见报错处理，见
[`docs/建仓与提交说明.md`](docs/建仓与提交说明.md)。

装好 Git 后可以直接运行脚本完成 6 次分组提交（不会推送）：

```powershell
.\tools\init-git.ps1
```

之后按脚本末尾提示关联远程并 `git push -u origin main`。
