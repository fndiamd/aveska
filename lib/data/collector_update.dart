/// A released collector version, "1.2.3". Anything else, such as a
/// development build, is not one.
class CollectorRelease implements Comparable<CollectorRelease> {
  const CollectorRelease._(this.major, this.minor, this.patch);

  static final _pattern = RegExp(r'^(\d{1,4})\.(\d{1,4})\.(\d{1,4})$');

  /// Null unless [text] is exactly three numbers. The version becomes part
  /// of a shell command, so nothing else may get through.
  static CollectorRelease? tryParse(String? text) {
    final m = _pattern.firstMatch(text ?? '');
    // `$` also matches before a final line break.
    if (m == null || m.end != text!.length || text.contains('\n')) return null;
    return CollectorRelease._(
      int.parse(m[1]!),
      int.parse(m[2]!),
      int.parse(m[3]!),
    );
  }

  final int major;
  final int minor;
  final int patch;

  @override
  int compareTo(CollectorRelease other) => major != other.major
      ? major.compareTo(other.major)
      : minor != other.minor
      ? minor.compareTo(other.minor)
      : patch.compareTo(other.patch);

  @override
  String toString() => '$major.$minor.$patch';
}

/// The version to offer, or null when [installed] is current or unknown.
CollectorRelease? collectorUpdate(String? installed, CollectorRelease? latest) {
  final now = CollectorRelease.tryParse(installed);
  if (now == null || latest == null) return null;
  return latest.compareTo(now) > 0 ? latest : null;
}

/// Installs [release] on the server it is run on. One line, because further
/// lines would be read as the sudo password. `sh -c` keeps it independent of
/// the login shell, and `set -e` stops before the install when the download
/// or its checksum fails.
String collectorUpdateCommand(CollectorRelease release) =>
    "sh -c 'set -e; "
    r'D=$(mktemp -d); trap "rm -rf $D" EXIT; cd "$D"; '
    r'F=aveska-linux-$(dpkg --print-architecture); '
    'U=https://github.com/fndiamd/aveska-collector/releases/download/v$release; '
    r'curl -fLO "$U/$F"; curl -fLO "$U/SHA256SUMS"; '
    r'sha256sum -c --ignore-missing SHA256SUMS; chmod +x "$F"; '
    r'sudo "./$F" install; sudo aveska doctor'
    "'";

/// Where the newest collector version comes from.
abstract interface class ReleaseSource {
  /// The newest release, or null when it is not known. Never throws: a
  /// failure here must not get in the way of monitoring.
  Future<CollectorRelease?> latest();
}

/// For sample data, which has no release to compare with.
class NoReleases implements ReleaseSource {
  const NoReleases();

  @override
  Future<CollectorRelease?> latest() async => null;
}
