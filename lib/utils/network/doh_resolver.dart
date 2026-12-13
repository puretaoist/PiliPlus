import 'dart:async';
import 'dart:io';

import 'package:PiliPlus/utils/diag_log.dart';
import 'package:PiliPlus/utils/network/doh_engine.dart';
import 'package:PiliPlus/utils/storage_pref.dart';

/// 无系统 DNS 依赖的解析器：B 站 HTTPDNS 优先，Cloudflare DoH 兜底。
///
/// 只给独立的媒体下载客户端使用。API、gRPC、GitHub 更新检查等控制面请求
/// 继续走系统 DNS：B 站 HTTPDNS 会把任意域名解析成它自己的节点（实测
/// `api.github.com` 被解析到单个海外 IP），挂到全局 `HttpClient` 会导致
/// 首页、动态和更新检查一起连不上。
///
/// 只缓存 A 记录。解析失败时调用方必须回落到系统 DNS，不能让播放失败。
/// 具体解析/回退逻辑在 [DohEngine]，这里只接 App 的设置与日志出口。
abstract final class DohResolver {
  static final _engine = DohEngine(
    enabled: () => Pref.enableDoh,
    onFailure: DiagLog.log,
    onFallback: DiagLog.once,
  );

  static Future<List<InternetAddress>> resolve(String host) =>
      _engine.resolve(host);

  /// 供 [HttpClient.connectionFactory] 使用。
  static Future<ConnectionTask<Socket>> connect(
    Uri url,
    String? proxyHost,
    int? proxyPort,
  ) => _engine.connect(url, proxyHost, proxyPort);
}
