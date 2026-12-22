# 变更日志

本文件记录本 fork（puretaoist/PiliPlus）相对上游 bggRGjQaUbCoE/PiliPlus 的改动。

## 2026-12-15 清理推荐实验开关（fork-2.2.1.9）

- 删除设置页的「BBSPACE 推荐参数（测试）」和「推荐请求日志（诊断）」开关，
  同时移除 BBSPACE 参数分支、设备型号查询以及 `rcmd.diag.req/res/fail`
  正常请求日志。
- App 推荐统一使用当前 PiliPlus 参数；仅保留重试、回退和失败等异常诊断日志。
- 验证：`rcmd_app_feed_test`、`flutter analyze --no-pub --no-fatal-infos`
  0 error / 0 warning。

## 2026-12-15 首页推荐真实游标、合并去重与回退

- App 推荐条目保存服务端返回的 `idx`。请求按触发场景成套发送：
  冷启动 `idx=0` / `flush=0` / `pull=true` / `open_event=cold`；
  下拉刷新使用当前列表最新 `idx` / `flush=6` / `pull=true` / `open_event=hot`；
  加载更多使用当前列表最旧 `idx` / `flush=8` / `pull=false` / `open_event=hot`。
  `login_event` 只在冷启动区分已登录/未登录。继续使用当前登录身份，不切换
  App/HD profile。
- 刷新合并旧列表按 `bvid` 去重；App 加载更多遇到整页重复或过滤后为空时
  最多补拉 3 次，仍为空或失败则回退 Web 并记录 `rcmd.fallback.web` /
  `rcmd.fallback.web.fail` 诊断。Web/Desktop 页码推荐路径保持原有行为。
- 推荐诊断日志改为记录过滤后条目的首尾 `idx`，并附带 `trigger` 与原始
  首尾 `idx`，避免广告/特殊卡导致 `firstIdx=null`、`lastIdx=-9` 的误判。
- 验证：`test/utils/rcmd_app_feed_test.dart` 通过（游标、去重、刷新合并、
  三种触发参数）；`flutter analyze --no-pub --no-fatal-infos` 0 error /
  0 warning。真机推荐与 Web 回退仍待发布后观察。

## 2026-12-15 推荐请求诊断日志

- 推荐设置新增默认关闭的「推荐请求日志（诊断）」：开启后 App 推荐会按
  `mode=piliplus|bbspace` 记录完整请求参数、返回与过滤条数、首尾 `idx` 和
  首条 `bvid`，便于对比 BBSPACE 测试参数是否产生差异；日志经 `DiagLog` 节流，
  且不记录 `access_key`、`sign` 等凭据。

## 2026-12-15 评论、缓存、直播与播放可靠性

- 移除旧「大肥鱼」AI 评论识别与屏蔽：删除本地评分、徽标、**标记/屏蔽疑似
  AI 评论**开关及灵敏度设置；旧存储键不再读取。
- 评论页新增本地规则屏蔽：作者 mid、昵称包含/精确匹配、关键词、@ 模式、
  纯表情评论。置顶主楼保留；被屏蔽的预览回复同步扣减数量；整页都命中时保留
  原页，避免分页游标卡死。主评论页与楼中楼单独页面统一生效。
- 评论正文只解码一层 HTML 实体（含数字/十六进制与常用命名实体），不解析
  标签；显示、复制/更多面板与本地规则判断使用同一解码结果。
- SponsorBlock 读取增加 64 条 LRU 缓存、ETag/304 复用、`no-store` 处理、
  节点指数退避和默认备用节点；空结果短缓存，投票/提交等写操作仍只走用户
  选择的服务器。
- 直播增加 CDN 延迟记忆与失败冷却，按真实播放进度记录成功、真实网络错误
  后自动换线，手动选线保持最高优先级；无备用线路时保留原重试逻辑。
- 直播首页推荐、分区和二级列表在 App 接口失败或返回空数据时回退 web 接口；
  直播弹幕改为同批合并写入后一次刷新，停止连接前先 flush。
- 点播新增默认关闭的「智能缓冲」：按实际观看时间、卡顿、暂停和倍速动态
  调整 mpv `cache-secs` 与 `demuxer-hysteresis-secs`；不改现有内存上限、
  码率和解码设置。
- BAS 叠加层只在脚本活跃或即将开始时运行 Ticker；空闲、暂停和缓冲期间停帧，
  播放位置变化后重新判断。
- 验证：`flutter analyze --no-pub --no-fatal-infos` 0 error / 0 warning；
  自适应缓冲、本地评论规则/适配器、HTML 解码、SponsorBlock 策略、直播
  CDN/接口回退/弹幕批处理专项脚本全部通过。真机播放、直播换线和 BAS
  帧率仍需发布后回归。

## 2026-12-15 合并上游 2.2.1 之后 25 个提交（至 d1fdfa186）

- UI 重构（cc14046fe）：卡片、评论、图片查看、底部弹层等组件重写。本 fork
  保留 `PressableScale` 按压动效、推荐归因 `trackId/reportData`、AI 评论徽标，
  以及 BAS 高级弹幕（`BasOverlay` + `reset(cid)` 状态清理）。`PlDanmaku` 适配
  上游新接口：去掉 `size` 与内置透明度动画，尺寸由调用方约束。
- 工具链升级：Flutter 3.50.3 / Dart >=3.14.0 / Java 21；依赖升级
  （`image_cropper 14`、`nativeapi 0.6.3`、`window_manager 0.7.2` 等）；新增
  `piliplus_share`、Windows Impeller 开关、桌面 PiP 修复。
- 音质面板修复与上游 `9ce040daa` 一致：`codecs == null` 不显示副标题，不再灰屏。
- 上游把空降抽象方法 `seekTo` 改名为 `onSeek`，
  `lib/pages/sponsor_block/block_mixin.dart` 的撤销逻辑同步改名。
- 同步上游新增/删除的 patch 文件；`patch.ps1` 中 `canvas_danmaku` 按
  `pubspec.lock` resolved-ref 精确匹配的逻辑保持不变。
- 验证：`flutter analyze --no-pub --no-fatal-infos` 0 error / 0 warning（77 info）；
  11 个 `tool/verify_*.dart` 全部通过；真机与 release 构建未验证。

## 2026-12-14 修复「选择音质」面板灰屏

- `lib/pages/video/widgets/header_control.dart` 的音质列表对 `AudioItem.codecs`
  取了非空断言。App 身份下部分音质（如杜比）不返回 `codecs`，release 构建里
  这个异常会被渲染成灰色 ErrorWidget，看起来就是「一片灰、看不到选项」。
  改为 `codecs == null` 时不显示副标题（与上游 9ce040daa 一致）。

## 2026-12-13 DoH 失败快速回退系统 DNS

- DoH 解析改为并发：B 站 HTTPDNS 与 Cloudflare 同时查询，取先返回的非空
  结果，整体预算 3 秒；全部失败立即返回空并回退系统 DNS。失败结果缓存
  30 秒起步，连续失败按 2 倍退避、上限 1 小时，期间新连接不再重复等 DoH，
  坏网络下不会每隔 30 秒再卡 3 秒。
- 修正连接超时无效的问题：`Socket.startConnect` 返回的 Future 只表示
  「开始连接」，真正的 TCP 握手在 `ConnectionTask.socket` 上。旧代码只对
  前者做 2 秒超时，地址不可达时仍会挂到 Windows 默认的约 20 秒，播放表现
  为卡住。现在等待 `task.socket`，超时立即 `cancel()` 并尝试下一个地址。
- DoH 返回的地址全部连接失败时，同样记入 30 秒负缓存，后续连接直接走
  系统 DNS。
- 解析器拆到纯 `dart:io` 的 `lib/utils/network/doh_engine.dart`，不依赖
  Flutter，可由脚本直接跑。`tool/verify_doh_fallback.dart` 覆盖：全部失败、
  解析挂起、成功后缓存、连续失败退避、黑洞地址回退、DoH 地址直连；
  `DOH_LIVE=1` 时额外实测真实媒体域名（本机 109ms 返回节点）。

## 2026-12-13 播放进度 / 下载续传 / 评论过滤 / 直播重连 / 空降撤销

**播放进度**

- 在线与本地播放退出、切集时都写入本地进度。在线进度按 `mid:bvid#cid`
  分账号；本地文件继续使用旧的纯 `cid` 键，下载页的进度显示与删除逻辑
  保持兼容。
- 5 秒保存门槛；95% 且进入片尾 60 秒视为看完，按旧行为写全长，续播时
  归零（推荐重排仍能识别「已看完」）；普通进度夹取到片尾前 1 秒；
  最多 4096 条，按时间淘汰。
