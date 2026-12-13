# 0.9.0 · G 界面与功能承接索引

本表将设计审查中的 **87 条映射**逐项关联到目标入口、现有代码及相关回归；跨报告的重叠项分别列出，不代表新增了 87 个功能。代码路径相对 `lib/`，测试路径相对 `test/`。本表是承接索引，**不是每项改造或每种设备、异常和数据状态已验证的证明**；实际验证范围与结果见 [STATUS](STATUS.md)。0.9.0 尚未发布；本地集成、独立验证及主会话代码/实图验收已完成，验证边界与未解决事项仍以 STATUS 记录为准。

## 服务器与提供商

| 审查 ID | 真实入口 / 行为 | 实现与相关测试 |
| --- | --- | --- |
| S01, S07 | 首页添加、空台账/示例确认、无结果和失败状态 | `servers/server_list.dart`, `servers/server_add.dart`; `widget_test.dart`, `server_list_ui_test.dart` |
| S02 | 搜索名称、地址/IPv6、提供商及其他字段，与筛选交集 | `servers/ledger_controller.dart`, `servers/server_list_state.dart`; `ipv6_search_test.dart`, `server_address_ui_test.dart` |
| S03, S04, S05 | 全部/常用/到期、分组/状态草稿、四种排序和两种不同清除语义 | `servers/server_list.dart`, `servers/server_list_state.dart`; `server_list_ui_test.dart`, `server_category_accessibility_test.dart`, `segmented_accessibility_test.dart`, `ledger_test.dart` |
| S06 | 统计分别打开过期、未来 `[0,30)` 筛选和费用 tab；部分月费用注明已知部分 | `servers/server_list.dart`, `home_shell.dart`; `server_list_ui_test.dart`, `server_monthly_metric_test.dart`, `server_overdue_metric_test.dart`, `ui_components_test.dart`, `layout_audit_test.dart`（点击、边界、双语朗读语义与按需图像审计） |
| S08, S09, S10 | 目录复制地址或建副本、到期直接记账、长按菜单、归档及限时撤销 | `servers/server_row.dart`, `servers/server_duplicate.dart`, `servers/server_archive.dart`; `server_duplicate_test.dart`, `server_list_ui_test.dart` |
| S11 | 设置 → 分组管理，点按改名、长按拖动排序；删除分组不删除服务器 | `settings/settings_page.dart`, `servers/server_management_pages.dart`; `tools_settings_navigation_test.dart`, `widget_test.dart`, `ledger_test.dart` |
| S12, S13, S14 | 新建/编辑基本资料、硬件地址、计费与账期保护 | `servers/server_form.dart`, `servers/server_resource_fields.dart`; `server_resource_fields_test.dart`, `billing_due_auto_test.dart`, `finance_store_test.dart` |
| S15, S16 | 详情身份/完整资料、备注、原币账期和估值 | `servers/server_detail.dart`, `servers/hardware_information_card.dart`; `server_address_ui_test.dart`, `server_basic_info_layout_test.dart`, `server_connection_layout_test.dart`, `hardware_information_card_test.dart`, `hardware_edit_refresh_test.dart`, `finance_widget_test.dart`, `layout_audit_test.dart` |
| S17, S18 | 详情付款＋/记录/计算器、提醒、SSH/SFTP、配置与其他连接操作 | `servers/server_detail.dart`, `settings/reminder_page.dart`; `server_duplicate_test.dart`, `finance_calculator_entry_test.dart`, `sftp_entry_test.dart`, `reminder_widget_test.dart` |
| P01, P02, P03 | 首页更多/设置 → 提供商，在用及目录、搜索和管理 | `servers/server_list.dart`, `settings/settings_page.dart`, `providers/provider_lists.dart`, `providers/provider_pages.dart`; `server_list_ui_test.dart`, `tools_settings_navigation_test.dart`, `provider_ui_test.dart`, `provider_directory_ui_test.dart` |
| P04, P05, P06 | 提供商详情与服务器回路、表单选择草稿、目录检查及自动更新 | `providers/provider_pages.dart`, `providers/provider_pickers.dart`, `providers/directory_widgets.dart`; `provider_ui_test.dart`, `provider_directory_ui_test.dart` |

