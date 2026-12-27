import 'security_controller.dart';

enum SecurityStatus { loading, failed, ready }

extension SecurityMetadataStatus on SecurityController {
  /// A failed mutation does not invalidate previously loaded metadata.
  /// A failed read always sets needsReload, including on first load.
  SecurityStatus get status {
    if (loaded && !needsReload) return SecurityStatus.ready;
    if (busy) return SecurityStatus.loading;
    if (needsReload || localizedError != null) return SecurityStatus.failed;
    return SecurityStatus.loading;
  }
}