- 真实 Hive 落盘验证：`tool/verify_playback_hive.dart` 关闭并重新打开
  box 模拟 App 重启，确认在线/本地进度都能读回。

**历史上报**

- App 通道改用 HD 身份（HD appkey/appsec/build/`android_hd`/statistics）
  签名，与 PiliPlus 登录 access_key 的签发身份一致。此前用手机 4297
  appkey 给 HD token 验签，`/x/v2/history/report` 恒定返回 -400。
- cookie 通道仍优先；App 通道作为无 cookie 账号的兜底。
- 验证：`tool/verify_history_report.dart` 离线校验参数与签名；设置
  `BILI_ACCESS_KEY` 与 `BILI_ALLOW_HISTORY_WRITE=1` 后可做真实写历史回环。

**下载续传**

- 请求失败不再删除 partial 文件；仅在已有字节时发送 `Range`；206 必须
  匹配 `Content-Range` 起点；服务器忽略 Range 返回 200 时从 0 重写；
  416 仅在已下载字节等于 total 时判定完成；结束前校验最终长度。
- 本地 `HttpServer` 实测 206 / 200 / 错误起点 / 416 四种响应，并校验落盘
  字节与参考下载一致。

**评论 AI 屏蔽**

- 移植 bdFun 的「大肥鱼」规则：账号名、品牌词、真实 @、单字「鱼/鲸」、
  全角标点；四档强度、三种楼中楼模式，置顶保留，默认关闭。
- 真实 B 站热门评论 18 条实测策略可运行；其中 2 个昵称含「肥鱼」的真实
  用户会被判定，这与 bdFun 上游规则一致，属于该规则已知的误伤面。

**直播弹幕重连**

- 指数退避 + jitter + 30 秒上限；75 秒无入站判定心跳超时；连接代次隔离
  旧 socket 的回调；重连前刷新 token/host 并重新鉴权；主动 `close()`
  不再重连。
- 本地 WebSocket 服务实测断线重连、旧代次消息丢弃、主动关闭不重连、
  连接失败退避。

**空降撤销**

- 同类片段 2 秒容差合并、任意重叠/嵌套合并；跳转前记录原位置，SnackBar
  提供一次撤销；撤销后本次播放内该片段不再自动空降。
- 22 项策略断言通过；真机全屏播放器里的 SnackBar 可见性与 seek 行为
  仍需回归。

**验证**

- `dart.exe analyze` 0 error / 0 warning；`bas_painter` 等既有 info 保持
  基线。
- 运行时脚本全部 PASS：`download_resume`、`playback_progress`、
  `playback_hive`、`comment_ai_block`、`comment_live`、`live_reconnect`、
  `sponsor_segment`、`rcmd_fatigue`、`feed_identity`。
- 未验证：真机播放上报、真实直播间长连、全屏空降撤销、BAS 重场景帧率。

## 2026-12-13 推荐重排增加疲劳抑制与 MAX_SHIFT

- 「推荐重排」新增疲劳抑制：同一 UP 连续第 2/3 次出现时惩罚递增；同一分区
  在最近 3 条里出现 2 次时加密度惩罚。已看完/看过一部分沿用原惩罚，不重复加。
- 新增 `MAX_SHIFT=3` 位移约束：单条上移、下移都不超过 3 位，避免首页观感突变。
- 保守生效：先按改动前的算法计算；只有结果里真的出现同 UP 连续/分区过密时
  才启用修正，候选顺序必须两项指标都不变差且至少一项改善才采用。
  没有任何疲劳/多样性信号时，输出顺序与改动前逐条一致。
- 排序算法抽到纯 Dart 的 `lib/utils/rcmd_resort_policy.dart`，`RcmdResort`
  接口不变；`dart.exe` 可直接跑 `test/utils/rcmd_fatigue_test.dart` 与
  `tool/verify_rcmd_fatigue.dart`，不依赖 `flutter test`。

## 2026-12-12 DoH 只用于视频域名，补齐重启提示

- 修复开启「DoH 域名解析」后首页推荐、动态 `DynRed`、更新检查一起连不上：
  `DohResolver` 之前对所有域名生效，而 B 站 HTTPDNS 会把任意域名解析到
  自己的节点（实测 `api.github.com` 只返回 1 个海外 IP），移动网络下直接
  `connectionError` 或 `badResponse`。
- 现在 DoH 只解析视频/CDN 域名（`bilivideo.*`、`akamaized.net`、`szbdyd.com`
  等），API、gRPC、GitHub 一律走系统 DNS；单个地址连接超时 2s、总预算 4s，
  失败结果缓存 30s，全部失败回退系统 DNS 并记 `doh.fallback`。
- 进一步把 DoH 从共享 `HttpClient` 上摘掉：`Request.dio` / `http11Dio` 不再
  安装 `connectionFactory`，只有下载客户端和 CDN 测速使用 DoH。即使域名
  判断出错，也不可能再影响首页、动态、gRPC 或更新检查。
- 修正「使用 HD 推荐池」开关在登录态下无效的问题：之前
  `Pref.hdFeed || recommendLoggedIn` 会强制 HD。现在开启走 HD（登录后
  个性化），关闭走手机端推荐参数但继续用 HD appkey 验签，同样保留账号
  个性化；只有未登录时才是纯匿名 App 身份。切换后立即重载首页。
- 首次使用 App 推荐池会先请求 `/x/v2/account/myinfo` 确认 mid；验签失败
  回退 HD 并记 `rcmd.appAuth.fail`，避免 feed/index 静默返回匿名内容。
- DoH 与系统代理开关补 `needReboot`，切换后提示「重启生效」；保存代理
  host/port 也提示重启，与上游需要重启的选项保持一致。
- 验证：`flutter analyze --no-pub --no-fatal-infos` 0 error / 0 warning；
  本地 HTTPDNS 查询确认 `api.github.com` 只返回 1 个海外 IP、
  `upos-*.bilivideo.com` 返回视频节点。真机 DoH 播放待验证。

## 2026-12-12 大日志复制改走文件分享（fork-2.2.4 后）

- 修复设置 → 日志 → 「复制日志」在日志过大时抛
  `TransactionTooLargeException`：真机日志 1,158,216 字节，超过 Android
  Binder 单次事务约 1MB 的上限，剪贴板实际未写入。
- 现在按 UTF-16 估算超过 512KB 时直接改走「导出日志」的系统分享；
  复制抛异常时记录 `log.copy.fail` 并回退到分享，不再先弹「复制成功」。
- 验证：`flutter analyze --no-pub --no-fatal-infos` 0 error / 0 warning。
  大日志在真机上的分享流程待验证。

## 2026-12-12 BAS 锁相时钟、specialDms 与按钮跳转（fork-2.2.4）

**BAS 播放时钟**

- 新增 `lib/utils/bas/bas_clock.dart`，移植 bbspace/Hermes 的
  `PlaybackClock`：20ms 死区、500ms 大相位、2s 吸附、4%/12.5% 追赶，
  暂停冻结，支持倍速和 seek。
- `BasOverlay` 改用该时钟驱动，不再直接用播放器粗粒度位置外推；暂停、
  拖动、2x 倍速下时间连续。同屏脚本先收集全部活动项，再按开始时间排序，
  避免窗口追加顺序导致新脚本被提前截断。

**specialDms 加载**

- 新增 `lib/utils/bas/bas_special_index.dart`：只扫描 protobuf 的
  offset/时间/mode，不下载内容字段；读到 progress/mode 后直接跳到条目末尾，
  减少 Range 请求。
- 新增 `lib/utils/bas/bas_special.dart`：请求
  `/x/v2/dm/web/view?type=1&oid=cid&pid=aid`，解析 `specialDms`，按窗口
  6 秒前瞻、4 并发加载 mode 9；`http://` CDN 地址统一升级为 `https://`；
  单文件上限 48MB、最多 24 个文件/2 万条，内容条目上限 128KB。
- `PlDanmakuController` 在首次 gRPC 弹幕成功后启动索引，播放中按 1 秒
  节流追加窗口结果，按弹幕 id 去重，最多保留 500 条；仅记录失败日志。

**BAS 交互**

- `BasPainter` 缓存每帧屏幕矩阵，新增 `targetAt` 反投影命中 button。
- `BasOverlay` 用 `Listener` 接收指针，移动超过 12px 视为拖动不触发；
  命中 `seek`/`av`/`bangumi` target 后执行跳转。
- `PlPlayerController.consumeBasTap` 让播放器忽略本次单击，避免点 BAS 按钮
  同时切换控制栏；控制栏已显示时不消费，保留原来的收起重播手势。

**验证**

