import 'package:intl/intl.dart';

/// A date the way people say it: "Today, 2:30 PM", "Yesterday", "12 Mar",
/// "12 Mar 2025".
///
/// A document list full of `Oct 23, 9:31 AM` entries asks the reader to work
/// out which ones are recent. "Today" and "Yesterday" answer that at a glance,
/// and the year appears only when it is not this one.
String friendlyDate(DateTime when, {DateTime? now}) {
  final DateTime today = _dateOnly(now ?? DateTime.now());
  final DateTime day = _dateOnly(when);
  final int days = today.difference(day).inDays;

  if (days == 0) {
    return 'Today, ${DateFormat.jm().format(when)}';
  }
  if (days == 1) {
    return 'Yesterday, ${DateFormat.jm().format(when)}';
  }
  if (days > 1 && days < 7) {
    return DateFormat.EEEE().format(when);
  }
  if (when.year == today.year) {
    return DateFormat.MMMd().format(when);
  }
  return DateFormat.yMMMd().format(when);
}

DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);
