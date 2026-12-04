import 'offline_downloads.dart';
import 'dart:async';
import 'image_path_cache.dart';
import 'native_call_scheduler.dart';
import 'reader_image_dimensions.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:jasmine/basic/comic_seal.dart';
import 'package:jasmine/basic/log.dart';

import 'entities.dart';

export 'entities.dart';

const methods = Methods._();

class HostOptions {
  final List<String> official;
  final List<String> custom;

  const HostOptions({required this.official, required this.custom});

  factory HostOptions.fromJson(Map<String, dynamic> json) {
    return HostOptions(
      official: _hostStrings(json["official"]),
      custom: _hostStrings(json["custom"]),
    );
  }

  List<String> get visible {
    final seen = <String>{};
    final hosts = <String>[];
    for (final host in [...official, ...custom]) {
      if (seen.add(host)) {
        hosts.add(host);
      }
    }
    return hosts;
  }

  bool isCustom(String host) => custom.contains(host);
}

List<String> _hostStrings(dynamic value) {
  if (value is! List) {
    return [];
  }
  return value.map((item) => "$item").where((item) => item.isNotEmpty).toList();
}

class UpdateShuntsResult {
  final bool apiOk;
  final bool cdnOk;
  final String apiError;
  final String cdnError;
  final String apiHost;
  final String cdnHost;

  const UpdateShuntsResult({
    required this.apiOk,
    required this.cdnOk,
    required this.apiError,
    required this.cdnError,
    required this.apiHost,
    required this.cdnHost,
  });

  factory UpdateShuntsResult.fromJson(Map<String, dynamic> json) {
    return UpdateShuntsResult(
      apiOk: json["api_ok"] == true,
      cdnOk: json["cdn_ok"] == true,
      apiError: "${json["api_error"] ?? ""}",
      cdnError: "${json["cdn_error"] ?? ""}",
      apiHost: "${json["api_host"] ?? ""}",
      cdnHost: "${json["cdn_host"] ?? ""}",
    );
  }

  String get message {
    final api = apiOk ? "API 分流已更新" : "API 分流更新失败：$apiError";
    final cdn = cdnOk ? "图片分流已更新" : "图片分流更新失败：$cdnError";
    return "$api\n$cdn";
  }
}

class Methods {
  const Methods._();

  static const _channel = MethodChannel("methods");
  static HttpClient httpClient = HttpClient();
  static final _scheduler = NativeCallScheduler();
  static final _pageImagePaths = ImagePathCache<(int, String)>();
  static final _coverImagePaths = ImagePathCache<(String, int)>();
  static int _imageStorageGeneration = 0;
  static final _chapterClock = Stopwatch()..start();
  static final _pageOrders =
      <(int, int), ({Duration expires, List<String> names})>{};
  static int _orderGeneration = 0;

  void invalidatePageOrder(int album, int chapter) {
    _orderGeneration++;
    _pageOrders.remove((album, chapter));
  }

  static String _readerProxy = '';
  static int _readerProxyRevision = 0;

  Future<T> _changingImageStorage<T>(Future<T> Function() action) async {
    _imageStorageGeneration++;
    _pageOrders.clear();
    _orderGeneration++;
    readerImageDimensions.clear();
    try {
      return await _pageImagePaths.invalidateDuring(
        () => _coverImagePaths.invalidateDuring(action),
      );
    } finally {
      // Also discard reads that began during a failed or successful mutation.
      _imageStorageGeneration++;
      _pageOrders.clear();
      _orderGeneration++;
      readerImageDimensions.clear();
    }
  }

  Future<dynamic> _callNative(
    String method, [
    dynamic arguments,
    Duration? timeout,
    Object? serialKey,
    Object? sharedKey,
  ]) {
    return _scheduler.run(
      () => _channel.invokeMethod(method, arguments),
      timeout: timeout ?? const Duration(seconds: 60),
      serialKey: serialKey,
      sharedKey: sharedKey,
    );
  }

