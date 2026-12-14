import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:lost_and_found/features/cutout/services/cutout_service.dart';

const _assets = 'assets/whats_new';

/// A sample photo of the demo. [part] is where its cut-out is, in fractions of the photo.
class DemoPhoto {
  const DemoPhoto(this.asset, this.size, this.part);

  final String asset;
  final Size size;
  final Rect part;
}

const dogPhoto = DemoPhoto('$_assets/dog.jpg', Size(853, 1280), Rect.fromLTRB(0.1758, 0.5555, 0.7034, 0.9086));
const friendsPhoto = DemoPhoto('$_assets/friends.jpg', Size(1280, 720), Rect.fromLTRB(0.0563, 0.1, 1, 1));
const dogCutAsset = '$_assets/dog_cut.webp';

/// What lifting from the sample photos gives, made ahead with the app's own model.
class DemoArt {
  DemoArt._(this.dog, this.friends, this.found, this.dogImage, this.friendsImage);

  final CutoutPicture dog;
  final CutoutPicture friends;

  /// What the loop round the friends has found, one more person in each.
  final List<CutoutPicture> found;

  final ui.Image dogImage;
  final ui.Image friendsImage;

  static Future<DemoArt> load() async {
    final dog = await _image('dog_cut');
    final friends = await _image('friends_cut');
    final found = <CutoutPicture>[];
    for (var i = 0; i < 4; i++) {
      final image = await _image('found$i');
      found.add(await _picture(image, const Rect.fromLTRB(0, 0, 1, 1)));
      image.dispose();
    }
    return DemoArt._(
      await _picture(dog, dogPhoto.part),
      await _picture(friends, friendsPhoto.part),
      found,
      dog,
      friends,
    );
  }

  static Future<ui.Image> _image(String name) async {
    final data = await rootBundle.load('$_assets/$name.webp');
    final codec = await ui.instantiateImageCodec(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
    final frame = await codec.getNextFrame();
    codec.dispose();
    return frame.image;
  }

  static Future<CutoutPicture> _picture(ui.Image image, Rect part) async => pictureOf(image, part);

  void dispose() {
    dogImage.dispose();
    friendsImage.dispose();
  }
}

/// [image] as the lift takes its pictures.
Future<CutoutPicture> pictureOf(ui.Image image, Rect part) async {
  final data = (await image.toByteData())!;
  return CutoutPicture(pixels: data.buffer.asUint8List(), width: image.width, height: image.height, part: part);
}

/// Answers a lift with a cut-out made ahead, after long enough for the search to be seen.
class DemoCutoutService extends CutoutService {
  DemoCutoutService(this.picture, {this.layers = const []});

  final CutoutPicture picture;
  final List<CutoutPicture> layers;

  static const _oneThing = Duration(milliseconds: 500);
  static const _perLayer = Duration(milliseconds: 280);

  final Stopwatch _loop = Stopwatch();

  @override
  Future<CutoutPicture?> lift(String uri, Offset point) => Future.delayed(_oneThing, () => picture);

  @override
  Future<CutoutPicture?> liftInside(String uri, List<Offset> loop, {int ticket = 0}) {
    _loop
      ..reset()
      ..start();
    return Future.delayed(_perLayer * (layers.length + 1), () => picture);
  }

  @override
  Future<({CutoutPicture picture, int number})?> found(int ticket, {required int after}) async {
    final number = (_loop.elapsedMilliseconds ~/ _perLayer.inMilliseconds).clamp(0, layers.length);
    return number <= after ? null : (picture: layers[number - 1], number: number);
  }

  @override
  Future<void> stop(int ticket) async {}
}