- `flutter analyze --no-pub --no-fatal-infos`：0 error / 0 warning。
- 本地 BAS 样本（16.5MB，50 条）：索引 50 条、protobuf 50 条，
  `mismatches=0`，最大时长 114514000ms。
- 真实网络 `BV1ZxtSzdEPn`（cid 31632460342，aid 115011036974919）：
  `specialDms=1`，文件 16550006 字节，索引 34 条 mode 9，34 条全部解析成功；
  首条 `start=3000ms duration=9065ms elements=270`。
- 纯 Dart 锁相时钟模拟：`maxStep=17.334ms`、暂停冻结、2x seek 1 秒前进
  2000ms。
- 未做真机验证：本机 `flutter test` 受 `nativeapi` / MSVC 限制；BAS 实际
  画面、按钮点击、与普通弹幕共存仍需安装 APK 后确认。

## 2026-12-12 BAS 渲染修复与推荐身份（fork-2.2.3）

**高级弹幕（BAS / mode 9）**

- 现象：播放带 BAS 的视频时，画面被一层几乎不透明的灰色/白色画布盖住，
  动画停在第一帧。
- 根因：`BasOverlay` 把播放器的 `position`（秒）直接当成毫秒，与脚本的
  `startTimeMs/durationMs` 比较。`progress=0`、`duration=114514s` 这类
  全屏背景脚本被判定为“永远激活”，且传给绘制器的时间恒为几毫秒。
- 修复 `lib/utils/bas/bas_overlay.dart`：改用播放器
  `positionInMilliseconds` + `Ticker` 外推，暂停时同步基准、seek 后自动
  重置；同屏最多 4 个脚本，关闭“高级”屏蔽后不再启动时钟。
- 重写 `lib/utils/bas/bas_painter.dart`：
  - 绘制顺序按 `zIndex` 排序，再按 `parent` 建树，父先子后，alpha 沿父链相乘；
  - 变换按 `translate → rotateX/Y/Z → scale → anchor` 组合，并按 Kotlin
    `BasScenePainter` 的透视公式投影；
  - `path` 支持 `viewBox` 缩放/居中/裁剪、容器百分比 `width/height`、
    填充色/透明度、`borderWidth/borderColor/borderAlpha`；
  - SVG path 补齐 `M/L/H/V/C/S/Q/T/A/Z` 大小写、隐式重复命令、`S/T` 反射
    控制点和完整圆弧 `A`；
  - 文本支持 `bold/fontFamily/strokeWidth/strokeColor/textShadow`，按内容、
    字号和量化透明度缓存排版；
  - button 支持圆角、填充和文字偏移。
- `lib/pages/danmaku/view.dart`：`BasOverlay` 跟随弹幕设置里的“高级”屏蔽项。

**首页推荐身份**

- 登录态 access_key 绑定 HD appkey（`114c...`），用手机 App appkey
  （`4297...`）签名会被服务端当成未登录，首页只剩通用推荐。
- `RcmdController` 在登录状态固定使用 HD 身份，App 身份仅对未登录请求生效；
  设置页文案同步说明。`login_event` 改用推荐账号的登录态判断。
- README 顶部补充 fork 修改摘要。

**验证**

- `flutter analyze --no-pub --no-fatal-infos`：0 error / 0 warning。
- 真实 BAS 样本 `BV1p34y1h7f5`（cid 715909919，50 条 mode 9）纯 Dart 冒烟：
  50 条全部解析成功；`back1` 的 `duration=114514000ms`；帧脚本 105 个元素
  在 `t=10000ms` 全部激活、`t=13000ms` 全部结束，不再永久常驻。
- 未做真机验证：本机 `flutter test` 仍受 `nativeapi` / MSVC 限制，BAS 实际
  画面、暂停/拖动和普通弹幕共存需安装 APK 后确认。

## 2026-12-12 功能批次（fork-2.2.2）

参考 bbspace / bdFun / BiliPai 的实现，补齐一批不影响既有上报链路的独立功能。

**网络与播放**

- 新增 `lib/utils/network/cdn_route.dart`：识别并降权 PCDN、裸 IP、
  `os=mcdn`、非 443 端口和风险域名；只降权不删除，全部线路都不可用时仍可播放。
- 新增 `lib/utils/network/auto_cdn_selector.dart`：用固定样本做 Range 测速，
  4 路并行、每线路两轮取较慢值，1 小时缓存并持久化；默认关闭，设置页可开启。
- 新增 `lib/utils/network/doh_resolver.dart`：B 站 HTTPDNS 优先、Cloudflare DoH
  兜底，失败回落系统 DNS；仅 HTTP/1.1 下接管连接，默认关闭。
- 推荐流新增干净 app 身份 `lib/utils/network/bili_app_profile.dart`，
  「使用 HD 推荐池」可在设置页切换，默认开启。
- `feedDislike` 增加 `action_id`，页面生命周期内稳定，刷新时换新。
- 新增签名失效重试：仅 `GET`、仅 `app.bilibili.com`，401/403 或业务
  `403/-403/-401` 时清空签名参数重试一次，带防循环标记。
- 推荐流 `flush` 改为明确语义：首次 0、下拉 6、加载更多 8、兴趣选择 3。
- 新增首页兴趣选择弹层，支持性别、年龄、一级/二级兴趣，提交后刷新推荐。

**弹幕**

- 新增 `lib/utils/bas/`：BAS（mode 9）词法、语法、时间轴、绘制和覆盖层。
  支持 text/button/path、模板、并行/串行动画、CSS 缓动、颜色和透明度插值。
  mode 9 不再落入普通滚动弹幕；解析失败的脚本直接忽略。
- 文本测量带 LRU 缓存；单页最多保留 200 个脚本，同屏最多叠加 4 个脚本。

**冷启动与评论**

- 新增 `lib/utils/cold_start.dart`：手写最小 protobuf 编解码，调用
  `bilibili.app.coldstart.v1.ColdStart/GetColdStartDeferredData` 获取 IP 归属，
  24 小时缓存；仅做区域缓存，不参与风控或上报。
- 新增 `lib/utils/ai_comment_detector.dart`：按昵称、签名、等级、认证、大会员
  和文本规则本地打分，评论区显示 `AI` / `AI?` 标记，只提示不拦截；默认关闭。

**已确认**

- 响度均衡已具备 `dynaudnorm` / `loudnorm` 预设，并有超 100% 音量的
  `alimiter` 防削波；本次未改动。

**未做**

- 本地个人档案与导出：按用户要求不做。
- 独立听视频页：按用户要求不做。
- 插件/策略接口、设备票据 Ticket：按用户要求不做。

**验证**

- `flutter analyze --no-pub --no-fatal-infos`：0 error / 0 warning / 46 info。
- BAS 解析器与时间轴用最小 Dart package config 跑通：模板、串行动画、
  `ease-in-out`、百分比坐标、透明度插值均符合预期。
- AI 评论规则纯 Dart 冒烟通过：高置信样本判为 fish，普通短评 0 分。
- 未做真机验证：本机 `flutter test` 仍受 `nativeapi` / MSVC 限制；BAS 实际
  渲染、自动测速、DoH、ColdStart 需安装 APK 后确认。

## 2026-12-06 UI 动效试点（fork-2.2.1.1）

参照 Telegram Android 的手感动效做的最小范围试点，只动「按下反馈」和「页面转场」，
不改布局、配色和字号。

**改动**

- 新增 `lib/common/widgets/pressable_scale.dart`：按下时缩到 0.96（90ms），
  松手 260ms 回弹（`Curves.easeOutBack`）；指针移动超过 12px 判定为滑动并取消
  按压。用 `Listener` 实现，不吞手势，不影响 `InkWell` 点击和长按。
  参数参考 Telegram `ScaleStateListAnimator`（按下 0.9/80ms、松手 350ms 过冲），
  这里按下幅度和时长都收小，避免列表里显得晃。
- `VideoCardV`（首页/推荐网格）和 `VideoCardH`（历史、搜索、热门、排行榜、
  相关视频等横排列表）套上 `PressableScale`。
- `Style` 增加动效 token：`durationFast` 90ms、`durationBase` 260ms、
  `curveStandard`（easeOutCubic）、`curveEmphasized`（easeOutBack）、`cardRadius`。
- 页面转场默认值 `Transition.native`（Android 原生 Zoom）→ `Transition.sharedAxis`
  （300ms 水平淡入 + 位移）。改动点在 `lib/utils/storage_pref.dart` 的
  `Pref.pageTransition`；`lib/utils/theme_utils.dart` 的 `PageTransitionsTheme`
  对 GetX 路由无效，不要改那里。

**为什么不用 Hero / 自定义转场**

GetX 的 `Transition.native` 分支在 git 依赖里硬编码了 `ZoomPageTransitionsBuilder`，
改主题无效；`Transition.sharedAxis` 是 GetX 自带、全局生效的入口，零依赖改动。

