class RestoreSummary {
  const RestoreSummary({
    required this.otRecords,
    required this.targets,
    required this.holidays,
    required this.profileFields,
    this.alreadyPresent = 0,
    this.queuedForSync = 0,
    this.skipped = 0,
    required this.pendingSync,
  });

  final int otRecords;
  final int targets;
  final int holidays;
  final int profileFields;
  final int alreadyPresent;
  final int queuedForSync;
  final int skipped;
  final bool pendingSync;

  int get restoredTotal => otRecords + targets + holidays + profileFields;
}