  Future<String> _invokeRaw(String method, dynamic params) async {
    final longRunning =
        method.startsWith('export_') ||
        method.startsWith('import_') ||
        method == 'sync_webdav' ||
        method == 'write_favorites_xlsx';
    final isPageRead = method == 'jm_page_image';
    final isCoverRead = method == 'jm_3x4_cover' || method == 'jm_square_cover';
    final isPageDelete = method == 'delete_jm_page_image_cache';
    final imageKey = isPageRead || isPageDelete
        ? ('page-image', (params as Map)['id'], params['image_name'])
        : null;
    final sharedImageKey = imageKey == null
        ? null
        : (imageKey, _imageStorageGeneration);
    if (isPageDelete) _scheduler.invalidateShared(sharedImageKey!);
    final Object? serialKey =
        imageKey ??
        ((method == 'login' || method == 'pre_login')
            ? 'session'
            : (method == 'get_proxy' || method == 'set_proxy')
            ? 'proxy'
            : method == 'save_property'
            ? 'property:${(params as Map)['k']}'
            : method == 'delete_property'
            ? 'property:$params'
            : method == 'update_view_log'
            ? 'view-log'
            : (method == 'clear_view_log' ||
                  method == 'delete_view_log_by_comic_id')
            ? 'view-log'
            : method == 'sync_webdav'
            ? 'webdav'
            : null);
    String encodeRequest() => jsonEncode({
      'method': method,
      'params': params is String ? params : jsonEncode(params),
    });
    // Snapshot ordinary arguments before a queued caller can mutate them.
    final immediateRequest = method == 'write_favorites_xlsx'
        ? null
        : encodeRequest();
    Future<String> invoke() => _scheduler.run<String>(
      () async {
        final request = immediateRequest ?? await Isolate.run(encodeRequest);
        final response = await _channel.invokeMethod<String>('invoke', request);
        if (response == null) throw StateError('原生核心未返回结果');
        return response;
      },
      timeout: longRunning
          ? const Duration(minutes: 30)
          : method == 'chapter' && _usesAndroidReaderFallback
          ? const Duration(seconds: 15)
          : const Duration(seconds: 60),
      serialKey: serialKey,
      sharedKey: isPageRead
          ? sharedImageKey
          : isCoverRead
          ? (method, params, _imageStorageGeneration)
          : null,
    );
    return await (longRunning
        ? NativeCallScheduler.speculative(invoke, isCancelled: () => false)
        : invoke());
  }

  Future<String> _invoke(String method, dynamic params) async =>
      _responseData(await _invokeRaw(method, params));

  static String _responseData(String resp) {
    final response = _Response.fromJson(jsonDecode(resp));
    if (response.errorMessage.isNotEmpty) {
      throw StateError(response.errorMessage);
    }
    return response.responseData;
  }

  Future init() {
    return _changingImageStorage(() => _invoke("init_dart", ""));
  }

  Future init2() {
    return _changingImageStorage(() => _invoke("init_dart2", ""));
  }

  Future setMetricsVersion(String version) {
    return _invoke("set_metrics_version", version);
  }

  Future<Map<String, String>> configLinks() async {
    final rsp = await _invoke("config_links", "");
    final decoded = jsonDecode(rsp);
    if (decoded is! Map) {
      return {};
    }
    return decoded.map((key, value) => MapEntry("$key", "$value"));
  }

  Future<Map<String, dynamic>> appConfig() async {
    final rsp = await _invoke("app_config", "");
    final decoded = jsonDecode(rsp);
    if (decoded is! Map) {
      return {};
    }
    return Map<String, dynamic>.from(decoded);
  }

  Future<String> loadProperty(String propertyKey) {
    return _invoke("load_property", propertyKey);
  }

  Future<String> getStartupImagePath() {
    return _invoke("get_startup_image_path", "");
  }

  Future saveStartupImage(String base64Data) {
    return _invoke("save_startup_image", base64Data);
  }

  Future deleteStartupImage() {
    return _invoke("delete_startup_image", "");
  }

  Future<ComicsResponse> comics(String slug, SortBy sortBy, int page) async {
    final rsp = await _invoke("comics", {
      "categories_slug": slug,
      "sort_by": sortBy.value,
      "page": page,
    });
    final response = ComicsResponse.fromJson(jsonDecode(rsp));
    for (final comic in response.content) {
      comic.sealed = matchComicSealedByRules(comic);
    }
    return response;
  }

