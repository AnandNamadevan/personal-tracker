import 'package:hive/hive.dart';

/// A one-off reminder fires once at [dateTime].
/// A weekly reminder repeats every week on [weekday] at the time-of-day
/// encoded in [dateTime].
/// A daily reminder repeats every day at the time-of-day encoded in
/// [dateTime] (weekday is unused).
/// A birthday reminder repeats every year on the month/day encoded in
/// [dateTime], at the time-of-day also encoded in [dateTime].
/// A monthly reminder repeats every month on the day-of-month encoded in
/// [dateTime] (clamped to the last day for short months), at that time.
/// An everyNDays reminder repeats every [intervalDays] days; [dateTime] holds
/// the next time it should fire and is advanced as occurrences pass.
/// New values must be appended at the end — the index is what's persisted.
enum ReminderType { once, weekly, daily, birthday, monthly, everyNDays }

class Reminder {
  final String id;
  String title;
  String rawText;
  DateTime dateTime;
  ReminderType type;
  int? weekday; // DateTime.monday..DateTime.sunday, only set when type == weekly
  bool active;
  final int notificationId;
  bool isAlarm; // if true, rings/vibrates on a loop like an alarm or call
  String? category; // optional user label, e.g. "Work", "Health"
  int? intervalDays; // repeat period, only set when type == everyNDays

  Reminder({
    required this.id,
    required this.title,
    required this.rawText,
    required this.dateTime,
    required this.type,
    required this.notificationId,
    this.weekday,
    this.active = true,
    this.isAlarm = true,
    this.category,
    this.intervalDays,
  });

  /// The next wall-clock time this reminder should fire at or after [now].
  /// Null for a one-time reminder whose moment has already passed.
  DateTime? nextOccurrence(DateTime now) {
    final h = dateTime.hour, m = dateTime.minute;
    switch (type) {
      case ReminderType.once:
        return dateTime.isAfter(now) ? dateTime : null;
      case ReminderType.everyNDays:
        var d = dateTime;
        final step = Duration(days: intervalDays ?? 1);
        while (!d.isAfter(now)) {
          d = d.add(step);
        }
        return d;
      case ReminderType.daily:
        var d = DateTime(now.year, now.month, now.day, h, m);
        if (!d.isAfter(now)) d = d.add(const Duration(days: 1));
        return d;
      case ReminderType.weekly:
        var d = DateTime(now.year, now.month, now.day, h, m);
        while (d.weekday != (weekday ?? 1) || !d.isAfter(now)) {
          d = d.add(const Duration(days: 1));
        }
        return d;
      case ReminderType.birthday:
        var d = DateTime(now.year, dateTime.month, dateTime.day, h, m);
        if (!d.isAfter(now)) {
          d = DateTime(now.year + 1, dateTime.month, dateTime.day, h, m);
        }
        return d;
      case ReminderType.monthly:
        final targetDay = dateTime.day;
        int clamp(int year, int month) {
          final last = DateTime(year, month + 1, 0).day;
          return targetDay > last ? last : targetDay;
        }

        var d = DateTime(now.year, now.month, clamp(now.year, now.month), h, m);
        if (!d.isAfter(now)) {
          final nm = now.month == 12 ? 1 : now.month + 1;
          final ny = now.month == 12 ? now.year + 1 : now.year;
          d = DateTime(ny, nm, clamp(ny, nm), h, m);
        }
        return d;
    }
  }

  /// Plain-map form for JSON backup/restore.
  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'rawText': rawText,
        'dateTime': dateTime.millisecondsSinceEpoch,
        'type': type.name,
        'weekday': weekday,
        'active': active,
        'notificationId': notificationId,
        'isAlarm': isAlarm,
        'category': category,
        'intervalDays': intervalDays,
      };

  factory Reminder.fromJson(Map<String, dynamic> json) => Reminder(
        id: json['id'] as String,
        title: json['title'] as String,
        rawText: json['rawText'] as String? ?? '',
        dateTime:
            DateTime.fromMillisecondsSinceEpoch((json['dateTime'] as num).toInt()),
        type: ReminderType.values.firstWhere(
          (t) => t.name == json['type'],
          orElse: () => ReminderType.once,
        ),
        weekday: (json['weekday'] as num?)?.toInt(),
        active: json['active'] as bool? ?? true,
        notificationId: (json['notificationId'] as num).toInt(),
        isAlarm: json['isAlarm'] as bool? ?? true,
        category: json['category'] as String?,
        intervalDays: (json['intervalDays'] as num?)?.toInt(),
      );
}

/// Hand-written Hive adapter (no build_runner/codegen required).
class ReminderAdapter extends TypeAdapter<Reminder> {
  @override
  final int typeId = 0;

  @override
  Reminder read(BinaryReader reader) {
    final numFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numFields; i++) reader.readByte(): reader.read(),
    };
    return Reminder(
      id: fields[0] as String,
      title: fields[1] as String,
      rawText: fields[2] as String,
      dateTime: DateTime.fromMillisecondsSinceEpoch(fields[3] as int),
      type: ReminderType.values[fields[4] as int],
      weekday: fields[5] as int?,
      active: fields[6] as bool,
      notificationId: fields[7] as int,
      isAlarm: fields[8] as bool? ?? true,
      category: fields[9] as String?,
      intervalDays: fields[10] as int?,
    );
  }

  @override
  void write(BinaryWriter writer, Reminder obj) {
    writer
      ..writeByte(11)
      ..writeByte(0)
      ..write(obj.id)
      ..writeByte(1)
      ..write(obj.title)
      ..writeByte(2)
      ..write(obj.rawText)
      ..writeByte(3)
      ..write(obj.dateTime.millisecondsSinceEpoch)
      ..writeByte(4)
      ..write(obj.type.index)
      ..writeByte(5)
      ..write(obj.weekday)
      ..writeByte(6)
      ..write(obj.active)
      ..writeByte(7)
      ..write(obj.notificationId)
      ..writeByte(8)
      ..write(obj.isAlarm)
      ..writeByte(9)
      ..write(obj.category)
      ..writeByte(10)
      ..write(obj.intervalDays);
  }
}
