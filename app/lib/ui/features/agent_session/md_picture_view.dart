import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'package:herdr_mobile/ui/core/kit.dart';

import '../../../data/acp/acp_models.dart';
import '../../../data/models/remote_file.dart'
    show RemoteEntry, RemoteEntryKind, RemoteFileErrorKind, RemoteFileException, RemotePath;
import '../../../data/observed/log_picture.dart';
import '../../../data/repositories/agent_session.dart';
import '../../../data/repositories/path_finder.dart' show PathNotFound;
import '../../../data/services/disk_cache.dart';
import '../../../data/services/image_prep.dart' show pictureExtensions;
import '../../render/markdown/markdown.dart';
import '../../render/visible_text.dart';
import '../files/file_thumb.dart' show ThumbLoader, thumbRequestPx;
import '../files/files_navigation.dart' show PathChoices, PathFound, resolveRemotePath;
import 'content_chip.dart';
import 'content_image.dart';
import 'content_image_cache.dart';
import 'path_image.dart';

/// A picture block of an agent session's Markdown ([MdPicture]): one preview
/// per picture, each from the one place its source actually is.
///
///  * `data:image/…;base64,…`: the bytes are in the message, drawn at once;
///  * a path on the session's machine: one probe of the places the path can
///    name (never a search: that walks the machine and belongs to a tap), then
///    a [thumbRequestPx] thumbnail through the [ThumbLoader] the file screens
///    share, so at most three travels at once, the machine's own thumbnail is
///    used when it can make one, a small file is read and shrunk when it
///    cannot, and the result is kept on the phone and shown again without
///    asking. A tap opens the whole picture in the app's one photo viewer;
///  * `http`/`https`: a quiet `Image: alt · host` line, never fetched (the
///    address can be the machine's own localhost), a tap shows the whole
///    address first;
///  * anything else: the reason, dimmed, never a broken image. A failure the
///    person can act on says what happened and what the tap does: retry when
///    the file may yet appear, open the file when the bytes are the only
///    problem.
///
/// A surface without this widget (the file viewer, a plan) keeps the text
/// renderer's chips: `MdBlockView` falls back to them.
class MdPictureView extends StatelessWidget {
  const MdPictureView({super.key, required this.picture, required this.session, this.cache});

  final MdPicture picture;
  final AgentSessionView session;

  /// The decoded previews; the shared one unless a test brings its own.
  final ImagePreviewCache? cache;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final (i, image) in picture.pictures.indexed) ...[
        if (i > 0) const SizedBox(height: Gap.xs),
        _Picture(image: image, session: session, cache: cache),
      ],
    ],
  );
}

/// Where a picture's bytes are.
enum _Kind { dataImage, dataOther, path, web, none }

final class _Source {
  const _Source(this.kind, {this.mime = '', this.data = '', this.raw = '', this.path = '', this.line, this.note = ''});

  final _Kind kind;
  final String mime;
  final String data;

  /// The source as written (a web address, or what the reason names).
  final String raw;

  /// The file a path names, with `file:` stripped and a `#L12` read as a line.
  final String path;
  final int? line;

  /// Why this cannot be a picture, in the person's words.
  final String note;
}

/// Reads one `src` the way the renderer classifies it, then by what this app
/// can do with it.
_Source _sourceOf(String raw) {
  final s = raw.trim();
  if (s.isEmpty) return const _Source(_Kind.none, note: 'The agent sent no picture data.');
  final (kind, target) = classifyLink(s);
  switch (kind) {
    case MdLinkKind.data:
      final comma = s.indexOf(',');
      if (comma <= 0) return const _Source(_Kind.dataOther, note: 'The picture data is damaged.');
      final meta = s.substring(5, comma).toLowerCase();
      final mime = meta.split(';').first.trim();
      if (!mime.startsWith('image/')) {
        return _Source(_Kind.dataOther, mime: mime, note: 'This isn’t a picture${mime.isEmpty ? '' : ' ($mime)'}.');
      }
      if (!meta.contains(';base64')) {
        return _Source(_Kind.dataOther, mime: mime, note: 'The picture is in a form this app can’t read.');
      }
      return _Source(_Kind.dataImage, mime: mime, data: s.substring(comma + 1).trim());
    case MdLinkKind.path:
      // `file://` and a `#L12` are stripped by the classifier; the raw string
      // is not a path (`file:///a/b.png` is not a file named `file:`).
      final path = target?.path ?? s;
      return _Source(_Kind.path, raw: s, path: path, line: target?.line, note: path);
    case MdLinkKind.web:
      return _Source(_Kind.web, raw: s);
    case MdLinkKind.none:
      return const _Source(_Kind.none, note: 'This source can’t be shown here.');
  }
}

