import 'package:flutter_hbb/common/peer_thumbnail.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('normalizePeerThumbnailId strips whitespace', () {
    expect(normalizePeerThumbnailId(' 123 456 789 '), '123456789');
    expect(normalizePeerThumbnailId('192.168.1.10:21118'), '192.168.1.10:21118');
  });

  test('peerThumbnailFileName keeps plain IDs and sanitizes special chars', () {
    expect(peerThumbnailFileName('123 456 789'), '123456789.png');
    final direct = peerThumbnailFileName('192.168.1.10:21118');
    expect(direct.endsWith('.png'), isTrue);
    expect(direct.contains(':'), isFalse);
    expect(direct.contains('.168.'), isFalse);
    expect(direct, isNot(peerThumbnailFileName('192_168_1_10_21118')));
  });
}
