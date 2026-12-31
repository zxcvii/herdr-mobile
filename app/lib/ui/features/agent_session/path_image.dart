import '../../../data/acp/acp_models.dart';

/// A picture that lives on the session's machine, drawn from the thumbnail of
/// it the chat fetches (see `MdPictureView`).
///
/// Its `data` is empty on purpose: the bytes are brought by the caller's
/// `fetch`, never base64 in the message. [key] names the thumbnail in the disk
/// cache and carries the file's stat, so a picture that changed is never served
/// from the old copy.
class PathImageBlock extends ImageBlock {
  const PathImageBlock({required this.path, required this.key, this.size, this.modified})
    : super(data: '', mimeType: '', uri: path);

  /// The file on the machine, absolute (the Markdown source is resolved first).
  final String path;

  /// The thumbnail's key in the disk cache (see `DiskCache.thumbKey`).
  final String key;

  /// The file's size when it was found, null when unknown.
  final int? size;

  /// The file's modification time when it was found, null when unknown.
  final DateTime? modified;
}