**验证**

- `flutter analyze --no-pub --no-fatal-infos`：0 error / 0 warning / 40 info（基线）。
- 未做真机验证：本机 `flutter test` 受 `nativeapi` / MSVC 限制跑不了，CI 也没有 test。
  按压反馈和转场效果需装 APK 实际滑动确认。

**回滚**

`git revert` 本次提交即可；三处改动互相独立，也可以只回滚转场默认值。

## 2026-11-24 上游同步 2.2.0.2 → 2.2.1（16 个提交）

合并上游 2.2.1。fork 侧的播放上报、首页重排、不感兴趣、内容偏好和诊断日志
改动均保留。

**冲突处理**

- `lib/pages/video/controller.dart`：上游删除了 `utils/extension/context_ext.dart`，
  移除对应 import，保留 fork 的 `diag_log.dart`。相关响应式写法改用上游新增的
  SDK 补丁提供的 `MediaQuery.shortestSideOf` / `MediaQuery.isPortraitOf`。

**适配**

- 上游新增文件 `lib/plugin/linux_webview.dart` 和
  `lib/pages/video/reply/widgets/reply_threaded_indent_box.dart` 原使用
  `package:flutter/material.dart`，已按本 fork 规则改为
  `package:material_ui/material_ui.dart`。
- 新增 `lib/scripts/media_query.patch`，并加入 `patch.ps1` 的 Android
  SDK 补丁列表。换 Flutter 版本或重装依赖后必须重新执行完整补丁链。

**依赖**

- `material_ui` 1.10.0 → **1.11.0**，9 个 material_ui 补丁已适配并验证。
- `image_cropper` 12.x → **13.0.0**。
- `audio_service_mpris` 改为 git `piliplus` 分支（`9a60ad5`）。
- Flutter 版本保持 **3.47.9**。

**验证**

- 在干净的临时 SDK 副本执行 `patch.ps1 android`：26 组 SDK 补丁（含
  `media_query.patch`）全部应用，material_ui 9 个补丁全部应用；丹幕补丁按
  `pubspec.lock` 的 `resolved-ref` 精确命中。
- `flutter analyze --no-pub --no-fatal-infos`：**0 error / 0 warning / 40 info**。
- `flutter pub get` 依赖解析成功，但本机因 Windows 开发者模式未开启，停在插件
  symlink 步骤；`flutter test` 仍受 `nativeapi` / MSVC 限制，未在本机运行。
- 播放上报链路尚未在真机验证。合并后仍需按回归清单播放 1 分钟视频、退出并回看
  历史页确认进度推进。

## 2026-11-10 上游同步 2.1.6.2 → 2.2.0.2（141 个提交）

合并上游 2.2.0 / 2.2.0.1 / 2.2.0.2，fork 侧 80 个提交全部保留。

**5 处冲突按「谁更合适用谁」处理**

- `.gitignore`：采用上游 `test*` + `!/test/` 豁免写法，保留 fork 的历史教训注释与
  `.flutter_tool_state`。
- `episode_panel/view.dart`：**采用上游**。上游把这页重写成 `_tabIndex()` 函数 +
  `_syncEpisodes` 动态取数，不再按列表长度持有控制器；fork 原先的「长度变化重建
  控制器 + 下标 clamp」在结构上已不需要（硬合并会破坏上游新逻辑）。
- `rcmd/controller.dart`：**综合**。上游的三路来源 switch（app/desktop/web）保留，
  app 分支注入 fork 的游标（`_cursor()` + `_idxNewest/_idxOldest` 冻结），
  desktop 用上游的 `ps=30`。
- `recommend_settings.dart`：合并双方 import（重排开关 + Storage）。
- `video/controller.dart`：**综合**。采用上游 `findTargetVideo` 元组重构，
  fork 的推荐归因 `reportContext` 插在其后，画质取元组的 `targetQuality`。

**适配上游重构的 API**

- `LoginHttp.buvid` / `LoginUtils.buvid` 已从上游移除 → 改用 `AnonymousAccount().buvid`
  （`player_unite.dart`、`recommend_label.dart`、`video.dart`）。
- 画质模型改为 `part of 'base_quality.dart'` → 只能 import `base_quality.dart`。

**依赖与补丁**

- Flutter 3.47.7 → **3.47.9**（pubspec 约束）。
- `canvas_danmaku` ref `275046d8` → `435063d0`，`danmaku_throttle.patch` 已按新版本
  重新生成（逻辑不变，仅行号）。**注意**：本地 pub cache 会同时残留多个 ref 目录，
  `patch.ps1` 已改为按 `pubspec.lock` 的 `resolved-ref` 精确匹配，不再用
  `Select-Object -Last 1`（那会在多版本缓存时给错误副本打补丁）。
- 新增依赖 `nativeapi`（screen_retriever/tray_manager/window_manager）→ host 端
  code assets 需要 MSVC 才能 `flutter test`；Android 构建走 NDK，不受影响。

**验证**

- `flutter analyze`：0 error（仅 info 级 lint）。
- `flutter test`：本机因缺 MSVC（nativeapi host 构建）无法运行，未在本机取得全绿结论。

## 2026-10-21 修复：「不感兴趣」未登录/未指定推荐账号时点不了

**现象**：首页卡片「我不想看」点任何理由都提示「请退出账号后重新登录」，
即使已经登录。原因是 `lib/http/video.dart` 里有一道硬门槛：

```dart
if (Accounts.get(AccountType.recommend).accessKey.isNullOrEmpty) {
  return const Error('请退出账号后重新登录');
}
```

`AccountType.recommend` 只有在「账号模式」里显式指定过推荐账号才有值，
否则落到 `AnonymousAccount`（`accessKey` 恒为 `null`）→ 永远提交不了。
这道门槛来自上游 `8daf603fd`，不是本 fork 引入的。

**为什么可以放心去掉**：
1. 官方 App 自己就是可选的 —— `pegasus/request/f.java` 里
   `if (strA != null) map.put("access_key", strA);`，缺失照样发请求；
2. `AccountManager.onRequest` 已经统一处理：**有 accessKey 就附加并签名，
   没有就只补 `appkey`/`ts`/`sign`**，业务层再拦一道纯属重复；
3. 实测匿名（无 `access_key`）+ 完整参数集返回 `code=0`；
4. 签名与否都验证过：不签名/签名、有无 `access_key`、假 `access_key`
   四种组合全部 `code=0`，所以去掉门槛不会引入 -400。

**同时修掉的两个隐患**（都会导致「提交成功但反馈没用」）：

- **`old_pegasus=1` 之前没带**。官方 `pegasus/api/D.java` 的 `b(...)` 必带此项，
  缺失时接口仍返回 `code=0`，但归因会退化。
- **`mid`/`rid`/`tag_id` 之前无条件下发**（`rid` 传的还是 `item.aid`，官方取
  `args.rid`）。官方写法是**仅当 `> 0` 才带** —— 传 `0` 等于明确告诉服务端
  「这个 UP 不存在」，比不传更糟。

**关键发现：`reason_id` 才是反馈是否生效的开关**

这一点做了严格的对照实验（同 buvid、同页面、随机对半分 UP，投一半留一半，
各 4 个 buvid × 40 页）：

| 投喂内容 | 投喂组命中 | 对照组命中 | 结论 |
|---|---|---|---|
| `reason_id=4`（UP主级） | **0 / 3200 (0.00%)** | 42 / 3200 (1.31%) | 完全抑制，4/4 buvid 一致 |
| 不带 `reason_id` | 31 / 2720 (1.14%) | 40 / 2720 (1.47%) | 22%，噪声范围，等于没投 |

也就是说：**服务端对「不说话的不感兴趣」只是收下不办**。这正好是
`docs/regression-checklist.md` 里「`code=0` ≠ 写入成功」那条陷阱的又一个实例。
UI 侧本来就会传 `reason_id`（取自 `three_point_v2`），所以这条不需要改代码，
但记了诊断：万一调用方漏传，会写一条 `dislike.noReason`，**不阻断请求**。

**改动**：抽出纯函数 `VideoHttp.buildFeedDislikeParams(...)`（便于单测断言参数），
`feedDislike` / `feedDislikeCancel` 共用；删除两处 accessKey 门槛；
失败时补 `dislike.fail` / `dislike.cancelFail` 诊断日志。

**验证**：`flutter analyze` 40 issues / **0 error 0 warning**（与改动前一致，
新增代码零提示）；新增 `test/http/feed_dislike_test.dart` 5 个用例守护参数构造
（含「不下发 `access_key`」「`mid`/`rid`/`tag_id` 为 0 时不下发」）。

