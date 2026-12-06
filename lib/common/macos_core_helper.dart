import 'dart:io';

import 'package:path/path.dart' as p;

typedef HelperCommandRunner =
    Future<ProcessResult> Function(String executable, List<String> arguments);

class MacosCoreHelper {
  static const installedPath =
      '/Library/PrivilegedHelperTools/com.follow.mclash.core';
  static const signatureRequirement =
      '=anchor apple generic and identifier "com.follow.mclash.core" and '
      'certificate leaf[subject.OU] = "42M7GZT4B7" and '
      'certificate leaf[field.1.2.840.113635.100.6.1.13] exists';

  final String bundledPath;
  final String helperPath;
  final HelperCommandRunner run;

  MacosCoreHelper({
    required this.bundledPath,
    this.helperPath = installedPath,
    HelperCommandRunner? runner,
  }) : run = runner ?? Process.run;

  Future<bool> isReady() async {
    try {
      final directory = p.dirname(helperPath);
      if (await FileSystemEntity.type(directory, followLinks: false) !=
              FileSystemEntityType.directory ||
          await FileSystemEntity.type(helperPath, followLinks: false) !=
              FileSystemEntityType.file) {
        return false;
      }
      for (final path in [directory, helperPath]) {
        final acl = await run('/bin/ls', ['-lde', path]);
        if (acl.exitCode != 0) return false;
        final aclLines = acl.stdout.toString().trimRight().split('\n');
        if (path == helperPath) {
          if (aclLines.length != 1) return false;
        } else if (aclLines.length > 1) {
          // Reject any allow-write/mutate ACE on /Library/PrivilegedHelperTools,
          // while tolerating benign macOS/MDM "group:everyone deny delete" ACEs.
          final hasWriteAllow = aclLines.skip(1).any(
            (line) => RegExp(
              r'\ballow\b.*\b(write|add_file|add_subdirectory|delete_child|append|chown)\b',
            ).hasMatch(line),
          );
          if (hasWriteAllow) return false;
        }
        final stat = await run('/usr/bin/stat', ['-f', '%u:%p', path]);
        if (stat.exitCode != 0) return false;
        final fields = stat.stdout.toString().trim().split(':');
        if (fields.length != 2 || fields[0] != '0') return false;
        final mode = int.tryParse(fields[1], radix: 8);
        if (mode == null || (mode & 0x12) != 0) return false;
        if (path == helperPath &&
            ((mode & 0x800) == 0 || (mode & 0x49) != 0x49)) {
          return false;
        }
      }
      // Fast path: exact byte-for-byte match.
      final comparison = await run('/usr/bin/cmp', [
        '-s',
        bundledPath,
        helperPath,
      ]);
      if (comparison.exitCode == 0) {
        return true;
      }
      // Cryptographic CDHash equivalence path: when an identical Go core binary
      // is re-signed with a newer RFC3161 CMS timestamp during an app update,
      // verify strict Apple Developer ID requirements on BOTH binaries and
      // confirm identical Mach-O CodeDirectory hashes (CDHash) so TUN starts
      // immediately on the privileged helper with zero non-root cold-start drop.
      return await _matchesVerifiedCdHash();
    } on FileSystemException {
      return false;
    } on ProcessException {
      return false;
    }
  }

  static final RegExp _cdHashPattern = RegExp(
    r'^CDHash=([0-9a-fA-F]{40,64})\s*$',
    multiLine: true,
  );

  Future<String?> _verifiedCdHashOf(String binaryPath) async {
    final verify = await run('/usr/bin/codesign', [
      '--verify',
      '--strict',
      '-R',
      signatureRequirement,
      binaryPath,
    ]);
    if (verify.exitCode != 0) return null;
    final info = await run('/usr/bin/codesign', ['-dvvv', binaryPath]);
    if (info.exitCode != 0) return null;
    final combined = '${info.stderr}\n${info.stdout}';
    final match = _cdHashPattern.firstMatch(combined);
    return match?.group(1)?.toLowerCase();
  }

  Future<bool> _matchesVerifiedCdHash() async {
    final bundledHash = await _verifiedCdHashOf(bundledPath);
    if (bundledHash == null || bundledHash.isEmpty) return false;
    final helperHash = await _verifiedCdHashOf(helperPath);
    return helperHash != null && helperHash == bundledHash;
  }

  static String _quote(String value) => "'${value.replaceAll("'", "'\\''")}'";

  String get installCommand {
    final directory = _quote(p.dirname(helperPath));
    final target = _quote(helperPath);
    final source = _quote(bundledPath);
    final requirement = _quote(signatureRequirement);
    final stopOrphanLine = helperPath == installedPath
        ? '/usr/bin/pkill -TERM -x com.follow.mclash.core 2>/dev/null || true\n'
        : '';
    return '''set -eu
umask 077
test ! -L $directory
if test ! -d $directory; then /bin/mkdir -m 755 $directory; fi
test "\$(/usr/bin/stat -f %u $directory)" = 0
mode=\$(/usr/bin/stat -f %p $directory)
test \$((0\$mode & 0022)) -eq 0
! /bin/ls -lde $directory | /usr/bin/tail -n +2 | /usr/bin/grep -Eq 'allow.*(write|add_file|add_subdirectory|delete_child|append|chown)'
test ! -L $target
if test -e $target; then test -f $target; fi
tmp=\$(/usr/bin/mktemp -d $directory/.mclash-core.XXXXXX)
trap '/bin/rm -f "\$tmp/core"; /bin/rmdir "\$tmp"' EXIT
/bin/cp $source "\$tmp/core"
/bin/chmod -N "\$tmp/core"
/usr/bin/codesign --verify --strict -R $requirement "\$tmp/core"
/usr/sbin/chown root:wheel "\$tmp/core"
/bin/chmod 4755 "\$tmp/core"
$stopOrphanLine/bin/mv -f "\$tmp/core" $target
''';
  }
}
