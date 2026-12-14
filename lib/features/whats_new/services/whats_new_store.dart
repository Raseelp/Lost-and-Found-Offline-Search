import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum WhatsNewRing { gone, unseen, seen }

/// Whether the "What's new" ring is among the stories, and whether it has been opened.
///
/// The ring stays [shownFor] from the first time the app finds this [_edition]. Settings keeps a way in after that. A
/// release with something else to show raises [_edition], which brings the ring back.
class WhatsNew {
  static const _edition = 1;
  static const _sinceKey = 'whats_new_${_edition}_since';
  static const _seenKey = 'whats_new_${_edition}_seen';
  static const shownFor = Duration(days: 7);

  static final ValueNotifier<WhatsNewRing> ring = ValueNotifier(WhatsNewRing.gone);

  /// How many times the app has come to the screen, the start of it being the first.
  static final ValueNotifier<int> openings = ValueNotifier(1);
  static int _introduced = 0;
  static AppLifecycleListener? _listener;

  /// True once for each opening, to the ring that is to greet it.
  static bool takeIntro() {
    if (_introduced >= openings.value) return false;
    _introduced = openings.value;
    return true;
  }

  /// Counts each return to the app as an opening.
  static void watchOpenings() => _listener ??= AppLifecycleListener(onShow: () => openings.value++);

  static Future<void> load({DateTime? now}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final today = now ?? DateTime.now();
      var since = prefs.getInt(_sinceKey);
      if (since == null) {
        since = today.millisecondsSinceEpoch;
        await prefs.setInt(_sinceKey, since);
      }
      final over = today.difference(DateTime.fromMillisecondsSinceEpoch(since)) >= shownFor;
      ring.value = over
          ? WhatsNewRing.gone
          : (prefs.getBool(_seenKey) ?? false ? WhatsNewRing.seen : WhatsNewRing.unseen);
    } catch (e) {
      debugPrint('reading whats new failed: $e');
    }
  }

  /// The ring changes only after an await, so this is safe to call while the screen that was opened is being built.
  static Future<void> markSeen() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_seenKey, true);
      if (ring.value == WhatsNewRing.unseen) ring.value = WhatsNewRing.seen;
    } catch (e) {
      debugPrint('saving whats new failed: $e');
    }
  }
}
