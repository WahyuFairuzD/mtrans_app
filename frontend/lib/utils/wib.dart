import 'package:flutter/material.dart';

const String kToday = 'Hari ini';

const List<String> _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'Mei',
  'Jun',
  'Jul',
  'Agu',
  'Sep',
  'Okt',
  'Nov',
  'Des',
];

String _two(int n) => n.toString().padLeft(2, '0');

DateTime toWib(DateTime t) => t.toUtc().add(const Duration(hours: 7));

String wibTime(DateTime t) {
  final w = toWib(t);
  return '${_two(w.hour)}:${_two(w.minute)}';
}

String wibDateLabel(DateTime t) {
  final w = toWib(t);
  final now = toWib(DateTime.now());

  if (w.year == now.year && w.month == now.month && w.day == now.day) {
    return kToday;
  }

  return '${w.day} ${_months[w.month - 1]} ${w.year}';
}

/// Jam dinding WIB (tanggal + jam) diubah ke ISO UTC siap kirim ke server.
String wibIsoOf(DateTime wallClock) => DateTime.utc(
  wallClock.year,
  wallClock.month,
  wallClock.day,
  wallClock.hour,
  wallClock.minute,
).subtract(const Duration(hours: 7)).toIso8601String();

/// Tanggal hari ini menurut WIB, tanpa jam.
DateTime todayWib() {
  final now = toWib(DateTime.now());
  return DateTime(now.year, now.month, now.day);
}

String wibDateLong(DateTime date) =>
    '${date.day} ${_months[date.month - 1]} ${date.year}';

String wibClock(TimeOfDay time) => '${_two(time.hour)}:${_two(time.minute)}';