  Future<ComicsResponse> comicSearch(
    String searchQuery,
    SortBy sortBy,
    int page,
  ) async {
    final rsp = await _invoke("comic_search", {
      "search_query": searchQuery,
      "sort_by": sortBy.value,
      "page": page,
    });
    final response = ComicsResponse.fromJson(jsonDecode(rsp));
    for (final comic in response.content) {
      comic.sealed = matchComicSealedByRules(comic);
    }
    return response;
  }

  Future<ComicsResponse> pageViewLog(int page) async {
    final rsp = await _invoke("page_view_log", page);
    return ComicsResponse.fromJson(jsonDecode(rsp));
  }

  Future<dynamic> deleteViewLogByComicId(int comicId) async {
    final rsp = await _invoke("delete_view_log_by_comic_id", comicId);
    return rsp;
  }

  Future<CategoriesResponse> categories() async {
    return CategoriesResponse.fromJson(
      jsonDecode(await _invoke("categories", "")),
    );
  }

  Future saveImageFileToGallery(String path) {
    return _callNative("saveImageFileToGallery", path);
  }

  Future saveProperty(String key, String v) {
    return _invoke("save_property", {"k": key, "v": v});
  }

  Future deleteProperty(String key) {
    return _invoke("delete_property", key);
  }

  Future<AlbumResponse> album(int id, {bool ignoreViewLog = false}) async {
    return AlbumResponse.fromJson(
      jsonDecode(
        await _invoke("album", {"id": id, "ignore_view_log": ignoreViewLog}),
      ),
    );
  }

  Future<ChapterResponse> chapter(int id) async {
    return ChapterResponse.fromJson(jsonDecode(await _invoke("chapter", id)));
  }

  Future<ChapterResponse> onlineChapter(
    AlbumResponse album,
    int chapterId,
  ) async {
    if (!_usesAndroidReaderFallback) return chapter(chapterId);
    final albumId = album.id;
    final key = (albumId, chapterId);
    final cached = _pageOrders.remove(key);
    final generation = _orderGeneration;
    ChapterResponse? core;
    List<String> names;
    if (cached != null && cached.expires > _chapterClock.elapsed) {
      _pageOrders[key] = cached;
      names = cached.names;
    } else {
      try {
        core = await chapter(chapterId);
      } on StateError catch (error) {
        // The official core reports an empty response in this exact form.
        if (error.message != 'EOF while parsing a value at line 1 column 0') {
          rethrow;
        }
      }
      if (core != null && core.images.isNotEmpty) return core;

      final raw = await _callNative('readerChapterPages', {
        'album': albumId,
        'chapter': chapterId,
        'proxy': _readerProxy,
      }, const Duration(seconds: 25));
      names = List<String>.from(jsonDecode(raw as String) as List);
      if (names.isEmpty && core != null) return core;
      if (names.any((name) => name.isEmpty))
        throw const FormatException('章节图片名称为空');
      if (names.isNotEmpty &&
          names.length <= 4096 &&
          generation == _orderGeneration) {
        _pageOrders[key] = (
          expires: _chapterClock.elapsed + const Duration(minutes: 2),
          names: names,
        );
        if (_pageOrders.length > 8) _pageOrders.remove(_pageOrders.keys.first);
      }
    }
    final series = core?.series;
    return ChapterResponse(
      id: chapterId,
      series: series == null || series.isEmpty ? album.series : series,
      tags: core?.tags ?? album.tags.join(' / '),
      name:
          core?.name ??
          album.series
              .where((item) => item.id == chapterId)
              .firstOrNull
              ?.name ??
          album.name,
      seriesId: albumId,
      isFavorite: core?.isFavorite ?? album.isFavorite,
      liked: core?.liked ?? album.liked,
      images: [
        for (var i = 0; i < names.length; i++)
          'jasmine-reader:${jsonEncode([albumId, chapterId, i, names[i]])}',
      ],
    );
  }

