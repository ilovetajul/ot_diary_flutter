/// Outcome of one restore item, keeping cache changes separate from sync work.
class RestoreItemResult {
  const RestoreItemResult({
    this.restored = false,
    this.queued = false,
    this.alreadyPresent = false,
    this.skipped = false,
  });

  final bool restored;
  final bool queued;
  final bool alreadyPresent;
  final bool skipped;
}
