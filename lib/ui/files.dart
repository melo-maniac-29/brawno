/// Handing a file to another app and reading one back. The Android side is built apart;
/// until it is joined, both say so.
library;

/// What [shareFile] calls.
Future<void> Function(String name, String text) shareFileHandler = (_, _) async =>
    throw StateError('Sharing files is not ready yet');

/// What [openFile] calls.
Future<String?> Function(int maxBytes) openFileHandler = (_) async =>
    throw StateError('Opening files is not ready yet');

Future<void> shareFile(String name, String text) => shareFileHandler(name, text);

/// The text of a file the person picks, or null when they picked none.
Future<String?> openFile({required int maxBytes}) => openFileHandler(maxBytes);
