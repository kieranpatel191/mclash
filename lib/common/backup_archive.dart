import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive_io.dart';
import 'package:path/path.dart' as p;

/// Read metadata without ZipDecoder eagerly expanding symbolic-link contents.
Archive decodeBackupZip(InputStream input, {int maxEntries = 10000}) {
  final directory = ZipDirectory()..read(input);
  if (directory.filePosition < 0 || directory.fileHeaders.length > maxEntries) {
    throw const FormatException('Invalid backup directory');
  }
  final names = <String>{};
  final archive = Archive();
  for (final header in directory.fileHeaders) {
    final file = header.file!;
    final mode = header.externalFileAttributes >> 16;
    if ((mode & 0xf000) == 0xa000 ||
        (file.flags & 1) != 0 ||
        !names.add(file.filename.toLowerCase()) ||
        (file.compressionMethod != CompressionType.none &&
            file.compressionMethod != CompressionType.deflate)) {
      throw const FormatException('Unsupported or duplicate backup entry');
    }
    final entry = file.filename.endsWith('/')
        ? ArchiveFile.directory(file.filename)
        : ArchiveFile.file(file.filename, file.uncompressedSize, file);
    entry.mode = mode;
    entry.compression = file.compressionMethod;
    archive.addFile(entry);
  }
  return archive;
}

/// Validate every member before writing into a fresh restoration directory.
Future<void> extractBackupArchive(
  Archive archive,
  Directory destination, {
  int maxEntries = 10000,
  int maxBytes = 2 * 1024 * 1024 * 1024,
}) async {
  if (archive.length > maxEntries) {
    throw const FormatException('Backup has too many entries');
  }
  final entries = <(ArchiveFile, String)>[];
  final names = <String>{};
  var total = 0;
  for (final file in archive.files) {
    final name = file.name;
    if (name.isEmpty ||
        name.contains('\\') ||
        name.contains(':') ||
        name.contains('\u0000') ||
        p.posix.isAbsolute(name) ||
        p.windows.isAbsolute(name) ||
        p.posix.split(name).contains('..') ||
        file.isSymbolicLink) {
      throw const FormatException('Unsafe backup entry');
    }
    final normalized = p.posix.normalize(name);
    if (normalized == '.' || !names.add(normalized.toLowerCase())) {
      throw const FormatException('Duplicate or empty backup path');
    }
    final kind = file.mode & 0xf000;
    if (kind != 0 && kind != 0x8000 && kind != 0x4000) {
      throw const FormatException('Unsupported backup entry type');
    }
    total += file.size;
    if (file.size < 0 || total > maxBytes) {
      throw const FormatException('Backup is too large');
    }
    entries.add((file, normalized));
  }
  final existing = await FileSystemEntity.type(
    destination.path,
    followLinks: false,
  );
  if (existing != FileSystemEntityType.notFound &&
      existing != FileSystemEntityType.directory) {
    throw const FormatException('Restore directory must not be a link');
  }
  if (existing == FileSystemEntityType.directory &&
      !await destination.list().isEmpty) {
    throw const FormatException('Restore directory must be empty');
  }
  await destination.create(recursive: true);
  final root = await destination.resolveSymbolicLinks();
  try {
    for (final (file, name) in entries) {
      final target = p.join(root, name);
      if (!p.isWithin(root, target)) {
        throw const FormatException('Backup path escapes restore directory');
      }
      if (!file.isFile) {
        await Directory(target).create(recursive: true);
        continue;
      }
      await Directory(p.dirname(target)).create(recursive: true);
      final output = _BoundedArchiveOutput(OutputFileStream(target), file.size);
      try {
        _writeContent(file, output);
        if (output.length != file.size) {
          throw const FormatException('Backup size mismatch');
        }
      } finally {
        await output.close();
      }
    }
  } catch (_) {
    await destination.delete(recursive: true);
    rethrow;
  }
}

void _writeContent(ArchiveFile file, OutputStream output) {
  final raw = file.rawContent;
  if (raw == null || !raw.isCompressed) {
    file.writeContent(output);
    return;
  }
  if (file.compression != CompressionType.deflate) {
    throw const FormatException('Unsupported backup compression');
  }
  final input = raw.getStream(decompress: false);
  final position = input.position;
  // The archive package's native decoder accumulates all output until close.
  // This direct sink enforces the byte limit during each decompression chunk.
  final decoder = ZLibCodec(
    raw: true,
  ).decoder.startChunkedConversion(_ArchiveSink(output));
  try {
    while (!input.isEOS) {
      decoder.add(input.readBytes(min(input.length, 1024)).toUint8List());
    }
    decoder.close();
  } finally {
    input.setPosition(position);
  }
}

class _ArchiveSink implements Sink<List<int>> {
  final OutputStream output;
  _ArchiveSink(this.output);
  @override
  void add(List<int> data) => output.writeBytes(data);
  @override
  void close() => output.flush();
}

class _BoundedArchiveOutput extends OutputStream {
  final OutputFileStream output;
  final int limit;

  _BoundedArchiveOutput(this.output, this.limit)
    : super(byteOrder: output.byteOrder);

  void _check(int count) {
    if (count < 0 || length + count > limit) {
      throw const FormatException('Backup entry exceeds declared size');
    }
  }

  @override
  int get length => output.length;
  @override
  void writeByte(int value) {
    _check(1);
    output.writeByte(value);
  }

  @override
  void writeBytes(List<int> bytes, {int? length}) {
    _check(length ?? bytes.length);
    output.writeBytes(bytes, length: length);
  }

  @override
  void writeStream(InputStream stream) {
    while (!stream.isEOS) {
      writeBytes(stream.readBytes(min(stream.length, 65536)).toUint8List());
    }
  }

  @override
  void flush() => output.flush();
  @override
  void clear() => output.closeSync();
  @override
  Future<void> close() => output.close();
  @override
  void closeSync() => output.closeSync();
  @override
  Uint8List subset(int start, [int? end]) => output.subset(start, end);
}