## 费用、付款与试算

| 审查 ID | 真实入口 / 行为 | 实现与相关测试 |
| --- | --- | --- |
| F01, F02 | 费用范围/显示币种与三指标下钻 | `finance/finance_page.dart`, `finance/finance_detail_pages.dart`; `provider_finance_scope_test.dart`, `finance_widget_test.dart` |
| F03, F04, F05 | 金额附近覆盖与不完整/缺汇率警告、指标及 30 天明细 | `finance/finance_page.dart`, `finance/finance_widgets.dart`, `finance/finance_detail_pages.dart`; `finance_widget_test.dart`, `finance_summary_theme_test.dart`, `finance_approx_rule_test.dart`, `finance_math_test.dart` |
| F06, F07 | 提供商/分组分布、六个月预测与月份明细 | `finance/finance_page.dart`, `finance/finance_cards.dart`; `finance_widget_test.dart`, `finance_summary_theme_test.dart`, `finance_snapshot_test.dart` |
| F08, F09, F10 | 近 30 天实付、手动汇率与计算规则 | `finance/finance_page.dart`, `finance/fx_page.dart`, `finance/payment_pages.dart`; `finance_widget_test.dart`, `finance_approx_rule_test.dart`, `finance_math_test.dart` |
| B01, B02, B03 | 服务器登记续费、日期滚轮与草稿退出、付款列表范围/筛选与记录详情 | `finance/payment_pages.dart`, `finance/payment_detail_page.dart`, `servers/server_picker.dart`; `finance_widget_test.dart`, `finance_store_test.dart`, `app_date_sheet_test.dart`, `payment_list_ux_test.dart`, `server_picker_test.dart` |
| B04, B05, B06 | 付款编辑、删除/可选账期回滚与孤立尾期修复 | `finance/payment_detail_page.dart`, `finance/payment_pages.dart`; `finance_widget_test.dart`, `finance_store_test.dart` |
| B07 | 历史独立账户账单可查看/编辑/删除；不新增未经确认的创建入口 | `finance/payment_pages.dart`, `finance/payment_detail_page.dart`; `finance_widget_test.dart`, `finance_store_test.dart` |
| C01, C02, C03 | 工具/费用/详情 → 独立或引用试算、结果/返回/复制 | `finance/calculator_page.dart`, `finance/calculation_result_page.dart`; `finance_calculator_entry_test.dart`, `finance_widget_test.dart` |
| C04, C05 | 可选报价、溢折价、手续费及双方结算 | `finance/calculation_result_page.dart`, `finance/finance_math.dart`; `finance_widget_test.dart`, `finance_math_test.dart` |
| C06 | 估值 PNG 预览和分享/保存白名单，不包含报价结算或身份资料 | `finance/calculation_share.dart`, `finance/png_share.dart`; `png_share_test.dart`, `mobile_share_widget_test.dart`, `finance_widget_test.dart` |

## 工具、连接与安全

