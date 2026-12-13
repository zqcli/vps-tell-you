# VPS Tell You 开发者指南

> 面向使用者的介绍见根目录 [README](../README.md)（[English](../README.en.md)）。本文记录当前 0.9.0 集成候选的代码结构、数据规则与验证要求。

VPS Tell You 是本地优先的个人 VPS 台账，Flutter 原生应用。当前集成候选为 **0.9.0+7（未发布）**；数据库仍为 schema v14，备份写入 v2 并兼容读取 v1/v2，无新增依赖。界面规范见 [MOBILE_UI_REDESIGN](MOBILE_UI_REDESIGN.md)，更新记录见 [CHANGELOG](../CHANGELOG.md)。Android / iOS 是产品平台，Linux 用于开发与自动验证。

## 当前可以做什么

- 默认空台账；用户确认后才载入 4 条明确标注的演示数据
- 手动新增、编辑、查看服务器，六项硬件未知可留空，保存厂商、用途、规格、备注与原币费用资料
- 搜索、常用、分组、到期筛选及排序；复制地址
- IPv4、IPv6、主机名分别独立记录（均可选），SSH / SFTP / TCP 检测均可用 IPv6，详见 [IPV6](IPV6.md)
- 分组重命名、排序与删除，删除分组后记录进入“未分组”
- 归档与撤销、归档列表恢复；服务器 ID 不变，不销毁云资源、不停止扣费
- SQLite 持久化、错误重试；数据库打不开时绝不自动删库重建

- 费用总览、原币小计、已知 / 未知 / 不适用 / 缺汇率覆盖率、厂商与分组分布、未来 30 天及六个自然月预测和明细
- 已付款记录、1–3 个周期续期、重复提交保护与安全撤销；保留历史独立账户账单；只记账，不向厂商支付
- 带日期的手动 USD / EUR 对 CNY 参考汇率；变更不重写历史原币金额
- 独立 / 引用资料的剩余价值计算器（费用页和工具页均可打开）、可选报价及手续费结算、只含计算信息的复制与 PNG 预览 / 分享

- 密码 / SSH 私钥导入、编辑、搜索、关联查看、替换 / 解除及删除影响确认
- 原生 SecretStore；SQLite 仅保存元数据与不透明引用，失败不降级到明文
- 每台独立 SSH 地址 / 端口 / 用户名，凭据默认用户名须显式采用
- 完整主机公钥的首次核验 / 拒绝 / 变化阻断 / 重新核实，接入真实 SSH 握手
- 支持设备认证的平台可短时查看密码，离开 / 后台 / 超时立即隐藏；Linux 无设备认证时拒绝查看

