import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:memories/core/utils/media_share_service.dart';
import 'package:photo_manager/photo_manager.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('com.gab8mar.memories/media');
  late List<MethodCall> calls;
  late MediaShareService service;

  setUp(() {
    calls = <MethodCall>[];
    service = MediaShareService(channel: channel);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return true;
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  AssetEntity makeAsset({
    required String id,
    required int typeInt,
    String? mimeType,
  }) {
    return AssetEntity(
      id: id,
      typeInt: typeInt,
      width: 1080,
      height: 1920,
      mimeType: mimeType,
    );
  }

  test('does not invoke method channel for empty list', () async {
    await service.shareAssets(const []);
    expect(calls, isEmpty);
  });

  test('shares single photo with Compartir foto title', () async {
    final photo = makeAsset(
      id: '101',
      typeInt: AssetType.image.index,
      mimeType: 'image/jpeg',
    );

    await service.shareAssets([photo]);

    expect(calls, hasLength(1));
    expect(calls.single.method, 'shareMedia');
    final args = Map<String, Object?>.from(calls.single.arguments as Map);
    expect(args['title'], 'Compartir foto');
    final items = (args['items'] as List)
        .map((e) => Map<String, Object?>.from(e as Map))
        .toList();
    expect(items, [
      {
        'id': '101',
        'isVideo': false,
        'mimeType': 'image/jpeg',
        'path': null,
      },
    ]);
  });

  test('shares single video with Compartir video title', () async {
    final video = makeAsset(
      id: '202',
      typeInt: AssetType.video.index,
      mimeType: 'video/mp4',
    );

    await service.shareAssets([video]);

    expect(calls, hasLength(1));
    final args = Map<String, Object?>.from(calls.single.arguments as Map);
    expect(args['title'], 'Compartir video');
    final items = (args['items'] as List)
        .map((e) => Map<String, Object?>.from(e as Map))
        .toList();
    expect(items, [
      {
        'id': '202',
        'isVideo': true,
        'mimeType': 'video/mp4',
        'path': null,
      },
    ]);
  });

  test('shares multiple items with count title', () async {
    final assets = [
      makeAsset(
        id: '1',
        typeInt: AssetType.image.index,
        mimeType: 'image/jpeg',
      ),
      makeAsset(
        id: '2',
        typeInt: AssetType.image.index,
        mimeType: 'image/png',
      ),
      makeAsset(
        id: '3',
        typeInt: AssetType.video.index,
        mimeType: 'video/mp4',
      ),
    ];

    await service.shareAssets(assets);

    expect(calls, hasLength(1));
    final args = Map<String, Object?>.from(calls.single.arguments as Map);
    expect(args['title'], 'Compartir 3 elementos');
    final items = (args['items'] as List)
        .map((e) => Map<String, Object?>.from(e as Map))
        .toList();
    expect(items, hasLength(3));
    expect(items[0]['isVideo'], isFalse);
    expect(items[2]['isVideo'], isTrue);
  });
}