  bool get _usesAndroidReaderFallback =>
      Platform.isAndroid ||
      (kDebugMode &&
          debugDefaultTargetPlatformOverride == TargetPlatform.android);

  Map<String, dynamic> _readerPage(int chapter, String key) {
    final parts = jsonDecode(key.substring('jasmine-reader:'.length)) as List;
    if (parts.length != 4 || parts[1] != chapter)
      throw const FormatException('无效的阅读页');
    return {
      'album': parts[0],
      'chapter': chapter,
      'index': parts[2],
      'name': parts[3],
    };
  }

  Future<CommentPage> forum(String? mode, int? aid, int? uid, int page) async {
    return CommentPage.fromJson(
      jsonDecode(
        await _invoke("forum", {
          "mode": mode,
          "aid": aid,
          "uid": uid,
          "page": page,
        }),
      ),
    );
  }

  Future<Favorite> favorites(int folderId, int page, String o) async {
    return Favorite.fromJson(
      jsonDecode(
        await _invoke("favorites", {
          "folder_id": folderId,
          "page": page,
          "o": o,
        }),
      ),
    );
  }

  Future<Favorite> favoritesForExport(int folderId, int page, String o) async {
    return Favorite.fromJson(
      jsonDecode(
        await _invoke("favorites_for_export", {
          "folder_id": folderId,
          "page": page,
          "o": o,
        }),
      ),
    );
  }

  Future<String> writeFavoritesXlsx(
    String dir,
    List<Map<String, dynamic>> rows, {
    String? filenameHint,
  }) async {
    // Spreadsheet rows contain scalar cells. Preserve the submitted values
    // while another background job holds the encoder/FFI slot.
    final params = <String, dynamic>{
      "dir": dir,
      "rows": [for (final row in rows) Map<String, dynamic>.of(row)],
    };
    if (filenameHint != null && filenameHint.isNotEmpty) {
      params["filename_hint"] = filenameHint;
    }
    return jsonDecode(await _invoke("write_favorites_xlsx", params));
  }

  Future<Favorite> favorite() async {
    return Favorite.fromJson(jsonDecode(await _invoke("favorite", "")));
  }

  Future<ActionResponse> setFavorite(int aid) async {
    return ActionResponse.fromJson(
      jsonDecode(await _invoke("set_favorite", aid)),
    );
  }

  Future createFavoriteFolder(String name) async {
    return _invoke("create_favorite_folder", name);
  }

  Future deleteFavoriteFolder(int folderId) async {
    return _invoke("delete_favorite_folder", folderId);
  }

  Future comicFavoriteFolderMove(int comicId, int folderId) async {
    return _invoke("comic_favorite_folder_move", [comicId, folderId]);
  }

  Future renameFavoriteFolder(int folderId, String name) async {
    return _invoke("rename_favorite_folder", ["$folderId", name]);
  }

  Future<GamePage> games(int page) async {
    return GamePage.fromJson(jsonDecode(await _invoke("games", page)));
  }

  Future<void> updateViewLog(
    int id,
    int lastViewChapterId,
    int lastViewPage,
  ) async {
    // Readers coalesce progress via DebouncedWriter; the shared scheduler
    // bounds remaining writes and serializes them with delete/clear.
    await _invoke("update_view_log", {
      "id": id,
      "last_view_chapter_id": lastViewChapterId,
      "last_view_page": lastViewPage,
    });
  }

  Future<ViewLog?> findViewLog(int id) async {
    final map = jsonDecode(await _invoke("find_view_log", id));
    if (map == null) {
      return null;
    }
    return ViewLog.fromJson(map);
  }

  Future cleanAllCache() async {
    return _changingImageStorage(() async {
      await _invoke('clean_all_cache', 'params');
      if (Platform.isAndroid) await _callNative('clearReaderPages');
    });
  }

  Future<String> jm3x4Cover(int comicId) {
    return _coverImagePaths.getOrLoad((
      'jm_3x4_cover',
      comicId,
    ), () => _invoke('jm_3x4_cover', comicId));
  }

