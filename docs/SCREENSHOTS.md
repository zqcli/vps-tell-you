# README / wiki 截图与 GIF · Screenshots and GIFs

`docs/images/{zh,en}/` 里的所有图都来自**真实 App 在 iOS 模拟器上的输出**（`xcrun simctl io` 截图 / 录屏，系统字体、状态栏固定为 9:41），不是设计稿或组件测试渲染。数据全部是合成的演示数据：文档保留地址（203.0.113.0/24、198.51.100.0/24、2001:db8::/32）、虚构服务器名，SSH 目标是只绑定 127.0.0.1 的演示服务器，不涉及任何真实凭据或真实服务器。

All images in `docs/images/{zh,en}/` are pixel-real simulator output of the real app with synthetic demo data (documentation-only IPs, invented names, a loopback-only demo SSH server). No real credentials or servers are involved.

## 组成 · Pieces

| 文件 | 作用 |
| --- | --- |
| `integration_test/screenshots_test.dart` | 脚本化巡览（`integration_test`，仅开发依赖，不进发布包）；需要截图 / 录屏时通过本机回环 HTTP 通知宿主 |
| `integration_test/demo_ledger.dart` | 全新演示账本：6 台服务器（BandwagonHost、阿里云、RackNerd、Hetzner、DMIT + 1 个自建提供商）、USD / CNY / EUR 付款历史、到期日分散（hk-01 5 天后到期） |
| `test_driver/integration_test.dart` | `flutter drive` 的标准 driver |
| `tool/make_screenshots.py` | 宿主编排：状态栏覆盖、模拟器语言、演示 SSH 服务、`flutter drive`、`simctl io screenshot / recordVideo` |
| `tool/demo_ssh_server.py` | 基于 `test/support/ssh_fixture/server.py` 的演示 SSH/SFTP 服务：仅回环，**从不执行任何命令**，对 `pwd / ls -lah / uptime / df -h / free -h` 返回固定的合成文本；SFTP 是夹具自带的 chroot 子系统，截图脚本每次使用新建的临时目录，待自身夹具退出后删除。独立运行时须将 `--sftp-root` 指向空的临时目录，因为种子文件会覆盖同名文件。登录：`demo` / `demo-password` |
| `tool/finish_images.py` | 后处理：PNG 缩到 440 px 宽并优化、GIF（360 px 宽、12 fps、≤ 4 MB）、`hero.png`（1600×900） |

## 重新生成 · Regenerate

前提：Flutter 3.47.6、已启动的 iOS 模拟器、带 `asyncssh` 的 Python（见 `test/support/ssh_fixture/README.md`）。巡览从宿主回环 HTTP 服务读取仓库内的 `catalog/` 和 Logo，并在独立演示目录缓存；不依赖远程目录或个人数据。

```sh
export PATH=/path/to/flutter/3.47.6/bin:$PATH
export VPS_SSH_FIXTURE_PYTHON=/path/to/venv/bin/python   # 装有 asyncssh
UDID=<模拟器 UDID>

# 1. 录制（每种语言约 4 分钟；会把模拟器切到该语言并重启一次）
python3 tool/make_screenshots.py --udid $UDID --lang zh --lang en --restore-zh

# 2. 应用图标（hero.png 用）
flutter test tool/app_icon_test.dart                      # -> build/app_icon/rounded.png

# 3. 后处理到 docs/images/
uv run --with pillow --with imageio-ffmpeg python tool/finish_images.py
```

- 单独重拍主要页面、到期视图及首页筛选 / 指标：`--only servers,agenda,detail,costs,tools,settings,servers-filter`（其他巡览名见 `screenshots_test.dart` 的 `tour(...)`）；`--theme dark` 改初始主题。无效或所需模式未启用的巡览名会报错；未重拍的旧图仍在原目录，不是本次结果。浅色与深色使用相同原始路径，重拍前先保存需要保留的文件。
- 资料不全及缺汇率状态：单独运行 `--only costs-incomplete --incomplete`；演示台账新增一条费用未知记录并移除 EUR 汇率，截图取自实际计算和下钻页面。首页仅有部分已知金额时，运行 `--only servers-partial --partial`；该模式保留汇率并显示真实小计与「已知部分」提示。
- 原始截图 / 视频在 `build/shots/<lang>/raw/`（已被 git 忽略）。
- `terminal.gif` 含首次连接的主机公钥确认，所以它必须在其他信任该演示主机的步骤之前录制；会改动账本的 `add-server` / `renew` 排在最后——不要调整这个顺序。
- 巡览会把所见都当作真实 UI 操作（点击、逐字输入）；只有系统通知权限用一个“已允许”的空实现代替，避免系统弹窗遮挡画面（提醒页内容仍由账本计算）。
- 模拟器的键盘首次引导提示可用 `xcrun simctl spawn $UDID defaults write com.apple.keyboard.preferences DidShowContinuousPathIntroduction -bool true` 关闭。

组件布局另有按需审计（不是模拟器截图）：`VPS_AUDIT_DIR=/tmp/vps-layout VPS_I18N_FONT='/Library/Fonts/Arial Unicode.ttf' flutter test test/layout_audit_test.dart`。五个主页面和 IPv6 详情覆盖中 / 英、浅 / 深色、320 / 390 / 430 / 440 pt 与 1× / 2× 字体；320 pt / 2× 另记录真实四标签栏、SFTP，390 pt / 1× 与 320 pt / 2× 记录筛选、指标跳转及首页部分金额提示，并以合成大数量验证常用分类。图标与等宽地址分别加载真实图标字体及仓库内等宽字体。PNG 与 `truncated.txt` 输出到指定目录；未设置 `VPS_AUDIT_DIR` 时只执行固定断言，不生成审计图。

## 交付规格 · Output

`hero.png` 1600×900；其余 PNG 440 px 宽；GIF 360 px 宽、≤ 4 MB。`docs/images` 总量 ≤ 25 MB。文件名见各语言目录（zh / en 同名）。
