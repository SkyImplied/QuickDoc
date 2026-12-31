<div align="center">
  <img src="./logo_dark.png" alt="QuickDoc 图标" width="112">
  <h1>QuickDoc</h1>
  <p>从 Finder 右键菜单和工具栏直接新建常用文件。</p>
  <p>
    <a href="https://github.com/SkyImplied/QuickDoc/releases/tag/v1.9.0"><img src="https://img.shields.io/badge/version-v1.9.0-blue" alt="版本 v1.9.0"></a>
    <img src="https://img.shields.io/badge/platform-macOS%2026%2B-lightgrey?logo=apple" alt="平台 macOS 26+">
    <img src="https://img.shields.io/badge/built%20with-Swift-F05138?logo=swift&logoColor=white" alt="使用 Swift 构建">
    <a href="https://github.com/SkyImplied/QuickDoc/releases/download/v1.9.0/QuickDoc-1.9.0.dmg"><img src="https://img.shields.io/badge/download-DMG-brightgreen?logo=apple&logoColor=white" alt="下载 DMG"></a>
    <a href="https://github.com/SkyImplied/QuickDoc/releases"><img src="https://img.shields.io/github/downloads/SkyImplied/QuickDoc/total?label=downloads" alt="下载量"></a>
  </p>
  <p>
    <a href="README.md">English</a> | 简体中文 | <a href="README.zh-TW.md">繁體中文</a> | <a href="README.ja.md">日本語</a>
  </p>
</div>

## 界面

<p align="center">
  <img src="./photos/v1.8.0/general.png" alt="QuickDoc 通用" width="720"><br>
  <strong>通用</strong>
</p>

<p align="center">
  <img src="./photos/v1.8.0/efficiency.png" alt="QuickDoc 效率工具" width="720"><br>
  <strong>效率工具</strong>
</p>

<p align="center">
  <img src="./photos/v1.8.0/permissions.png" alt="QuickDoc 权限与扩展" width="720"><br>
  <strong>权限与扩展</strong>
</p>

<p align="center">
  <img src="./photos/v1.8.0/file-types.png" alt="QuickDoc 新建文件类型" width="720"><br>
  <strong>新建文件类型</strong>
</p>

<p align="center">
  <img src="./photos/v1.8.0/finder.png" alt="QuickDoc 访达操作" width="720"><br>
  <strong>访达操作</strong>
</p>

<p align="center">
  <img src="./photos/v1.8.0/about.png" alt="QuickDoc 关于" width="720"><br>
  <strong>关于</strong>
</p>

QuickDoc 是一个围绕 macOS Finder Sync 扩展构建的效率工具。它会在 Finder 右键菜单中加入一个实用的“新建文件”子菜单；从 v1.3 开始，它还支持把 QuickDoc 添加到 Finder 工具栏，从工具栏直接调用新建文件能力。

## v1.9.0 更新亮点

1. 升级右键菜单内置文件类型至最新格式（修复 #29）：Word（`.docx`）升级为现代 Microsoft 365 格式（`compatibilityMode="15"`、Aptos Office 主题），默认以最新格式打开、不再进入兼容模式；Excel（`.xlsx`）与 PowerPoint（`.pptx`）升级为最新 Microsoft 365 模板（Aptos 主题与完整 11 种幻灯片版式）；CSV、HTML、RTF 同步升级为带 UTF-8 BOM 的 RFC 4180、现代 HTML5 与完整 RTF 1.9.1 格式。
2. 优化应用内检查更新体验：在 GitHub API 触发限流时支持从 Releases 页面兜底解析安装包校验值，并提供清晰的多语言限流提示。

## v1.8.9 更新亮点

1. 优化「在终端中打开」行为：在保留空白处右键打开当前目录的基础上，新增支持右键选中文件夹直接进入该目录，选中文件或应用包自动进入其所在路径。

## v1.8.8 更新亮点

1. 新增功能：一次多选文件/文件夹，支持分行同时拷贝路径。
2. 优化菜单栏显示与功能传递。

## v1.8.7 更新亮点

