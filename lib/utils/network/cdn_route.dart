/// 播放链路的 CDN 路由风险分类。
///
/// PCDN/MCDN 节点并不总是坏，但在晚高峰和跨网时更容易出现首帧慢、限速和
/// 302 跳转。这里只做“降权”，不直接删除：所有候选都不可用的时候仍然要能播。
enum CdnRouteKind { official, mcdn, pcdn, unknown }

class CdnRouteRisk {
  final CdnRouteKind kind;
  final bool deprioritized;
  final List<String> reasons;

  const CdnRouteRisk({
    required this.kind,
    required this.deprioritized,
    required this.reasons,
  });
}

abstract final class CdnRoute {
  static const _pcdnSuffixes = [
    '.szbdyd.com',
    '.mountaintoys.cn',
    '.nexusedgeio.com',
    '.ahdohpiechei.com',
  ];

  static const _knownPcdnHosts = {
    'upos-sz-mirror14b.bilivideo.com',
  };

  static final _ipv4 = RegExp(r'^(\d{1,3}\.){3}\d{1,3}$');
  static final _mcdnHost = RegExp(
    r'\.mcdn\.bilivideo\.(?:com|cn|net)$',
    caseSensitive: false,
  );

  static CdnRouteRisk classify(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null || uri.host.isEmpty) {
      return const CdnRouteRisk(
        kind: CdnRouteKind.unknown,
        deprioritized: true,
        reasons: ['invalid-url'],
      );
    }
    final host = uri.host.toLowerCase();
    final firstLabel = host.split('.').first;
    final reasons = <String>[];
    if (_mcdnHost.hasMatch(host)) reasons.add('mcdn-host');
    if (uri.queryParameters['os']?.toLowerCase() == 'mcdn') {
      reasons.add('mcdn-query');
    }
    if (_ipv4.hasMatch(host)) reasons.add('ip-host');
    if (_knownPcdnHosts.contains(host)) reasons.add('known-pcdn-host');
    if (_pcdnSuffixes.any(host.endsWith)) reasons.add('known-pcdn-suffix');
    if (firstLabel.startsWith('upos-') && firstLabel.contains('302')) {
      reasons.add('redirect-pcdn-host');
    }
    if (uri.hasPort && uri.port != 443) reasons.add('non-standard-port');

    final deprioritized = reasons.isNotEmpty;
    final official = const [
      '.bilivideo.com',
      '.bilivideo.cn',
      '.akamaized.net',
      '.gcdn.co',
      '.hdslb.com',
    ].any((suffix) => host == suffix.substring(1) || host.endsWith(suffix));
    return CdnRouteRisk(
      kind: _mcdnHost.hasMatch(host) ||
              uri.queryParameters['os']?.toLowerCase() == 'mcdn'
          ? CdnRouteKind.mcdn
          : deprioritized
          ? CdnRouteKind.pcdn
          : official
          ? CdnRouteKind.official
          : CdnRouteKind.unknown,
      deprioritized: deprioritized,
      reasons: reasons,
    );
  }

  /// 稳定排序：风险节点放最后，同风险内保持接口返回顺序。
  static List<String> prioritize(Iterable<String> urls) {
    final list = urls.toList(growable: false);
    final regular = <String>[];
    final risky = <String>[];
    for (final url in list) {
      (classify(url).deprioritized ? risky : regular).add(url);
    }
    return [...regular, ...risky];
  }
}
