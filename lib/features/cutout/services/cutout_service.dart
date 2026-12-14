import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:lost_and_found/core/native/native_channel.dart';
import 'package:permission_handler/permission_handler.dart';

/// A picture to lay over the photo, and where: [part] is in fractions of the photo's width and height.
class CutoutPicture {
  const CutoutPicture({required this.pixels, required this.width, required this.height, required this.part});

  factory CutoutPicture.fromMap(Map<dynamic, dynamic> map) {
    double at(String name) => (map[name] as num).toDouble();
    return CutoutPicture(
      pixels: map['pixels'] as Uint8List,
      width: map['width'] as int,
      height: map['height'] as int,
      part: Rect.fromLTRB(at('left'), at('top'), at('right'), at('bottom')),
    );
  }

  /// Premultiplied RGBA, [width] by [height].
  final Uint8List pixels;
  final int width;
  final int height;
  final Rect part;

  /// The picture ready to draw. The caller disposes it.
  Future<ui.Image> decode() {
    final image = Completer<ui.Image>();
    ui.decodeImageFromPixels(pixels, width, height, ui.PixelFormat.rgba8888, image.complete);
    return image.future;
  }
}

/// What a cut-out was made from, to change it later: the photo and how solid each pixel is, 0 to 255, over the whole
/// photo the right way up.
class CutoutSource {
  const CutoutSource({required this.uri, required this.mask, required this.width, required this.height});

  final String uri;
  final Uint8List mask;
  final int width;
  final int height;

  CutoutSource withMask(Uint8List mask) => CutoutSource(uri: uri, mask: mask, width: width, height: height);
}

/// A lifted object on its way to a sticker, with what it was made from when it can still be changed.
typedef LiftedPiece = ({ui.Image image, CutoutSource? source});

/// Lifting an object out of a photo, on the Android side. The photo and what was last lifted out of it stay there,
/// so the actions need no bytes sent back.
class CutoutService {
  const CutoutService();

  /// The picture another app shared with the app, on the screen opened for it, or with [picked] the one chosen from the
  /// phone: a copy that can be read and its bytes.
  Future<({String uri, Uint8List bytes})> open([String? picked]) async {
    final map = await nativeChannel.invokeMapMethod<String, dynamic>('cutoutOpen', {'uri': picked});
    return (uri: map!['uri'] as String, bytes: map['bytes'] as Uint8List);
  }

  /// A photo chosen from the phone, or null when none was.
  Future<String?> pickPhoto() async {
    try {
      return await nativeChannel.invokeMethod<String>('pickImage');
    } on PlatformException catch (e) {
      if (e.code == 'CANCELLED') return null;
      rethrow;
    }
  }

  /// Leaves the shared-picture screen for the app, to search by what was lifted there.
  Future<void> openSearch() => nativeChannel.invokeMethod('cutoutOpenSearch');

  /// The search [openSearch] asked for, once. Null when there is none.
  Future<({String uri, Uint8List bytes})?> takeSearch() async {
    final map = await nativeChannel.invokeMapMethod<String, dynamic>('cutoutTakeSearch');
    return map == null ? null : (uri: map['uri'] as String, bytes: map['bytes'] as Uint8List);
  }

  /// Gets the models and the photo ready, which is the slow part of a lift. Called as a hold begins, so that the work
  /// is under way while the finger is still down.
  Future<void> prepare(String uri) => nativeChannel.invokeMethod('cutoutPrepare', {'uri': uri});

  /// The object at [point], in fractions of the photo, or null when there is nothing to lift there.
  Future<CutoutPicture?> lift(String uri, Offset point) async {
    final map = await nativeChannel.invokeMapMethod<String, dynamic>('cutoutLift', {
      'uri': uri,
      'x': point.dx,
      'y': point.dy,
    });
    return map == null ? null : CutoutPicture.fromMap(map);
  }

  /// Everything inside [loop], whose points are fractions of the photo, or null when there is nothing to lift in it.
  /// While it works, [found] tells what there is so far, under the same [ticket].
  Future<CutoutPicture?> liftInside(String uri, List<Offset> loop, {int ticket = 0}) async {
    final map = await nativeChannel.invokeMapMethod<String, dynamic>('cutoutLiftLoop', {
      'uri': uri,
      'points': Float64List.fromList([for (final p in loop) ...[p.dx, p.dy]]),
      'ticket': ticket,
    });
    return map == null ? null : CutoutPicture.fromMap(map);
  }