1. 新增「右键菜单显示图标」开关（通用设置）：可控制 Finder 右键菜单中的 QuickDoc 项目是否显示图标，并同步反映到菜单预览与访达体验卡片。
2. 新增「简化菜单名称」开关（新建文件类型 → 菜单顺序）：开启后「新建文件」子菜单只显示简短格式名（如 Word、PowerPoint、TXT、Markdown），支持四语及菜单预览。
3. Finder Sync 扩展性能与轻量化优化：缓存单次菜单构建选区查询与剪贴板文件 URL、预计算配置/模板路径、跳过无用选区查询，并在诊断日志关闭时延迟求值。

## v1.8.6 更新亮点

1. 支持添加自定义软件打开目录、指定文件。

## v1.8.5 更新亮点

1. 支持通过 Homebrew（`SkyImplied/homebrew-tap`）安装、升级和卸载 QuickDoc。
2. 应用内检查更新支持识别 Homebrew 安装方式，并可一键复制更新命令。

## v1.8.4 更新亮点

1. 修复了一些小问题。

## v1.8.3 更新亮点

1. 检查更新仍会先询问，确认后才下载 GitHub 上的 ZIP。
2. 确认后打开紧凑的独立更新窗口，显示进度、已下载和总大小，并可以取消。下载过程中主程序保持打开。
3. 更新包会核对发布记录中的 SHA-256，以及主程序、访达扩展和登录项的身份与版本，再执行 `codesign --verify --deep --strict`。
4. 只有点击「安装并重启应用」后，QuickDoc 才会替换并重新打开。
5. 替换失败时恢复刚才的版本。
6. 发布包仍是 ad-hoc 签名，没有 Developer ID，也没有公证。macOS 仍可能提示无法验证开发者。这项校验不会绕过 Gatekeeper。

## v1.8.2 更新亮点

1. 修复跟随系统时地区优先于文字，导致 `zh-Hans-HK` 等简体中文被误识别为繁体中文。
2. 修复没有单独选择语言时，继承的系统 `AppleLanguages` 被当成手动选择。
3. 已经在设置中选择的语言会保留。

## v1.8.1 更新亮点

1. 新增繁體中文、English 和日本語，并保留简体中文。
2. 默认跟随 macOS 首选语言，也支持地区变体。可以在设置里选择「跟随系统」、简体中文、繁體中文、English 或 日本語。
3. 设置窗口和菜单会立即使用所选语言。访达扩展会在下次显示菜单时使用同一语言。

## v1.8.0 更新亮点

1. 默认设置窗口缩小为 960×720，最小尺寸为 880×660。
2. 设置界面做了简约化重设计，使用原生可收起侧栏，并整理了各个页面。
3. 新增默认关闭的「外置硬盘右键菜单（实验性）」。不建议一般用户开启。开启后会监听外置硬盘挂载点，Finder 可能把磁盘图标显示为 QuickDoc Logo；关闭后，Finder 可能仍暂时保留已更换的图标，直到重新读取该磁盘。介意图标变化请保持关闭，建议将 QuickDoc 添加到访达工具栏使用。
4. 该开关只为直接挂在 `/Volumes/名称`、本地且可浏览、DiskArbitration 报告为非内置，并且协议是 USB、Thunderbolt、PCI Express、SD、FireWire、SATA、SAS、SCSI 或 ATAPI 的卷提供右键菜单。磁盘映像、网络卷和模拟器卷不会加入。这不表示所有外置磁盘或文件系统都可用。

## v1.7.7 更新亮点

1. 修复 Finder 工具栏菜单在组菜单时同步向访达发送 AppleEvent，导致菜单出现「正在等待…」并卡住的问题。
2. 修复未监视目录（包括外置磁盘）上使用工具栏时，目标可能错误落到用户主目录的问题。无法确定目标文件夹时会取消操作，不再静默写入其他目录。
3. 为主应用补上访达自动化 entitlement，使 macOS 可以按正常流程请求 QuickDoc 控制访达的权限；查找失败时会记录 AppleEvent 数字错误码。

## v1.7.6 更新亮点

1. 解决挂载外置硬盘、U 盘等系统磁盘图标错误显示的 bug；外置磁盘仅保留 Finder 顶部工具栏调用，不再注入右键菜单。
2. 外置硬盘磁盘格式不受 macOS 支持或以只读方式挂载时，新增明确的写入提示。

