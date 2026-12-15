/// Decides whether a language/display preference arriving from the server should replace the one on the phone.
/// Rule: never overwrite a change that is still waiting to be sent; otherwise the newer timestamp wins.
bool shouldApplyRemotePreference({
  required DateTime? localUpdatedAt,
  required DateTime remoteUpdatedAt,
  required bool hasPendingLocalChange,
}) {
  if (hasPendingLocalChange) return false;
  if (localUpdatedAt == null) return true;
  return remoteUpdatedAt.isAfter(localUpdatedAt);
}
