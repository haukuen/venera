import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/cache_manager.dart';
import 'package:venera/network/images.dart';

import '../support/app_test_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await initAppForTest();
  });

  tearDownAll(() async {
    CacheManager().close();
    await pumpEventQueue();
  });

  test(
    'loadThumbnail serves a cached thumbnail without requesting the network',
    () async {
      // A URL whose request cannot succeed quickly: if the cache hit falls
      // through to the network path, stream collection fails instead of
      // returning the cached image.
      const url = 'invalid://thumbnail-cache-hit';
      final bytes = List<int>.generate(64, (i) => i);
      await CacheManager().writeCache('$url@null', bytes);

      final progress = await ImageDownloader.loadThumbnail(url, null).toList();

      expect(progress, hasLength(1));
      expect(progress.single.imageBytes, bytes);
      expect(progress.single.currentBytes, bytes.length);
      expect(progress.single.totalBytes, bytes.length);
    },
  );
}
