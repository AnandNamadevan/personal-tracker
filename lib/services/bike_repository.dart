import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'hive_encryption.dart';

/// One odometer reading, used to estimate how many km/day the bike is ridden.
class OdoReading {
  final double km;
  final DateTime at;
  const OdoReading(this.km, this.at);

  Map<String, dynamic> toMap() => {'km': km, 'at': at.millisecondsSinceEpoch};
  factory OdoReading.fromMap(Map m) => OdoReading(
        (m['km'] as num?)?.toDouble() ?? 0,
        DateTime.fromMillisecondsSinceEpoch((m['at'] as num?)?.toInt() ?? 0),
      );
}

/// The (single) bike being tracked.
class BikeProfile {
  String name;
  String? model;
  String? regNumber;
  double odometer;
  DateTime odometerAt;
  double? avgKmPerDayOverride;
  List<OdoReading> readings;

  BikeProfile({
    required this.name,
    this.model,
    this.regNumber,
    required this.odometer,
    required this.odometerAt,
    this.avgKmPerDayOverride,
    List<OdoReading>? readings,
  }) : readings = readings ?? [];

  Map<String, dynamic> toMap() => {
        'name': name,
        'model': model,
        'regNumber': regNumber,
        'odometer': odometer,
        'odometerAt': odometerAt.millisecondsSinceEpoch,
        'avgKmPerDayOverride': avgKmPerDayOverride,
        'readings': [for (final r in readings) r.toMap()],
      };

  factory BikeProfile.fromMap(Map m) => BikeProfile(
        name: (m['name'] as String?) ?? 'My bike',
        model: m['model'] as String?,
        regNumber: m['regNumber'] as String?,
        odometer: (m['odometer'] as num?)?.toDouble() ?? 0,
        odometerAt: DateTime.fromMillisecondsSinceEpoch(
            (m['odometerAt'] as num?)?.toInt() ??
                DateTime.now().millisecondsSinceEpoch),
        avgKmPerDayOverride: (m['avgKmPerDayOverride'] as num?)?.toDouble(),
        readings: [
          for (final r in (m['readings'] as List? ?? const []))
            OdoReading.fromMap(Map<dynamic, dynamic>.from(r as Map)),
        ],
      );
}

enum BikeHealth { ok, soon, overdue }

/// How the reminder for a maintenance item is decided.
/// * [auto] — the app estimates the due date from km + how much you ride.
/// * [onDate] — you picked an exact date ([MaintenanceItem.reminderDate]).
/// * [off] — no reminder; the item is still tracked in-app.
enum MaintenanceReminderMode { auto, onDate, off }

/// A recurring maintenance job (engine oil, chain lube, …). Interval can be in
/// km, in days, or both — whichever comes first wins.
class MaintenanceItem {
  final String id;
  String name;
  String emoji;
  int? intervalKm;
  int? intervalDays;
  double? lastDoneKm;
  DateTime? lastDoneAt;
  bool enabled;
  String? reminderId;

  MaintenanceReminderMode reminderMode;

  /// The exact date to fire on when [reminderMode] is [MaintenanceReminderMode.onDate].
  /// Consumed (cleared) when the item is marked done.
  DateTime? reminderDate;

  /// Fire the reminder this many days *before* the due / chosen date.
  int leadDays;

