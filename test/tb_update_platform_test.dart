import 'package:flutter_test/flutter_test.dart';
import 'package:zhongyu_toolbox/data/api/tb_api.dart';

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
}