/// One picture of the block: classified once per `src`, so a big `data:` URI
/// is not copied again every time the row rebuilds.
class _Picture extends StatefulWidget {
  const _Picture({required this.image, required this.session, this.cache});

  final MdImage image;
  final AgentSessionView session;
  final ImagePreviewCache? cache;

  @override
  State<_Picture> createState() => _PictureState();
}

class _PictureState extends State<_Picture> {
  late _Source _src;

  @override
  void initState() {
    super.initState();
    _src = _sourceOf(widget.image.src);
  }

  @override
  void didUpdateWidget(_Picture old) {
    super.didUpdateWidget(old);
    if (old.image.src != widget.image.src) _src = _sourceOf(widget.image.src);
  }

  @override
  Widget build(BuildContext context) {
    final src = _src;
    switch (src.kind) {
      case _Kind.dataImage:
        return ContentImagePreview(
          block: ImageBlock(data: src.data, mimeType: src.mime),
          cache: widget.cache ?? ImagePreviewCache.shared,
          alt: widget.image.alt,
          origin: 'Said in the answer',
        );
      case _Kind.path:
        return _PathPicture(src: src, alt: widget.image.alt, session: widget.session, cache: widget.cache);
      case _Kind.web:
      case _Kind.dataOther:
      case _Kind.none:
        return _chip(context, src, widget.image.alt);
    }
  }
}

/// A quiet `Image: alt · host` line for a source the chat never fetches, or
/// for one it cannot show, with a tap only when a tap can do something.
Widget _chip(BuildContext context, _Source src, String alt) {
  final actions = MdActions.maybeOf(context);
  final label = proseText(alt).trim();
  final host = src.kind == _Kind.web ? Uri.tryParse(src.raw)?.host ?? '' : '';
  final detail = [
    if (label.isNotEmpty) label,
    if (host.isNotEmpty) host,
    if (src.mime.isNotEmpty) src.mime,
  ].join(' · ');
  final link = src.kind == _Kind.web ? actions?.onLink : null;
  VoidCallback? tap;
  if (link != null) tap = () => link(context, hasHiddenCharacters(src.raw) ? visibleText(src.raw) : src.raw);
  final note = src.kind == _Kind.web ? null : src.note;
  return ContentChip(
    icon: HerdrIcons.picture,
    title: 'Image',
    detail: detail,
    note: note,
    muted: tap == null,
    onTap: tap,
  );
}

/// A picture on the machine: its path probed to a file, then the thumbnail the
/// shared [ThumbLoader] brings of it, kept in the [DiskCache] under the file's
/// stat.
class _PathPicture extends StatefulWidget {
  const _PathPicture({required this.src, required this.alt, required this.session, this.cache});

  final _Source src;
  final String alt;
  final AgentSessionView session;
  final ImagePreviewCache? cache;

  @override
  State<_PathPicture> createState() => _PathPictureState();
}

class _PathPictureState extends State<_PathPicture> {
  PathImageBlock? _block;
  String? _problem;
  var _resolving = true;

  /// A reason a second ask does not change (an ambiguous path, a format the
  /// phone cannot draw): the line stays, and its tap opens the file instead.
  var _retryable = true;

  /// A tap can still reach the file itself (the file viewer): always true once
  /// a file was found, and for a format this app cannot draw.
  var _openable = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void didUpdateWidget(_PathPicture old) {
    super.didUpdateWidget(old);
    if (old.src.path != widget.src.path || old.session.machine != widget.session.machine) {
      _block = null;
      _problem = null;
      _retryable = true;
      _openable = false;
      _resolving = true;
      _start();
    }
  }

  void _start() {
    final extension = _extensionOf(widget.src.path);
    if (extension.isNotEmpty && !pictureExtensions.contains(extension)) {
      // Not a picture the phone can draw: no probe, no fetch. The file is still
      // there to open, which is what a tap on this line does.
      _resolving = false;
      _retryable = false;
      _openable = true;
      _problem = 'This format can’t be shown here (${extension.toUpperCase()}).';
    } else {
      _openable = true;
      unawaited(_resolve());
    }
  }

  static String _extensionOf(String path) {
    final slash = path.lastIndexOf('/');
    final dot = path.lastIndexOf('.');
    return dot > slash && dot >= 0 && dot < path.length - 1 ? path.substring(dot + 1).toLowerCase() : '';
  }