## v1.7.5 更新亮点

### Bug 修复

- 修复重大安全隐患：未选中任何项目时，在空白处执行剪切、拷贝或彻底删除，不再误操作当前目录或目录下的全部文件。
- 修复选中文件或文件夹后，拷贝、剪切和彻底删除无响应的问题。
- 修复执行彻底删除后，QuickDoc 图标异常出现在 Dock 中的问题。
- 加强操作对象与选中场景校验，避免空白处误触发高风险文件操作。

### 应用升级与美化

- 全面升级界面视觉，统一卡片、图标、间距与交互样式。
- 重新整理侧边栏，将“效率工具”等功能独立分类。
- 美化通用设置、效率工具、新建文件类型、自定义模板及菜单预览页面。
- 新增 Finder 右键菜单与菜单栏动态操作演示。
- 优化拷贝、粘贴、剪切布局，并增加与系统菜单相互独立的醒目提示。
- 优化终端选择、路径复制、显示方式及软件更新说明。
- 提升整体信息辨识度、操作安全性与使用体验。

## v1.7.1 更新亮点

- 权限与扩展演示卡片支持深色模式。

## v1.7.0 更新亮点

- 新增深色、浅色、跟随系统外观模式切换。
- 新增扩展权限设置演示卡片，便于直观设置。

## v1.6.5 更新亮点

- 支持自定义显示或隐藏拷贝、粘贴和剪切。
- 拷贝、粘贴和剪切的 icon 图标风格统一化更新。
- 新增“彻底删除”某文件或文件夹功能，执行前会提示永久删除风险并要求确认。
- 拷贝、粘贴、剪切、彻底删除可统一收纳于“快捷操作”，或单独展示在一级菜单。

## v1.6.4 更新亮点

- 快捷操作支持自定义展开或折叠。
- 选择展开快捷操作时，拷贝、粘贴和剪切会直接显示在 Finder 右键一级菜单中。
- 选择折叠快捷操作时，行为和旧版一致，拷贝、粘贴和剪切统一收纳在“快捷操作”一级菜单内。

## v1.6.3 更新亮点

- 修复通用设置里显示方式触发区域 bug。

## v1.6.1 更新亮点

- 修复终端直达功能使用时概率错误打开软件本体的 bug。
- 修复部分用户界面软件 Logo 显示异常问题。

## v1.6.0 更新亮点

- 修复在云盘、外置硬盘访达中通过工具栏调用 QuickDoc 时，复制和剪切功能失效的问题。
- 新增外置硬盘访达右键菜单快捷调用支持。旧版本只支持通过工具栏调用；云盘受限于 Apple 政策，暂时未支持右键直接调用，仍请通过工具栏调用。
- 美化通过 DMG 安装时的安装界面。

## v1.5.5 更新亮点

- “复制当前路径”现在会跟随 Finder 当前选择：未选中文件时复制当前文件夹路径，选中文件或文件夹时复制所选项目的完整路径。
- “通用设置”中已将“终端直达”和“路径复制”拆分为两个独立板块，终端选择与路径复制规则不再混在一起。
- 优化路径复制说明，让启用前就能清楚理解“复制文件夹路径”和“复制所选项目路径”的区别。

## v1.5.4 更新亮点

- 新增自定义文件模板功能，可为已启用的文件类型上传自己的模板文档，不再只能新建空白默认文档。
- 新增按文件类型分组的模板管理板块，支持自定义右键菜单显示名、显示/隐藏、排序、重命名和删除。
- Finder 右键的“新建文件”菜单在某个文件类型存在可显示模板时，会自动变成三级菜单，并保留“空白默认文档”作为第一个选项。
- 自定义文件类型统一使用 `icons/空白.png` 图标；模板管理区只展示已在上方新建文件类型设置中启用的类型。

## v1.5.2 更新亮点

- 修复一些已知问题
- 优化软件使用体验，更新“关于”页面中的功能介绍与联系信息
- 优化通过 DMG 安装的软件安装流程，安装窗口现在拥有更清晰的拖拽指引、更大的图标、居中的内容布局与更清晰的 Retina 文案

