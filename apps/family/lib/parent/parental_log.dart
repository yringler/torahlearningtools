// Owner: package B. The explicit change-log line for switching parental controls on or off (05-open-mode.md §6).
// PrefsSettingsStore.save does not describe a mode change, so the switch writes its own entry.

import '../core/change_log.dart';
import '../services.dart';

Future<void> logParentalControls(Services services, {required bool on}) => services.log.append(
  LogEntry(
    at: services.timeSource.wallNow(),
    kind: on ? LogKind.parentalOn : LogKind.parentalOff,
    text: on ? 'Parental controls turned on' : 'Parental controls turned off',
  ),
);
