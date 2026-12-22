import 'package:matrix/matrix.dart';

extension LocalRoomName on Room {
  static const _key = 'im.vextera.local_room_name';

  String? get localName {
    final name = roomAccountData[_key]?.content.tryGet<String>('name')?.trim();
    return name == null || name.isEmpty ? null : name;
  }

  String vexteraDisplayname([
    MatrixLocalizations i18n = const MatrixDefaultLocalizations(),
  ]) => localName ?? getLocalizedDisplayname(i18n);

  Future<void> setLocalName(String? name) => client.setAccountDataPerRoom(
    client.userID!,
    id,
    _key,
    {'name': name?.trim() ?? ''},
  );
}