  MaintenanceItem({
    required this.id,
    required this.name,
    this.emoji = '🔧',
    this.intervalKm,
    this.intervalDays,
    this.lastDoneKm,
    this.lastDoneAt,
    this.enabled = true,
    this.reminderId,
    this.reminderMode = MaintenanceReminderMode.auto,
    this.reminderDate,
    this.leadDays = 0,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'emoji': emoji,
        'intervalKm': intervalKm,
        'intervalDays': intervalDays,
        'lastDoneKm': lastDoneKm,
        'lastDoneAt': lastDoneAt?.millisecondsSinceEpoch,
        'enabled': enabled,
        'reminderId': reminderId,
        'reminderMode': reminderMode.name,
        'reminderDate': reminderDate?.millisecondsSinceEpoch,
        'leadDays': leadDays,
      };

  factory MaintenanceItem.fromMap(Map m) => MaintenanceItem(
        id: (m['id'] as String?) ??
            DateTime.now().microsecondsSinceEpoch.toString(),
        name: (m['name'] as String?) ?? 'Service',
        emoji: (m['emoji'] as String?) ?? '🔧',
        intervalKm: (m['intervalKm'] as num?)?.toInt(),
        intervalDays: (m['intervalDays'] as num?)?.toInt(),
        lastDoneKm: (m['lastDoneKm'] as num?)?.toDouble(),
        lastDoneAt: (m['lastDoneAt'] as num?) == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(
                (m['lastDoneAt'] as num).toInt()),
        enabled: m['enabled'] as bool? ?? true,
        reminderId: m['reminderId'] as String?,
        reminderMode: MaintenanceReminderMode.values.firstWhere(
          (e) => e.name == m['reminderMode'],
          orElse: () => MaintenanceReminderMode.auto,
        ),
        reminderDate: (m['reminderDate'] as num?) == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(
                (m['reminderDate'] as num).toInt()),
        leadDays: (m['leadDays'] as num?)?.toInt() ?? 0,
      );
}

/// One logged visit to the garage (or DIY session).
class ServiceLogEntry {
  final String id;
  DateTime date;
  double odometer;
  List<String> items;
  double? cost;
  String? garage;
  String? notes;

  ServiceLogEntry({
    required this.id,
    required this.date,
    required this.odometer,
    List<String>? items,
    this.cost,
    this.garage,
    this.notes,
  }) : items = items ?? [];

  Map<String, dynamic> toMap() => {
        'id': id,
        'date': date.millisecondsSinceEpoch,
        'odometer': odometer,
        'items': items,
        'cost': cost,
        'garage': garage,
        'notes': notes,
      };

  factory ServiceLogEntry.fromMap(Map m) => ServiceLogEntry(
        id: (m['id'] as String?) ??
            DateTime.now().microsecondsSinceEpoch.toString(),
        date: DateTime.fromMillisecondsSinceEpoch(
            (m['date'] as num?)?.toInt() ?? 0),
        odometer: (m['odometer'] as num?)?.toDouble() ?? 0,
        items: [for (final i in (m['items'] as List? ?? const [])) '$i'],
        cost: (m['cost'] as num?)?.toDouble(),
        garage: m['garage'] as String?,
        notes: m['notes'] as String?,
      );
}

/// A dated document (insurance, PUC, RC, road tax, licence…).
class BikeDocument {
  final String id;
  String type;
  DateTime expiry;
  String? notes;

  /// Fires this many days before [expiry]. A second reminder always fires on
  /// the expiry day itself.
  int leadDays;
  String? reminderId; // the "N days before" nudge
  String? reminderId2; // the "expires today" nudge

