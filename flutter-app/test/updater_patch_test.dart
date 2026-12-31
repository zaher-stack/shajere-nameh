import 'package:bagzadeh_baneh/updater.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const installChannel = MethodChannel('bagzadeh/install');

  test('loads the installed package version from the Android channel once',
      () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var calls = 0;
    Updater.resetCurrentAppVersionForTesting();
    messenger.setMockMethodCallHandler(installChannel, (call) async {
      calls++;
      expect(call.method, 'getVersionName');
      return '1.16.9';
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(installChannel, null);
      Updater.resetCurrentAppVersionForTesting();
    });

    expect(await Updater.loadAppVersion(), '1.16.9');
    expect(Updater.currentAppVersion, '1.16.9');
    expect(await Updater.loadAppVersion(), '1.16.9');
    expect(calls, 1);
  });

  test('falls back to APP_VERSION if the native channel has no version',
      () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    Updater.resetCurrentAppVersionForTesting();
    messenger.setMockMethodCallHandler(installChannel, (call) async => null);
    addTearDown(() {
      messenger.setMockMethodCallHandler(installChannel, null);
      Updater.resetCurrentAppVersionForTesting();
    });

    const buildVersion =
        String.fromEnvironment('APP_VERSION', defaultValue: '0.0.0');
    expect(Updater.currentAppVersion, buildVersion);
    expect(await Updater.loadAppVersion(), buildVersion);
  });

  test('compares releases against the installed package version', () {
    final savedAppVersion = Updater.currentAppVersion;
    addTearDown(() => Updater.setCurrentAppVersionForTesting(savedAppVersion));

    Updater.setCurrentAppVersionForTesting('1.16.9');
    expect(Updater.isApkUpdateAvailable('1.16.9'), isFalse,
        reason:
            'installing the full 1.16.9 APK must not re-trigger release 1.16.9');
    expect(Updater.isApkUpdateAvailable('1.16.10'), isTrue);

    Updater.setCurrentAppVersionForTesting('1.16.10');
    expect(Updater.isApkUpdateAvailable('1.16.10'), isFalse);
    expect(Updater.isApkUpdateAvailable('1.16.9'), isFalse);
  });

  test('plans a contiguous verified patch chain to the exact target version',
      () {
    final chain = Updater.buildPatchChain(
      fromVersion: '1.16.6',
      targetVersion: '1.16.8',
      patches: <String, Map<String, dynamic>>{
        '1.16.6': <String, dynamic>{
          'url': 'https://example.test/6-7.bsdiff',
          'size': 100,
          'toVersion': '1.16.7',
          'toSha256': 'a' * 64,
        },
        '1.16.7': <String, dynamic>{
          'url': 'https://example.test/7-8.bsdiff',
          'size': 200,
          'fromVersion': '1.16.7',
          'toVersion': '1.16.8',
          'fromSha256': 'a' * 64,
          'toSha256': 'b' * 64,
        },
      },
    );

    expect(chain, isNotNull);
    expect(chain!.map((patch) => patch['fromVersion']),
        <String>['1.16.6', '1.16.7']);
    expect(
        chain.map((patch) => patch['toVersion']), <String>['1.16.7', '1.16.8']);
    expect(
        chain.fold<int>(0, (sum, patch) => sum + (patch['size'] as int)), 300);
  });

  test('infers the next version for legacy patch metadata', () {
    final chain = Updater.buildPatchChain(
      fromVersion: '1.16.6',
      targetVersion: '1.16.8',
      patches: <String, Map<String, dynamic>>{
        '1.16.6': <String, dynamic>{
          'url': 'https://example.test/6-7.bsdiff',
          'size': 100,
        },
        '1.16.7': <String, dynamic>{
          'url': 'https://example.test/7-8.bsdiff',
          'size': 200,
          'toVersion': '1.16.8',
        },
      },
    );

    expect(chain, isNotNull);
    expect(chain!.map((patch) => patch['toVersion']),
        <String>['1.16.7', '1.16.8']);
  });

  test('refuses incomplete, mislabelled, or overshooting patch chains', () {
    expect(
      Updater.buildPatchChain(
        fromVersion: '1.16.6',
        targetVersion: '1.16.8',
        patches: <String, Map<String, dynamic>>{
          '1.16.6': <String, dynamic>{
            'url': 'https://example.test/6-7.bsdiff',
            'size': 100,
            'toVersion': '1.16.7',
          },
        },
      ),
      isNull,
    );

    expect(
      Updater.buildPatchChain(
        fromVersion: '1.16.6',
        targetVersion: '1.16.8',
        patches: <String, Map<String, dynamic>>{
          '1.16.6': <String, dynamic>{
            'url': 'https://example.test/wrong-source.bsdiff',
            'size': 100,
            'fromVersion': '1.16.5',
            'toVersion': '1.16.8',
          },
        },
      ),
      isNull,
    );

    expect(
      Updater.buildPatchChain(
        fromVersion: '1.16.6',
        targetVersion: '1.16.8',
        patches: <String, Map<String, dynamic>>{
          '1.16.6': <String, dynamic>{
            'url': 'https://example.test/overshooting.bsdiff',
            'size': 100,
            'toVersion': '1.16.9',
          },
        },
      ),
      isNull,
    );
  });

  test('automatic delta update requires a valid final SHA-256', () {
    final savedVersion = Updater.apkVersionLatest;
    final savedHash = Updater.apkSha256;
    final savedPatches = Updater.apkPatches;
    final savedAppVersion = Updater.currentAppVersion;
    addTearDown(() {
      Updater.apkVersionLatest = savedVersion;
      Updater.apkSha256 = savedHash;
      Updater.apkPatches = savedPatches;
      Updater.setCurrentAppVersionForTesting(savedAppVersion);
    });

    Updater.setCurrentAppVersionForTesting('1.16.9');
    Updater.apkVersionLatest = '1.16.10';
    Updater.apkSha256 = 'b' * 64;
    Updater.apkPatches = <String, Map<String, dynamic>>{
      '1.16.8': <String, dynamic>{
        'url': 'https://example.test/8-9.bsdiff',
        'size': 100,
        'fromVersion': '1.16.8',
        'toVersion': '1.16.9',
        'fromSha256': '0' * 64,
        'sha256': 'd' * 64,
        'toSha256': 'a' * 64,
      },
      '1.16.9': <String, dynamic>{
        'url': 'https://example.test/9-10.bsdiff',
        'size': 123,
        'fromVersion': '1.16.9',
        'toVersion': '1.16.10',
        'fromSha256': 'a' * 64,
        'sha256': 'c' * 64,
        'toSha256': 'b' * 64,
      },
    };

    expect(Updater.canDeltaUpdateFromCurrent, isTrue);
    expect(Updater.deltaSizeForCurrent(), 123);

    Updater.apkPatches['1.16.9']!.remove('toSha256');
    Updater.apkSha256 = '';
    expect(Updater.canDeltaUpdateFromCurrent, isFalse);
    expect(Updater.deltaSizeForCurrent(), isNull);

    Updater.apkPatches['1.16.9']!['toSha256'] = 'not-a-sha';
    expect(Updater.canDeltaUpdateFromCurrent, isFalse);
  });

  test('a patch chain larger than the full APK is not usable', () {
    final savedVersion = Updater.apkVersionLatest;
    final savedHash = Updater.apkSha256;
    final savedSize = Updater.apkSizeBytes;
    final savedPatches = Updater.apkPatches;
    final savedAppVersion = Updater.currentAppVersion;
    addTearDown(() {
      Updater.apkVersionLatest = savedVersion;
      Updater.apkSha256 = savedHash;
      Updater.apkSizeBytes = savedSize;
      Updater.apkPatches = savedPatches;
      Updater.setCurrentAppVersionForTesting(savedAppVersion);
    });

    Updater.setCurrentAppVersionForTesting('1.17.29');
    Updater.apkVersionLatest = '1.17.30';
    Updater.apkSha256 = 'a' * 64;
    Updater.apkSizeBytes = 1000;
    Updater.apkPatches = <String, Map<String, dynamic>>{
      '1.17.29': <String, dynamic>{
        'url': 'https://example.test/patch-1.17.29.bsdiff',
        'size': 1500,
        'fromVersion': '1.17.29',
        'toVersion': '1.17.30',
        'fromSha256': 'c' * 64,
        'sha256': 'b' * 64,
        'toSha256': 'a' * 64,
      },
    };
    expect(Updater.canDeltaUpdateFromCurrent, isFalse);
    expect(Updater.deltaSizeForCurrent(), isNull);
  });
  test('pickAbiEntry selects per-abi url/sha/size/patches', () {
    final meta = <String, dynamic>{
      'apkByAbi': {
        'arm64-v8a': {
          'url': 'https://x/arm.apk',
          'sha256': 'a' * 64,
          'size': 123,
        },
        'armeabi-v7a': {
          'url': 'https://x/v7.apk',
          'sha256': 'b' * 64,
          'size': 456,
        },
      },
      'apkPatchesByAbi': {
        'arm64-v8a': {
          '1.17.35': {'url': 'https://x/p.bsdiff', 'size': 10},
        },
      },
    };
    final e = Updater.pickAbiEntry(meta, 'arm64-v8a');
    expect(e, isNotNull);
    expect(e!['url'], 'https://x/arm.apk');
    expect(e['sha256'], 'a' * 64);
    expect(e['size'], 123);
    expect((e['patches'] as Map).keys, ['1.17.35']);
    expect(Updater.pickAbiEntry(meta, 'x86_64'), isNull);
    expect(Updater.pickAbiEntry(meta, null), isNull);
    expect(Updater.pickAbiEntry(<String, dynamic>{}, 'arm64-v8a'), isNull);
  });

}
