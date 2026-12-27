# DeepSeek Harness 客户端

[![Latest Release](https://img.shields.io/github/v/release/bingoogolapple/bga-dsh-client)](../../releases/latest)
[![Bundled DSH](https://img.shields.io/badge/dsh-0.4.0--rc.1-4D6BFE)](scripts/bundle-runtime.mjs)
[![Bundled Node](https://img.shields.io/badge/node-v26.13.1-339933)](scripts/bundle-runtime.mjs)
[![Bundled pnpm](https://img.shields.io/badge/pnpm-11.25.0-F69220)](scripts/bundle-runtime.mjs)
[![Build](https://img.shields.io/github/actions/workflow/status/bingoogolapple/bga-dsh-client/release.yml)](../../actions/workflows/release.yml)
[![License](https://img.shields.io/github/license/bingoogolapple/bga-dsh-client)](LICENSE)
[![Downloads](https://img.shields.io/github/downloads/bingoogolapple/bga-dsh-client/total)](../../releases/latest)
[![Platform](https://img.shields.io/badge/platform-macOS%20%7C%20Windows%20%7C%20Linux-000000)](https://www.apple.com/macos)

中文 | [English](README.en.md)

一个把 [DeepSeek Harness](https://github.com/deepseek-ai/deepseek-harness) 的 Web 管理界面包装成桌面应用的桌面壳——基于 [Tauri](https://tauri.app) 构建，自动探测/拉起服务、常驻系统托盘、支持局域网扫码与内网穿透隧道配对访问。

![主界面截图](images/main-window-zh.png)
![dsh 服务控制](images/dsh-server-zh.png)
![dsh 版本管理](images/dsh-version-manage-zh.png)
![局域网代理服务控制](images/lan-proxy-zh.png)

## 功能介绍

### ⚙️ 服务管理

- **启动 / 重启 / 停止**服务：可分别从主界面底部、设置页、托盘菜单操作；可验证归属的外部 DSH 同样支持管理，普通未知占端口程序保持保护。
- **两种拉起方式，完全自动**（无需配置）：普通版（plain）使用 `npx --yes @deepseek-ai/dsh@latest web --no-open` 拉起 dsh 服务（自动跟随 npm 最新版；已缓存的安装复用，重启秒启——严禁 `--prefer-online`，那会每次重新下载整个依赖树导致重启卡死）；内置版（bundled，仅 `-bundled` 产物）应用自带 Node.js 与 dsh，完全离线可用。应用按构建类型自动选择。
- **自动探测 + 自动接管**：启动时探测 3080 端口——可识别的外部 DSH 直接接管并允许停止/重启；无法确认归属的普通占端口程序只复用、不操作。
- 若在「dsh 版本管理」中指定了具体版本，则始终以该版本启动（优先级最高），默认的自动拉起逻辑不再生效，详见下文「📦 dsh 版本管理」。
- 服务日志实时滚动展示，写入系统 app_config 目录的 `service.log`；超过 5MB 自动轮转（保留两份旧档）。npx 使用**独立缓存目录**（不读写用户 `~/.npm`，绕开权限/缓存损坏问题）。
- 顶栏与设置页的状态徽标实时显示：未运行 / 启动中 / 运行中 / 失败。

### 🗂️ 系统托盘

- 常驻托盘菜单：**客户端设置 / 显示主界面 / 浏览器中打开 dsh 服务页面 / 启动服务 / 重启服务 / 停止服务 / 局域网代理服务控制 / 打赏支持作者 / GitHub Star / 退出应用**。
- 每项带语义单色图标；服务类菜单项随服务状态动态禁用（与设置页同一套规则）；点击「启动/重启/停止」会立即打开设置窗口并切到「dsh 服务控制」面板，直接看到操作过程与日志；「局域网代理服务控制」「打赏支持作者」分别切到对应面板，「GitHub Star」在浏览器打开仓库主页。
- 关闭窗口只是隐藏，随时可从托盘唤回；单实例运行，重复启动只聚焦主窗口。

### 🔧 行为设置

- **「退出应用时停止服务」开关**：勾选 = 托盘「退出应用」时一并停止本应用管理的服务；取消（默认）= 服务放生、继续在 3080 后台运行，下次启动自动接管。
- 可识别为 DSH 的外部服务也支持停止和重启；无法确认归属的普通占端口程序不会被本应用操作。
- 配置持久化到 `~/.dsh/bga-dsh-client/settings.json`。

### 📦 dsh 版本管理

- 设置页「dsh 版本管理」面板可查看并切换本客户端使用的 dsh 版本：**默认行为完全自动**（内置版用 bundled 运行时自带的 dsh，普通版用 npx 跟随 npm 最新版）；一旦选定某个具体版本，服务就直接以该版本启动，不再跟随 npm 最新版自动升级。
- 版本列表 = **本地已下载 + 内置版本 + npm registry 上的远程版本**，语义化倒序排列（`0.1.10 > 0.1.9`，而非字典序），当前使用的版本置顶；每行标注状态：内置 / 使用中 / 已下载 / 可下载。
- **下载**：点「下载」在后台执行 `npm install --save-exact @deepseek-ai/dsh@<版本>`，安装到 `~/.dsh/bga-dsh-client/dsh-versions/<版本>/`（每个版本约 30–50 MB）；下载过程有 toast 与「下载中…」按钮态，失败自动清理残留目录。下载用的 npm 缓存在应用独立目录（`dsh-download-cache`），不读写用户 `~/.npm`。
- **切换下载源**：可切 npm 官方源（`registry.npmjs.org`）或淘宝镜像源（`registry.npmmirror.com`），国内网络下载慢时切换即可，下次下载/刷新版本列表生效。
- **切换版本 / 恢复默认**：均需二次确认，确认后自动重启服务生效——面板会轮询等待 3080 就绪并刷新左下角的 dsh 版本显示。「恢复默认」清除选定版本：内置版回到 bundled 运行时、普通版回到 npx latest。
- **删除**：只能删除「已下载且非使用中」的版本（内置版本与正在使用的版本不给删除入口），删除在后台线程执行，按钮期间显示「删除中…」。
- 远程版本列表取自 npm registry 并**缓存 1 小时**：打开面板时若缓存过期自动后台刷新，也可点「刷新版本列表」手动拉取；**断网时仍可正常使用本地已下载与内置版本**。
- 选定版本后的启动命令形如 `<node> <dsh-versions/<版本>/…/bin.js> web --no-open`：内置版使用自带 Node.js，普通版使用系统 PATH 中的 `node`——因此**普通版要使用「版本管理」功能，本机需已安装 Node.js**。
- `dsh_version`（选定版本）与 `npm_registry`（下载源）均持久化在 `~/.dsh/bga-dsh-client/settings.json`。

### 🔄 应用更新检测

- 启动 5 秒后自动检查一次 GitHub Releases 最新版本（两次自动检查间隔 ≥ 24 小时，不频繁请求），发现新版本时设置页版本区显示「发现新版本」提示。
- 设置页左侧版本区同时展示 node / pnpm / dsh 三个工具的版本信息：服务在线时优先显示**运行中服务自报的真实版本**（npx 拉起的也能拿到；若已在「dsh 版本管理」中选定版本，则直接显示该选定版本），否则显示内置 runtime（bundled 版）或系统 PATH（plain 版）的版本；并提供「**检查更新**」按钮，可随时手动检查；检查结果实时显示：发现新版本 / 已是最新版本 / 检查失败。
- 发现新版本时可直接「**前往下载**」（系统浏览器打开 Releases 页面）；点「**忽略**」后不再提示，直到发布更新的版本。
- 检查结果缓存到 `~/.dsh/bga-dsh-client/update-cache.json`；网络不可用或 GitHub API 限流时静默降级，不影响正常使用。
- 维护者无需额外发版步骤：沿用现有 tag 发布流程，应用自动读取最新 Release。

### 🎫 局域网访问（扫码配对）

- 服务继续只监听本机 `127.0.0.1:3080`（本机 Loopback 直接访问不受影响），另起「配对门禁 + 反向代理」，从 `0.0.0.0:18080` 起自动尝试空闲端口（18080~18110）。
- 设置页「局域网访问」打开配对窗口：展示局域网地址、6 位一次性配对码与二维码，可一键**复制链接 / 复制二维码 PNG**。
- 手机与电脑连同一 Wi-Fi 后扫码（QR 内含配对码），该**浏览器会话**放行 **30 分钟**，之后在手机浏览器直接打开 Harness 界面；代理把 Host 与 Origin 一并改写为 loopback，天然通过 Harness 的 trusted-hosts 校验。
- **同时支持内网穿透隧道**（如 `ssh -R 80:localhost:<网关端口> nokey@localhost.run`）：隧道流量同样走配对门禁——**所有访问（包括 loopback 来源）都必须先配对**，杜绝「拿不到配对码也能访问」；局域网与隧道各自配对、互不影响。
- 配对身份跟随 **浏览器会话令牌（Cookie）** 而非设备 IP：配对成功即签发 `dsh_pair` Cookie，后续请求凭 Cookie 通过门禁，且任意时刻「一台设备配对」都不会放行其他设备。
- 配对码为**真·一次性**：任一设备配对成功即立即作废并换新码（同一码最多只能成功配对一台设备），已配对设备不受影响，新设备需扫窗口内新码；可随时「重新生成配对码」并清空已配对会话。
- 配对窗口实时展示**已配对会话列表**（来源 IP + 剩余分钟，隧道访问统一显示 `127.0.0.1`）与配对日志（`pairing.log`，同样 5MB 轮转）；未配对访问返回 **403**，本机服务未启动时返回 **503**。

### 🌐 多语言（中文 / English）

- 客户端界面跟随 **DeepSeek Harness 的语言配置**：读取 `$DSH_HOME/settings.yaml`（默认 `~/.dsh/settings.yaml`，也支持 `.yml` / `.json`）的 `locale.preference`，`zh`（含 `zh-CN` / `zh_Hans`）显示中文、`en`（含 `en-US`）显示英文，其他取值回落中文。
- 覆盖范围：托盘菜单、配对页面（手机浏览器端错误页）、设置窗口、主界面启动页、状态徽标与日志提示等全部文案；服务详情等动态文案也会随语言切换实时刷新（已生成的历史详情保持上次语言，等下一次状态事件更新）。
- 运行中修改 Harness 配置文件（如改 `locale.preference: en`）无需重启：桌面客户端每 2 秒检测一次配置变更，检测到后立即切换界面语言。

### 🔒 隐私与遥测

- 客户端集成 [Sentry](https://sentry.io) 用于崩溃监控与匿名行为统计，上报内容仅限**行为事件**（应用启动、服务启动/停止、配对开关、设置保存、更新检查结果、设置页打开、dsh 版本切换、下载源切换等），详见 [docs/Sentry.md](docs/Sentry.md)。
- 设备标识为**匿名机器 ID**（基于主机名与 MAC 地址的不可逆哈希，UUID 格式），不含任何可识别的个人信息。
- **不采集性能追踪**（`traces_sample_rate = 0`），也**不上报任何业务内容**（文件内容、聊天记录、API Key 等）。
- 上报在后台线程异步执行、失败静默忽略，不影响正常使用。

## 软件使用者

如果你只是想用这个桌面客户端，按下面步骤即可，**无需安装 Node.js、pnpm 或 dsh，也不用敲任何命令**——下载安装即可直接上手。

### 安装

1. 打开本仓库的 [Releases](../../releases/latest) 页面，在最新版本的 Assets 中下载对应你操作系统的安装包：
   - **macOS**：`.dmg` 文件，打开后拖入「应用程序」目录。

     > 🍎 **选哪个 `.dmg`？（仅 Mac 需要选择）** 先确认芯片：点击屏幕左上角苹果菜单  → **关于本机**，看「芯片」一栏。
     > - **Apple（M 系列）**：M1 / M2 / M3 / M4…（2020 年后机型）→ 下载 `*_aarch64.dmg`
     > - **Intel**：Core i3 / i5 / i7…（2020 年前机型）→ 下载 `*_x64.dmg`
   - **Windows**：`.exe` 安装程序（NSIS），双击运行即可。
   - **Linux**：`.deb` 包，使用 `dpkg -i` 安装。

   > 💡 **想最省事？优先下载文件名带 `-bundled` 后缀的安装包**（如 `DeepSeekHarness-bundled-macos-aarch64.dmg`）。它会**内置 Node.js / npx / dsh 运行时，完全离线可用**，双击即用，不需要你在本机准备任何开发环境；普通版（文件名不带 `-bundled`）需要在系统 PATH 上准备满足当前 dsh 要求的 Node.js 和 npx，首次启动时会联网下载 dsh。
2. 启动 DeepSeekHarness，应用会自动探测本机是否已有 DSH 服务运行；如果没有则按设置页配置的方式自动拉起。

> **macOS 打开报错处理**（本项目未做开发者签名与公证，被 Gatekeeper 拦截属正常现象）：
>
> 1. **提示「无法打开，因为无法验证开发者」**：右键 app → 打开；或「系统设置 → 隐私与安全性 → 仍要打开」。放行一次后即可正常使用。
> 2. **提示「“DeepSeekHarness”已损坏，无法打开。你应该将它移到废纸篓」**：这个提示有误导性，**文件通常没有损坏**，是「下载隔离标记 + 未签名/未公证」被 Gatekeeper 误判所致。处理方式：先确认下载的版本与你的 Mac 架构匹配（Intel Mac 装 aarch64 版会报同样的错误），再把 app 拖入「应用程序」，打开「终端」执行：
>
>    ```bash
>    xattr -dr com.apple.quarantine /Applications/DeepSeekHarness.app
>    ```
>
>    然后正常双击即可打开。该命令仅移除「从网上下载」的隔离标记，不做任何其他修改。

### 使用

1. 启动应用后，主界面会显示 DSH Web GUI，与浏览器访问 `http://127.0.0.1:3080` 完全一致。
2. 关闭窗口不会退出应用，而是隐藏到系统托盘，可随时从托盘唤回。
3. 如需局域网内其他设备访问，可在设置页打开「局域网访问」，用手机扫码配对。
4. 默认跟随 npm 上的最新 dsh；若想**固定在某个 dsh 版本**（不跟随最新版，或需要回退到旧版），在设置页「dsh 版本管理」中下载该版本并「切换使用」即可，随时可「恢复默认」。

## 软件维护者

如果你是仓库维护者或想基于源码自行修改、重新构建，请往下看。

### 目录结构

```
bga-dsh-client/
├── .github/workflows/
│   ├── verify.yml                # 分支检查、缓存预热和故障回放
│   ├── quality.yml               # 共享的代码检查和依赖审计
│   ├── release.yml               # 汇总四平台产物，推送 tag 时发布
│   ├── release-platform.yml      # 单平台构建和独立冷启动
│   └── retry-release.yml         # 定向重试托管运行器故障
├── assets/
│   ├── icon-source.svg           # 应用图标源文件（SVG）
│   ├── icon-1024.png             # 应用图标（1024×1024 PNG）
│   └── menu-icons/               # 托盘菜单图标（SVG 源）
├── images/                       # README 截图素材（中文/英文各一组）
│   ├── main-window-zh.png / main-window-en.png   # 主界面
│   ├── dsh-server-zh.png / dsh-server-en.png     # dsh 服务控制
│   ├── dsh-version-manage-zh.png / dsh-version-manage-en.png  # dsh 版本管理
│   └── lan-proxy-zh.png / lan-proxy-en.png       # 局域网代理服务控制
├── scripts/
│   ├── build-release.sh          # 发布构建脚本（bundled / two 模式）
│   ├── bundle-runtime.mjs        # 运行时打包逻辑
│   ├── set-app-version.sh        # 批量设置应用版本号
│   └── set-runtime-version.sh    # 批量设置运行时版本号
├── docs/
│   ├── Sentry.md                 # 遥测行为与隐私说明
│   ├── RUNTIME-VERSIONING.md     # 内置运行时版本管理约定
│   └── RETAG.md                  # 构建失败后重打 tag 的操作步骤
├── src-tauri/                    # Rust 后端（Tauri 核心）
│   ├── Cargo.toml                # Rust 依赖声明
│   ├── Cargo.lock                # Rust 依赖锁定
│   ├── tauri.conf.json           # Tauri 应用配置（窗口、打包、安全策略等）
│   ├── capabilities/             # Tauri 权限声明
│   ├── icons/                    # 各尺寸打包图标 + menu/（托盘菜单 PNG 图标）
│   ├── resources/                # 运行时资源（内置 Node.js 等，仅 bundled 版）
│   └── src/                      # Rust 源码
│       ├── main.rs               # 应用入口：窗口/托盘/服务/配对/更新编排
│       ├── service.rs            # DSH 服务管理：探测、拉起、停止、日志
│       ├── settings.rs           # 设置解析与持久化
│       ├── tray.rs               # 系统托盘
│       ├── update.rs             # 应用更新检测
│       ├── dsh.rs                # dsh 版本管理：版本列表、下载、切换、删除、下载源
│       ├── version.rs            # 版本探测与缓存（设置页左下角 node/pnpm/dsh 版本区）
│       ├── telemetry.rs          # Sentry 遥测（匿名行为事件）
│       ├── i18n.rs               # 多语言（跟随 Harness 语言配置）
│       └── pairing/              # 局域网配对网关（mod/forward/rewrite/tunnel）
├── ui/                           # 前端（纯静态 HTML/CSS/JS，无构建步骤）
│   ├── index.html                # 主界面
│   ├── settings.html             # 设置页
│   └── assets/                   # app.js / settings.js / splash.js / i18n.js / app.css
├── dist/release/                 # 构建产物输出目录
├── package.json                  # Node.js 依赖（@tauri-apps/cli）
├── pnpm-lock.yaml                # pnpm 依赖锁定
├── rust-toolchain.toml           # Rust 工具链版本锁定
├── LICENSE                       # MIT License
├── README.md                     # 中文说明（默认）
└── README.en.md                  # English 说明
```

### 从源码构建

前置条件：macOS / Windows / Linux、Rust（通过 `rust-toolchain.toml` 自动管理）、Node.js（含 pnpm）。

```bash
pnpm install          # 安装 @tauri-apps/cli 等依赖
pnpm dev              # 开发模式：ui/ 是纯静态前端，改动即生效；Rust 改动自动热编译重启
cargo test            # Rust 单元测试（设置解析/持久化、i18n、配对代理改写等）
pnpm build            # 发布构建（普通版），产物在 src-tauri/target/release/bundle/ 下
pnpm bundled          # 捆绑版：内置 Node.js + dsh 运行时，离线可用，产物名带 -bundled 后缀
pnpm two              # 一次出两个版本：普通版（plain）+ 捆绑版（bundled），产物在 dist/release/ 下
```

> 提示：`pnpm dev` 持有单实例锁（socket），此时再启动 release 版会被自动交接退出（设计行为）；开发环境需要系统已运行或可拉起 DSH 服务（3080 端口）。

三种发布构建模式的区别：

| 模式 | 命令 | 运行时依赖 | 产物特点 |
| --- | --- | --- | --- |
| **plain**（默认） | `pnpm build` | 依赖系统已安装的 Node.js / npx / dsh | 体积小，用户需自行准备 DSH 环境 |
| **bundled** | `pnpm bundled` | 内置 Node.js + pnpm + dsh，离线可用 | 体积大，开箱即用，产物名带 `-bundled` 后缀 |
| **two** | `pnpm two` | 同时产出 plain + bundled | 一次构建两个版本，方便同时分发 |

### 安装包冷启动验证

用 GitHub CLI 手动运行 **Installer cold start**，选择要验证的分支：

```bash
gh workflow run verify-dsh-startup.yml --ref develop -f dsh_version=''
```

默认覆盖 Windows 和 Linux 的普通版与内置版。加上 `-f include_macos=true` 可同时验证两种 Mac 架构。这里将 `dsh_version` 留空，只测试默认启动。需要额外验证指定的 DSH 版本时，传入具体版本号。截图保存在运行的 **Artifacts** 中。

### 打包发布

发布通过 GitHub Releases 进行，流程：

1. **设置应用版本号**（打 tag 前必做）：运行 `set-app-version.sh` 统一修改 `package.json`、`src-tauri/Cargo.toml`、`src-tauri/tauri.conf.json` 三处版本号，保证与 tag 一致（`release.yml` 有校验）。

   ```bash
   ./scripts/set-app-version.sh 0.2.0        # 修改客户端应用版本
   ./scripts/set-app-version.sh 0.2.0-beta.1 # 也支持 pre-release 格式
   ```

2. **升级内置运行时版本**（可选）：如需更新 bundled 版中内置的 Node.js / pnpm / dsh 版本，运行 `set-runtime-version.sh`。它会同步修改 `bundle-runtime.mjs`（唯一版本源）和 `RUNTIME-VERSIONING.md`，并自动重建运行时进行验证。

   ```bash
   ./scripts/set-runtime-version.sh                     # 交互式：选择组件 → 选择/输入版本
   ./scripts/set-runtime-version.sh node v24.11.0       # 直接指定 node 版本
   ./scripts/set-runtime-version.sh pnpm 10.1.0 dsh 0.2.0  # 一次改多个组件
   ./scripts/set-runtime-version.sh dsh 0.2.0 --no-rebuild  # 只改文件，不重建运行时
   ./scripts/set-runtime-version.sh node v24.11.0 --dry-run  # 只预览，不实际修改
   ```

3. 在 GitHub Actions 上试跑 `gh workflow run release.yml --ref develop`，将 `develop` 换成待验证分支。手动运行会验证安装包，不会发布。
4. 打一个版本 tag 并推送，例如：

   ```bash
   git tag v0.0.2
   git push origin v0.0.2
   ```

5. 推送后，**Release** 在四个平台各编译一次，再分别打包普通版和内置版。每个平台上传安装包后立即启动自己的两项冷启动检查。通过全部 8 项冷启动、12 个附件校验、代码检查和依赖审计后，才会公开 Release。安装包在 Actions 保留 30 天，页面截图保留 14 天。

### 发布缓存与故障恢复

- `develop` 推送运行 Linux 快速检查，目标为 `main` 的 PR 还会编译另外三个平台。`main` 上的依赖或构建配置变化会触发缓存预热。也可以在打标签前运行 `gh workflow run verify.yml --ref main -f warm-cache=true`，等预热完成后再推标签。
- **Retry Release runner failures** 只处理受信任的标签发布和 `main` 手动试跑。GitHub 明确报告运行器失联或未分配、所有失败均属于此类且发布步骤尚未开始时，最多自动重试两次。冷启动重试复用安装包，Apple Silicon 构建首选 `xcode-27`，冷启动首选 `macos-15`。第 2 次尝试分别换用 `macos-15` 和 `macos-26`，第 3 次回到首选镜像。手动试跑可加 `-f arm_build_runner=macos-15` 调换构建镜像顺序。
- 用 `gh workflow run verify.yml --ref main -f run_id=52068361376 -f attempt=4` 只读回放某次判定，省略 `attempt` 则查看最新一次。加上 `-f artifact_ids=ID1,ID2,ID3,ID4` 可单独核对该次运行的四个安装包产物及 12 个文件。如果来源是当前分支手动触发的 Release，还可加 `-f arm_smoke_runner=macos-15` 独立诊断两种 Apple Silicon 安装包，也支持 `macos-26` 和 `xcode-27`。诊断结果不会替代发布前的冷启动和完整性校验。实际测试、审计或附件检查失败需要排查日志。详见[发布失败处理](docs/RETAG.md)。

使用者始终从 [Releases](../../releases/latest) 页面下载最新版本。

## 打赏支持作者

* 作者主要使用的 Coding Plan 是 [OpenCode Go](https://opencode.ai/go?ref=8CYK5082AG)，基于开源的 [opencode.ai](https://opencode.ai/go?ref=8CYK5082AG) 提供云端订阅（OpenCode Go）。通过作者的邀请链接 [订阅 OpenCode Go](https://opencode.ai/go?ref=8CYK5082AG)，**您和作者各可得 $5 订阅额度**——欢迎通过此链接支持作者，感谢！

OpenCode Go 包含以下使用额度限制，使用便宜点的模型几乎不会有 Token 焦虑：

- 5 小时限制 — 12 美元使用额度
- 每周限制 — 30 美元使用额度
- 每月限制 — 60 美元使用额度

## 作者项目推荐

* 欢迎您使用作者开发的第一个独立开发软件产品 [上帝小助手浏览器扩展/插件开发平台](https://github.com/bingoogolapple/bga-god-assistant-config)
* 欢迎您使用作者的另一个 DeepSeek Harness 插件 [DSH 工作台插件（bga-dsh-workbench）](https://github.com/bingoogolapple/bga-dsh-workbench)：在 hero 空态页展示个性化横幅与头像、完成回合时撒彩带庆祝，并内置一个可驱动 agent 会话执行、支持 5 段 cron 定时调度的任务看板

## License

本项目基于 [MIT License](LICENSE) 开源，可自由使用、修改与分发。
