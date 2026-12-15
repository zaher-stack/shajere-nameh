import 'package:bagzadeh_baneh/updater.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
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
    addTearDown(() {
      Updater.apkVersionLatest = savedVersion;
      Updater.apkSha256 = savedHash;
      Updater.apkPatches = savedPatches;
    });

    Updater.apkVersionLatest = '1.16.9';
    Updater.apkSha256 = 'b' * 64;
    Updater.apkPatches = <String, Map<String, dynamic>>{
      '1.16.8': <String, dynamic>{
        'url': 'https://example.test/8-9.bsdiff',
        'size': 123,
        'toVersion': '1.16.9',
        'sha256': 'c' * 64,
        'toSha256': 'b' * 64,
      },
    };

    expect(Updater.canDeltaUpdateFromCurrent, isTrue);
    expect(Updater.deltaSizeForCurrent(), 123);

    Updater.apkPatches['1.16.8']!.remove('toSha256');
    Updater.apkSha256 = '';
    expect(Updater.canDeltaUpdateFromCurrent, isFalse);
    expect(Updater.deltaSizeForCurrent(), isNull);

    Updater.apkPatches['1.16.8']!['toSha256'] = 'not-a-sha';
    expect(Updater.canDeltaUpdateFromCurrent, isFalse);
  });
}