## 2026-10-21 新增：首页推荐重排（设置 → 推荐 → 推荐重排）

**为什么做**：实测发现服务端下发的首页主要是**热门库存池，不是画像**。
100 条采样里 60~73% 来自 `newuser` 池（`high_quality_newuser_ann_dssm_u2i_v2`
/ `newuser_u2u`），推荐理由 82/100 为空、其余全是「1万点赞」「5千点赞」这类
点赞数导向，没有一条是「因为你看了 X」。

更关键的反向证据：**两台全新设备之间** 20 条推荐有 12 条重合（Jaccard 42.86%），
而**同一设备连续两次**请求 0 条重合（0.00%）。方向完全反了 —— 若个性化生效，
同设备两次应高度重合。这说明个性化只做了很浅的一层叠加。

所以"补曝光上报"救不回推荐质量（原 P0 已降级为 P3），改为在客户端用**已有的、
零额外请求的**信号重排。

**做什么**（`lib/utils/rcmd_resort.dart`，纯函数 + 可单测）：

1. `isFollowed`（服务端给的「已关注 / 新关注」）→ `+3.0` 提权
2. 本地 `watchProgress`（按 cid 存进度，用户真的点开过才写）：
   已看完 `−4.0`、看过一部分 `−1.0`
3. 相邻错开：与上一条同 UP `−4.0`、同分区 `−0.8`

**刻意不做**（都在代码注释里写明理由）：
- 不按播放量/点赞率排序（"爆款"不等于用户爱看；`RcmdStat` 本来就没有 like 字段）
- 不删除任何条目（只重排，条目变少会让首页刷空）
- 不新增持久化数据（不建画像、不加黑名单，避免隐私与迁移负担）
- 不设"每 UP 最多 N 条"硬上限（关注了就该看到，掰开即可，不减少总量）

**三个必须处理的坑**（都写了对应验证）：

1. **游标**：app 推荐 `idx` 在页内**递减**，`_cursor()` 原本读 `list.first/last.idx`。
   重排后首/末条不再是原始极值 → 回传错误游标会跳页或反复拿同一批。
   修法：`handleListResponse` 里**先把极值缓存到 `_idxNewest`/`_idxOldest`**，
   重排只影响展示顺序。
2. **「上次看到这里」标记**：`lastRefreshAt` 是位置索引。重排只作用于
   `[0, freshLength)`（本批新数据），拼接进来的旧内容一个字都不动，
   标记位置恰好等于 `freshLength`，因此不漂移。
3. **拼接顺序**：`enableSaveLastData` 会在新数据后拼上次内容；重排必须在
   拼接之后、且只覆盖新数据段，否则会把已经显示过的内容打乱。

**默认关闭**，需在设置里手动打开（`SettingBoxKey.rcmdResort`）。顺序无变化时
`computeOrder` 返回 null，调用方完全跳过写入 —— 没有可用信号时首页一个字都不动。

**验证**（本机 `flutter test` 被 `nativeapi` 的 MSVC 需求挡住，改用独立脚本）：
- `verify_rcmd_resort.dart` 算法 17/17：关注提权、看完沉底、看完边界（5 秒）、
  同 UP 相邻从 4 降到 ≤1、整批同 UP 不抖动、结果是 0..n-1 排列不丢条目
- `verify_rcmd_cursor.dart` 游标 9/9：重排前后极值不变
- `verify_rcmd_marker.dart` 标记 7/7：新数据仍在标记前、旧数据顺序未动
- `verify_rcmd_e2e.dart` 端到端 9/9：真实形态（UP 连发 6 条）下相邻同 UP 从 5 降到 0
- `flutter analyze` 40 条全 info、**0 error / 0 warning**（基线一致）

## 2026-10-18 上游同步 2.1.6 → 2.1.6.2（45 个提交）

**无冲突自动合并**（160 个文件，+4640/−2904），fork 的改动全部存活。

### 环境要求再次上调

| 项 | 之前 | 现在 |
|---|---|---|
| Flutter | 3.47.6 | **3.47.7** |
| material_ui | 1.5.0 | **1.6.0** |
| cupertino_ui | 1.1.1 | **1.1.2** |

`.fvmrc` 与 `pubspec.yaml` 都已由上游改成 3.47.7。本机 SDK 停在 3.47.6 时
`flutter pub get` 会直接报 `Because PiliPlus requires Flutter SDK version 3.47.7,
version solving failed`，进而让 `patch.ps1` 报 `material_ui package not found
in pub cache`（那个报错是假象，真因是版本解不出来，补丁脚本连包都没下载）。

### 依赖迁移（上游完成，fork 无需跟改）

- **`waterfall_flow` → `flutter_staggered_grid_view ^0.7.0`**：旧包已删除，
  仓库内无残留引用（`lib/utils/waterfall.dart` 等 9 个文件改用新包）
- **新增 `nativeapi ^0.5.2`**：用于桌面端窗口/几何计算
  （`lib/utils/desktop/window_controller.dart`、`calc_window_position.dart`、
  `lib/pages/main/view.dart`，以及 `lib/plugin/pl_player/controller.dart`
  的画中画窗口尺寸计算）
- `tray_manager` 0.5.1 → 0.8.0、`screen_retriever` 0.2.0 → 0.3.0
- 上游把 `window_manager` 迁移到 `lib/utils/desktop/`（`calc_window_position.dart`
  从 `lib/utils/` 移入）

### 本机测试跑不了的原因（不是代码问题）

`nativeapi` 带 native build hook（`cnativeapi` + `native_toolchain_c`），
在 Windows 上需要 MSVC：

```
No compiler set in BuildInput.cCompiler.cc.
Found no Visual Studio Locator in [...]
No Visual Studio installation found with the requested
Microsoft.VisualStudio.Component.VC.Tools.x86.x64 component.
Building native assets failed.
```

本机没装 VS Build Tools → `flutter test` 全部失败。CI 跑 Linux/macOS，不受影响。
**本机可用的验证只剩 `flutter analyze`**（40 条 info，0 error / 0 warning）。

### fork 逻辑存活核查（逐条确认）

`mobileHeartBeat`（3）、`column_timestamp`、`login_event`、
`_writePlaybackProgress`（2）、`history.completed.early`、`hasSource`（2）、
`_initControllers`（3）、`class DiagLog`、`genSession`、`RecLabelAction`（2）
—— 命中数全部 ≥1，`rcmdVideoListApp` 的实测参数
（`device: pad` / `mobi_app: android_hd` / `column: 2` / `video_mode: 1` /
`voice_balance: 1` / `login_event` 冷热启动区分 / `flush` 走参数）逐项核对在位。

### 发布

首次全平台 Release：tag **`v2.1.6.2-fork1`**，一次 `workflow_dispatch` 触发
`build.yml` 的 5 个 job（Android + 通过 `uses:` 复用的 iOS / macOS /
Windows x64 / Linux x64）。签名 secret（`SIGN_KEYSTORE_BASE64`、
`KEYSTORE_PASSWORD`、`KEY_ALIAS`、`KEY_PASSWORD`）已配置。

## 2026-10-18 合并后回归：didPopNext 里 playerInit 空断言

真机日志 `piliplus_log_1792288847632.log`（b314cfe，10/06–10/18，87 条）里
7 次 `Null check operator`，其中 6 次是老的框架语义崩溃（`object.dart:6271`），
**第 7 次是上游合并引入的新回归、在我们自己的代码里**：

```
#0 VideoDetailController.playerInit (pages/video/controller.dart:750)
#1 _VideoDetailPageVState.didPopNext  (pages/video/view.dart:454)
```

**根因**：`didPopNext`（从子页面返回）里两条分支不对称 ——
`preInitPlayer` 那条检查了 `videoUrl != null`，而 `autoPlay` 那条没有。
若此时 `onReset` 已把 `videoUrl` 置空（换 P / 换视频还没取完流），
`playerInit` 会走到 `videoSource: videoUrl!` 并抛空断言。

**修复**（`dc1c06f66`）：给 `autoPlay` 分支补同样的判空，
并保留本地文件播放路径（`isFileSource` 本来就不需要 `videoUrl`）：

```dart
final hasSource = isFileSource || videoUrl != null;
if (autoPlay && hasSource) { playerInit(...); }
```

**同段日志的其余结论**

- `拦下误报的"已看完"` 触发 **9 次**，全部拦下（含 1754s/1743s、
  3458s/3419s 这类接近片尾的边界，说明只在真到位时才放行）
- 无 `heartbeat.fail` / `history.*.fail` —— 上游播放器大改（4 次
  `opt update PlaybackState` 等）**没有破坏上报链路**
