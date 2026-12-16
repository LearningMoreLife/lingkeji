import 'package:flutter_test/flutter_test.dart';
import 'package:lingkeji/update/app_update_config.dart';
import 'package:lingkeji/update/app_update_manifest.dart';

Map<String, Object?> _valid() {
  return <String, Object?>{
    'version': '1.1.0',
    'released_at': '2026-12-15T10:00:00Z',
    'rollback': false,
    'notes': '## 修复\n- 记录筛选\n',
    'abi': <String, Object?>{
      'arm64-v8a': <String, Object?>{
        'code': 2002,
        'size': 19470077,
        'sha256': 'abc123',
        'urls': <String>[
          'https://bucket.example.com/releases/1.1.0/arm64-v8a.apk',
          'https://github.com/o/r/releases/download/v1.1.0/a.apk',
        ],
      },
      'armeabi-v7a': <String, Object?>{
        'code': 1002,
        'size': 17063007,
        'sha256': 'def456',
        'urls': <String>['https://bucket.example.com/releases/1.1.0/v7a.apk'],
      },
    },
  };
}

void main() {
  group('UpdateManifest.tryParse', () {
    test('读出每个 ABI 的版本号和地址', () {
      final UpdateManifest? manifest = UpdateManifest.tryParse(_valid());
      expect(manifest, isNotNull);
      expect(manifest!.version, '1.1.0');
      expect(manifest.rollback, isFalse);
      expect(manifest.artifacts['arm64-v8a']!.code, 2002);
      expect(manifest.artifacts['arm64-v8a']!.urls.length, 2);
    });

    test('按 ABI 挑包，未知 ABI 退回 arm64-v8a', () {
      final UpdateManifest manifest = UpdateManifest.tryParse(_valid())!;
      expect(manifest.artifactFor('armeabi-v7a')!.code, 1002);
      expect(manifest.artifactFor(null)!.code, 2002);
      expect(manifest.artifactFor('x86_64'), isNull);
    });

    test('结构不对返回 null；单个 ABI 坏只丢这一条', () {
      expect(UpdateManifest.tryParse(null), isNull);
      expect(UpdateManifest.tryParse('oops'), isNull);
      final Map<String, Object?> raw = _valid();
      (raw['abi']! as Map<String, Object?>)['x86_64'] = <String, Object?>{
        'code': '2002',
        'urls': <String>['https://example.com/a.apk'],
      };
      final UpdateManifest manifest = UpdateManifest.tryParse(raw)!;
      expect(manifest.artifacts.containsKey('x86_64'), isFalse);
      expect(manifest.artifacts.containsKey('arm64-v8a'), isTrue);
    });

    test('拒绝非 https 地址与非正 code', () {
      final Map<String, Object?> raw = _valid();
      (raw['abi']! as Map<String, Object?>)['arm64-v8a'] = <String, Object?>{
        'code': 2002,
        'urls': <String>['http://evil.example.com/a.apk'],
      };
      final UpdateManifest manifest = UpdateManifest.tryParse(raw)!;
      expect(manifest.artifacts.containsKey('arm64-v8a'), isFalse);

      final Map<String, Object?> zero = _valid();
      (zero['abi']! as Map<String, Object?>)['arm64-v8a'] = <String, Object?>{
        'code': 0,
        'urls': <String>['https://example.com/a.apk'],
      };
      expect(
        UpdateManifest.tryParse(zero)!.artifacts.containsKey('arm64-v8a'),
        isFalse,
      );
    });

    test('rollback 只有明确 true 才算', () {
      final Map<String, Object?> raw = _valid()..['rollback'] = 'true';
      expect(UpdateManifest.tryParse(raw)!.rollback, isFalse);
      final Map<String, Object?> yes = _valid()..['rollback'] = true;
      expect(UpdateManifest.tryParse(yes)!.rollback, isTrue);
    });
  });

  group('更新地址配置', () {
    test('配了哪几家就排哪几家，没配的源不占位', () {
      expect(
        buildManifestUrls(
          primary: 'https://s4.example.com/latest.json',
          cnb: '',
          r2: 'https://r2.example.com/latest.json',
          mirror: 'https://github.com/g/r/releases/latest/download/latest.json',
        ),
        <String>[
          'https://s4.example.com/latest.json',
          'https://r2.example.com/latest.json',
          'https://github.com/g/r/releases/latest/download/latest.json',
        ],
      );
      expect(
        buildManifestUrls(
          primary: '',
          cnb: '',
          r2: '',
          mirror: 'https://github.com/g/r/releases/latest/download/latest.json',
        ),
        <String>[
          'https://github.com/g/r/releases/latest/download/latest.json',
        ],
      );
    });

    test('默认兜底到灵课记公开仓库，下载页地址也是灵课记自己的', () {
      expect(manifestUrls, <String>[kMirrorManifestUrl]);
      expect(updateConfigured, isTrue);
      expect(
        kMirrorManifestUrl,
        'https://github.com/LearningMoreLife/lingkeji/releases/latest/download/latest.json',
      );
      expect(kDownloadPageUrl, 'https://learningmorelife.github.io/lingkeji/');
    });
  });

  group('shouldOfferUpdate', () {
    test('更高版本提示、相同版本不提示', () {
      expect(
        shouldOfferUpdate(
          currentCode: 1,
          highestSeenCode: 1,
          artifactCode: 2002,
          rollbackAllowed: false,
        ),
        isTrue,
      );
      expect(
        shouldOfferUpdate(
          currentCode: 2002,
          highestSeenCode: 2002,
          artifactCode: 2002,
          rollbackAllowed: true,
        ),
        isFalse,
      );
    });

    test('更低版本默认拒绝，rollback 才允许', () {
      expect(
        shouldOfferUpdate(
          currentCode: 2002,
          highestSeenCode: 2002,
          artifactCode: 2001,
          rollbackAllowed: false,
        ),
        isFalse,
      );
      expect(
        shouldOfferUpdate(
          currentCode: 2002,
          highestSeenCode: 2002,
          artifactCode: 2001,
          rollbackAllowed: true,
        ),
        isTrue,
      );
    });

    test('比见过的最高版本低时不允许推回旧版', () {
      expect(
        shouldOfferUpdate(
          currentCode: 1,
          highestSeenCode: 2002,
          artifactCode: 2001,
          rollbackAllowed: false,
        ),
        isFalse,
      );
    });
  });
}