  BikeDocument({
    required this.id,
    required this.type,
    required this.expiry,
    this.notes,
    this.leadDays = 14,
    this.reminderId,
    this.reminderId2,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'type': type,
        'expiry': expiry.millisecondsSinceEpoch,
        'notes': notes,
        'leadDays': leadDays,
        'reminderId': reminderId,
        'reminderId2': reminderId2,
      };

  factory BikeDocument.fromMap(Map m) => BikeDocument(
        id: (m['id'] as String?) ??
            DateTime.now().microsecondsSinceEpoch.toString(),
        type: (m['type'] as String?) ?? 'Document',
        expiry: DateTime.fromMillisecondsSinceEpoch(
            (m['expiry'] as num?)?.toInt() ?? 0),
        notes: m['notes'] as String?,
        leadDays: (m['leadDays'] as num?)?.toInt() ?? 14,
        reminderId: m['reminderId'] as String?,
        reminderId2: m['reminderId2'] as String?,
      );
}

/// A ready-made maintenance job the user can add in one tap. Intervals are
/// typical for a 100–200cc Indian commuter; the user can tweak them per bike.
class MaintenancePreset {
  final String name;
  final String emoji;
  final int? km;
  final int? days;
  const MaintenancePreset(this.name, this.emoji, this.km, this.days);
}

const List<MaintenancePreset> kMaintenancePresets = [
  MaintenancePreset('Engine oil', '🛢️', 3000, 120),
  MaintenancePreset('Oil filter', '🧯', 6000, 365),
  MaintenancePreset('Air filter — clean', '💨', 5000, 180),
  MaintenancePreset('Air filter — replace', '💨', 18000, null),
  MaintenancePreset('Chain lube', '⛓️', 500, 14),
  MaintenancePreset('Chain clean & adjust', '⛓️', 2000, 60),
  MaintenancePreset('Chain & sprocket set', '⚙️', 25000, null),
  MaintenancePreset('Front brake pads', '🛑', 15000, null),
  MaintenancePreset('Rear brake pads / shoes', '🛑', 20000, null),
  MaintenancePreset('Spark plug', '⚡', 10000, 365),
  MaintenancePreset('Clutch plates', '🔩', 25000, null),
  MaintenancePreset('Coolant', '❄️', 20000, 730),
  MaintenancePreset('Throttle body / carb clean', '🌀', 10000, 365),
  MaintenancePreset('Front tyre', '🛞', 25000, null),
  MaintenancePreset('Rear tyre', '🛞', 20000, null),
  MaintenancePreset('Battery', '🔋', null, 1095),
  MaintenancePreset('Valve / tappet clearance', '📏', 12000, null),
  MaintenancePreset('General service', '🧰', 5000, 180),
];

const List<String> kDocumentTypes = [
  'Insurance',
  'PUC certificate',
  'Registration (RC)',
  'Road tax',
  'Fitness certificate',
  'Driving licence',
];

/// The status of one maintenance item, resolved against the current odometer
/// and estimated usage.
class ItemStatus {
  final BikeHealth health;
  final double? kmRemaining; // null when the item is time-only
  final int? daysRemaining; // null when unknown
  final DateTime? dueDate; // best estimate of when it's due
  final double? dueKm;

  const ItemStatus({
    required this.health,
    this.kmRemaining,
    this.daysRemaining,
    this.dueDate,
    this.dueKm,
  });
}

/// Local storage + due-date maths for the "Bike" maintenance tab. Plain dynamic
/// Hive box, no codegen.
class BikeRepository {
  BikeRepository._();
  static final BikeRepository instance = BikeRepository._();

  static const _boxName = 'bike';
  static const _profileKey = 'profile';
  static const _itemsKey = 'items';
  static const _logKey = 'log';
  static const _docsKey = 'documents';

  static const double _defaultKmPerDay = 30;
  static const int _soonKm = 300;
  static const int _soonDays = 10;

  late Box _box;

  Future<void> init() async {
    _box = await HiveEncryption.openBox(_boxName);
  }

  ValueListenable<Box> listenable() => _box.listenable();

  // ---- profile ----

  BikeProfile? get profile {
    final raw = _box.get(_profileKey);
    return raw == null
        ? null
        : BikeProfile.fromMap(Map<dynamic, dynamic>.from(raw as Map));
  }

  bool get hasBike => profile != null;

  Future<void> saveProfile(BikeProfile p) => _box.put(_profileKey, p.toMap());

  Future<void> deleteEverything() => _box.clear();

  /// Record a fresh odometer reading (keeps a short rolling history so the
  /// km/day estimate improves over time).
  Future<void> updateOdometer(double km, {DateTime? at}) async {
    final p = profile;
    if (p == null) return;
    final when = at ?? DateTime.now();
    if (km < p.odometer) {
      // Never let the odometer go backwards, but still move the timestamp.
      p.odometerAt = when;
      await saveProfile(p);
      return;
    }
    p.readings.add(OdoReading(p.odometer, p.odometerAt));
    if (p.readings.length > 8) {
      p.readings.removeRange(0, p.readings.length - 8);
    }
    p.odometer = km;
    p.odometerAt = when;
    await saveProfile(p);
  }