  /// Gives up the [liftInside] given [ticket].
  Future<void> stop(int ticket) => nativeChannel.invokeMethod('cutoutStop', {'ticket': ticket});

  /// What the [liftInside] given [ticket] has found so far, when something was added after the find numbered [after].
  /// Null otherwise.
  Future<({CutoutPicture picture, int number})?> found(int ticket, {required int after}) async {
    final map = await nativeChannel.invokeMapMethod<String, dynamic>('cutoutFound', {'ticket': ticket, 'after': after});
    return map == null ? null : (picture: CutoutPicture.fromMap(map), number: map['number'] as int);
  }

  /// What was lifted, turned the right way up, to place on a sticker.
  Future<CutoutPicture?> piece() async {
    final map = await nativeChannel.invokeMapMethod<String, dynamic>('cutoutPiece');
    return map == null ? null : CutoutPicture.fromMap(map);
  }

  /// What the lifted object was made from.
  Future<CutoutSource?> source() async {
    final map = await nativeChannel.invokeMapMethod<String, dynamic>('cutoutSource');
    if (map == null) return null;
    return CutoutSource(
      uri: map['uri'] as String,
      mask: map['mask'] as Uint8List,
      width: map['width'] as int,
      height: map['height'] as int,
    );
  }

  /// The whole of [uri] the right way up.
  Future<CutoutPicture> photo(String uri) async {
    final map = await nativeChannel.invokeMapMethod<String, dynamic>('cutoutPhoto', {'uri': uri});
    return CutoutPicture.fromMap(map!);
  }

  /// The mask of the thing at [point] of [source]'s photo, or null when there is none. When [removing], a thing that
  /// would leave the cut-out nearly empty is passed over for a smaller one.
  Future<Uint8List?> objectAt(CutoutSource source, Offset point, {required bool removing}) =>
      nativeChannel.invokeMethod<Uint8List>('cutoutObjectAt', {
        'uri': source.uri,
        'x': point.dx,
        'y': point.dy,
        'mask': source.mask,
        'removing': removing,
      });

  /// The mask of everything inside [loop] of [source]'s photo, or null when there is nothing.
  Future<Uint8List?> objectsInside(CutoutSource source, List<Offset> loop) =>
      nativeChannel.invokeMethod<Uint8List>('cutoutObjectsInside', {
        'uri': source.uri,
        'points': Float64List.fromList([for (final p in loop) ...[p.dx, p.dy]]),
      });

  /// Cuts the lifted object again with [source]'s mask.
  Future<CutoutPicture?> apply(CutoutSource source) async {
    final map = await nativeChannel.invokeMapMethod<String, dynamic>('cutoutApply', {
      'uri': source.uri,
      'mask': source.mask,
      'width': source.width,
      'height': source.height,
    });
    return map == null ? null : CutoutPicture.fromMap(map);
  }

  Future<void> copy() => nativeChannel.invokeMethod('cutoutCopy');

  Future<void> share() => nativeChannel.invokeMethod('cutoutShare');

  /// Saves what was lifted to the Cut-outs folder. False when storage access, which Android 9 and older need for it,
  /// was turned down.
  Future<bool> save() => _saving(() => nativeChannel.invokeMethod('cutoutSave'));

  /// The same for a finished sticker, a PNG.
  Future<bool> saveSticker(Uint8List png) => _saving(() => nativeChannel.invokeMethod('cutoutStickerSave', {'png': png}));

  Future<bool> _saving(Future<void> Function() save) async {
    try {
      await save();
    } on PlatformException catch (e) {
      if (e.code != 'NEEDS_STORAGE') rethrow;
      if (!(await Permission.storage.request()).isGranted) return false;
      await save();
    }
    return true;
  }

  Future<void> shareSticker(Uint8List png) => nativeChannel.invokeMethod('cutoutStickerShare', {'png': png});

  /// A picture of what was lifted to search by, and where the search can read it.
  Future<({String uri, Uint8List bytes})> searchImage() async {
    final map = await nativeChannel.invokeMapMethod<String, dynamic>('cutoutSearchImage');
    return (uri: map!['uri'] as String, bytes: map['bytes'] as Uint8List);
  }

  /// The screen that changed a cut-out of [uri] has closed: nothing more is read for it, and the models are freed a
  /// little later.
  Future<void> rest(String uri) => nativeChannel.invokeMethod('cutoutRest', {'uri': uri});

  /// The viewer of [uri] has closed. The photo is let go of at once and the models a little later.
  Future<void> release(String uri) => nativeChannel.invokeMethod('cutoutRelease', {'uri': uri});
}
