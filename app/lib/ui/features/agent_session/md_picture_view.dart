import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'package:herdr_mobile/ui/core/kit.dart';

import '../../../data/acp/acp_models.dart';
import '../../../data/models/remote_file.dart'
    show RemoteEntryKind, RemoteFileErrorKind, RemoteFileException, RemotePath, RemoteStat;
import '../../../data/observed/log_picture.dart';
import '../../../data/repositories/agent_session.dart';
import '../../../data/repositories/path_finder.dart' show PathNotFound;
import '../../../data/services/disk_cache.dart';
import '../../../data/services/image_prep.dart' show pictureExtensions;
import '../../../data/services/remote_files.dart' show ReadCancel;
import '../../render/markdown/markdown.dart';
import '../../render/visible_text.dart';
import '../files/files_navigation.dart' show PathChoices, PathFound, resolveRemotePath;
import 'content_chip.dart';
import 'content_image.dart';
import 'content_image_cache.dart';
import 'path_image.dart';

/// Longest side of the thumbnail the chat asks the machine for, in pixels: the
/// host encodes it, the phone only draws it (a few tens of KB).
const chatThumbPx = 256;

/// A picture block of an agent session's Markdown ([MdPicture]): one preview
/// per picture, each from the one place its source actually is.
///
///  * `data:image/…;base64,…`: the bytes are in the message, drawn at once;
///  * a path on the session's machine: resolved once (no file search), then
///    a [chatThumbPx] thumbnail through the helper, kept on the phone and
///    shown again without asking; a tap opens the whole picture in the app's
///    one photo viewer;
///  * `http`/`https`: a quiet `Image: alt · host` line, never fetched (the
///    address can be the machine's own localhost), a tap shows the whole
///    address first;
///  * anything else: the reason, dimmed, never a broken image.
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
  const _Source(this.kind, {this.mime = '', this.data = '', this.raw = '', this.note = ''});

  final _Kind kind;
  final String mime;
  final String data;
  final String raw;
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
      return _Source(_Kind.path, raw: s, note: target?.path ?? s);
    case MdLinkKind.web:
      return _Source(_Kind.web, raw: s);
    case MdLinkKind.none:
      return const _Source(_Kind.none, note: 'This source can’t be shown here.');
  }
}

class _Picture extends StatelessWidget {
  const _Picture({required this.image, required this.session, this.cache});

  final MdImage image;
  final AgentSessionView session;
  final ImagePreviewCache? cache;

  @override
  Widget build(BuildContext context) {
    final src = _sourceOf(image.src);
    switch (src.kind) {
      case _Kind.dataImage:
        return ContentImagePreview(
          block: ImageBlock(data: src.data, mimeType: src.mime),
          cache: cache ?? ImagePreviewCache.shared,
        );
      case _Kind.path:
        return _PathPicture(src: src, alt: image.alt, session: session, cache: cache);
      case _Kind.web:
        return _chip(context, src, image.alt);
      case _Kind.dataOther:
      case _Kind.none:
        return _chip(context, src, image.alt);
    }
  }
}

