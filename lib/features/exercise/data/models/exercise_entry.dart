class ExerciseEntry {
  final int? id;
  final DateTime date;
  final DateTime timestamp;
  final ExerciseType type;

  // Run-specific fields
  final RunType? runType;
  final double? distance; // in km
  final Duration? duration;
  final Duration? pace; // per km

  // Interval-specific fields
  final Duration? intervalDistance;
  final Duration? intervalTime;
  final Duration? restTime;
  final int? intervalCount;

  // Weight lifting-specific fields
  final String? exerciseName;
  final EquipmentType? equipmentType;
  final int? reps;
  final double? weight; // in kg
  final int? sets;

  final String? notes;
  final int? exerciseItemId; // canonical exercise in exercise_items
  final String? rawText; // original Daylio line, when imported

  /// How hard it felt, 1–10 (Borg CR10 RPE); null when not said.
  final int? rpe;

  /// Whether [timestamp]'s time of day was given; when not, it's only when
  /// it was logged, kept for ordering.
  final bool timeKnown;

  ExerciseEntry({
    this.id,
    required this.date,
    required this.timestamp,
    required this.type,
    this.runType,
    this.distance,
    this.duration,
    this.pace,
    this.intervalDistance,
    this.intervalTime,
    this.restTime,
    this.intervalCount,
    this.exerciseName,
    this.equipmentType,
    this.reps,
    this.weight,
    this.sets,
    this.notes,
    this.exerciseItemId,
    this.rawText,
    this.rpe,
    this.timeKnown = true,
  });

  /// Short description of the amount: "5.0 km", "3×12 @ 20 kg", "40 reps".
  /// Null when nothing beyond the name was recorded.
  String? get amount {
    if (type == ExerciseType.run) {
      final parts = [
        if (runType == RunType.interval && intervalCount != null) '$intervalCount×',
        if (distance != null) '$distance km',
      ];
      return parts.isEmpty ? null : parts.join();
    }
    if (type == ExerciseType.sport) {
      final parts = [
        if (duration != null && duration!.inMinutes > 0) '${duration!.inMinutes} min',
        if (distance != null) '$distance km',
      ];
      return parts.isEmpty ? null : parts.join(' · ');
    }
    final parts = [
      if (sets != null && reps != null) '$sets×$reps' else if (reps != null) '$reps reps',
      if (weight != null && weight! > 0) '$weight kg',
    ];
    return parts.isEmpty ? null : parts.join(' @ ');
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'date': date.toIso8601String(),
      'timestamp': timestamp.toIso8601String(),
      'type': type.toString(),
      'runType': runType?.toString(),
      'distance': distance,
      'duration': duration?.inSeconds,
      'pace': pace?.inSeconds,
      'intervalDistance': intervalDistance?.inSeconds,
      'intervalTime': intervalTime?.inSeconds,
      'restTime': restTime?.inSeconds,
      'intervalCount': intervalCount,
      'exerciseName': exerciseName,
      'equipmentType': equipmentType?.toString(),
      'reps': reps,
      'weight': weight,
      'sets': sets,
      'notes': notes,
      'exercise_item_id': exerciseItemId,
      'raw_text': rawText,
      'rpe': rpe,
      'time_known': timeKnown ? 1 : 0,
    };
  }

  factory ExerciseEntry.fromMap(Map<String, dynamic> map) {
    return ExerciseEntry(
      id: map['id'] as int?,
      date: DateTime.parse(map['date'] as String),
      timestamp: DateTime.parse(map['timestamp'] as String),
      type: ExerciseType.values.firstWhere(
        (e) => e.toString() == map['type'],
        orElse: () => ExerciseType.run,
      ),
      runType: map['runType'] != null
          ? RunType.values.firstWhere(
              (e) => e.toString() == map['runType'],
              orElse: () => RunType.flat,
            )
          : null,
      distance: map['distance'] as double?,
      duration: map['duration'] != null
          ? Duration(seconds: map['duration'] as int)
          : null,
      pace: map['pace'] != null ? Duration(seconds: map['pace'] as int) : null,
      intervalDistance: map['intervalDistance'] != null
          ? Duration(seconds: map['intervalDistance'] as int)
          : null,
      intervalTime: map['intervalTime'] != null
          ? Duration(seconds: map['intervalTime'] as int)
          : null,
      restTime: map['restTime'] != null
          ? Duration(seconds: map['restTime'] as int)
          : null,
      intervalCount: map['intervalCount'] as int?,
      exerciseName: map['exerciseName'] as String?,
      equipmentType: map['equipmentType'] != null
          ? EquipmentType.values.firstWhere(
              (e) => e.toString() == map['equipmentType'],
              orElse: () => EquipmentType.dumbbell,
            )
          : null,
      reps: map['reps'] as int?,
      weight: map['weight'] as double?,
      sets: map['sets'] as int?,
      notes: map['notes'] as String?,
      exerciseItemId: map['exercise_item_id'] as int?,
      rawText: map['raw_text'] as String?,
      rpe: map['rpe'] as int?,
      timeKnown: (map['time_known'] as int? ?? 1) != 0,
    );
  }

  ExerciseEntry copyWith({
    int? id,
    DateTime? date,
    DateTime? timestamp,
    ExerciseType? type,
    RunType? runType,
    double? distance,
    Duration? duration,
    Duration? pace,
    Duration? intervalDistance,
    Duration? intervalTime,
    Duration? restTime,
    int? intervalCount,
    String? exerciseName,
    EquipmentType? equipmentType,
    int? reps,
    double? weight,
    int? sets,
    String? notes,
    int? exerciseItemId,
    String? rawText,
    int? rpe,
    bool? timeKnown,
  }) {
    return ExerciseEntry(
      id: id ?? this.id,
      date: date ?? this.date,
      timestamp: timestamp ?? this.timestamp,
      type: type ?? this.type,
      runType: runType ?? this.runType,
      distance: distance ?? this.distance,
      duration: duration ?? this.duration,
      pace: pace ?? this.pace,
      intervalDistance: intervalDistance ?? this.intervalDistance,
      intervalTime: intervalTime ?? this.intervalTime,
      restTime: restTime ?? this.restTime,
      intervalCount: intervalCount ?? this.intervalCount,
      exerciseName: exerciseName ?? this.exerciseName,
      equipmentType: equipmentType ?? this.equipmentType,
      reps: reps ?? this.reps,
      weight: weight ?? this.weight,
      sets: sets ?? this.sets,
      notes: notes ?? this.notes,
      exerciseItemId: exerciseItemId ?? this.exerciseItemId,
      rawText: rawText ?? this.rawText,
      rpe: rpe ?? this.rpe,
      timeKnown: timeKnown ?? this.timeKnown,
    );
  }
}

