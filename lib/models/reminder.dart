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
/// An interval reminder fires [repeatCount] times every day, the first pulse at
/// the time-of-day encoded in [dateTime] and each following pulse
/// [intervalMinutes] later (e.g. "drink water 8 times a day, every hour").
/// New values must be appended at the end — the index is what's persisted.
enum ReminderType {
  once,
  weekly,
  daily,
  birthday,
  monthly,
  everyNDays,
  interval
}

class Reminder {
  final String id;
  String title;
  String rawText;
  DateTime dateTime;
  ReminderType type;
  int?
      weekday; // DateTime.monday..DateTime.sunday, only set when type == weekly
  bool active;
  final int notificationId;
  bool isAlarm; // if true, rings/vibrates on a loop like an alarm or call
  // Absolute path to a voice recording (.m4a) in the app's documents dir. When
  // set, this clip is played on a loop as the reminder's alert sound instead
  // of the ringtone/alarm tone. Recorded on-device, never leaves it.
  String? voicePath;
  String? category; // optional user label, e.g. "Work", "Health"
  int? intervalDays; // repeat period, only set when type == everyNDays
  int? intervalMinutes; // gap between pulses, only set when type == interval
  int? repeatCount; // pulses per day, only set when type == interval
  String? note; // optional longer free-text note beyond the title
  // Last date this repeating reminder should still fire on. Ignored for
  // `once` and `birthday`. Null means "repeat forever".
  DateTime? repeatUntil;
  // While set and in the future, this reminder is skipped when scheduling —
  // stays active/on in the list, just silenced until then (e.g. "pause my
  // gym reminder for 2 weeks while traveling"). Distinct from the app-wide
  // pause in Settings.
  DateTime? pausedUntil;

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
    this.voicePath,
    this.category,
    this.intervalDays,
    this.intervalMinutes,
    this.repeatCount,
    this.note,
    this.repeatUntil,
    this.pausedUntil,
  });

  /// Whether this reminder has passed its [repeatUntil] end date, in which
  /// case it should be deactivated rather than rescheduled.
  bool isExpired(DateTime now) {
    final until = repeatUntil;
    return until != null && now.isAfter(until);
  }

  /// Whether [pausedUntil] is set and still in the future.
  bool isPaused(DateTime now) {
    final until = pausedUntil;
    return until != null && now.isBefore(until);
  }

  /// How many notification IDs an interval reminder reserves, starting at
  /// [notificationId]. Caps the selectable pulse count and gives the
  /// scheduler a fixed block to cancel.
  static const int intervalIdBlock = 16;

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
      case ReminderType.interval:
        final count = repeatCount ?? 1;
        final gap = intervalMinutes ?? 60;
        final startMin = h * 60 + m;
        final base = DateTime(now.year, now.month, now.day);
        for (var i = 0; i < count; i++) {
          final total = startMin + i * gap;
          final d = base.add(Duration(minutes: total));
          if (d.isAfter(now)) return d;
        }
        // Every pulse today has passed — first pulse tomorrow.
        return base.add(Duration(days: 1, minutes: startMin));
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
        'voicePath': voicePath,
        'category': category,
        'intervalDays': intervalDays,
        'intervalMinutes': intervalMinutes,
        'repeatCount': repeatCount,
        'note': note,
        'repeatUntil': repeatUntil?.millisecondsSinceEpoch,
        'pausedUntil': pausedUntil?.millisecondsSinceEpoch,
      };

  factory Reminder.fromJson(Map<String, dynamic> json) => Reminder(
        id: json['id'] as String,
        title: json['title'] as String,
        rawText: json['rawText'] as String? ?? '',
        dateTime: DateTime.fromMillisecondsSinceEpoch(
            (json['dateTime'] as num).toInt()),
        type: ReminderType.values.firstWhere(
          (t) => t.name == json['type'],
          orElse: () => ReminderType.once,
        ),
        weekday: (json['weekday'] as num?)?.toInt(),
        active: json['active'] as bool? ?? true,
        notificationId: (json['notificationId'] as num).toInt(),
        isAlarm: json['isAlarm'] as bool? ?? true,
        voicePath: json['voicePath'] as String?,
        category: json['category'] as String?,
        intervalDays: (json['intervalDays'] as num?)?.toInt(),
        intervalMinutes: (json['intervalMinutes'] as num?)?.toInt(),
        repeatCount: (json['repeatCount'] as num?)?.toInt(),
        note: json['note'] as String?,
        repeatUntil: json['repeatUntil'] == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(
                (json['repeatUntil'] as num).toInt()),
        pausedUntil: json['pausedUntil'] == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(
                (json['pausedUntil'] as num).toInt()),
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
      voicePath: fields[16] as String?,
      category: fields[9] as String?,
      intervalDays: fields[10] as int?,
      intervalMinutes: fields[11] as int?,
      repeatCount: fields[12] as int?,
      note: fields[13] as String?,
      repeatUntil: fields[14] == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(fields[14] as int),
      pausedUntil: fields[15] == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(fields[15] as int),
    );
  }

  @override
  void write(BinaryWriter writer, Reminder obj) {
    writer
      ..writeByte(17)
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
      ..write(obj.intervalDays)
      ..writeByte(11)
      ..write(obj.intervalMinutes)
      ..writeByte(12)
      ..write(obj.repeatCount)
      ..writeByte(13)
      ..write(obj.note)
      ..writeByte(14)
      ..write(obj.repeatUntil?.millisecondsSinceEpoch)
      ..writeByte(15)
      ..write(obj.pausedUntil?.millisecondsSinceEpoch)
      ..writeByte(16)
      ..write(obj.voicePath);
  }
}