- 原生 SSH 密码 / 私钥认证、全屏 xterm PTY、点按键盘与单行特殊键、按需命令抽屉、离线开源等宽字体、连接取消 / 超时 / 断线 / 手动重连
- 加密私钥优先支持：导入时用口令本地校验，默认不保存口令；每次连接可临时输入，错误或取消不打开 SSH 连接。可明确选择把口令存入设备安全存储
- 单目标 TCP 检测，标明本机来源 / 结束时间；连通不等于业务健康
- 命令片段增改查删、完整转义预览；只插入独立草稿，就地编辑并选择“发送”或“发送并执行”
- SFTP 文件管理（服务器详情“SFTP 文件”或终端 ⋯ 菜单的整页面板）：浏览 / 新建 / 重命名移动 / 删除（含显式递归确认）/ 文本编辑 / 上传 / 下载，复用 SSH 凭据与主机核验；终端内打开不中断 shell。详见 [SSH_TERMINAL_UX](SSH_TERMINAL_UX.md)
- 单机 SSH 重启 / 关机，经影响确认和完整目标二次核对；不开机、无 API 电源，不自动重试不确定结果
- **代理（0.6.0）**：SSH（终端与 SFTP）和 TCP 检测可经 SOCKS5 / HTTP / HTTPS 代理。在“设置 / 安全 / 代理”保存，密码只在安全存储、不进备份；代理不可用一律失败，绝不回退直连。详见 [SSH_TERMINAL_UX](SSH_TERMINAL_UX.md) “代理”一节
- **后台宽限（0.6.0）**：切到后台时 SSH / SFTP 会话先保留。iOS 用 `beginBackgroundTask`（时间由系统决定，通常约 30 秒），Android 固定 30 秒；超时干净关闭并提示，运行中的 SFTP 传输被取消。长任务仍建议远端 tmux / screen
- **错误详情（0.6.0）**：点击 SSH / SFTP / TCP 失败提示条或“详情 ›”打开，显示失败环节、目标、所用代理、时间和已去除密码 / 口令 / 私钥 / 代理凭据 / Authorization 头的原始错误，可复制；只在内存中，不写库、不记日志、不导出。用户自己取消的连接不显示。shell 自行正常退出（如输入 `exit`）不算错误，终端页返回并提示“已退出 SSH 会话”（非 0 退出状态会附带退出码）
- **服务器行手势**：目录右滑可复制地址或建副本，到期视图右滑可记一笔或复制地址，左滑可连接 SSH 或切换常用。长按菜单保留建副本和归档确认。副本预填提供商、分组、地区、用途、系统、硬件和费用，不复制地址、日期、备注、付款或 SSH 配置，保存前不写入。
- **iOS 26 液态玻璃（0.6.0）**：仅 iOS 26 及以上使用克制的玻璃样式（`lib/core/ui/app_glass.dart`：标签栏、导航按钮、搜索框、弹窗按钮），其他平台保持毛玻璃，“增强对比度”时为不透明
- **更新记录（0.6.0）**：“设置 / 关于 / 更新记录”按版本从新到旧列出；已发布版本的说明与同名 tag 的 GitHub Release 一致，未发布版本没有发布链接（`python3 tool/release_notes.py <版本>` 从 CHANGELOG 生成）
- **性能（0.6.0）**：服务器列表懒加载、费用页按台账版本缓存（数据见 STATUS）

- 提供商（我的提供商 + 提供商目录）：新增服务器时全屏搜索选择提供商（也可不选或新建）；服务器列表、详情、选择页和提供商页统一显示目录里的 Logo，自建或不在目录里的提供商显示首字母头像。提供商页显示简介、官网（点按复制）和它的全部服务器，本地提供商可重命名 / 删除（服务器保留）
- 提供商目录（名称、Logo、简介）放在仓库 `catalog/`，**不随应用打包**：应用启动时（距上次成功检查 ≥ 12 小时，可在“设置 / 提供商”关闭）和手动“检查更新”时从 GitHub（含 jsDelivr 镜像）下载公开的目录并缓存，离线时继续用缓存；只下载公开文件，台账不会离开设备

每台到期提醒 / 使用计划、原生通知权限接线、PNG 系统分享、台账 JSON 导出 / 空台账恢复、深浅色与跟随系统外观已实现。手机实际投递 / 分享与安装持久化仍须真机验证，不以云端测试代替。没有系统快照、最近使用或费用“接下来需要做什么”。

简体中文 / English 界面与「设置 / 语言」已接入；默认保留中文，另可选择跟随系统。切换保留草稿和当前连接，规则与数据边界见 [LOCALIZATION](LOCALIZATION.md)。中文界面用语与行为边界见 [UI_COPY_REVIEW](UI_COPY_REVIEW.md)。

提供商模型、目录格式与下载 / 缓存 / 更新流程、隐私说明、迁移与备份见 [PROVIDERS](PROVIDERS.md)；如何添加目录条目见 [catalog/README.md](../catalog/README.md)（`python3 tool/build_catalog.py` 校验并生成 `index.json`）。

服务器资料的历史设计背景见 [SERVER_MANAGEMENT_UX](SERVER_MANAGEMENT_UX.md)（云关联已移除）；当前界面与承接入口见 [MOBILE_UI_REDESIGN](MOBILE_UI_REDESIGN.md) 和 [G_PARITY](G_PARITY.md)。全屏终端、快捷输入与字体说明见 [SSH_TERMINAL_UX](SSH_TERMINAL_UX.md)。

## 环境与运行

验证 SDK：**Flutter 3.47.6 stable**，framework `5fc346839b`，**Dart 3.13.5**。

```sh
flutter pub get --enforce-lockfile
flutter run -d linux
```