  Future<String> jmSquareCover(int comicId) {
    return _coverImagePaths.getOrLoad((
      'jm_square_cover',
      comicId,
    ), () => _invoke('jm_square_cover', comicId));
  }

  Future<String> jmPageImage(int id, String imageName) {
    if (imageName.startsWith("jasmine-offline:")) {
      return offlineDownloads.pageFile(id, imageName);
    }
    if (imageName.startsWith('jasmine-reader:')) {
      final key = (id, imageName);
      final args = _readerPage(id, imageName);
      return _pageImagePaths.getOrLoad(key, () async {
        try {
          return await _callNative(
                'readerPageFile',
                {...args, 'proxy': _readerProxy},
                const Duration(seconds: 35),
                key,
                (key, _imageStorageGeneration, _readerProxyRevision),
              )
              as String;
        } on PlatformException catch (error) {
          if (error.code == 'reader_order_changed') {
            invalidatePageOrder(args['album'] as int, id);
          }
          rethrow;
        }
      });
    }
    return _pageImagePaths.getOrLoad((
      id,
      imageName,
    ), () => _invoke("jm_page_image", {"id": id, "image_name": imageName}));
  }

  Future<String?> cachedJmPageImage(int id, String imageName) async {
    if (imageName.startsWith('jasmine-offline:')) {
      return offlineDownloads.pageFile(id, imageName);
    }
    return _pageImagePaths.getCached((id, imageName));
  }

  Future deleteJmPageImageCache(int id, String imageName) {
    _pageImagePaths.invalidate((id, imageName));
    readerImageDimensions.invalidate(id, imageName);
    if (imageName.startsWith('jasmine-reader:')) {
      final key = (id, imageName);
      _scheduler.invalidateShared((
        key,
        _imageStorageGeneration,
        _readerProxyRevision,
      ));
      return _callNative(
        'deleteReaderPage',
        _readerPage(id, imageName),
        null,
        key,
      );
    }
    if (imageName.startsWith("jasmine-offline:")) return Future<void>.value();
    return _invoke("delete_jm_page_image_cache", {
      "id": id,
      "image_name": imageName,
    });
  }

  Future<String> jmPhotoImage(String imageName) {
    return _invoke("jm_photo_image", imageName);
  }

  Future<ImageSize> imageSize(String path) async {
    return ImageSize.fromJson(jsonDecode(await _invoke("image_size", path)));
  }

  Future httpGet(String versionUrl) {
    return _invoke("http_get", versionUrl);
  }

  Future<String> loadApiHost() {
    return _invoke("load_api_host", "");
  }

  Future<String> loadCdnHost() {
    return _invoke("load_cdn_host", "");
  }

  Future saveApiHost(String choose) {
    return _invoke("save_api_host", choose);
  }

  Future saveCdnHost(String choose) {
    return _invoke("save_cdn_host", choose);
  }

  Future<HostOptions> loadApiHostOptions() async {
    return HostOptions.fromJson(
      Map<String, dynamic>.from(
        jsonDecode(await _invoke("load_api_host_options", "")),
      ),
    );
  }

  Future<HostOptions> loadCdnHostOptions() async {
    return HostOptions.fromJson(
      Map<String, dynamic>.from(
        jsonDecode(await _invoke("load_cdn_host_options", "")),
      ),
    );
  }

  Future<String> addApiHostCustom(String host) {
    return _invoke("add_api_host_custom", host);
  }

  Future removeApiHostCustom(String host) {
    return _invoke("remove_api_host_custom", host);
  }

  Future<String> addCdnHostCustom(String host) {
    return _invoke("add_cdn_host_custom", host);
  }

  Future removeCdnHostCustom(String host) {
    return _invoke("remove_cdn_host_custom", host);
  }

  Future<UpdateShuntsResult> updateShunts() async {
    return UpdateShuntsResult.fromJson(
      Map<String, dynamic>.from(jsonDecode(await _invoke("update_shunts", ""))),
    );
  }

  Future<PreLoginResponse> preLogin() async {
    return PreLoginResponse.fromJson(
      jsonDecode(await _invoke("pre_login", "")),
    );
  }

