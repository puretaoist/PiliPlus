# 改动影响面审计清单

> 背景：2026-09-10 的三轮回归（首页空白、body 缺 appkey、历史断记）都源于
> "改了 A 没审计 A 承担的其他职责"。每次修改播放/上报/首页相关代码后，
> 过一遍本清单。

## 核心链路与验证方式

| # | 链路 | 涉及文件 | 验证方式 |
|---|---|---|---|
| 1 | 播放 → mobile 心跳归因 | `http/video.dart` `mobileHeartBeat`、`pl_player/controller.dart` `send()` | **本地脚本** `bilibili/hb_verify.py`（code=0）；真机日志不应出现 `heartbeat.fail`（成功不写日志） |
| 2 | 播放 → 观看进度/历史 | `pl_player/controller.dart` `_writePlaybackProgress`（**web 心跳** `http/video.dart` `heartBeat`）、无 csrf 时退 `http/video.dart` `reportHistory` | 看视频 1 分钟 → 退出 → 历史页**显示刚看的进度**且点进去从该处续播；日志不应出现 `history.app.fail`（-400 刷屏） |
| 3 | 首页 → 推荐加载/刷新 | `pages/rcmd/controller.dart`、`utils/rcmd_app_feed_policy.dart` | 首页首次加载 + 下拉刷新 + 加载更多；诊断日志检查 `idx`/`flush`/`pull`/`open_event`/`login_event` 及 `rcmd.fallback.web` |
| 4 | 4K/app 流探测 | `pages/video/controller.dart` `_probeGrpcStream` | 播放视频，日志无 `grpc.unreachable`（有则回退 web，属预期） |
| 5 | 内容偏好读写 | `http/recommend_label.dart`、`pages/recommend_label/view.dart` | **本地脚本** `bilibili/uinterest_verify.py <access_key>`（只读）+ `--write`（可回滚读写回环，应全绿）；真机：编辑页勾选/取消 → 完成 → 重进页面确认标签变了 |
| 6 | 弹幕渲染 | `scripts/danmaku_throttle.patch` | 开弹幕播放，肉眼确认流畅度 |

## 已知的"一改就坏"陷阱

1. **rcmd `handleListResponse` 里的 `dataList`**：运行时是
   `List<RcmdVideoItemXxx>`（泛型具体化）。对它 `addAll(Iterable<dynamic>)`
   （包括 `response.take(n)` 的返回值和任何 `List<dynamic>`）会触发集合类型
   检查抛异常 → 首页空白/刷新失败。**只能逐元素 add 或逐索引赋值**。
2. **心跳的 `appkey`**：必须同时出现在【签名计算】和【请求体】里。只参与签名
   会被服务端 -400（参数校验先于验签）。
3. **`Request()` 的全局拦截器**（AccountManager）会覆盖 headers、补 web
   referer、重算 sign。任何需要"干净 app 身份"的请求必须用独立 Dio
   （参考 `_heartbeatDio` 模式）。
4. **回退链路的副作用**：改"失败回退"逻辑前，先审计回退路径承担的所有职责
   （例：web 心跳回退曾兼职写历史记录）。
5. **material_ui 依赖升级**：pub get 下载干净副本会丢掉全部 9 个 material
   补丁 → 大量 error。升级后必须对新版本重新打补丁（CI 的 patch.ps1 已处理）。
6. **CI pub 缓存**：缓存会保存"已打补丁"的包。新增的 patch 步骤必须做幂等
   （`git apply --check --reverse` 已应用则跳过），参考 danmaku 段。
7. **uinterest/mng 的三个字段**（2026-09-12 踩过）：`fixed_label`/`unfixed_label`
   是**逗号拼接的标签名字符串**，不是 JSON 数组；`action` 是官方定义的
   1..7（1=取消固定、2=删固定、3=删自选、4=自选升固定、5=加单个、6=恢复默认、
   7=批量加），**没有"1=保存"这种取值**。猜错不会报错：服务端照样返回
   code=0，只是偏好一个字都没变。有单元测试守护
   `test/http/recommend_label_test.dart`。
8. **新建页面必须 `import 'package:material_ui/material_ui.dart'`**（2026-09-12 踩过）：
   本 fork 的 `GetMaterialApp` 来自 `bggRGjQaUbCoE/getx.git`，它 build 的是
   **material_ui 包**的 MaterialApp。若页面 import `package:flutter/material.dart`，
   该页的 `AppBar/BackButton`、`showDialog`、`showModalBottomSheet` 会去查
   flutter 侧的 `MaterialLocalizations`（另一个类）→ 取到 null →
   真机 `Null check operator used on a null value`。
   `flutter analyze` **查不出**这个问题，只能靠真机日志。
   自查：`Select-String -Path lib\**\*.dart -Pattern "^import 'package:flutter/material\.dart';"`
   应无输出（`@docImport` 注释不算）。