Linux 需要 clang、CMake、Ninja、pkg-config、GTK 3 开发包、OpenSSL CLI（本地 TLS 测试）、SQLite 运行环境及 `libsecret-1-dev`。凭据读写还需要可用且已解锁的 Secret Service（如 GNOME Keyring）；无服务 / 被锁 / 失败时明确报错，台账仍可使用。默认窗口 430×900，可缩放；界面最大宽度 760。首次打开空数据，演示日期相对于当前设备日期生成，演示 IP 使用文档保留地址，不进行真实网络请求。

```sh
dart format --output=none --set-exit-if-changed lib test
flutter analyze
VPS_SSH_FIXTURE_PYTHON="$PWD/.ssh-test-venv/bin/python" flutter test
flutter build linux --release
```

Linux 可执行文件：`build/linux/x64/release/bundle/vps_tell_you`。运行时需保留整个 bundle。

Android / iOS 是真实 Flutter 工程，不是 Web 包装。2026-10-08（UTC+8）已在 macOS / Xcode 26.2 编译、安装并启动 iOS Debug 模拟器版，实际确认 iPhone 17 Pro / iOS 26.2 的中文空台账首页。此前宿主 GPU / Metal 初始化故障在用户重启 Mac 后恢复，无需降级 Xcode 或切换渲染模式；尚未验收全部交互或真机能力。Android 测试 APK 与其他平台验收记录见 [STATUS](STATUS.md) / [ACCEPTANCE](ACCEPTANCE.md)，不能以模拟器结果替代真机结果。当前无生产 Web 数据库适配。

Mac 上需使用符合上述约束的 Flutter SDK；本次单独安装在 `/Users/zzq/Develops/flutter/3.47.6`，未覆盖原有 SDK。运行方式：

```sh
export PATH="/Users/zzq/Develops/flutter/3.47.6/bin:$PATH"
flutter pub get --enforce-lockfile
flutter build ios --simulator --debug --no-codesign
open -a Simulator
flutter devices
# 使用 flutter devices 列出的 iOS 模拟器 ID
flutter run -d <simulator-id>
```

