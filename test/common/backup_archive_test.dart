import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:fl_clash/common/backup_archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory sandbox;
  late Directory destination;
  setUp(() async {
    sandbox = await Directory.systemTemp.createTemp('mclash-backup-test-');
    destination = Directory(p.join(sandbox.path, 'restore'));
  });
  tearDown(() async => sandbox.delete(recursive: true));

  for (final name in [
    '../outside',
    '/tmp/absolute',
    'C:\\outside',
    'nested/../../outside',
    'nested\\outside',
  ]) {
    test('rejects unsafe member $name before writing any file', () async {
      final archive = Archive()
        ..addFile(ArchiveFile('config.json', 2, [123, 125]))
        ..addFile(ArchiveFile(name, 1, [1]));
      await expectLater(
        extractBackupArchive(archive, destination),
        throwsFormatException,
      );
      expect(destination.existsSync(), isFalse);
    });
  }

  test('extracts regular files and directory entries', () async {
    final archive = Archive()
      ..addFile(ArchiveFile.directory('profiles/'))
      ..addFile(ArchiveFile('profiles/1.yaml', 3, [97, 98, 99]));
    await extractBackupArchive(archive, destination);
    expect(
      await File(p.join(destination.path, 'profiles/1.yaml')).readAsString(),
      'abc',
    );
  });

  test('rejects archive links and case-colliding members', () async {
    final link = ArchiveFile('link', 0, <int>[])..symbolicLink = '../outside';
    await expectLater(
      extractBackupArchive(Archive()..addFile(link), destination),
      throwsFormatException,
    );
    final duplicate = Archive()
      ..addFile(ArchiveFile('Config.json', 0, <int>[]))
      ..addFile(ArchiveFile('config.json', 0, <int>[]));
    await expectLater(
      extractBackupArchive(duplicate, destination),
      throwsFormatException,
    );
    expect(destination.existsSync(), isFalse);
  });

  test('rejects existing symlink destinations', () async {
    await Link(destination.path).create(sandbox.path);
    await expectLater(
      extractBackupArchive(Archive(), destination),
      throwsFormatException,
    );
  });

  test('limits declared and actual decompressed output', () async {
    final archive = Archive()..addFile(ArchiveFile('data', 3, [1, 2, 3]));
    await expectLater(
      extractBackupArchive(archive, destination, maxBytes: 2),
      throwsFormatException,
    );
    expect(destination.existsSync(), isFalse);
    final mismatched = Archive()..addFile(ArchiveFile('data', 1, [1, 2, 3]));
    await expectLater(
      extractBackupArchive(mismatched, destination),
      throwsFormatException,
    );
    expect(destination.existsSync(), isFalse);
  });

  test(
    'streams deflated zip and enforces actual size before full expansion',
    () async {
      final source = Archive()
        ..addFile(
          ArchiveFile(
            'data',
            4 * 1024 * 1024,
            List<int>.filled(4 * 1024 * 1024, 0),
          ),
        );
      final compressed = ZipEncoder().encode(source);
      final archive = decodeBackupZip(InputMemoryStream(compressed));
      archive.first.size = 1;
      await expectLater(
        extractBackupArchive(archive, destination),
        throwsFormatException,
      );
      expect(destination.existsSync(), isFalse);
      final good = decodeBackupZip(InputMemoryStream(compressed));
      await extractBackupArchive(good, destination);
      expect(
        await File(p.join(destination.path, 'data')).length(),
        4 * 1024 * 1024,
      );
    },
  );

  test('rejects zip symlinks without decoding their payload', () {
    final entry = ArchiveFile('link', 3, [97, 98, 99])
      ..mode = 0xa1ff
      ..symbolicLink = '../outside';
    final zip = ZipEncoder().encode(Archive()..addFile(entry));
    expect(
      () => decodeBackupZip(InputMemoryStream(zip)),
      throwsFormatException,
    );
  });
}