9. **别把"主链路"当成"兜底"降级/删掉**（2026-09-12 踩过，代价最大的一次）：
   fork 把上游写观看进度的 `/x/click-interface/web/heartbeat` 降级成
   "手机心跳失败才回退"，另起 `/x/v2/history/report` 顶替；而后者**返回
   `code=0` 却并不落库** → 历史进度停更（真机：实际看到 5:00，历史停在
   00:15，再点进去从 00:15 续播）。改上报链路前先回答三个问题：
   - 这条通道**现在**还在承担哪些职责？（写历史？写进度？归因？）改之前先
     把它的调用点全捞出来（`grep 函数名`），别只看名字
   - 降级/替换后，那些职责由谁接？接的那条**验证过真的落库吗**？
   - **"返回 code=0" ≠ "写进去了"**：能回读校验的接口（历史、内容偏好），
     改完必须回读一次比对，光看 code 会被"静默空转"骗过去
   附带一条：**兜底链会掩盖"主通道根本没被调用"**。保留兜底时，兜底被触发
   必须记一条日志（`DiagLog.log('xxx.fallback', ...)`），否则日志里看起来一切
   正常，实际问题早就存在了。
10. **首页推荐必须区分 App 真实游标与 Web/Desktop 页码**（2026-12-15）：
    - App：`RcmdVideoItemAppModel` 保存响应 `idx`。冷启动 `idx=0` + `initial`；
      下拉刷新取当前列表最新 `idx` + `refresh`；加载更多取当前列表最旧
      `idx` + `loadMore`。
    - 三种触发场景必须成套发送：`flush=0/6/8`、`pull=true/true/false`、
      `open_event=cold/hot/hot`、`login_event` 仅冷启动为 `2/1`。不要只改
      `idx` 而把 `flush` 固定成 8。
    - Web/Desktop 继续走 `freshIdx: page` 的页码路径，不要把 App 游标套过去。
    - 不要加回客户端重排：游标必须来自当前可见列表的真实首尾 `idx`，重排会
      破坏续推顺序；刷新合并旧列表时按 `bvid` 去重。
    - App 加载更多遇到整页重复或过滤后为空时最多补拉 3 次；仍为空或请求
      失败则回退 Web，并记 `rcmd.fallback.web`/`rcmd.fallback.web.fail`，
      不能静默换源。Web/Desktop 的失败回退也不能破坏原有分页。
    - App 与回退 Web 的列表统一为 `List<BaseRcmdVideoItemModel>`，避免不同
      具体化泛型拼接触发 Dart 集合类型检查异常。
11. **「不感兴趣」的 `reason_id` 才是开关，`code=0` 不代表生效**
    （2026-10-21 修 P2 时实测确认）：`/x/feed/dislike` 无论带不带 `reason_id`
    都返回 `code=0`，但效果天差地别 —— 带官方下发的 UP主级理由（`id=4`，
    即 `three_point_v2` 里的「UP主:xxx」）时，后续 **3200 条曝光中该 UP 出现
    0 次**（对照 42 次=1.31%，4/4 个 buvid 方向一致）；**不带理由时抑制率只有
    22%，落在噪声范围内**，等于没投。
    另外三件事一起记住：
    - **不要再给 `feedDislike` 加 accessKey 门槛**。官方自己就是可选的
      （`pegasus/request/f.java`：`if (strA != null) map.put("access_key", strA)`），
      且 `AccountManager.onRequest` 已经会「有就自动附加+签名，没有就只补
      appkey/ts/sign」。业务层再拦一道，会让「账号模式里没给 recommend 指定
      账号」的用户（落到 `AnonymousAccount`，`accessKey` 恒为 null）永远点不了
      不感兴趣 —— 这正是 P2 要修的 bug。
    - **`mid`/`rid`/`tag_id` 只在 `> 0` 时才下发**（官方 `D.b(...)` 就是这么写的）。
      传 `0` 不是"没有"，是"明确告诉了服务端一个不存在的 UP"。
    - **`old_pegasus=1` 必带**：缺了接口照样 `code=0`，但归因会退化。
    参数构造在 `VideoHttp.buildFeedDislikeParams`（纯函数），由
    `test/http/feed_dislike_test.dart` 守护；投放效果的实测脚本在本机
    `bilibili/feed_dislike_final.py`。
12. **本地 pub cache 会残留多个 `canvas_danmaku-*` 目录**（2026-11-10 上游同步时踩到）：
    上游把 ref 从 `275046d8` 升到 `435063d0`，旧目录仍在。`patch.ps1` 原来用
    `Select-Object -Last 1` 挑目录，结果给错误的旧副本打了补丁，随后
    `danmaku_throttle.patch` 报 `patch does not apply`（真依赖那份没打上）。
    现在脚本按 `pubspec.lock` 的 `resolved-ref` 精确匹配。
    **排查口诀**：补丁失败先 `ls ~/.pub-cache/git/canvas_danmaku-*` 看有几个，
    再对照 `pubspec.lock` 的 `resolved-ref` 确认打的是哪一个。