  Future<SelfInfo> login(String username, String password) async {
    return SelfInfo.fromJson(
      jsonDecode(
        await _invoke("login", {"username": username, "password": password}),
      ),
    );
  }

  Future logout() async {
    await _invoke("logout", {});
  }

  Future<CommentResponse> commentResponse(int aid, String comment) async {
    return CommentResponse.fromJson(
      jsonDecode(await _invoke("comment", {"aid": aid, "comment": comment})),
    );
  }

  Future<CommentResponse> comment(int aid, String comment) async {
    return CommentResponse.fromJson(
      jsonDecode(await _invoke("comment", {"aid": aid, "comment": comment})),
    );
  }

  Future<CommentResponse> childComment(
    int aid,
    String comment,
    int? commentId,
  ) async {
    return CommentResponse.fromJson(
      jsonDecode(
        await _invoke("child_comment", {
          "aid": aid,
          "comment": comment,
          "comment_id": commentId,
        }),
      ),
    );
  }

  Future<String> loadUsername() {
    return _invoke("load_username", "");
  }

  Future<String> loadLastLoginUsername() {
    return _invoke("loadLastLoginUsername", "");
  }

  Future<String> loadPassword() {
    return _invoke("load_password", "");
  }

  Future clearViewLog() {
    return _invoke("clear_view_log", "");
  }

  Future<List<SearchHistory>> lastSearchHistories(int count) async {
    return List.of(
      jsonDecode(await _invoke("last_search_histories", "$count")),
    ).map((e) => SearchHistory.fromJson(e)).toList().cast<SearchHistory>();
  }

  /// 下载列表
  Future<List<DownloadAlbum>> allDownloads() async {
    final raw = await _invokeRaw("all_downloads", "");
    List<DownloadAlbum> decode() => (jsonDecode(_responseData(raw)) as List)
        .map((row) => DownloadAlbum.fromJson(row))
        .toList();
    return raw.length > 64 * 1024 ? await Isolate.run(decode) : decode();
  }

  Future<({int count, int downloaded, int total})> downloadProgress() async {
    final String raw = await _invokeRaw("all_downloads", "");
    return Isolate.run(() {
      var count = 0, downloaded = 0, total = 0;
      for (final row in jsonDecode(_responseData(raw)) as List) {
        if (row['dl_status'] != 0) continue;
        count++;
        downloaded += row['dled_image_count'] as int;
        total += row['image_count'] as int;
      }
      return (count: count, downloaded: downloaded, total: total);
    });
  }

  /// 寻找下载
  Future<DownloadCreate?> downloadById(int id) async {
    var map = jsonDecode(await _invoke("download_by_id", "$id"));
    if (map == null) {
      return map;
    }
    return DownloadCreate.fromJson(map);
  }

  /// 创建下载
  Future<dynamic> createDownload(DownloadCreate create) async {
    return _invoke("create_download", create);
  }

  /// 下载图片列表
  Future<List<DlImage>> dlImageByChapterId(int id) async {
    return List.of(
      jsonDecode(await _invoke("dl_image_by_chapter_id", "$id")),
    ).map((e) => DlImage.fromJson(e)).toList().cast<DlImage>();
  }

  Future<dynamic> deleteDownload(int id) async {
    return _invoke("delete_download", id);
  }

  Future<dynamic> renewAllDownloads() async {
    return _invoke("renew_all_downloads", "");
  }

  /// 获取安卓的屏幕刷新率
  Future<List<String>> loadAndroidModes() async {
    return List.of(
      await _callNative("androidGetModes"),
    ).map((e) => "$e").toList();
  }

  /// 设置安卓的屏幕刷新率
  Future setAndroidMode(String androidDisplayMode) {
    return _channel.invokeMethod("androidSetMode", {
      "mode": androidDisplayMode,
    });
  }

  /// 获取安卓的版本
  Future<int> androidGetVersion() async {
    if (Platform.isAndroid) {
      return await _callNative("androidGetVersion", {});
    }
    return 0;
  }

  bool get _supportDownloadNotification {
    final os = Platform.operatingSystem;
    return os == 'android' || os == 'ohos';
  }

