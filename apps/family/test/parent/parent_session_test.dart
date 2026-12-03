import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tlt_family/parent/parent_session_impl.dart';

void main() {
  test('unlock, lock and the 5-minute idle timer', () {
    fakeAsync((async) {
      final s = ParentSessionImpl();
      final changes = <bool>[];
      s.changes.listen(changes.add);
      expect(s.unlocked, isFalse);
      s.unlockedNow();
      async.flushMicrotasks();
      expect(s.unlocked, isTrue);
      async.elapse(const Duration(minutes: 4));
      s.touch();
      async.elapse(const Duration(minutes: 4));
      expect(s.unlocked, isTrue, reason: 'touch() restarted the timer');
      async.elapse(const Duration(minutes: 1, seconds: 1));
      expect(s.unlocked, isFalse);
      s.touch();
      expect(s.unlocked, isFalse, reason: 'touch never unlocks');
      s.unlockedNow();
      s.lock();
      s.lock();
      async.flushMicrotasks();
      expect(changes, [true, false, true, false]);
    });
  });
}
