import 'package:extera_next/config/app_settings.dart';

enum ReadReceiptStyle { checkmarks, avatars }

enum GroupReceiptAvatars { all, latest, hidden }

GroupReceiptAvatars get groupReceiptAvatars =>
    switch (AppSettings.groupReceiptAvatars.value) {
      'all' => GroupReceiptAvatars.all,
      'hidden' => GroupReceiptAvatars.hidden,
      _ => GroupReceiptAvatars.latest,
    };

ReadReceiptStyle get currentReadReceiptStyle {
  if (AppSettings.messageStyle.value == 'modern') {
    return ReadReceiptStyle.avatars;
  }
  return AppSettings.readReceiptsStyle.value == 'avatars'
      ? ReadReceiptStyle.avatars
      : ReadReceiptStyle.checkmarks;
}
