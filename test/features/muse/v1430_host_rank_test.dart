// 穿云 1.43.0 - 连接 › 域名排行：主域名归并、按流量排序、搜索过滤；页面不在文件里放常驻动画。
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/features/muse/local_api/local_api_client.dart';
import 'package:hiddify/features/muse/logic/host_rank.dart';

MuseConn _c(String host, int up, int down, {String dest = '1.2.3.4:443'}) => MuseConn(
  id: '$host$up', host: host, destination: dest, network: 'tcp', inbound: 'tun', chains: const [], rule: '', process: '', upload: up, download: down, start: DateTime(2026),
);

void main() {
  test('主域名归并', () {
    expect(museRegistrableDomain('a.b.example.com'), 'example.com');
    expect(museRegistrableDomain('x.example.co.uk'), 'example.co.uk');
    expect(museRegistrableDomain('example.com'), 'example.com');
    expect(museRegistrableDomain('1.2.3.4'), '1.2.3.4');
    expect(museRegistrableDomain(''), '');
  });

  test('按流量从大到小，个数与合计正确', () {
    final r = museHostRanking([_c('a.foo.com', 10, 90), _c('b.foo.com', 5, 5), _c('bar.org', 500, 0), _c('', 1, 1, dest: '9.9.9.9:80')]);
    expect(r.map((e) => e.domain), ['bar.org', 'foo.com', '9.9.9.9:80']);
    expect(r[1].count, 2);
    expect(r[1].total, 110);
  });

  test('搜索过滤', () {
    final r = museHostRanking([_c('a.foo.com', 1, 1), _c('bar.org', 2, 2)], query: 'FOO');
    expect(r.length, 1);
    expect(r.first.domain, 'foo.com');
  });
}