- `grpc 非 0 状态 ... code=-304 msg=木有改动`（弹幕无变化）4 次，属业务码噪音
- 其余是网络类：`tls handshake -0x4e/-0x7280`、`ffurl_write 0xffffff99`、
  `Stream ends prematurely`、`Invalid OBU length`（AV1 解码）、DNS 失败
- `grpc 取流失败 ... 取流超时（10 秒无响应）` 3 次 —— 网络，已正确回退

## 2026-10 上游同步 2.1.3 → 2.1.6（125 个提交）

合并 `upstream/main`（`4ed5968f3` Release 2.1.6），291 个文件，**只有 2 个文件冲突**。

**上游带来的关键变化**

- **Flutter 3.47.2 → 3.47.6**（`366d6de18`）+ `.fvmrc` 同步；`material_ui` 解析到
  **1.5.0**（原 1.2.0）
- 依赖源换成上游的 fork：`media-kit`（`My-Responsitories` + `bggRGjQaUbCoE`）、
  `audio_session`(dev)、`font_awesome_flutter`、`cached_network_image_ce`、
  `flutter_inappwebview` 等；`file_picker ^13.1.0`
- 播放器大改：`refa player bar`、`opt set playback speed`、
  `skip to next/prev from audio session`、`opt update PlaybackState`（4 次）
- 新功能：离线合集/离线跳过、iOS 画中画、转发时回复、搜索全量、桌面 webview 等

**冲突解决（2 处，结论要留着）**

1. `lib/http/video.dart` —— 上游改了 app 推荐参数与过滤 API
   - **保留 fork 的实测参数**（`column_timestamp` / `device:pad` /
     `device_name` 动态获取 / `flush` 走参数 / `login_event` / `video_mode` /
     `voice_balance`）—— 这是归因心跳生效的前提，**别再被上游默认值覆盖**
   - **采纳上游的 `_filterAppRcmd` + `RecommendFilter.filterWithExempt`**
     （上游已把 `filter()` 改名，全仓无旧调用点）
   - **保留 fork 的 `try/catch`**（单条脏数据不该让首页空白）
2. `lib/pages/episode_panel/view.dart` —— 上游只把 `Future.delayed` 换成
   `Future.pause`，**并没有修**那个 RangeError
   - **保留 fork 的控制器重建修复**（`_initControllers` +
     `_tabIndex` / `_safeInitialTabIndex` 夹取），采纳上游的 `Future.pause` 写法

**补丁与本地环境**

- 合并后必须重打补丁（SDK 与 material_ui 都换版本了）。按 CI 流程本地验证：
  `patch.ps1 android` 在 **Flutter 3.47.6 + material_ui 1.5.0** 下
  **25 个 SDK 补丁 + 9 个 material 补丁全部应用成功**
- `patch.ps1` 在 **Windows 本地**直接跑会失败：android/ios/linux/macos 分支用
  `~/.pub-cache`，只有 windows 分支用 `$env:LOCALAPPDATA/Pub/Cache`（CI 的 Linux
  约定）。本机建一个 `~/.pub-cache` 目录联接指向真实缓存即可
- `patch.ps1` 开头会把**全局 git 身份**改成 `ci/example@example.com`，
  在开发者机器上跑完记得改回来
- 上游自 `d1d5c323c` 起使用 `Future.pause(...)`（6 处），仓库与依赖里均无定义
  —— 它是 **Flutter 3.47.6 的 API**，这也是本次必须升 SDK 的直接原因

**验证**：`flutter analyze` 39 条 info（与合并前一致，**0 error 0 warning**）；
`flutter test` **19/19 通过**；CI 构建 `b314cfe26` **success**（22.5 MB ×2）。

**遗留风险**：上游播放器大改与 fork 的上报分层（`send()` /
`_writePlaybackProgress`）落在同一文件（上游改了 395 行），编译通过但**行为只能
在真机确认** —— 重点看心跳/历史是否仍正常（日志里不该有 `heartbeat.fail`、
`history.*.fail`），以及倍速、上/下一个、进度条是否正常。

## 2026-09-22 时长对账：上报值是对的，播放器实测值不可靠（删掉误报日志）

装上 `47ccbd66d` 后的真机日志（`piliplus_log_1789993045198.log`，09/18~09/21）
里 `上报时长与播放器实测不一致` 报了 **12 次**，看着像"时长还是不对"。
于是把三方拉出来对账（脚本 `bilibili/check_duration3.py`：上报值 vs 播放器实测值
vs 公开接口的真实时长）：

| aid | 真实 | 上报(ctx) | 实测(播放器) |
|---|---|---|---|
| 116937984055032 | 1456s | **1455s** ✅ | 886s ❌ |
| 117060105408540 | 175s | **174s** ✅ | 1360s ❌ |
| 117282420294520 | 162s | **161s** ✅ | 1104s ❌ |
| 117274702775460 | 763s | **762s** ✅ | 193s ❌ |

**上报值 11/11 与真实一致**（差 1s 来自 `~/1000` 取整），
**播放器实测值 0/11 准确**（既偏小 886/1456，又偏大 1360/175 —— 疑似 EDL
播放列表加载不全，或残留了上一个视频的时长）。

结论与改动：

- `report.duration.mismatch` 属**误报**（拿不可信基线去比可信值），删除；
  取流模型的时长仍是权威来源
- 播放器实测值只在 `ctx.videoDuration <= 0`（gRPC 路径没给 timelength）时兜底，
  并按异常记 `report.duration.missing` / `report.duration.zero`

顺带确认本轮真机表现：`拦下误报的"已看完"` 触发 2 次并**正确拦下**
（其中一次正是"切视频后 completed 落到新 ctx"那种串场：播放器 27s/27s、
会话最大进度 0s/190s → 本次不报）；整段没有 `history.*` 失败，
**也没有再出现语义崩溃**（上一份日志 6 天 5 次，本段 3.5 天 0 次）。

## 2026-09-18 分集面板 index 越界崩溃（真机 RangeError）

真机日志（`piliplus_log_1789704124003.log`，09/16 22:26 连续三条）抓到分集面板崩溃：

```
RangeError (length): Invalid value: Not in inclusive range 0..5: 6
  #1 _IndicatorPainter.centerOf (material_ui/src/tabs.dart:604)   ← TabBar 指示器
  #2 _TabBarState._tabScrollOffset → _handleTabControllerTick
RangeError (length): Invalid value: Not in inclusive range 0..4: 5
  #1 _EpisodePanelState._buildBody (pages/episode_panel/view.dart)
RangeError (length): Invalid value: Not in inclusive range 0..4: 6
  #0 _EpisodePanelState.didUpdateWidget.jumpToCurrent (pages/episode_panel/view.dart)
```

**根因**：`EpisodePanel` 的 tab 控制器与每个 tab 的滚动控制器都是 `late final`，
只在 `initState` 按当时的 `widget.list.length` 建一次；而分集数据会在**同一个
State** 上变长变短（合集加载完从 1 个 tab 变成 N 个、切视频、番剧换季），
`widget.initialTabIndex` 又是父级按新列表算的 —— index 于是落到控制器列表之外，
连插件内部的 TabBar 指示器也一起越界。

**修复**：

- `_initControllers()` 抽出来，`initState` 与 `didUpdateWidget`（列表长度变化时）
  都调用；重建前 dispose 旧的 tab / 滚动控制器
- 所有取下标的地方统一夹到 `[0, list.length-1]`：新增 `_tabIndex`（当前 tab）
  与 `_safeInitialTabIndex`（父级给的初始 tab），替换 `_getCurrEpisodes`、
  `_animToTopOrBottom`、跳至当前、顺序/倒序按钮等 6 处
- `_getCurrEpisodes` 对空列表返回空，避免 `widget.list[0]` 越界

## 2026-09-14 没看完的视频被标成"已看完"（第二道拦截 + 构建身份可辨）

反馈"当前包下仍有没看完的视频被归为已看完"。先从日志确认在跑的到底是哪版：
`piliplus_log_1789361123441.log` 里直到 09/14 12:07 都还有 `mobileHeartBeat ok`、
`首页推荐拉取`、`心跳节流生效` 这些在 `7a6bebc9b` 就删掉的"成功日志" —— 说明
当时跑的是 `c71b94ea4`，**`history.completed.early` 拦截（`e1cdac31f`）根本不在包里**。

在此基础上把拦截做扎实（原来只有一个判据）：

- **① 播放器自证**：`duration - position <= 1s`（播放器实测值最可信；切视频后
  position 归零，这一条就能拦下把刚打开的视频标成已看完）
- **② 会话自证**：本次会话 `maxProgress` 到过片尾（拦 media_kit 的 `completed`
  事件落到**新的** `reportContext` 上那种串场）