## v1.5.1 更新亮点

- 修复通过 Finder 右键新建 PowerPoint（`.pptx`）后，PowerPoint 提示文件内容有问题并需要修复的情况
- 更新内置空白 PPTX 模板，补齐 PowerPoint 需要的母版、版式、主题、文档属性等标准结构

## v1.5.0 更新亮点

- “在终端中打开”新增第三方自定义终端支持，用户可以选择自己常用的终端 App，不再局限于系统终端
- “通用”设置页会展示当前选定终端的图标、名称与路径，并提供“更换终端 App”和“恢复系统终端”两个直接操作
- 内置文件类型 icons 进行统一化风格重构，整体视觉更一致

## v1.4.1 更新亮点

- 在“通用”设置页的“开机自启动”下新增“静默启动”开关
- 开启后，登录 macOS 时 QuickDoc 会直接在后台运行，不再弹出软件主界面

## v1.4.0 更新亮点

- 菜单栏图标升级为专用模板图标，可自动适配 macOS 明暗模式
- 左键和右键点击菜单栏图标都会打开快捷菜单
- 菜单栏新增“新建文件类型”和“其他功能”快捷配置，无需打开主窗口即可调整 Finder 右键菜单
- 二级菜单中的开关支持连续勾选，调整多个项目时菜单不会反复关闭
- 通用设置页新增“检查更新”，发现新版本后会先请求用户确认，再下载 ZIP 安装包、校验并在退出后覆盖旧版本，重新启动后提示更新完成

## v1.3.1 更新亮点

