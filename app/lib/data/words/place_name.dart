import '../models/pane_name.dart';
import '../models/places.dart';

/// `…/work/herdr-mobile`: the last two segments of [path], cut from the front
/// when still long, so a folder that no repo owns fits one row or one line of
/// text. A place that belongs to a repo is named by its folder and branch
/// instead (see `places_for_form.dart`).
String shortPath(String path, {int max = 26}) {
  final parts = path.split('/').where((s) => s.isNotEmpty).toList();
  final tail = parts.length <= 2 ? parts.join('/') : '…/${parts.sublist(parts.length - 2).join('/')}';
  if (tail.length <= max) return tail;
  return '…${tail.substring(tail.length - (max - 1))}';
}

/// What a where-line calls the folder [cwd]. A linked worktree reads
/// `worktree-a · herdr-mobile`: its own name first, so the part that tells
/// checkouts apart survives an ellipsis, then the repo it belongs to. Anything
/// else (the main checkout, a sub-folder of it, a folder git does not know)
/// keeps the last path segment: those already read as the repo or the folder.
String placeName(PlaceIndex places, String? cwd) {
  final place = places.of(cwd);
  if (place != null && place.isLinked) return '${place.checkoutName} · ${place.repoName}';
  return paneFolder(cwd);
}