/// A quiet `Image: alt · host` line for a source the chat never fetches, or
/// for one it cannot show, with a tap only when a tap can do something.
Widget _chip(BuildContext context, _Source src, String alt) {
  final actions = MdActions.maybeOf(context);
  final label = proseText(alt).trim();
  final name = src.kind == _Kind.path ? RemotePath.basename(src.raw) : '';
  final host = src.kind == _Kind.web ? Uri.tryParse(src.raw)?.host ?? '' : '';
  final detail = [
    if (label.isNotEmpty) label,
    if (name.isNotEmpty) name,
    if (host.isNotEmpty) host,
    if (src.mime.isNotEmpty) src.mime,
  ].join(' · ');
  final link = src.kind == _Kind.web ? actions?.onLink : null;
  final path = src.kind == _Kind.path ? actions?.onPath : null;
  VoidCallback? tap;
  if (link != null) tap = () => link(context, hasHiddenCharacters(src.raw) ? visibleText(src.raw) : src.raw);
  if (tap == null && path != null) {
    tap = () => path(context, src.note, null);
  }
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

/// A picture on the machine: its path resolved to a file, then the thumbnail
/// the helper makes of it, kept in the [DiskCache] under the file's stat.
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
  /// The thumbnail in flight is the one this row's time bought: when the row
  /// goes, the host is told to stop making it.
  final _cancel = ReadCancel();

  PathImageBlock? _block;
  String? _problem;
  var _resolving = true;

  /// A reason no second ask changes (no file support on this machine, a
  /// format the phone cannot draw): the line stays, without a retry.
  var _retryable = true;

  @override
  void initState() {
    super.initState();
    final extension = _extensionOf(widget.src.raw);
    if (extension.isNotEmpty && !pictureExtensions.contains(extension)) {
      // Not a picture the phone can draw: no probe, no fetch, the reason only.
      _resolving = false;
      _retryable = false;
      _problem = 'This format can’t be shown here (${extension.toUpperCase()}).';
    } else {
      unawaited(_resolve());
    }
  }

  @override
  void dispose() {
    _cancel.cancel();
    super.dispose();
  }

  static String _extensionOf(String path) {
    final slash = path.lastIndexOf('/');
    final dot = path.lastIndexOf('.');
    return dot > slash && dot >= 0 && dot < path.length - 1 ? path.substring(dot + 1).toLowerCase() : '';
  }

  Future<void> _resolve() async {
    final session = widget.session;
    final source = widget.src.raw;
    try {
      final found = await resolveRemotePath(session.machine, source, cwd: session.cwd, hints: session.pathHints());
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
          });
        case PathChoices():
          _fail('More than one file matches this path.');
      }
    } on PathNotFound catch (e) {
      _fail(e.message);
    } on RemoteFileException catch (e) {
      _fail(e.message, retryable: e.kind != RemoteFileErrorKind.unsupported);
    } on Object {
      _fail('The picture couldn’t be found on the machine.');
    }
  }

  void _fail(String why, {bool retryable = true}) {
    if (!mounted) return;
    setState(() {
      _problem = why;
      _resolving = false;
      _retryable = retryable;
    });
  }

  Future<Uint8List> _fetch(PathImageBlock block) async {
    final held = await DiskCache.shared.get(block.key);
    if (held != null && held.isNotEmpty) return held;
    final bytes = await widget.session.machine.files.thumbnail(
      block.path,
      maxPx: chatThumbPx,
      expect: RemoteStat(path: block.path, kind: RemoteEntryKind.file, size: block.size, modified: block.modified),
      cancel: _cancel,
    );
    if (bytes == null || bytes.isEmpty) {
      throw const LogPictureException('The machine couldn’t make a thumbnail of this picture.');
    }
    unawaited(DiskCache.shared.put(block.key, bytes));
    return bytes;
  }

  @override
  Widget build(BuildContext context) {
    final block = _block;
    if (block != null) {
      return ContentImagePreview(
        block: block,
        cache: widget.cache ?? ImagePreviewCache.shared,
        fetch: () => _fetch(block),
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
    final label = proseText(widget.alt).trim();
    return ContentChip(
      icon: HerdrIcons.picture,
      title: 'Image',
      detail: [
        if (label.isNotEmpty) label,
        if (RemotePath.basename(widget.src.raw).isNotEmpty) RemotePath.basename(widget.src.raw),
      ].join(' · '),
      note: _retryable ? '${_problem ?? 'The picture couldn’t be loaded'} Tap to retry.' : _problem,
      muted: !_retryable,
      onTap: !_retryable
          ? null
          : () {
              Haptics.tick();
              setState(() {
                _resolving = true;
                _problem = null;
              });
              unawaited(_resolve());
            },
    );
  }
}