  /// Estimated km ridden per day — a manual override, else derived from the
  /// reading history, else a sensible default.
  double get kmPerDay {
    final p = profile;
    if (p == null) return _defaultKmPerDay;
    if (p.avgKmPerDayOverride != null && p.avgKmPerDayOverride! > 0) {
      return p.avgKmPerDayOverride!;
    }
    final points = [...p.readings, OdoReading(p.odometer, p.odometerAt)]
      ..sort((a, b) => a.at.compareTo(b.at));
    if (points.length < 2) return _defaultKmPerDay;
    final first = points.first;
    final last = points.last;
    final days = last.at.difference(first.at).inMinutes / (60 * 24);
    final km = last.km - first.km;
    if (days < 2 || km <= 0) return _defaultKmPerDay;
    final v = km / days;
    return v.clamp(3, 300);
  }

  // ---- maintenance items ----

  List<MaintenanceItem> get items {
    final raw = _box.get(_itemsKey, defaultValue: <dynamic>[]) as List;
    return raw
        .map((e) =>
            MaintenanceItem.fromMap(Map<dynamic, dynamic>.from(e as Map)))
        .toList();
  }

  Future<void> _saveItems(List<MaintenanceItem> v) =>
      _box.put(_itemsKey, [for (final i in v) i.toMap()]);

  Future<void> upsertItem(MaintenanceItem item) async {
    final v = items;
    final i = v.indexWhere((x) => x.id == item.id);
    if (i >= 0) {
      v[i] = item;
    } else {
      v.add(item);
    }
    await _saveItems(v);
  }

  Future<void> deleteItem(String id) async {
    await _saveItems(items..removeWhere((x) => x.id == id));
  }

  /// Mark an item serviced now (at the current odometer). A one-off "on a
  /// date" reminder is consumed — the item goes back to auto estimates for
  /// the next cycle.
  Future<void> markItemDone(String id, {double? atKm, DateTime? on}) async {
    final v = items;
    final i = v.indexWhere((x) => x.id == id);
    if (i < 0) return;
    v[i].lastDoneKm = atKm ?? profile?.odometer ?? 0;
    v[i].lastDoneAt = on ?? DateTime.now();
    if (v[i].reminderMode == MaintenanceReminderMode.onDate) {
      v[i].reminderMode = MaintenanceReminderMode.auto;
      v[i].reminderDate = null;
    }
    await _saveItems(v);
  }

  /// Resolve one item's status against the current odometer + usage estimate.
  ItemStatus statusOf(MaintenanceItem item) {
    final p = profile;
    final now = DateTime.now();
    final odo = p?.odometer ?? 0;
    final perDay = kmPerDay;

    DateTime? kmDue;
    double? kmRemaining;
    double? dueKm;
    if (item.intervalKm != null && item.lastDoneKm != null) {
      dueKm = item.lastDoneKm! + item.intervalKm!;
      kmRemaining = dueKm - odo;
      kmDue = now
          .add(Duration(minutes: ((kmRemaining / perDay) * 24 * 60).round()));
    }

    DateTime? timeDue;
    if (item.intervalDays != null && item.lastDoneAt != null) {
      timeDue = item.lastDoneAt!.add(Duration(days: item.intervalDays!));
    }

    DateTime? due;
    if (kmDue != null && timeDue != null) {
      due = kmDue.isBefore(timeDue) ? kmDue : timeDue;
    } else {
      due = kmDue ?? timeDue;
    }

    final daysRemaining = due?.difference(now).inDays;

    BikeHealth health;
    final overdueByKm = kmRemaining != null && kmRemaining <= 0;
    final overdueByTime = timeDue != null && timeDue.isBefore(now);
    if (overdueByKm || overdueByTime) {
      health = BikeHealth.overdue;
    } else if ((kmRemaining != null && kmRemaining <= _soonKm) ||
        (daysRemaining != null && daysRemaining <= _soonDays)) {
      health = BikeHealth.soon;
    } else {
      health = BikeHealth.ok;
    }

    return ItemStatus(
      health: health,
      kmRemaining: kmRemaining,
      daysRemaining: daysRemaining,
      dueDate: due,
      dueKm: dueKm,
    );
  }

