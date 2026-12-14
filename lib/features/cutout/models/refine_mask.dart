import 'dart:math';
import 'dart:typed_data';
import 'dart:ui';

/// Changes to the mask of a cut-out: one value from 0 to 255 for each pixel, row after row. Every change returns a new
/// mask and leaves the old one, which is what undo goes back to. Points are in the mask's own pixels.
class RefineMask {
  const RefineMask(this.width, this.height);

  final int width;
  final int height;

  /// [mask] with [object] added to it.
  Uint8List add(Uint8List mask, Uint8List object) {
    final out = Uint8List.fromList(mask);
    for (var i = 0; i < out.length; i++) {
      if (object[i] > out[i]) out[i] = object[i];
    }
    return out;
  }

  /// [mask] with [object] taken out, and a pixel more round it, so that no fringe of it is left.
  Uint8List remove(Uint8List mask, Uint8List object) {
    final out = Uint8List.fromList(mask);
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        var reach = 0;
        for (var ny = max(0, y - 1); ny <= min(height - 1, y + 1); ny++) {
          for (var nx = max(0, x - 1); nx <= min(width - 1, x + 1); nx++) {
            reach = max(reach, object[ny * width + nx]);
          }
        }
        final at = y * width + x;
        out[at] = min(out[at], 255 - reach);
      }
    }
    return _withoutSpecks(out);
  }

  /// [mask] with everything inside [loop] taken out.
  Uint8List erase(Uint8List mask, List<Offset> loop) {
    final out = Uint8List.fromList(mask);
    final crossings = <double>[];
    for (var y = 0; y < height; y++) {
      final row = y + 0.5;
      crossings.clear();
      for (var i = 0; i < loop.length; i++) {
        final a = loop[i];
        final b = loop[(i + 1) % loop.length];
        if ((a.dy <= row) == (b.dy <= row)) continue;
        crossings.add(a.dx + (row - a.dy) / (b.dy - a.dy) * (b.dx - a.dx));
      }
      crossings.sort();
      for (var i = 0; i + 1 < crossings.length; i += 2) {
        final from = max(0, (crossings[i] - 0.5).ceil());
        final to = min(width - 1, (crossings[i + 1] - 0.5).floor());
        if (to >= from) out.fillRange(y * width + from, y * width + to + 1, 0);
      }
    }
    return _withoutSpecks(out);
  }

  /// [mask] painted along [stroke] with a round brush of [radius].
  Uint8List paint(Uint8List mask, List<Offset> stroke, double radius, {required bool adding}) {
    final out = Uint8List.fromList(mask);
    for (var i = 0; i < stroke.length; i++) {
      final a = stroke[i];
      final b = i + 1 < stroke.length ? stroke[i + 1] : a;
      final along = b - a;
      final length = along.distanceSquared;
      final left = max(0, (min(a.dx, b.dx) - radius - 1).floor());
      final right = min(width - 1, (max(a.dx, b.dx) + radius + 1).ceil());
      final top = max(0, (min(a.dy, b.dy) - radius - 1).floor());
      final bottom = min(height - 1, (max(a.dy, b.dy) + radius + 1).ceil());
      for (var y = top; y <= bottom; y++) {
        for (var x = left; x <= right; x++) {
          final p = Offset(x + 0.5, y + 0.5) - a;
          final t = length == 0 ? 0.0 : ((p.dx * along.dx + p.dy * along.dy) / length).clamp(0.0, 1.0);
          final cover = ((radius - (p - along * t).distance + 0.5).clamp(0.0, 1.0) * 255).round();
          if (cover == 0) continue;
          final at = y * width + x;
          out[at] = adding ? max(out[at], cover) : min(out[at], 255 - cover);
        }
      }
    }
    return out;
  }

  /// The smallest rectangle round what [mask] keeps, or null when it keeps nothing.
  Rect? bounds(Uint8List mask) {
    var left = width;
    var right = -1;
    var top = height;
    var bottom = -1;
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        if (mask[y * width + x] < 8) continue;
        left = min(left, x);
        right = max(right, x);
        top = min(top, y);
        bottom = y;
      }
    }
    return right < 0 ? null : Rect.fromLTRB(left.toDouble(), top.toDouble(), right + 1, bottom + 1);
  }

  /// Takes out the crumbs a removal leaves behind: pieces under a two-thousandth of the photo.
  Uint8List _withoutSpecks(Uint8List mask) {
    final smallest = max(4, width * height ~/ 2000);
    final seen = Uint8List(mask.length);
    final found = Int32List(mask.length);
    for (var start = 0; start < mask.length; start++) {
      if (mask[start] == 0 || seen[start] != 0) continue;
      seen[start] = 1;
      found[0] = start;
      var size = 1;
      var read = 0;
      void visit(int next) {
        if (mask[next] != 0 && seen[next] == 0) {
          seen[next] = 1;
          found[size++] = next;
        }
      }

      while (read < size) {
        final at = found[read++];
        final x = at % width;
        if (x > 0) visit(at - 1);
        if (x < width - 1) visit(at + 1);
        if (at >= width) visit(at - width);
        if (at < mask.length - width) visit(at + width);
      }
      if (size < smallest) {
        for (var i = 0; i < size; i++) {
          mask[found[i]] = 0;
        }
      }
    }
    return mask;
  }
}