  Future<bool> showDownloadNotification({
    required String title,
    required String text,
    required int progress,
    required int max,
  }) async {
    if (!_supportDownloadNotification) {
      return false;
    }
    final result = await _channel.invokeMethod("showDownloadNotification", {
      "title": title,
      "text": text,
      "progress": progress,
      "max": max,
    });
    return result == true;
  }

  Future<void> cancelDownloadNotification() async {
    if (!_supportDownloadNotification) {
      return;
    }
    await _channel.invokeMethod("cancelDownloadNotification", {});
  }

  Future export_jm_jpegs(List<int> idList, String path, bool deleteExported) {
    return _invoke("export_jm_jpegs", {
      "comic_id": idList,
      "dir": path,
      "delete_exported": deleteExported,
    });
  }

  Future export_jm_zip(List<int> idList, String path, bool deleteExported) {
    return _invoke("export_jm_zip", {
      "comic_id": idList,
      "dir": path,
      "delete_exported": deleteExported,
    });
  }

  Future export_jm_zip_single(
    int id,
    String folder,
    String? rename,
    bool deleteExported,
  ) {
    return _invoke("export_jm_zip_single", {
      "id": id,
      "folder": folder,
      "rename": rename,
      "delete_exported": deleteExported,
    });
  }

  Future export_jm_jpegs_zip_single(
    int id,
    String folder,
    String? rename,
    bool deleteExported,
  ) {
    return _invoke("export_jm_jpegs_zip_single", {
      "id": id,
      "folder": folder,
      "rename": rename,
      "delete_exported": deleteExported,
    });
  }

  Future export_jm_jmi(List<int> idList, String path, bool deleteExported) {
    return _invoke("export_jm_jmi", {
      "comic_id": idList,
      "dir": path,
      "delete_exported": deleteExported,
    });
  }

  Future export_jm_jmi_single(
    int id,
    String folder,
    String? rename,
    bool deleteExported,
  ) {
    return _invoke("export_jm_jmi_single", {
      "id": id,
      "folder": folder,
      "rename": rename,
      "delete_exported": deleteExported,
    });
  }

  Future export_cbzs_zip_single(
    int id,
    String folder,
    String? rename,
    bool deleteExported,
  ) {
    return _invoke("export_cbzs_zip_single", {
      "id": id,
      "folder": folder,
      "rename": rename,
      "delete_exported": deleteExported,
    });
  }

  Future export_jm_pdf(int id, String folder, bool deleteExported) {
    return _invoke("export_jm_pdf", {
      "comic_id": [id],
      "dir": folder,
      "delete_exported": deleteExported,
    });
  }

  Future export_jm_pdf2(int id, String folder, bool deleteExported) {
    return _invoke("export_jm_pdf2", {
      "comic_id": [id],
      "dir": folder,
      "delete_exported": deleteExported,
    });
  }

  Future export_jm_epub(List<int> idList, String path, bool deleteExported) {
    return _invoke("export_jm_epub", {
      "comic_id": idList,
      "dir": path,
      "delete_exported": deleteExported,
    });
  }

  Future export_jm_epub_single(
    int id,
    String folder,
    String? rename,
    bool deleteExported,
  ) {
    return _invoke("export_jm_epub_single", {
      "id": id,
      "folder": folder,
      "rename": rename,
      "delete_exported": deleteExported,
    });
  }

  Future import_jm_zip(String path) {
    debugPrient(path);
    return _invoke("import_jm_zip", path);
  }

  Future import_jm_jmi(String path) {
    debugPrient(path);
    return _invoke("import_jm_jmi", path);
  }

  Future import_jm_dir(String path) {
    debugPrient(path);
    return _invoke("import_jm_dir", path);
  }

  Future<IsPro> isPro() async {
    return IsPro.fromJson(jsonDecode(await _invoke("is_pro", "")));
  }

  Future<ProInfoAll> proInfoAll() async {
    return ProInfoAll.fromJson(jsonDecode(await _invoke("pro_info_all", "")));
  }