模拟器产物：`build/ios/iphonesimulator/Runner.app`；不用于真机安装。本次构建、宿主故障及重启后启动验证的准确范围见 [ACCEPTANCE](ACCEPTANCE.md#macos-ios-模拟器编译2026-10-07-utc)。

## 代码结构与数据规则

- `lib/core`：主题色板与 `lib/core/ui` 设计组件（用法见 `lib/core/ui/README.md`）、纯 Dart 日期 / Money 值类型
- `lib/data`：同一 LedgerStore / 数据库按服务器、财务、安全元数据、片段、设置、备份和迁移拆分实现；schema v14、事务边界与平台打开方式保持
- `lib/servers`：`LedgerController` 发布台账快照，`ServerListState` 保存筛选与折叠选择，`server_list_index.dart` 计算查询结果、计数和到期分段，列表行只展示匹配信息；另含表单、详情、分组与归档管理
- `lib/finance`：财务 / FX、付款、计算器、白名单 PNG 导出。费用概览、明细与小组件通过 `FinanceTotal.usesRate` 判断合计是否用到汇率；异步写入完成后由 `completeFinanceRoute` 关闭发起操作的页面
- `lib/security`：凭据元数据与原生存储、密钥校验、设备认证、SSH 配置、已保存代理（`proxy_models.dart` / `proxy_pages.dart`）、完整主机信任
- `lib/connections`：SSH 服务 / xterm、临时连接、单目标 TCP、片段 / 待发送区与电源确认
- `lib/providers`：提供商目录（`ProviderDirectory`：HTTP 来源、缓存、检查更新）、`ProviderLogo`、提供商页面与选择流程；`provider_search.dart` 统一目录去重、双语别名匹配及排序
- `catalog/`、`tool/build_catalog.py`：提供商目录数据与生成 / 校验脚本
- `lib/settings`：分组、归档、币种与手动汇率、提醒纯逻辑 / 原生调度、权限、外观与备份
- `lib/l10n`：官方 ARB / gen-l10n、简体中文与英文、稳定语言偏好和显示时本地化消息
- `lib/app.dart`：启动、恢复及通知导航；`lib/home_shell.dart` 管理四个标签页和小组件导航。截图巡览的临时台账关闭小组件桥接，避免覆盖已安装应用的共享快照

只有一个本地数据库，无后端或额外状态/路由框架；仅使用 Flutter 官方 gen-l10n 生成本地化访问代码。依赖来自 pub.dev 维护者，直接版本固定，传递版本保存于 `pubspec.lock`。

服务器和分组使用稳定本地 ID。归档不删除服务器。服务器资料全部由用户维护。财务表保存服务期间、付款与手动 FX。安全表保存凭据元数据、SSH 引用、公开主机公钥与未引用秘密清理队列；没有明文秘密表。provider_id 表示当前业务归属，原 vendor 文字为历史资料；providers.catalog_id 关联提供商目录条目。

USD / CNY / EUR 金额使用整数分，0 是免费、null 是未知，不跨币种直接相加。比例与 FX 使用 BigInt 精确分数，合计后四舍五入到分，中点远离 0；缺汇率明确显示可转换部分与覆盖率。日期是日历日期，服务期 `[start, due)`；UTC 仅作日序数，避免 DST 午夜毫秒差。缺日期保持未知。未来 30 天为今天起 `[0, 30)`，不含第 30 天。显示的“未检测”不代表运行状态。

剩余价值逐个已知服务期间按当前续费价折算，未来完整期计整价，历史实付独立。续期以原日期锚点加月，保留月底 / 闰日语义；付款、追加期间与新到期日在同一 SQLite 事务。账户账单只计一次，不分摊至实例。付款记录可随时编辑金额 / 币种 / 日期 / 备注（不改服务期与到期日），带整行版本检查；删除为软删除（保留幂等键，不计入统计）：仅当服务器仍停在该次续费之后才可同时回退到期日与服务期，否则只删记录并保留服务期。后续编辑 / 续期不会被旧回退覆盖新资料。多期记录不允许普通编辑直接更改期限或计费类型。

独立计算器明确假设到期日前连续服务，最多反推 100 年；引用计算器复制已知期间，改变估值日 / 金额不回写台账。手续费折算为显示币种后分摊，奇数分余数归买方。PNG 白名单排除名称、IP、用户、账户、备注、秘密及可选报价。桌面保存优先 Downloads，其次 Documents；平台无法提供这两个目录时保存至应用支持目录并显示实际路径。Android / iOS 预览仅提供系统分享，可在分享面板中存储图像或存到文件，不提供独立本地保存按钮；选择分享操作不代表对方已收到，取消与未知结果分别显示。Linux 仅本地保存。

编辑使用版本检查。归档撤销只恢复归档标记；分组删除不会把旧分组复活。写入成功但读取失败会保留成功结果；当前页面显示重读提示，并暂停后续修改直到重读成功，避免重复提交或把已提交写入误判为失败。

## 数据与恢复

数据库 `ledger.sqlite3` 位于平台的 application-support 目录，Linux 通常是 `$XDG_DATA_HOME/com.vpstellyou.vps_tell_you/`。应用没有遥测、自动上传或云同步；除用户主动发起的 SSH / SFTP / TCP 之外，唯一的网络请求是下载公开的提供商目录（只读 GET，不含任何台账数据），可在“设置 / 提供商”关闭启动时更新。

可在“设置 / 台账备份与恢复”导出未加密 JSON，范围见下节；凭据不在其中。不要清除应用数据、卸载重装或删除数据库来“修复”。打不开时先检查磁盘空间、权限与应用版本，再点“重试打开”。较新 schema 会阻止旧应用打开，不执行破坏性降级。旧版本事务迁移保留 ID、分组、归档及费用字段，只为可推断的预付资料建立初始服务期；不虚构历史实付或汇率。v2 → v3 只添加安全资料表，不读取或创建钥匙环；v3 → v4 只添加命令片段表；v4 → v5 曾添加面板适配器表（v12 已移除）。v5 → v6 仅添加提醒规则、服务器创建触发器与外观设置。v6 → v7 仅添加可空的本地资源配置 JSON，保留全部既有资料。v7 → v8 为可空硬件字段与独立流量周期提供版本围栏，不重写旧数据。v8 → v9 只添加默认中文的界面语言偏好。v12 → **v13**：套餐功能移除，同一事务内清除服务器的套餐关联（两列保留但不再使用）、解除第 6 轮示例目录 id，并添加 `app_settings.provider_directory_auto`（默认开）；失败整体回滚。

v11 → **v12**：面板适配器功能整体移除。同一事务内把全部适配器秘密引用写入已有的清理队列（由“重试清理”从设备安全存储删除），删除 cloud_accounts / cloud_observations / cloud_bindings 与相关触发器，把适配器产生的“待确认”提供商转为普通提供商（无服务器的占位提供商删除、重名追加序号），新增 providers.catalog_id（与随后在 v13 退役的 servers.package_id / package_snapshot），并清除资源 JSON 中的 API 来源标记（数值保留）。不删除服务器、付款、SSH 配置或凭据；失败整体回滚。JSON 备份见下文 v2。细节见 [PROVIDERS](PROVIDERS.md)。

v13 → **v14**（代理，0.6.0）：新增 `proxies` 表（id、名称、类型 socks5/http/https、主机、端口、可选用户名、可选 `secret_ref`、revision）与可空 `ssh_configurations.proxy_id`（`ON DELETE RESTRICT`）；代理密码只在安全存储，删除/替换时引用进入既有 `secret_cleanup`。迁移在 sqflite 的升级事务内，失败整体回滚（`test/schema14_store_migration_test.dart`）。JSON 备份格式仍是 v2，不包含代理（元数据和密码都不导出），恢复后需重新添加代理。后续 schema 变更仍须增加事务迁移并验证旧数据。

恢复开发：先读本文件、`docs/STATUS.md`、`docs/ACCEPTANCE.md` → 检查 `git status`、当前分支与远端 → 核对远端 SHA/CI → 执行分析与最小测试 → 从首个未通过项继续。不要自动 tag、强推或改变其他分支。

不得提交真实密码、私钥、API Token、用户数据库或凭据文件。当前备注也不应存秘密。

## 凭据安全与 SSH 连接

直接依赖固定为 flutter_secure_storage 11.2.0、local_auth 3.0.2、dartssh2 4.1.0、xterm 4.0.0、crypto 3.0.7、file_selector 1.1.0。支持单个 OpenSSH / PEM RSA、Ed25519、NIST P-256 / 384 / 521 私钥；格式、口令和私钥 / 公钥一致性均校验。限制文件大小和 bcrypt KDF 轮数（最多 256），解析放入 isolate；不支持的格式应先在用户设备上重新导出。

更换秘密采用可恢复顺序：先持久化未引用清理记录，再用新引用写入原生存储并读回验证，再事务提交元数据 / 引用，最后清理无引用旧秘密。跨 SQLite 与 OS 存储不是原子事务；故障时保留旧连接，遗留秘密可显式重试清理。原生操作超时后仍保持同引用串行，迟到写入不会越过清理。重读失败会保留已提交结果并阻止后续修改。

查看密码需要设备验证，最多显示 20 秒。没有秘密复制 / 导出入口，私钥详情只展示公开指纹。设备认证是应用级查看门禁，不宣称把每项秘密与生物认证加密绑定；Dart 也不保证全内存安全擦除。Linux 已在隔离合成钥匙环验证实际插件读写、覆盖、应用进程重启后读回、删除与缺失，以及无服务时失败；Linux 不支持设备认证查看。

主机信任按规范化 host + port 保存公钥类型、完整公钥和 SHA-256 指纹。变化不能直接继续认证；重新核实带版本 / generation 检查，旧弹窗不能覆盖删除后重建的信任。SSH 连接使用 beginHostVerification → 首次 / 变化时显式 attempt.confirm → attempt.authenticate，并在取消、离开或目标变化时取消 attempt；不能只查一次指纹后绕过该门禁。协议级回归使用仅监听 loopback 的独立 AsyncSSH fixture；只在内存中核验合成身份、回显输入，从不执行 shell / exec。

Android 源码关闭数据备份 / 设备迁移、禁止秘密存储错误自动 reset，并配置设备认证和 FLAG_SECURE。iOS 使用解锁时可用、仅本机、不同步的 Keychain 选项，配置 entitlements 和 Face ID 文案。上述手机能力仅完成源码接线；签名、Keystore / Keychain、屏幕锁、Face ID / PIN、取消 / 锁定 / 后台和备份恢复均未做真机验证。不要把 Linux 通过当成手机通过。


## SSH / TCP 使用边界与测试

进入“工具 / SSH 快速连接”或服务器详情，明确选择单台配置并点连接。演示记录不能连接。主机信任未确认前发送零认证字节，私钥及其解密口令永不发到远端；私钥签名认证由 dartssh2 执行。秘密可在用户点连接后于本机读取 / 解密；本机读取不等于已向服务器认证。没有 SSH agent、批量连接、端口转发或自动重连；SFTP 仅限单台、用户明确打开的文件管理（见 SSH_TERMINAL_UX）。

加密私钥和登录密码是两种不同资料。导入时的私钥口令仅用于校验，默认不存储；只有勾选“在设备安全存储中保存私钥口令”才保存。未保存时连接弹出独立的隐藏输入框，本次口令取消 / 后台 / 离开 / 换目标即清空，重连重新输入。错误口令不发起网络连接；不会自动重试。已有保存口令的凭据仍兼容，重新导入可改变口令保存选择。完整 PEM 粘贴使用专门按钮保留换行，秘密字段始终隐藏；不把秘密放进终端草稿。

dartssh2 的公开核验回调只返回 SHA-256 指纹。本应用仅观察首次 NEWKEYS 前的报文边界与完整公钥字段，以完整公钥 SHA-256 严格匹配库已验证握手签名的指纹；不改写报文、不自制加密、不禁用签名核验。观察器有 256 KiB 总量 / 64 KiB 报文 / 32 KiB 公钥 / 8 候选上限，不支持或无法绑定就拒绝。后续加密与 rekey 均由库处理并保持同一 pin。xterm 4.0.0 的 DECCKM 箭头映射有一处上游状态字段问题；小型公共 input handler 按 cursorKeysMode 处理无修饰箭头，其他输入全交回 xterm，不自写 ANSI 解析。

终端键盘与特殊键直接发送；常用命令、片段和按需打开的草稿完全独立。快捷栏 Ctrl V、菜单粘贴与硬件 Ctrl+V/Cmd+V 按需读取系统剪贴板，按选区插入可编辑的本地草稿，不直接发送 0x16 或剪贴板内容。发送区就地显示完整目标；含 CR / LF / 控制字符 / bidi 时显示转义原文和提示。“发送”保持原文全部字节；“发送并执行”只在原文后追加一个 CR，不再弹出发送确认或要求勾选。原文已有换行或控制字符时，即使不追加 CR，也可能立即执行。插入、取消、切换目标、断线或重连均不会自动发送草稿。写入失败保留草稿并提示核实远端结果，不自动重试；本地写入成功不代表远端命令已执行成功。电源只派发固定 `sudo -n shutdown -r now` 或 `sudo -n shutdown -h now`，需要服务器权限和命令存在；每次会话最多派发一次，测试只使用 spy，不实际重启或关闭机器。

应用进入后台时先保留会话一小段宽限时间（iOS 由系统决定，通常约 30 秒；Android 固定 30 秒，实现见 `lib/core/background_grace.dart`），超时或退出应用则清理连接；后台常驻不受保证，长任务建议远端 tmux / screen。SSH / SFTP / TCP 检测的代理设置见 [SSH_TERMINAL_UX](SSH_TERMINAL_UX.md)。浏览器没有原生 TCP，不提供 SSH 中转后端。Android / iOS 键盘、IME、旋转、切网、后台与真实 VPS 兼容性仍须设备验证。

完整自动测试（本候选实际结果见 STATUS，不沿用历史测试数量）需要独立本地 SSH fixture 的 Python 3.10+ 依赖，代理端到端测试也用它；代理 HTTPS 测试需要 `openssl` 命令。它不创建 OS 账户、authorized_keys 或实际访问权限：

```sh
python3 -m venv .ssh-test-venv
.ssh-test-venv/bin/python -m pip install -r test/support/ssh_fixture/requirements.txt
VPS_SSH_FIXTURE_PYTHON="$PWD/.ssh-test-venv/bin/python" flutter test
```

fixture 只绑定 loopback 临时端口，从不执行 shell / exec；依赖缺失会明确失败，不把跳过当通过。CI 安装同一固定 AsyncSSH 版本。所有 `.fixture` 私钥均为合成测试资料，不得用于真实访问。

## 到期提醒与外观

iPhone 主屏幕组件使用 `ios/Renewals` 的 WidgetKit 扩展。`lib/finance/renewal_widget.dart` 生成连续七天的本地快照，按本地日界切换，最后一天结束后提示打开应用。小号显示过期与未来七天的台数；中号附最近三笔、未来 30 天预计合计，资料或汇率不完整时隐藏合计。仅将日期、金额、台数、语言及假设续费标记写入受保护的 App Group 缓存。`vpstellyou://widget/due` 和 `vpstellyou://widget/costs` 只定位对应标签，不关闭草稿、不触发付款或连接。

每台规则默认提前 7 / 3 / 1 天、09:00；可选 30 / 14 / 7 / 3 / 1 / 当天，显式保存才生效。未知日期、非预付、已归档、关闭或演示记录不排程。“到期不再使用”仍保留取消续费核对提醒，不会取消厂商续费、归档服务器或改变付款记录。

日期按日历计算，再使用实际设备 IANA 时区生成时刻。夏令时缺失时间向后顺延，跨午夜的短跳变仍处理；重复时间使用时区库的一次确定性选择，错过后不补第二次，整天被跳过的日期省略。通知用绝对到期日期，避免系统延迟后“今天 / N 天后”失真。

只有用户点击按钮才申请系统通知权限；启动不会弹授权。权限/通知渠道关闭时保留本地规则并取消旧任务。修改规则、到期日期、续期、归档、恢复及回到前台会重新核对，异步排程串行执行，失败不会把已经提交的台账操作说成未保存。当前只提交未来 366 天内的已知提醒，iOS 最近 64 条、Android 最近 256 条，其余显示未覆盖。请定期打开应用补排；旅行后需打开应用核对时区，未打开期间可能按旧时区触发。系统节电、专注模式、设备厂商限制会影响投递，系统待排程列表不是送达证明。

Android 使用非精确闹钟，不申请精确闹钟、全屏通知、后台服务或免打扰豁免。Linux 不支持定时排程，不会显示伪成功；Web 没有生产适配。通知内容不含名称、IP、账户、用户名或金额。外观有跟随系统 / 浅色 / 深色，保存在同一 SQLite 中。

## JSON 台账备份（写出 v2，读取 v1 / v2）

这是**未加密、部分范围**的可携带台账文件。包括提供商（名称与目录关联）、分组、服务器公开台账字段（含所属提供商）（含可选本地六项资源）、费用 / 服务期间、付款及撤销标记、手动汇率；保留稳定 ID。名称、地址、用途、规格和费用均为明文，用户在这些字段手动填写的敏感内容也可能在文件中，请妥善保存。

不包含服务器/付款备注、命令片段、SSH 配置、已保存代理、凭据及秘密引用、主机信任、通知权限、提醒规则、外观偏好和提供商目录缓存（Logo、简介）；不是密钥保险库、整库镜像或云同步。恢复后的提醒默认关闭；SSH 授权和主机信任需独立重新建立。旧版本（第 6–8 轮）写出的 v2 文件里的套餐字段会被忽略。未指定提供商的空文字只在导出时投影为旧格式占位，本机原文保持。

导出先预览范围，随后用户自行保存或通过系统分享。导入要求格式 v1 或 v2、10 MiB 以内、每个集合不超过 20,000 行；校验类型、日期、金额、重复 ID、引用和财务关系。先预览再明确确认，且**只向空台账恢复**；不覆盖、不自动合并已有数据。写入事务内再次检查空台账，途中失败全部回滚。异常包不损伤现有资料，未来格式版本明确拒绝。移动端文件选择 / 分享与实际新设备恢复仍需设备验证。

## 移动端交接

Android 工程 minSdk 24、compile/targetSdk 36；Java 17、AGP 9.1.0、Gradle 9.3.1、NDK 28.2.13676358。通知使用 core-library desugaring 2.1.4。iOS 工程最低 15.0，Linux 环境无法编译/签名 iOS。

```sh
flutter build apk --release --target-platform android-arm64,android-x64
```

该命令生成包含 arm64-v8a 与 x86_64 的单个通用 APK，不支持 32 位 x86。当前 release build type 使用测试 debug key，属于可安装测试候选，不是生产签名或商店发布。具体构建结果、哈希和未运行项以 `docs/STATUS.md` / `docs/ACCEPTANCE.md` 为准。

接手设备后逐项核对：安装与重启持久化；屏幕锁/Keystore/Keychain/设备验证；合成凭据 SSH 的键盘、IME、旋转、后台及切网；通知允许/拒绝/渠道关闭、重启、时区及省电限制；PNG/JSON 分享与取消、文件选择；空台账导入后重新授权与重新核实主机；iOS 签名安装。不要把 Linux 通过、APK 生成或模拟器安装当作这些项目全部通过。

## iOS 提审构建说明（原生资产 / 隐私清单 / 插件）

- **WidgetKit 签名**：Runner 与 `com.zqcli.vpstellyou.renewals` 扩展使用同一团队，两个标识均需启用 App Groups 并关联 `group.com.zqcli.vpstellyou`，更新开发或分发描述文件。手动导出需同时映射两个 Bundle ID。检查 `Runner.app/PlugIns/Renewals.appex` 与主包版本、构建号一致；未签名构建不能验证团队权限和真机桌面行为。
- **Bundle ID**：0.6.0 起 iOS 的 Bundle ID 为 `com.zqcli.vpstellyou`（付费团队，测试目标为 `….RunnerTests`），旧的 `com.vpstellyou.vpsTellYou`（个人团队侧载版）已弃用。因此 App Store 版是一个**全新的 App**：iOS 沙盒按 Bundle ID 隔离，不会从此前侧载的版本迁移台账，请先在旧版导出 JSON 备份再在新版导入。Android / Linux 应用 ID 不变。团队 ID 不写入工程，签名时通过命令行传入（如 `DEVELOPMENT_TEAM=<ID>`）。
- **SQLite 原生资产**：`pubspec.yaml` 的 `hooks: user_defines: sqlite3: source: system`（`sqlite3` 3.5.2 的 build hook 选项，仅支持全局、不能按 OS 区分）让 hook 不再打包自带的 SQLite。`sqflite_common_ffi` 只服务 Linux / Windows 桌面适配（`lib/data/open_ledger.dart`）与测试；iOS / Android 用 sqflite 平台插件。此前 iOS 包内的 `Frameworks/sqlite3.framework` 导入 `statfs/stat` 且无隐私清单，现在不再产生。代价：Linux release bundle 不再自带 SQLite，运行时需 `libsqlite3.so`（Debian/Ubuntu 的 `libsqlite3-dev`，CI 已安装）；macOS 测试宿主使用系统 `libsqlite3.dylib`。验证：`flutter build ios --release --no-codesign` 后 `ls build/ios/iphoneos/Runner.app/Frameworks` 只有 `App`、`Flutter`、`objective_c` 三个框架。

- **integration_test 插件**：Flutter 3.47.6 对 iOS / macOS 的 release 构建仍不过滤 dev 依赖插件（flutter#163874；`injectPlugins` 对 Darwin 使用未过滤列表），所以只要 `integration_test` 在 `pubspec.yaml` 里，`GeneratedPluginRegistrant.m` 与 SwiftPM 包就会把它链接进 release。因此它**不再写在 pubspec 里**；`tool/make_screenshots.py` 在跑 `flutter drive` 期间临时加入该 dev 依赖，结束（含失败）后恢复 `pubspec.yaml` / `pubspec.lock` 并重新 `pub get`。`analysis_options.yaml` 因此排除 `integration_test/**` 与 `test_driver/**`；需要分析它们时在脚本的临时依赖下运行 `flutter analyze`。截图流程见 [SCREENSHOTS](SCREENSHOTS.md)，命令不变。

## 许可证 / License

本项目以 [MIT 许可证](../LICENSE) 发布（Copyright (c) 2026 zqcli and contributors），免费、开源，仅接受自愿捐赠。第三方组件保留各自的许可证（逐项核对见 [LICENSES](LICENSES.md)，应用内「设置 / 关于 / 开源组件」可查看全文）。`catalog/` 中的提供商名称和 Logo 属于各自所有者的商标或版权，仅用于识别。

Released under the [MIT License](../LICENSE). Third-party components keep their own licenses. Provider names and logos in `catalog/` are trademarks of their respective owners and are used for identification only.