  Future<void> _resolve() async {
    final session = widget.session;
    try {
      // One probe of the places the path can name. Never a search: drawing a
      // row must not walk the machine (`probe: true`).
      final found = await resolveRemotePath(
        session.machine,
        widget.src.path,
        cwd: session.cwd,
        hints: session.pathHints(),
        probe: true,
      );
      if (!mounted) return;
      switch (found) {
        case PathFound(:final stat):
          final modified = stat.modified;
          final key = DiskCache.thumbKey(
            session.machine.files.machineId,
            stat.path,
            stat.size ?? 0,
            modified?.millisecondsSinceEpoch ?? 0,
          );
          setState(() {
            _block = PathImageBlock(path: stat.path, key: key, size: stat.size, modified: modified);
            _resolving = false;
            _problem = null;
            _retryable = true;
            _openable = true;
          });
        case PathChoices():
          // Two worktrees hold it: a retry cannot answer, a tap opens the
          // chooser the file screens already have.
          _fail('More than one file matches this path.', retryable: false);
      }
    } on PathNotFound catch (e) {
      // The file may yet appear (an agent writing it as it answers): retry.
      _fail(e.message, openable: false);
    } on RemoteFileException catch (e) {
      _fail(e.message, retryable: e.kind != RemoteFileErrorKind.unsupported, openable: false);
    } on Object {
      _fail('The picture couldn’t be found on the machine.', openable: false);
    }
  }

  void _fail(String why, {bool retryable = true, bool? openable}) {
    if (!mounted) return;
    setState(() {
      // The preview gives way to the line that says what the tap does.
      _block = null;
      _problem = why;
      _resolving = false;
      _retryable = retryable;
      if (openable != null) _openable = openable;
    });
  }

  /// The thumbnail of the file, through the loader the file screens use: it
  /// keeps at most three in flight, asks the machine for one when the machine
  /// can make it, reads and shrinks a small file when it cannot (SFTP), and
  /// keeps the answer on disk under the file's stat.
  Future<Uint8List> _fetch(PathImageBlock block) async {
    final entry = RemoteEntry(
      name: RemotePath.basename(block.path),
      path: block.path,
      kind: RemoteEntryKind.file,
      size: block.size,
      modified: block.modified,
    );
    // The bytes belong to the picture, not to this row: a second row showing
    // the same picture waits on the same entry, so leaving one row does not
    // cancel the answer the other row still needs.
    final bytes = await ThumbLoader.shared.load(widget.session.machine.files, entry, cancelled: () => false);
    if (bytes == null || bytes.isEmpty) {
      // The file was found, so a tap can still open it; a retry of a broken
      // read rarely helps a person more than looking at the file.
      _fail('The picture couldn’t be brought from the machine.', retryable: false, openable: true);
      throw const LogPictureException('The picture couldn’t be brought from the machine.');
    }
    return bytes;
  }

  void _retry() {
    Haptics.tick();
    setState(() {
      _resolving = true;
      _problem = null;
      _block = null;
      _retryable = true;
    });
    unawaited(_resolve());
  }

  @override
  Widget build(BuildContext context) {
    final block = _block;
    if (block != null) {
      return ContentImagePreview(
        block: block,
        cache: widget.cache ?? ImagePreviewCache.shared,
        fetch: () => _fetch(block),
        alt: widget.alt,
        origin: 'Said in the answer',
      );
    }
    if (_resolving) {
      // The room is reserved from the first frame: a path that resolves in
      // a few milliseconds must not move what is below it.
      return const Align(
        alignment: Alignment.centerLeft,
        child: ImagePending(size: imagePlaceholderSize, spinner: false),
      );
    }
    final actions = MdActions.maybeOf(context);
    final onPath = actions?.onPath;
    final label = proseText(widget.alt).trim();
    final name = RemotePath.basename(widget.src.path);
    final detail = [if (label.isNotEmpty) label, if (name.isNotEmpty) name].join(' · ');
    final VoidCallback? tap;
    final String note;
    if (_retryable) {
      tap = _retry;
      note = '${_problem ?? 'The picture couldn’t be loaded'} Tap to retry.';
    } else if (_openable && onPath != null) {
      tap = () {
        Haptics.tick();
        onPath(context, widget.src.path, widget.src.line);
      };
      note = '${_problem ?? 'The picture couldn’t be loaded'} Tap to open the file.';
    } else {
      tap = null;
      note = _problem ?? 'The picture couldn’t be loaded';
    }
    return ContentChip(
      icon: HerdrIcons.picture,
      title: 'Image',
      detail: detail,
      note: note,
      muted: tap == null,
      onTap: tap,
    );
  }
}