  /// Items ordered most-urgent first (overdue, then due-soon, then by date).
  List<MaintenanceItem> get itemsByUrgency {
    final list = items.where((i) => i.enabled).toList();
    list.sort((a, b) {
      final sa = statusOf(a);
      final sb = statusOf(b);
      final r = sb.health.index.compareTo(sa.health.index);
      if (r != 0) return r;
      final da = sa.dueDate;
      final db = sb.dueDate;
      if (da == null && db == null) return a.name.compareTo(b.name);
      if (da == null) return 1;
      if (db == null) return -1;
      return da.compareTo(db);
    });
    return list;
  }

  // ---- service log ----

  List<ServiceLogEntry> get log {
    final raw = _box.get(_logKey, defaultValue: <dynamic>[]) as List;
    final list = raw
        .map((e) =>
            ServiceLogEntry.fromMap(Map<dynamic, dynamic>.from(e as Map)))
        .toList()
      ..sort((a, b) => b.date.compareTo(a.date));
    return list;
  }

  Future<void> _saveLog(List<ServiceLogEntry> v) =>
      _box.put(_logKey, [for (final e in v) e.toMap()]);

  /// Log a service and roll every named item's "last done" forward.
  Future<void> logService(ServiceLogEntry entry) async {
    await _saveLog(log..add(entry));
    if (entry.odometer > 0) {
      await updateOdometer(entry.odometer, at: entry.date);
    }
    final v = items;
    for (final name in entry.items) {
      final i = v.indexWhere((x) => x.name == name);
      if (i >= 0) {
        v[i].lastDoneKm = entry.odometer;
        v[i].lastDoneAt = entry.date;
      }
    }
    await _saveItems(v);
  }

  Future<void> deleteLogEntry(String id) async {
    await _saveLog(log..removeWhere((e) => e.id == id));
  }

  /// Replaces an existing entry in place (by id). Unlike [logService], this
  /// doesn't roll items' "last done" forward — it's a plain edit of a past
  /// record, not a new service being logged.
  Future<void> updateLogEntry(ServiceLogEntry updated) async {
    final v = log;
    final i = v.indexWhere((e) => e.id == updated.id);
    if (i < 0) return;
    v[i] = updated;
    await _saveLog(v);
  }

  double get totalSpent => log.fold(0.0, (s, e) => s + (e.cost ?? 0));

  // ---- documents ----

  List<BikeDocument> get documents {
    final raw = _box.get(_docsKey, defaultValue: <dynamic>[]) as List;
    final list = raw
        .map((e) => BikeDocument.fromMap(Map<dynamic, dynamic>.from(e as Map)))
        .toList()
      ..sort((a, b) => a.expiry.compareTo(b.expiry));
    return list;
  }

  Future<void> _saveDocs(List<BikeDocument> v) =>
      _box.put(_docsKey, [for (final d in v) d.toMap()]);

  Future<void> upsertDocument(BikeDocument doc) async {
    final v = documents;
    final i = v.indexWhere((x) => x.id == doc.id);
    if (i >= 0) {
      v[i] = doc;
    } else {
      v.add(doc);
    }
    await _saveDocs(v);
  }

  Future<void> deleteDocument(String id) async {
    await _saveDocs(documents..removeWhere((x) => x.id == id));
  }

  // ---- backup / restore ----

  Map<String, dynamic> exportRaw() {
    final out = <String, dynamic>{};
    for (final key in _box.keys) {
      out[key.toString()] = _jsonSafe(_box.get(key));
    }
    return out;
  }

  Future<void> importRaw(Map<String, dynamic> data) async {
    await _box.clear();
    for (final entry in data.entries) {
      await _box.put(entry.key, entry.value);
    }
  }

  Future<void> clearAll() => _box.clear();

  static dynamic _jsonSafe(dynamic value) {
    if (value is Map) {
      return value.map((k, v) => MapEntry(k.toString(), _jsonSafe(v)));
    }
    if (value is List) return value.map(_jsonSafe).toList();
    return value;
  }
}
