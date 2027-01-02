import 'package:matrix/matrix.dart';

extension EventPreview on Event {
  /// SDK 21 formats synchronously using only members already in memory.
  Future<String> localizedPreview(
    MatrixLocalizations locals, {
    required bool withSenderNamePrefix,
    required bool removeMarkdown,
  }) async {
    if (redacted) {
      await redactedBecause?.fetchSenderUser();
    } else if (withSenderNamePrefix &&
        (type == EventTypes.Message || type == EventTypes.Encrypted)) {
      await fetchSenderUser();
    }
    return calcLocalizedBody(
      locals,
      withSenderNamePrefix: withSenderNamePrefix,
      plaintextBody: true,
      hideReply: true,
      hideEdit: true,
      removeMarkdown: removeMarkdown,
    );
  }
}