  Future reloadPro() {
    return _invoke("reload_pro", "");
  }

  Future inputCdKey(String cdKey) {
    return _invoke("input_cd_key", cdKey);
  }

  Future<String> referralCall(String payload) {
    return _invoke("referral_call", payload);
  }

  Future checkPat(String accessKey) {
    return _invoke("check_pat", accessKey);
  }

  Future bindPatAccount(String accessKey, String username) {
    return _invoke(
      "bind_pat",
      jsonEncode({"access_key": accessKey, "username": username}),
    );
  }

  Future reloadPatAccount() {
    return _invoke("reload_pat_account", "");
  }

  Future clearPat() {
    return _invoke("clear_pat", "");
  }

  Future<int> load_download_thread() async {
    return (int.tryParse(await _invoke("load_download_thread", "")) ?? 1).clamp(
      1,
      5,
    );
  }

  Future set_download_thread(int count) {
    return _invoke("set_download_thread", "${count}");
  }

  Future clearAllSearchLog() {
    return _invoke("clear_all_search_log", "");
  }

  Future clearASearchLog(String log) {
    return _invoke("clear_a_search_log", log);
  }

  Future<String> setProxy(String url) async {
    final result = await _invoke('set_proxy', url);
    _updateReaderProxy(url);
    return result;
  }

  Future<String> getProxy() async {
    final proxy = await _invoke('get_proxy', '');
    _updateReaderProxy(proxy);
    return proxy;
  }

  void _updateReaderProxy(String proxy) {
    if (_readerProxy == proxy) return;
    _readerProxy = proxy;
    _readerProxyRevision++;
    _pageOrders.clear();
    _orderGeneration++;
  }

  Future webDavSync(dynamic params) {
    return _invoke("sync_webdav", params);
  }

  Future<String> iosGetDocumentDir() async {
    return await _callNative("iosGetDocumentDir");
  }

  Future<String> androidDefaultExportsDir() async {
    return await _callNative("androidDefaultExportsDir");
  }

  Future<String> getDownloadAndExportTo() async {
    return await _invoke("get_download_and_export_to", "");
  }

  Future<String> getHomeDir() async {
    return await _invoke("getHomeDir", "");
  }

  Future setDownloadAndExportTo(String path) async {
    return _changingImageStorage(
      () => _invoke("set_download_and_export_to", path),
    );
  }

  Future<int> ping(String idx) async {
    debugPrient("PING API $idx");
    return int.parse(await _invoke("ping_server", idx));
  }

  Future<int> pingCdn(String idx) async {
    debugPrient("PING CDN $idx");
    return int.parse(await _invoke("ping_cdn", idx));
  }

  Future mkdirs(String path) {
    return _invoke("mkdirs", path);
  }

  Future androidMkdirs(String path) async {
    return await _callNative("androidMkdirs", path);
  }

  Future<String> picturesDir() async {
    return await _callNative("picturesDir");
  }

  Future<String> copyPictureToFolder(String folder, String path) async {
    return await _invoke("copyPictureToFolder", {
      "folder": folder,
      "path": path,
    });
  }

  Future<String> getProServerName() async {
    return await _invoke("get_pro_server_name", "");
  }

  Future setProServerName(String serverName) async {
    return await _invoke("set_pro_server_name", serverName);
  }

  Future<bool> verifyAuthentication() async {
    return await _callNative("verifyAuthentication");
  }

  Future<String> daily(int uid) {
    return _invoke("daily", uid);
  }

  Future<WeekData> week(int page) async {
    return WeekData.fromJson(jsonDecode(await _invoke("week", {"page": page})));
  }

  Future<WeekFilterResponse> weekFilter(
    String categoryId,
    String typeId,
    int page,
  ) async {
    return WeekFilterResponse.fromJson(
      jsonDecode(
        await _invoke("week_filter", {
          "category_id": categoryId,
          "type_id": typeId,
          "page": page,
        }),
      ),
    );
  }
}

class _Response {
  late String errorMessage;
  late String responseData;

  _Response.fromJson(Map json) {
    errorMessage = json["error_message"];
    responseData = json["response_data"];
  }
}