| 审查 ID | 真实入口 / 行为 | 实现与相关测试 |
| --- | --- | --- |
| T01, T02 | 工具页恰好五项；计算器可独立或引用服务器 | `tools_page.dart`, `finance/calculator_page.dart`; `tools_settings_navigation_test.dart`, `finance_calculator_entry_test.dart` |
| T03, T04 | 已存/临时 SSH 目标和服务器 SSH 配置 | `connections/connection_pages.dart`, `security/ssh_configuration_page.dart`; `security_widget_test.dart`, `terminal_widget_test.dart` |
| T05, T06, T07 | 首次主机核验、密钥变化阻断、一次性私钥口令 | `connections/ssh_prompts.dart`, `connections/ssh_service.dart`; `ssh_service_test.dart`, `terminal_widget_test.dart` |
| T08, T09, T10, T11 | 终端输入、草稿与显式发送、片段、终端配色 | `connections/terminal_page.dart`, `connections/snippet_pages.dart`, `connections/terminal_chrome.dart`; `terminal_widget_test.dart`, `snippet_widget_test.dart`, `terminal_scheme_test.dart` |
| T12, T13 | 服务器详情独立 SFTP 与已连接终端复用子通道；没有全局 SFTP | `connections/sftp_connect_page.dart`, `connections/terminal_page.dart`; `sftp_entry_test.dart` |
| T14, T15, T16 | SFTP 浏览/文件操作、大文件与覆盖/递归删除确认 | `connections/sftp_pages.dart`; `sftp_ui_test.dart`, `sftp_loopback_ui_test.dart` |
| T17, T18 | SFTP 传输队列、取消/分享、文本编辑与未保存退出 | `connections/sftp_transfer_widgets.dart`, `connections/sftp_editor_page.dart`; `sftp_ui_test.dart`, `sftp_transfer_queue_test.dart` |
| T19, T20 | 单目标 TCP、直连/已存/临时代理与后台取消 | `connections/tcp_test_page.dart`; `tcp_widget_test.dart`, `proxy_widget_test.dart`, `proxy_connector_test.dart` |
| T21, T22 | 工具/终端/详情 → 电源，影响确认后再核对完整目标 | `connections/power_action.dart`, `connections/terminal_page.dart`; `terminal_widget_test.dart` |
| T23, T24 | SSH/SFTP 后台有限宽限、脱敏错误详情与复制 | `core/background_grace.dart`, `connections/error_details_ui.dart`; `background_grace_test.dart`, `error_details_ui_test.dart` |
| T26, T27 | 凭据列表、密码/私钥管理和导入 | `security/security_pages.dart`, `security/credential_form.dart`; `security_widget_test.dart`, `security_store_test.dart` |
| T28, T29 | 密码设备验证及自动隐藏、完整主机信任管理 | `security/credential_pages.dart`, `security/host_trust_pages.dart`; `security_widget_test.dart`, `security_review_test.dart` |
| T30, T31 | 代理管理及引用保护，连接代理失败闭合 | `security/proxy_pages.dart`, `security/security_controller.dart`, `connections/ssh_service.dart`; `proxy_widget_test.dart`, `proxy_ssh_e2e_test.dart` |

## 设置与横切边界

| 审查 ID | 真实入口 / 行为 | 实现与相关测试 |
| --- | --- | --- |
| T25, T38, T39 | 设置四组入口、语言/外观跟随系统、关于与隐私 | `settings/settings_page.dart`, `settings/about_page.dart`; `tools_settings_navigation_test.dart`, `locale_preference_test.dart`, `about_test.dart`, `privacy_page_test.dart` |
| T32, T33, T34, T35 | 通知权限与覆盖、服务器规则、系统数量/时间窗限制 | `settings/reminder_page.dart`, `settings/reminder_overview.dart`; `tools_settings_navigation_test.dart`, `reminder_widget_test.dart`, `reminder_overview_test.dart`, `reminder_scheduler_test.dart` |
| T36, T37 | 明文备份预览及秘密排除，仅空台账恢复 | `settings/backup_page.dart`, `data/ledger_backup.dart`; `tools_settings_navigation_test.dart`, `backup_page_test.dart`, `ledger_backup_test.dart` |
| X01 | 失败/不可写、已写入但重读失败与防重复提交 | `servers/refresh_failure_notice.dart`, `servers/ledger_controller.dart`, 各表单; `ledger_controller_update_test.dart`, `finance_store_test.dart` |

归档不停止远端计费，付款只是记账，汇率/估值仅供参考；备份不含秘密。主机密钥变化和代理失败仍阻断，片段不自动执行，电源仍为两次确认。数据库 schema v14，备份写 v2、读 v1/v2；真实设备通知、系统分享与认证不因模拟器/夹具结果而自动视为验证通过。