- 两条都过不了就不报 `-1`：有可信进度就按实际进度上报，没有就**本次不报**
  （position 可能是上一个视频的，报什么都不对；周期心跳本来就在持续写进度）

顺带解决"这份日志是哪版跑出来的"这个反复踩的坑：

- CI 构建加 `--dart-define=pili.hash=$(git rev-parse --short HEAD)`，
  `BuildConfig.commitHash` 会进每条日志的 `customParameters` —— 以后拿到导出的
  日志一眼就能确认构建（**不传** `pili.time`，自构建版本靠 `buildTime == 0`
  跳过更新检查，这个行为要保留）

## 2026-09-12 历史进度不再更新（真机：看5分钟记00:15）—— 根因与修复

反馈："实际看了 5:00，记录却是 00:15，从历史记录再点进去从 00:15 开始。"

**根因**：fork 把上游写入观看进度的通道**降级成了兜底**。

- 上游 `bggRGjQaUbCoE/PiliPlus` 的 `makeHeartBeat` 里，`send()` 就是
  `VideoHttp.heartBeat(...)` —— 打 `/x/click-interface/web/heartbeat`，
  表单里的 `played_time` **就是进度秒数**（看完传 -1），并级联出历史记录进度；
  节流规则是 `playing` 进度每 +5s、`status` 每 +2s、`completed` 强制一次
- `c7e5fb0ea`（归因心跳）把 `send()` 换成了 mobile 心跳，
  `59081212b` 又加了 `/x/v2/history/report` 写历史，web 心跳只剩
  "手机心跳失败才回退" 的兜底 —— 于是它基本不再被调用，历史进度停更
- 日志能印证：`reportHistory failed -400` 刷了 514 行（APP 身份被拒），
  cookie 兜底返回 code=0 但**并不落库**（否则真机上进度不会停在 00:15），
  而 mobile 心跳本身"只做归因不写历史"，`2130fa9fd` 的注释也写明了这点
- 等于三条路里：APP 身份被拒、cookie 路径空转、只有被降级的 web 心跳真能写

**修复**：把两件事解耦，各走各的通道

- ① **写观看进度**：有 cookie 就每次 `send()` 都发 web 心跳
  `/x/click-interface/web/heartbeat`（上游通道，节流仍用上游的
  playing +5s / status +2s / completed 强制）；只有 access_key、没有 csrf 的
  账号才退到 `/x/v2/history/report`
- ② **归因心跳**：mobile 心跳保持 60s 一次，只做推荐归因，不再承担写历史
- 去掉了"手机心跳失败→回退 web 心跳""历史上报失败→回退 web 心跳"两条兜底链：
  web 心跳现在是每次都发的主通道，兜底逻辑反而会掩盖它没发这件事

上一节的两处加固（时长兜底、误报"已看完"拦截）保留，它们解决的是另一类症状。

## 2026-09-12 历史记录的时长/进度可信化

反馈"历史记录的视频时长与真实的相悖"。先把上报值拿来对账：把日志里 8 条
`mobileHeartBeat` 的 `video_duration` 与公开的 `/x/web-interface/view`
逐分P真实时长比对（脚本 `bilibili/check_duration.py`），**8/8 一致**
（差值都是 -1s，来自 `timelength(ms) ~/ 1000` 的向下取整）：

```
aid 117233464379094  cid 41684437830  real 124s   reported 123s
aid 117133841336527  cid 41134588587  real 2102s  reported 2101s   … 全部一致
```

所以**上报的时长本身是对的**，对不上的更可能是历史记录角标里的"已看完"状态
（`pages/history/widgets/item.dart`：`progress == -1` 时角标显示"已看完"，
否则显示 `进度/时长`）。据此做两处加固：

- **时长兜底**：`VideoReportContext.videoDuration` 改为可变。取流模型
  （`PlayUrlModel.timeLength`）在 gRPC 路径上可能为 0，上报前用播放器实测
  时长（`durationInMilliseconds`）补齐；仍然拿不到就按异常记
  `report.duration.zero`，与实测值差 >2s 记 `report.duration.mismatch`
- **"已看完"必须名副其实**：`media_kit` 的 `completed` 事件在切视频/重新
  `open` 播放列表时也可能落到**新的** `reportContext` 上，把刚打开的视频报成
  "已看完"。现在用会话内最大进度兜一道：`maxProgress < videoDuration - 5s`
  就不允许标记看完，改为如实上报实际进度，并记 `history.completed.early`
  （宁可显示进度，也不要把没看完的标成已看完）

排查脚本 `bilibili/check_duration.py <日志或 grep 结果>` 可复用：它把日志里
上报的 `video_duration` 与真实时长逐条对账。

## 2026-09-12 全链路诊断日志 + 播放历史 -400 修复

真机日志（`piliplus_log_1789220265150.log`）统计出来的两类问题：

**1. 播放历史 APP 通道 100% 失败，且把日志刷爆**

- **514 次** `[DIAG] reportHistory failed ... {code: -400, message: 请求错误}`：
  `/x/v2/history/report` 的 access_key（APP）身份被恒定拒绝；同期心跳
  `mobileHeartBeat ok {code: 0}`（同一套 appkey/sign），说明不是签名问题，
  而是该接口对 app 身份的严格校验。整条日志因此涨到 700KB
- **0 次** cookie 通道失败（`reportHistory(cookie) failed` 一行都没有）：
  说明真正在记历史的一直是 cookie 回退路径
- 修复：**有 cookie（csrf）时优先走 cookie**（与 web 端一致），APP 方式退化为
  无 cookie 账号的兜底；任一条失败自动切另一条并把"可用通道"记进会话
  （不再每条上报都白跑一次注定失败的请求）；两条都失败才记日志
- 顺带补全 APP 方式的头（buvid / session_id / aurora / trace-id），与心跳对齐

**2. 日志刷屏 → 统一诊断日志出口 `lib/utils/diag_log.dart`**

- 原则：**只记出问题的事**。正常播放/正常读写不在日志里留任何行 ——
  排查时看到的每一行都应该是"有东西不对"，所以成功路径一律不写日志
- `DiagLog.log(key, msg)`：同一个 key 前 3 次逐条记，之后每 50 次记一条并带
  累计次数；`DiagLog.once()` 只记第一次（降级/回退/通道切换）
- 有单元测试守护节流行为（`test/utils/diag_log_test.dart`，含"100 次只落 5 行"）

**3. 给 fork 改过的每条链路补上"出问题才出声"的留痕**

| 链路 | 保留的日志（key，全部是异常/降级路径） |
|---|---|
| 4K/app 取流 | `grpc.unreachable`（探测不可达→回退 web）/ `grpc.error` / `grpc.probe.empty` / `grpc.probe.status` / `grpc.probe.err` / `grpc.parse.empty`（服务端没给可用档位） |
| gRPC 传输 | `grpc.transport.err`（断网/超时）/ `grpc.transport.fail` / `grpc.status`（非 0 状态码）/ `grpc.status.err` |
| 心跳 | `heartbeat.fail`（带参数快照）/ `heartbeat.webFallback` |
| 播放历史 | `history.cookie.fail/err`、`history.app.fail/err`（带完整参数）、`history.switch`（换通道）、`history.bothFailed`、`history.webFallback` |
| 首页推荐 | `rcmd.error`（含"保留旧数据 / 显示错误"的判定结果） |
| 内容偏好 | `uinterest.fail`、`uinterest.open.fail`、`uinterest.mng.fail`（带完整请求） |
| 功耗 | `power.hz.empty`（设备没有 ≤61Hz 档位，功能无法生效）/ `power.hz.err` |
| 更新检查 | `update.fail` / `update.err` |
| 日志导出 | `log.export.err` |

**4. 首轮日志验收（装包后）确认全绿，据此删掉了成功路径的日志**

装上新包后导出的 `piliplus_log_1789223730121.log`（22KB，旧日志是 721KB）里
22 行全是"正常"，其中关键三条：

- `uinterest/mng ok action=3` ×6、`action=6`、`action=7` → 内容偏好写接口在真机
  上真的生效了（删自选 / 恢复默认 / 批量加三种 action 全 code=0）
- `reportHistory(cookie) ok` 仅 1 行 → -400 刷屏消失，且没有再触发通道切换
- 没有任何 `Null check operator` → 页面崩溃修复有效

确认这些链路健康后，把它们的成功路径日志（`heartbeat.ok`、`history.*.ok`、
`grpc.ok`、`grpc.parse.ok`、`rcmd.mode/fetch/result/append`、`uinterest.open/more`、
`uinterest/mng ok`、`power.hz.pin/restore`、`update.skip/latest/available`、
日志导出成功）全部删除，`DiagLog.always()` 一并移除。现在正常使用下日志应当
**一行都不产生**。