- 修复在桌面创建文件后可能额外打开 Finder 窗口的问题
- 修复“在终端中打开”可能额外启动一个用户主目录终端窗口的问题
- 感谢 [DD-hit](https://github.com/DD-hit) 在 [#4](https://github.com/SkyImplied/QuickDoc/pull/4) 中贡献以上修复

## v1.3 更新亮点

- 新增 Finder 工具栏入口，可将 QuickDoc 添加到访达工具栏并直接调用程序
- 工具栏入口适用于本地访达、外置硬盘、云盘等所有已监控文件夹
- 扩展监控范围覆盖用户主目录、常用目录、外置卷与 iCloud Drive，解决外置硬盘和云盘无法使用的问题
- 新增完整设置应用，包含“通用”“权限与扩展”“新建文件类型”“访达操作”等页面
- 新增 4 种显示方式：仅菜单栏、同时隐藏菜单栏和 Dock、仅 Dock、菜单栏和 Dock 同时显示
- 新增开机自启动、终端直达、路径复制开关
- 新增扩展状态检测，可在应用内确认 Finder Sync 是否已启用，并一键跳转系统设置
- 新增右键菜单预览与排序编辑，设置顺序后 Finder 菜单会同步更新
- 优化 Finder 重启流程，扩展配置修改后刷新更稳定

## 为什么用 QuickDoc

- 不用打开其他应用，直接在 Finder 里右键新建常见文件
- 可以从自己的模板新建文件，常用文档样式不用每次从头整理
- 只显示你真正需要的文件类型，菜单更干净
- 支持添加自定义后缀，适配个人工作流
- 通过可视化预览调整菜单顺序，减少常用项查找成本
- 在同一个右键菜单里用选定的终端打开当前文件夹，或复制当前路径
- 从可选的“快捷操作”菜单中拷贝、粘贴或剪切 Finder 项目
- 自动避免重名，如果文件已存在会自动追加数字后缀

## 支持的新建文件类型

v1.8.0 内置支持：

- TXT
- Markdown（`.md`）
- Word（`.docx`）
- Excel（`.xlsx`）
- CSV
- PowerPoint（`.pptx`）
- JSON
- 空白文件
- Python（`.py`）
- HTML
- Shell（`.sh`）
- Rich Text（`.rtf`）

默认启用的类型为：`TXT`、`Markdown`、`Word`、`Excel`、`CSV`、`PowerPoint`、`JSON`、`空白文件`。

## 使用方式

1. 启动 `QuickDoc.app`
2. 打开“权限与扩展”页面，或点击 `打开扩展设置`
3. 在 macOS 的 Finder Extensions 中启用 `QuickDocFinderSync`
4. 在 Finder 的文件夹空白处、选中的文件夹上，或桌面上点击右键
5. 选择 `新建文件`，创建你需要的文件

如果你在设置中开启了相关开关，Finder 顶层右键菜单中还会额外出现 `在终端中打开` 和 `复制当前路径`。拷贝、粘贴、剪切、彻底删除可以分别启用或关闭，并可统一收纳在 `快捷操作` 内，或者展开为一级菜单项。

`在终端中打开` 会使用“通用”设置页里选定的终端 App。你可以随时选择第三方终端，也可以恢复为系统终端。

## 安装方式

### 方式一：通过 Homebrew 安装

```bash
brew tap SkyImplied/tap
brew install --cask quickdoc
```

也可以用一条命令直接安装：

```bash
brew install --cask SkyImplied/tap/quickdoc
```

> 使用 Homebrew 7 及以上版本时，首次从第三方 tap 安装可能需要先信任仓库：`brew trust skyimplied/tap`。

常用管理命令：

```bash
# 升级（也会随常规 brew upgrade 一起升级）
brew upgrade --cask quickdoc

# 卸载应用
brew uninstall --cask quickdoc

# 卸载并一并清除本地配置与扩展数据
brew uninstall --cask --zap quickdoc
```

### 方式二：下载 DMG 手动安装

从 GitHub Releases 下载最新的 `QuickDoc-<version>.dmg`，打开后把 `QuickDoc.app` 拖到 `Applications`。

安装完成后：

1. 打开 `QuickDoc.app`
2. 进入 `权限与扩展` 页面，或点击 `打开扩展设置`
3. 在 `系统设置 > 隐私与安全性 > 登录项与扩展` 中启用 `QuickDocFinderSync`
4. 如果右键菜单没有马上出现，可直接使用 QuickDoc 中的 `立即重启 Finder`

安装 v1.4.0 或后续版本后，可以在“通用”页面底部点击 `检查更新`。QuickDoc 会先询问是否下载。从 v1.8.3 起，确认后打开紧凑更新窗口，显示进度、已下载和总大小，并可以取消；下载过程中主程序保持打开。SHA-256、应用身份、版本和代码签名核对完成后，QuickDoc 会等待。只有点击「安装并重启应用」才会替换并重新打开。替换失败时恢复刚才的版本。已经安装的 v1.8.3 之前版本在确认后仍会立刻替换，因为那一步属于旧版本本身。

如果 macOS 提示应用来自未识别开发者，可以在 Finder 中按住 `Control` 点击应用，再选择 `打开`。发布包使用 ad-hoc 签名，没有 Developer ID，也没有公证。

## 从源码编译

QuickDoc 依赖完整 Xcode，因为 Finder Sync 扩展不能只靠 Command Line Tools 构建。

### 方式一：一键本地构建并运行

```bash
sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
./script/build_and_run.sh
```

这个脚本会自动：

1. 构建 `QuickDoc` 主程序和 Finder 扩展
2. 刷新 Finder 扩展注册
3. 重启 Finder
4. 启动 `QuickDoc.app`

首次运行后，如果系统还没有自动启用扩展，请手动开启 `QuickDocFinderSync`。

### 方式二：使用 Xcode 手动编译

1. 如有需要，先执行一次：

```bash
sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
```

2. 使用 Xcode 打开 `QuickDoc.xcodeproj`
3. 选择 `QuickDoc` scheme
4. 点击 `Run`
5. 在 Finder Extensions 中启用 `QuickDocFinderSync`

## 从源码生成发布产物

如果你想自己生成 `.app`、`.zip` 或 `.dmg`：

```bash
./script/package_release.sh
```

生成产物会输出到 `build/release/` 目录。

## 故障排查

如果修改设置或重新编译后 Finder 菜单没有刷新，可以手动重启 Finder：

```bash
killall Finder
```

如果点击菜单没有反应，可以边操作边查看应用与扩展日志：

```bash
log stream --info --style compact --predicate 'process == "QuickDoc" OR process == "QuickDocFinderSync"'
```
