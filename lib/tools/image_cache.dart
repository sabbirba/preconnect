import 'package:flutter/foundation.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:preconnect/tools/http/http_utils.dart';

class AppImageCache extends CacheManager with ImageCacheManager {
  AppImageCache._()
    : super(
        Config(
          'libCachedImageData',
          repo: kIsWeb
              ? NonStoringObjectProvider()
              : JsonCacheInfoRepository(databaseName: 'libCachedImageData'),
          fileService: HttpFileService(
            httpClient: kIsWeb ? null : HttpUtils.client,
          ),
        ),
      );

  static final AppImageCache instance = AppImageCache._();
}
