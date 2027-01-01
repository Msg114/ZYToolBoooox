import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

import '../../data/api/oss_api.dart';
import '../../data/api/user_profile_api.dart';
import '../../data/models/user_profile.dart';
import '../storage/session_manager.dart';
import '../util/urls.dart';

/// 插件个人信息宿主服务：读取/更新 zytbapi 资料、选择并上传头像。
///
/// 签名、登录 token 与 OSS 上传都留在宿主侧，插件只调用 RPC。
class PluginProfileService {
  PluginProfileService._();

  static Future<Map<String, Object?>> getProfile({
    required String school,
    required String userId,
    String apiBaseUrl = '',
  }) async {
    final profile = await UserProfileApi.getUserInfo(
      school: school,
      userId: userId,
    );
    return _toJson(profile, apiBaseUrl: apiBaseUrl);
  }

  static Future<Map<String, Object?>> updateProfile({
    required String school,
    required String userId,
    String apiBaseUrl = '',
    String? surname,
    String? name,
    String? picture,
  }) async {
    final current = await UserProfileApi.getUserInfo(
      school: school,
      userId: userId,
    );
    final nextSurname = surname ?? current.surname;
    final nextName = name ?? current.name;
    final nextPicture = picture ?? current.pictrue;
    final updated = current.copyWith(
      surname: nextSurname,
      name: nextName,
      pictrue: nextPicture,
    );
    await UserProfileApi.updateUserInfo(
      school: school,
      userId: userId,
      profile: updated,
      surname: nextSurname,
      name: nextName,
      picture: nextPicture,
    );
    final manager = SessionManager.instance;
    final account = manager.currentAccount;
    if (account != null) {
      await manager.editAccount(
        account,
        realName: updated.fullName,
        photo: nextPicture,
      );
    }
    return <String, Object?>{
      'saved': true,
      'profile': _toJson(updated, apiBaseUrl: apiBaseUrl),
    };
  }

  static Future<Map<String, Object?>> uploadAvatar({required String userId}) async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.image,
      withData: true,
      allowMultiple: false,
    );
    if (result == null || result.files.isEmpty) {
      return const <String, Object?>{'cancelled': true};
    }
    final picked = result.files.first;
    Uint8List? bytes = picked.bytes;
    if ((bytes == null || bytes.isEmpty) && picked.path != null) {
      bytes = await File(picked.path!).readAsBytes();
    }
    if (bytes == null || bytes.isEmpty) {
      throw const FormatException('无法读取所选头像文件');
    }
    if (bytes.length > 15 * 1024 * 1024) {
      throw const FormatException('头像文件过大（最大 15 MB）');
    }
    final lowerName = picked.name.toLowerCase();
    String extension = '.jpg';
    String mime = 'image/jpeg';
    if (lowerName.endsWith('.png')) {
      extension = '.png';
      mime = 'image/png';
    } else if (lowerName.endsWith('.webp')) {
      extension = '.webp';
      mime = 'image/webp';
    } else if (lowerName.endsWith('.gif')) {
      extension = '.gif';
      mime = 'image/gif';
    } else if (lowerName.endsWith('.bmp')) {
      extension = '.bmp';
      mime = 'image/bmp';
    } else if (lowerName.endsWith('.jpeg') || lowerName.endsWith('.jpg')) {
      extension = '.jpg';
      mime = 'image/jpeg';
    }
    final url = await OssApi.uploadBytes(
      bytes: bytes,
      fileName: 'avatar$extension',
      userId: userId,
      fc: 'note_v2',
      mime: mime,
    );
    return <String, Object?>{'cancelled': false, 'picture': url};
  }

  static Map<String, Object?> _toJson(
    UserProfile profile, {
    String apiBaseUrl = '',
  }) {
    final rawPicture = profile.pictrue;
    return <String, Object?>{
      'id': profile.id,
      'pictrue': rawPicture,
      'picture': rawPicture,
      'pictureUrl': userAvatarUrl(rawPicture, apiBaseUrl: apiBaseUrl),
      'userName': profile.userName,
      'number': profile.number,
      'name': profile.name,
      'surname': profile.surname,
      'fullName': profile.fullName,
      'gender': profile.gender,
      'enterSchoolYearGradeId': profile.enterSchoolYearGradeId,
      'classId': profile.classId,
      'enterSchoolYear': profile.enterSchoolYear,
      'gradeName': profile.gradeName,
      'className': profile.className,
      'credentialsType': profile.credentialsType,
      'idNumber': profile.idNumber,
      'brithDay': profile.brithDay,
      'birthplace': profile.birthplace,
      'nation': profile.nation,
      'homeAddress': profile.homeAddress,
      'mobile': profile.mobile,
      'telephone': profile.telephone,
      'schoolRollStatus': profile.schoolRollState,
      'schoolRollState': profile.schoolRollState,
      'state': profile.state,
    };
  }
}