**5. gRPC 传输层异常不再向上抛**

`GrpcReq.request` 约定返回 `LoadingState`，但传输异常（断网/超时/DNS）此前会
直接抛出，4K 取流的"失败→回退 web"分支根本走不到。现在统一转成
`Error('grpc 请求异常: ...')` 并记日志，回退逻辑得以生效。

**6. 又一轮日志复核（`piliplus_log_1789361123441.log`）去掉一类噪音**

gRPC `code > 0` 是业务码而不是故障：日志里出现的
`grpc 非 0 状态 ... code=12061 msg=UP主已关闭评论区` 属于正常交互结果、
UI 自己会提示，不该进诊断日志。现在业务码只在**取流链路**
（`GrpcUrl.playViewUnite`，fork 自己改的）才记，其余只在系统级失败
（无 code / code ≤ 0）时记。

## 2026-09-12 内容偏好管理（uinterest/mng）契约修正 + 页面崩溃修复

真机日志（`piliplus_log_*.log`）里抓到内容偏好页的三次 `Null check operator
used on a null value`，根因不是接口而是**页面 import 错了 Material**：

- 本 fork 的 `GetMaterialApp` 来自 `bggRGjQaUbCoE/getx.git`（dev 分支），该分支
  已改成 `import 'package:material_ui/material_ui.dart'` → 全 App 注册的是
  **material_ui 的 MaterialLocalizations**
- 内容偏好页此前 import 的是 `package:flutter/material.dart`（全 lib 仅此一处，
  另两处是 @docImport 注释），于是本页 `AppBar/BackButton` 与 `showDialog`
  去查 flutter 侧的 MaterialLocalizations → `Localizations.of` 返回 null
  → `!` 抛异常（日志栈：`_RecommendLabelPageState._backToDefault` →
  `new DialogRoute` → `MaterialLocalizations.of`）
- 修复：改为 `import 'package:material_ui/material_ui.dart'`，与其余 468 个文件一致

深入反编译官方 APK 8.62 的 `com.bilibili.pegasus.recommendlabel` 包后，发现
mng 写接口的字段编码与 action 语义此前都猜错了，导致"提交成功但偏好没变"：

- **字段编码**：`fixed_label` / `unfixed_label` 是**标签名用 "," 拼接的字符串**，
  不是 JSON 数组。官方 Kotlin 侧走 `Jt0.b.a(List<String>)` 拼接，服务端按逗号切分；
  旧实现发 `jsonEncode(list)`（`["动画","游戏"]`），服务端把它当成**一个**标签名，
  于是返回 code=0 却什么都没改
- **action 语义**（来自 `l0#c` 的 7 个调用点，此前只有 1/2 两个猜测值）：
  1=取消固定、2=删除固定标签、3=删除自选标签、4=自选升为固定、5=新增单个标签、
  6=恢复默认、7=批量新增（勾选后一次提交）。旧实现把 1 当成"保存修改"、
  把 2 当成"恢复默认"，两个都是错的
- **快照语义**：每次提交的是**变更后的全量快照**（变更后 is_fixed==1 的标签名 +
  变更后 is_fixed==0 的标签名 + 本次改动的标签名），不是增量
- 编辑页改为对齐官方：勾选/取消勾选 = 我的标签集合的增删；保存时**先逐个删除**
  （固定标签 action 2、自选标签 action 3，官方没有批量删除），**再一次批量新增**
  （action 7）；恢复默认走 action 6（两个列表都提交空且不带 changed_label）
- 接上编辑页的「更多标签」入口（`/x/v2/feed/uinterest/more`，此前 `uinterestMore()`
  是死代码）：底部弹层展示候选池，**默认全部勾选**、一个不勾则按钮置灰、
  文案全部用服务端下发的 title/subtitle/add_button/toast，候选为空时 toast
  "没有更多啦"，与官方 `BottomSheetContent` 的行为一致
- 顺带补齐 `back_to_default_window`（服务端下发的二次确认弹窗文案：title /
  subtitle / cancel_button / confirm_button / toast）
- 新增回归守护：`test/http/recommend_label_test.dart`（字段编码 + action 取值 +
  服务端字段解析）
- 新增真机之外的自证脚本 `bilibili/uinterest_verify.py`：
  `python uinterest_verify.py <access_key>` 只读打印当前偏好；
  加 `--write` 做一次**可回滚**的读写回环（新增 → 确认生效 → 删回）

## 2026-09-10 上游同步

- 合并上游 main（9730d29a8 → 32538c4d7，共 5 个提交：评论区 API 迁移、
  动态优化、依赖升级等），零冲突
- 依赖升级（上游 upgrade deps）：material_ui 1.1.1 → **1.2.0** ——
  升级会丢补丁，已对 1.2.0 重新应用全部 9 个 material 补丁（上游同步适配过）
- 本地脚本注意：material_ui 升级后需重新打补丁（见 apply_patches.ps1）

## 2026-09-09 ~ 2026-09-10

### 4K / 高清播放

- 修复 gRPC 取流探测：改用**不带拦截器的裸 Dio**（AccountManager 会给所有请求补 Referer，
  带 Referer 拉 app 流会被 CDN 403），探测失败静默回退 web 流
- 播放头对齐 bbspace：按流 URL 的 platform 选择 UA/Referer
- 探测**实际会播放的那个 URL**（`getCdnUrl` 选出的可能是 backupUrl，不是 `playUrls.first`），
  避免探测错对象导致误判不可用
- 探测并行化 + 超时收紧（8s→5s），最坏等待从 16s 降到 5s

### 首页推荐

- **移除**本地去重：实测服务端重推概率很低，本地记录的收益不抵复杂度（曾尝试
  删除式过滤与降权沉底，均因第三方客户端拿不到曝光上报、推荐池有限而问题多），
  改为专注把"归因上报"做对（见下）
- **修复首页空白**：请求失败不再被 `handleError` 静默吞掉（无旧数据时正常显示错误）
- 推荐解析加固：空列表 / 脏数据转为可见错误，不再让页面崩溃
- **归因心跳**：播放时上报 `/x/report/heartbeat/mobile`（正确 host 为
  `api.bilibili.com`，签名与表单传输编码严格一致），带 `track_id` /
  `report_flow_data` / `from_spmid`，让服务端知道"这条推荐被消费了"，
  从而服务端侧去重、更新画像 —— 这是改善推荐质量的正路
  - 按官方节奏节流（60s 一次），退出 / 完成时强制上报
  - 被拒时回退 web 心跳，保证进度与历史记录不丢
  - 失败写入可导出日志（含 HTTP 状态码与业务 code），便于定位
  - 修复"退出详情页被上报成看完整部"的语义 bug

### 内容偏好（uinterest）

- 新增「内容偏好调节」页面（设置 → 推荐设置）
- 读：`GET /x/v2/feed/uinterest`（我的标签 / 全部分区 / 近期偏好分布）
- 读：`GET /x/v2/feed/uinterest/more`
- 写：`POST /x/v2/feed/uinterest/mng`（保存修改 / 恢复默认）
- 接口契约逆向自官方客户端 `RecommendLabelApiService`（2026-09）

### 功耗

- **弹幕重绘节流到 60fps**：canvas_danmaku 的 `_tick` 每个 vsync 都全量重绘画布，
  高刷屏上功耗随刷新率线性上涨；加时间闸门后重绘减半，视觉无损
- **全屏时临时钉 ≤60Hz**（Android），退出全屏恢复用户设置

### 构建 / CI

- 新增 `lib/scripts/danmaku_throttle.patch`，接入 CI 的 `patch.ps1` 与本地 `apply_patches.ps1`
- 桌面端（Windows / Linux）构建无需改动：`lib/` 共享代码自动包含，
  补丁由各平台 workflow 的 Apply Patch 步骤完成，Flutter 版本由 pubspec 锁定在 3.47.2（补丁锚点）

### 日志

- 日志页面新增「导出日志」：把 `.pili_logs.json` 通过系统分享面板导出，便于反馈问题

### 真机验证结果

- ✅ **归因心跳已打通**：真机日志 `mobileHeartBeat ok http=200: {code: 0}`
  （参数表按官方 APK 8.62 的 `HeartbeatParams` 逐字段对齐；关键点是
  `appkey` 必须同时出现在请求体里，只用于签名会导致服务端 -400）
- ✅ 内容偏好写接口的 action 取值已校准（见 2026-09-12 一节：1/2 的猜测作废，
  正确语义为 2=删固定 / 3=删自选 / 6=恢复默认 / 7=批量新增）
- ⏳ 弹幕节流 / 全屏 60Hz 的功耗改善幅度待实测对比
