# RUNTIME VERSIONING — 内置 Node.js 运行时版本管理

本文说明 **bga-dsh-client 内置版**（`DeepSeekHarness-…-bundled`）中三项运行时组件的版本
在哪里定义、如何升级（推荐一键脚本）、手工改动要同步哪些文件、以及如何验证。

涉及组件与当前默认版本：

| 组件 | 当前默认版本 | 作用 |
|---|---|---|
| Node.js | `v26.13.1` | 执行 dsh 的运行时（`runtime/nd/bin/node`） |
| @deepseek-ai/dsh | `0.4.0-rc.1` | DSH 本体（`runtime/rt/node_modules/…/lib/bin.js`） |
| pnpm | `11.25.0` | 供 dsh 的 `dsh plugin` 命令转发调用（插件管理） |

> 三者是**相互独立的版本链**，可分别升级；非内置版（plain）不携带任何运行时，
> 与本文无关。

---

## 0. 一键脚本（强烈推荐）

`./scripts/set-runtime-version.sh` 是版本升级的**首选入口**：自动完成「bundle-runtime.mjs
（唯一版本源）+ RUNTIME-VERSIONING.md 表格更新 + 可选重建 runtime + 冒烟验证」，
避免手工改漏导致 CI/本地版本不一致。

### 用法

```bash
./scripts/set-runtime-version.sh                                   # 交互式：选组件 → 选/输版本
./scripts/set-runtime-version.sh dsh 0.2.0                         # 直接改 dsh
./scripts/set-runtime-version.sh node v24.11.0 pnpm 10.1.0         # 一次改多个
./scripts/set-runtime-version.sh dsh 0.2.0 --no-rebuild            # 只改文件，不重建运行时
./scripts/set-runtime-version.sh dsh 0.2.0 --dry-run               # 只预览改动（零副作用）
./scripts/set-runtime-version.sh --help                            # 查看用法
```

### 交互模式说明（不带参数时）

1. 先打印当前版本：`当前内置运行时：node v24.10.0 / pnpm 11.22.0 / dsh 0.1.0-rc.7`；
2. 选择要升级的组件：`node` / `pnpm` / `dsh` / `全部`（全部会依次询问三个版本）；
3. **联网时**自动列出候选版本供编号选择：
   - node：nodejs.org `dist/index.json` **最近 30 个正式版**（过滤 nightly/rc）；
   - pnpm：`npm view pnpm versions` **最近 20 个正式版**（过滤 rc/beta）；
   - dsh：`npm view @deepseek-ai/dsh versions` **最近 20 个版本**（该包至今只有
     `-rc.x` 预发布、无正式版，故不过滤，否则候选会为空）；
   - 也可选「手动输入」（断网时直接手输）；
   - node 版本可省略 `v` 前缀，脚本自动补全。
4. 版本与当前相同会自动跳过该组件。

### 行为

- **改动文件**（全部精确替换，命中数逐一打印）：
  - `scripts/bundle-runtime.mjs` — 版本唯一事实来源（**构建/CI 自动读取，无需改其他**）；
  - `RUNTIME-VERSIONING.md` — 本页「当前默认版本」表格。
  - （release.yml / build-release.sh 均不硬编码版本，无需触碰。）
- **默认重建**时，升级脚本会清理 `rt/`，调用 `node scripts/bundle-runtime.mjs` 生成新的锁文件和运行时，再用内置 Node 检查三个组件的版本。

  ```
  node : v24.11.0
  dsh  : 0.2.0
  pnpm : 11.22.1
  manifest: node=… dsh=… pnpm=…
  ```

- 结束时打印 `git diff --stat` 并提醒：dsh/pnpm 版本变化需提交新的
  `rt/package.json` + `rt/package-lock.json`；CI 的 runtime 缓存 key 已随版本自动失效。
- `--dry-run` 全程不落盘，只预览要改什么，建议正式执行前先跑一次。

---

## 1. 版本定义的入口（全链路）

版本**不依赖任何环境变量**（已移除 `BUNDLE_NODE_VER` / `BUNDLE_DSH_VERSION` /
`BUNDLE_PNPM_VERSION` 覆盖通道）。唯一需要维护的地方是 `scripts/bundle-runtime.mjs`
的三个常量（②），CI（①）与本地校验（③）都在构建时自动读取它：