enum ExerciseType {
  run,
  weightLifting,

  /// A game or activity timed in minutes: badminton, football, a swim.
  sport,
}

extension ExerciseTypeNames on ExerciseType {
  /// What an entry with no name is called.
  String get fallbackName => switch (this) {
        ExerciseType.run => 'Run',
        ExerciseType.weightLifting => 'Weights',
        ExerciseType.sport => 'Sport',
      };

  /// The catalog category a new exercise of this type is filed under.
  String get category => switch (this) {
        ExerciseType.run => 'cardio',
        ExerciseType.weightLifting => 'strength',
        ExerciseType.sport => 'sport',
      };

  /// The type a catalog exercise of [category] is logged as.
  static ExerciseType forCategory(String category) => switch (category) {
        'cardio' => ExerciseType.run,
        'sport' => ExerciseType.sport,
        _ => ExerciseType.weightLifting,
      };
}

enum RunType {
  interval,
  flat,
}

enum EquipmentType {
  barbell,
  dumbbell,
  kettlebell,
  bodyweight,
  machine,
}

extension EquipmentTypeExtension on EquipmentType {
  String get displayName {
    switch (this) {
      case EquipmentType.barbell:
        return 'Barbell';
      case EquipmentType.dumbbell:
        return 'Dumbbell';
      case EquipmentType.kettlebell:
        return 'Kettlebell';
      case EquipmentType.bodyweight:
        return 'Bodyweight';
      case EquipmentType.machine:
        return 'Machine';
    }
  }

  String get weightLabel {
    switch (this) {
      case EquipmentType.barbell:
        return 'Weight (kg)';
      case EquipmentType.dumbbell:
        return 'Weight per dumbbell (kg)';
      case EquipmentType.kettlebell:
        return 'Weight per kettlebell (kg)';
      case EquipmentType.bodyweight:
        return 'Additional weight (kg, optional)';
      case EquipmentType.machine:
        return 'Weight (kg)';
    }
  }
}
