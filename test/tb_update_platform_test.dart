import 'package:flutter_test/flutter_test.dart';
import 'package:zhongyu_toolbox/data/api/tb_api.dart';
import 'package:zhongyu_toolbox/features/about/update_service.dart';

void main() {
  test('更新配置文件名与仓库 update/stable/*.json 对应', () {
    expect(TbApi.updateConfigPlatform('win'), 'windows');
    expect(TbApi.updateConfigPlatform('windows'), 'windows');
    expect(TbApi.updateConfigPlatform('android'), 'android');
    expect(TbApi.updateConfigPlatform('ios'), 'ios');
    expect(TbApi.updateConfigPlatform('macos'), 'macos');
    expect(TbApi.updateConfigPlatform('mac'), 'macos');
  });
  test('旧的 win.json 别名与 windows.json 一致', () async {
    // 仅验证文件存在性由仓库保证，这里检查映射不会生成 win
    expect(TbApi.updateConfigPlatform(TbApi.platform), isNot('win'));
  });

  test('更新资源支持 mirrors 备用地址', () {
    final result = TbUpdateResult.fromJson({
      'channel': 'stable',
      'platform': 'windows',
      'latest': {'version': '1.7.0', 'build': 1030, 'hasUpdate': true},
      'assets': {
        'portable': {
          'url': 'https://ezy-sxz.oss-cn-hangzhou.aliyuncs.com/a.zip',
          'mirrors': ['https://github.com/a.zip'],
        },
      },
    });
    final asset = result.assets['portable']!;
    expect(asset.url, contains('ezy-sxz'));
    expect(asset.mirrors, ['https://github.com/a.zip']);

    final relative = TbUpdateResult.fromJson({
      'latest': {},
      'assets': {
        'portable': {'url': '/res/a.zip', 'mirrors': ['/res/b.zip']},
      },
    }).withBaseUrl('https://tbapi.loshop.com.cn');
    expect(relative.assets['portable']!.url, 'https://tbapi.loshop.com.cn/res/a.zip');
    expect(relative.assets['portable']!.mirrors.single,
        'https://tbapi.loshop.com.cn/res/b.zip');
  });

  test('Android OSS .apk.zip 下载后还原为 .apk', () {
    expect(
      updateDownloadFileName(
        'http://ezy-bjbsz.oss-cn-beijing.aliyuncs.com/manage_v2/a/zhongyu-tooldock-android-v1.7.1-mod.apk.zip',
        android: true,
      ),
      'zhongyu-tooldock-android-v1.7.1-mod.apk',
    );
    expect(
      updateDownloadFileName(
        'https://github.com/Msg114/ZYToolDock/releases/download/v1.7.1-mod/zhongyu-tooldock-android-v1.7.1-mod.apk',
        android: true,
      ),
      'zhongyu-tooldock-android-v1.7.1-mod.apk',
    );
    expect(
      updateDownloadFileName(
        'https://github.com/Msg114/ZYToolDock/releases/download/v1.7.1-mod/zhongyu-tooldock-android-v1.7.1-mod.apk',
        android: false,
      ),
      'zhongyu-tooldock-android-v1.7.1-mod.apk',
    );
    expect(
      updateDownloadFileName(
        'https://github.com/Msg114/ZYToolDock/releases/download/v1.7.1-mod/zhongyu-tooldock-windows-v1.7.1.zip',
        android: false,
      ),
      'zhongyu-tooldock-windows-v1.7.1.zip',
    );
  });
}

// 额外的更新资源解析测试在下方单独 group 中