13. **`flutter test` 在 Windows 本机可能因 `nativeapi` 无法运行**（2026-11-10 起）：
    上游 2.2.0 引入 `nativeapi`（`screen_retriever`/`tray_manager`/`window_manager`），
    其 host 端 code assets 构建需要 MSVC（`cl.exe` + Windows SDK）。本机只有
    VS2022 的空壳（无 C++ 工作负载）时，`flutter test` 会在
    `cnativeapi/hook/build.dart` 处报 `No compiler configured on host 'windows_x64'`。
    这不是代码问题；Android/CI 构建不受影响（走 NDK/系统 clang）。
    没有 MSVC 的环境只能以 `flutter analyze` 0 error 为准，test 结论留待 CI。
14. **DoH 只能用于视频/CDN 域名**（2026-12-12 真机踩到）：`DohResolver` 接的是
    全局 `HttpClient.connectionFactory`，一旦对所有域名生效，B 站 HTTPDNS 会把
    `app.bilibili.com`、`api.github.com` 等控制面域名也解析到自己的节点
    （实测 `api.github.com` 只返回 1 个海外 IP），表现为首页推荐、动态 `DynRed`、
    更新检查同时 `badResponse`/`connectionError`，看起来像"整个 App 连不上网"。
    现在 `resolve()` 只处理 `_mediaSuffixes` 里的媒体域名，其余直接走系统 DNS；
    新增域名前先确认它只承载视频/CDN，别把 API 域名加进去。
    更彻底的做法是别把 `connectionFactory` 挂到共享的 `Request.dio`：现在只有
    下载客户端和 CDN 测速启用 DoH，接口连接完全不受它影响。排查"开 DoH 就
    连不上服务器"时，先确认 `init.dart` 没有把 `DohResolver.connect` 装回
    全局客户端。
15. **App/HD 推荐池切换已撤销**（2026-12-21）：fork 不再提供该开关，
    推荐流沿用上游身份。`BiliAppProfile` 目前仅保留给播放历史上报使用，
    不要重新接回首页推荐。

## 上报参数的权威来源（勿凭记忆修改）

- mobile 心跳：官方 APK 8.62 `tv.danmaku.biliplayerimpl.report.heartbeat.HeartbeatParams`
  （33 字段），反编译产物在 `bilibili/decompiled_rest/`
- 播放历史：`/x/v2/history/report`，官方实现是
  `kntr.common.inline.history.PlayerHistoryCloudSyncHelper`（反编译产物在
  `bilibili/decompiled_small/`）：`type/sub_type/cid/aid/sid/epid/progress/duration/
  scene=front/start_ts/device_ts/source`；`source` 取值见 `PlayerBizSourceType`
  （播放器主链路是 `player-old`）
- 内容偏好：`/x/v2/feed/uinterest/mng` 的 action 语义见
  `com.bilibili.pegasus.recommendlabel.l0#c`（反编译产物在 `decompiled_small/`）
- 签名：`md5(sorted(biliUrlEncode(k=v)) + appsec)`，**有单元测试守护**
  `test/utils/bili_report_sign_test.dart`（含官方验签期望值）

## 诊断日志约定（排查真机问题时全靠它）

- **只记出问题的事**：正常播放/正常读写不写日志，日志里出现的每一行都应该
  指示"有东西不对"。加日志前先问：这行在一切正常时会不会出现？会就别加
- **显式诊断开关例外**：用户主动开启的测试模式（如「BBSPACE 推荐参数（测试）」，
  `rcmd.diag.*`；或普通/BBSPACE 共用「推荐请求日志（诊断）」）可以记录脱敏后的
  请求参数与响应摘要，便于 A/B 对比线上行为；必须用 `DiagLog.log` 节流，且不得
  记录 `access_key`、`sign` 等凭据
- 统一走 `lib/utils/diag_log.dart`（`DiagLog.log` 节流 / `DiagLog.once` 只记一次），
  **不要**直接写 `Utils.reportError('[DIAG] ...')`：同一个失败每次重试都写一行，
  会刷爆日志（2026-09-11 实测一次运行 514 行、700KB）
- key 用 `模块.事件`：`heartbeat.fail`、`history.*`、`rcmd.error`、`grpc.*`、
  `uinterest.*`、`power.hz.*`、`update.*`、`log.export.err`
- 失败日志要带**可定位的上下文**（aid/cid/type/qn/HTTP 状态/响应体），
  参数类错误（-400）没有参数快照就没法查；凭据（access_key/sign）先剔除

## 提交前检查（修改上述文件时）

- [ ] `flutter analyze` 0 error 0 warning
- [ ] `flutter test` 全绿
- [ ] 若改了心跳/历史参数：跑 `bilibili/hb_verify.py`（应 code=0）
- [ ] 若改了内容偏好读写：跑 `bilibili/uinterest_verify.py <access_key> --write`
- [ ] **若改了播放上报链路：真机看 1 分钟视频 → 退出 → 历史页确认进度在动**
      （这条 CI 永远发现不了，历史上就是这么漏掉的）
- [ ] 若改了回退/失败路径：核对回退路径承担的职责是否都有替代（陷阱 9）
- [ ] 若改动了某条通道的调用频率/优先级：把它的调用点全捞一遍，确认没人靠它兼职
- [ ] 若新增/修改了链路：只补**异常/降级路径**的 `DiagLog`，正常路径不写
- [ ] 若改了 UI 可见行为：CHANGELOG.md 补一行