### ① CI 发版

`.github/workflows/release.yml` 在校验应用版本时读取 Node 和 DSH 版本，供各平台安装验证使用。共享步骤 `.github/actions/setup-build/action.yml` 以操作系统、架构、`scripts/bundle-runtime.mjs` 和 `rt/package*.json` 的摘要区分运行时缓存。任一组件版本变化都会产生新键。缓存只还原 `nd/`、`rt/node_modules/` 和 `runtime-manifest.json`，保留仓库中的依赖清单和锁文件。

### ② 运行时版本

`scripts/bundle-runtime.mjs` 中的 `NODE_VER`、`DSH_VERSION` 和 `PNPM_VERSION` 决定内置版本。建议用 `set-runtime-version.sh` 同步更新脚本和本文开头的版本表。打包过程不会修改版本常量或文档。

### ③ 打包前校验

`scripts/build-release.sh` 在打包内置版之前执行 `node scripts/bundle-runtime.mjs --if-needed`。脚本核对平台、架构、组件版本、锁文件 SHA-256、裁剪模式以及 Node、DSH 和 pnpm 入口。只有全部匹配时才复用。重建成功后才写入 manifest，避免后续打包复用中断的安装。

---

## 2. 生成物（不手改，重建时自动更新）

运行 `scripts/bundle-runtime.mjs`（或打包脚本触发）后自动产生/更新，**不要手工编辑**：

```
src-tauri/resources/runtime/
├── nd/                          # Node 运行时（darwin/linux: bin/node；win32: node.exe）
│   └── …（解压根经过瘦身）
├── rt/
│   ├── package.json             # dependencies: @deepseek-ai/dsh + pnpm 精确版本
│   ├── package-lock.json        # npm lock：dsh 完整依赖树（七层）
│   └── node_modules/            # 安装产物（约 330M，gitignore）
└── runtime-manifest.json        # nodeVersion / dshVersion / pnpmVersion / 平台 / 校验和
```

**lock 文件必须提交**（`rt/package.json` + `rt/package-lock.json` 已允许入库，
`nd/` 与 `rt/node_modules/` 已 gitignore）：提交后本机/CI 重建时走 `npm ci`。缺少锁文件或直接依赖版本不匹配时，打包脚本先更新锁文件，再运行 `npm ci`。

---

## 3. 升级步骤

### 方式 A：一键脚本（推荐）

```bash
./scripts/set-runtime-version.sh dsh 0.2.0 --dry-run   # 先预览
./scripts/set-runtime-version.sh dsh 0.2.0             # 应用 + 重建 + 冒烟
git add src-tauri/resources/runtime/rt/package.json \
        src-tauri/resources/runtime/rt/package-lock.json   # 提交新 lock
```

之后推送 tag 发版即可（CI 读取到新版本后缓存 key 自动失效）。

### 方式 B：手工（示例：dsh 0.1.0-rc.7 → 0.2.0）

1. 确认版本存在：`npm view @deepseek-ai/dsh versions`；
2. 改 `scripts/bundle-runtime.mjs` 中的 `DSH_VERSION` 为 `'0.2.0'`
   （这是唯一版本定义点：CI 的 release.yml 与本地 build-release.sh 都自动读取，
   `RUNTIME-VERSIONING.md` 表格记得同步）；
3. 本地验证（会触发重建）：
   ```bash
   ./scripts/build-release.sh two
   cat src-tauri/resources/runtime/runtime-manifest.json   # 确认三个字段
   src-tauri/resources/runtime/nd/bin/node \
     src-tauri/resources/runtime/rt/node_modules/@deepseek-ai/dsh/lib/bin.js --version
   ```
4. 提交新的 `rt/package.json` + `rt/package-lock.json`（dsh 版本变化必然引起 lock 更新）；
5. 推送 tag 发版：CI 读取新版本 → cache key 自动 miss → 各架构重建新版本运行时并重新缓存。

升级 Node 或 pnpm 同理，只是第 1 步换成检查 nodejs.org / npm 上对应版本
（node 需确认目标平台包存在，见 §6）。

