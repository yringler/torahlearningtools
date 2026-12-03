// Owner: package B. Small text helpers for the parent screens (no intl dependency in v1).

import '../../auth/http_family_api.dart';
import '../../core/parent_auth.dart';

/// 0 → "0 min", 75 → "1 h 15 min" (from seconds, rounded down to whole minutes).
String formatMinutes(int seconds) {
  final m = seconds ~/ 60;
  if (m < 60) return '$m min';
  final h = m ~/ 60;
  final rest = m % 60;
  return rest == 0 ? '$h h' : '$h h $rest min';
}

/// 45 s → "45 seconds", 90 s → "2 minutes" (rounded up), 1 h → "60 minutes".
String formatWait(Duration d) {
  final s = d.inMilliseconds <= 0 ? 0 : (d.inMilliseconds + 999) ~/ 1000;
  if (s < 60) return s == 1 ? '1 second' : '$s seconds';
  final m = (s + 59) ~/ 60;
  return m == 1 ? '1 minute' : '$m minutes';
}

/// "M:SS" for a countdown.
String formatCountdown(Duration d) {
  final s = d.inMilliseconds <= 0 ? 0 : (d.inMilliseconds + 999) ~/ 1000;
  final h = s ~/ 3600;
  final m = (s % 3600) ~/ 60;
  final sec = (s % 60).toString().padLeft(2, '0');
  return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$sec' : '$m:$sec';
}

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// "3 Dec 2026, 14:05" in local time.
String formatDateTime(DateTime t) {
  final l = t.toLocal();
  return '${l.day} ${_months[l.month - 1]} ${l.year}, '
      '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
}

/// "3 Dec" for a "yyyy-mm-dd" day key.
String formatDayKey(String key) {
  final m = int.tryParse(key.substring(5, 7)) ?? 1;
  final d = int.tryParse(key.substring(8, 10)) ?? 1;
  return '$d ${_months[(m - 1).clamp(0, 11)]}';
}

/// What to tell the parent when an email step fails.
String describeAuthError(Object e) => switch (e) {
  Unavailable() => 'No connection to our server. Check the internet connection and try again.',
  EmailNotSent() => 'We couldn’t send the email, so nothing was changed. Try again in a little while.',
  InvalidCode(:final attemptsLeft) =>
    attemptsLeft == null
        ? 'That code isn’t right.'
        : attemptsLeft <= 0
        ? 'That code isn’t right, and it can’t be used any more. Ask for a new code.'
        : 'That code isn’t right. ${attemptsLeft == 1 ? '1 try' : '$attemptsLeft tries'} left.',
  CodeExpired() => 'That code has expired or a newer one was sent. Ask for a new code.',
  RateLimited(:final retryAfter) =>
    retryAfter == null ? 'Too many tries. Try again later.' : 'Too many tries. Try again in ${formatWait(retryAfter)}.',
  NotLinked() => 'This device’s parent email is no longer linked. You can add it again in the parent area.',
  RecoveryNotAllowed() => 'PIN reset by email is off on this device.',
  FamilyApiException(status: 400) => 'Check the email address and try again.',
  _ => 'Something went wrong. Try again.',
};

/// A rough check before sending (the server validates properly).
bool looksLikeEmail(String s) => RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(s.trim());