---

## 4. 不要改（常见误解）

| 位置 | 为什么不能动 |
|---|---|
| `.github/actions/setup-build/action.yml` 里的 Node 和 pnpm | 用于构建客户端外壳，内置版本由 `bundle-runtime.mjs` 指定 |
| 仓库根 `package.json`（`@tauri-apps/cli`） | 构建工具版本，与运行时无关 |
| `src-tauri/Cargo.toml` / `tauri.conf.json` version | 应用自身版本号（与 tag 对齐用），不属于运行时 |
| `ui/` 前端 | 前端不感知运行时版本 |

---

## 5. 与「dsh 版本管理」面板的区别（易混淆）

本文描述的是**内置运行时（bundled 版打包进去的 node / dsh / pnpm）的版本**，由维护者
在源码里锁定、随应用发版。设置页「dsh 版本管理」面板是**另一套机制**，二者互不影响：

| | 内置运行时版本（本文） | dsh 版本管理面板（`src-tauri/src/dsh.rs`） |
|---|---|---|
| 谁在改 | 仓库维护者（改 `bundle-runtime.mjs` 后发版） | 终端用户（在设置页下载/切换） |
| 版本来源 | 源码常量，构建时打包进应用 | 运行时从 npm registry 下载 |
| 存放位置 | `src-tauri/resources/runtime/` | `~/.dsh/bga-dsh-client/dsh-versions/<ver>/` |
| 影响范围 | bundled 版默认启动用的 dsh | 用户选定版本后**覆盖**默认行为（两种构建都可选） |

要点：

- 面板里标着「内置」的那一版就是本文 `DSH_VERSION` 对应的版本（读 `runtime-manifest.json`
  的 `dshVersion` 得来），它**不可删除**，选中它等价于「恢复默认（bundled 运行时）」。
- 用户选定其他版本后，服务直接用 `dsh-versions/<ver>/…/bin.js` 启动，**不再使用内置版本**，
  本文的 dsh 版本也就不再是实际运行版本（左下角版本区显示的是选定版本）。
- 因此：**改本文的版本不会改变用户已选定的版本，也不会删掉用户已下载的版本**；
  反之用户切换版本也不会改动内置运行时。
- 详细说明见 README 的「📦 dsh 版本管理」一节。

---

## 6. 约束与注意事项

- **Node 版本必须存在相应平台包**：脚本按目标平台拼 URL，缺了会下载失败——
  - macOS arm64 / x64：`https://nodejs.org/dist/<ver>/node-<ver>-darwin-{arm64,x64}.tar.gz`
  - Windows（交叉打包 `RUNTIME_TARGET=win32`）：`node-<ver>-win-x64.zip`
  - Linux（交叉打包 `RUNTIME_TARGET=linux`，可选 `TARGET_ARCH=arm64`）：
    `node-<ver>-linux-{x64,arm64}.tar.gz`
  - Linux 的官方路径是 ubuntu-26.04 runner 上不设 RUNTIME_TARGET 本机构建（deb 产物）
- **按目标平台生成运行时**。Node 二进制、node-pty、sharp 等原生依赖都必须匹配系统和架构，切换目标时脚本会重新生成。
- **建议精确锁定 dsh 版本**：写成 `latest` 会导致依赖漂移（重建时装到最新版），
  且与已提交的 lock、manifest 不一致。
- **缓存范围**。完整运行时使用精确键。npm 下载缓存允许复用同一平台和架构下的历史下载，`npm ci` 仍按锁文件校验安装。
- **pnpm 仅 dsh 插件管理需要**：`dsh plugin` 命令把参数转发给 PATH 中的 pnpm，
  内置版承诺离线可用，因此 pnpm 必须一并捆绑（详见打包脚本注释与
  `dsh-desktop-hub` 的 `src/core/harness.ts` 中 runtime PATH 说明）。
- **构建环境提示**：本地跑 `scripts/build-release.sh` 前确保 `cargo` 在 PATH
  （如 `export PATH="$HOME/.cargo/bin:$PATH"`），否则 `tauri build` 会因找不到
  `cargo metadata` 失败。
