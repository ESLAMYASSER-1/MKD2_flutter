import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

/// Round 3 #11: Measures local SQLite reported DB size before archiving, after
/// DELETE only, and after VACUUM. Documented result (asserted below):
/// - DELETE reduces row count but does NOT shrink reported size (`page_count * page_size`).
/// - VACUUM/compaction is required to shrink reported size.
void main() {
  test('Archiving DELETE does not shrink reported SQLite size until VACUUM', () {
    final tempDir = Directory.systemTemp.createTempSync('mkd2_archive_size_');
    final dbFile = File(p.join(tempDir.path, 'archive_size.sqlite'));
    final db = sqlite3.open(dbFile.path);
    try {
      db.execute('create table sales_chain_rows (id integer primary key, payload blob not null)');
      db.execute('begin');
      final blob = Uint8List(8192)..fillRange(0, 8192, 0x5A);
      for (var i = 0; i < 600; i++) {
        db.execute('insert into sales_chain_rows (payload) values (?)', [blob]);
      }
      db.execute('commit');

      int pageCount() => (db.select('PRAGMA page_count').first.values.first as int);
      int pageSize() => (db.select('PRAGMA page_size').first.values.first as int);
      int reportedBytes() => pageCount() * pageSize();
      int rowCount() => (db.select('select count(*) as c from sales_chain_rows').first['c'] as int);

      final rowsBefore = rowCount();
      final pagesBefore = pageCount();
      final bytesBefore = reportedBytes();
      expect(rowsBefore, 600);
      expect(bytesBefore, greaterThan(600 * 8192));

      // "Archive": delete 590 of 600 chains (keep 10 retained/open rows).
      db.execute('delete from sales_chain_rows where id > 10');
      final rowsAfterDelete = rowCount();
      final pagesAfterDelete = pageCount();
      final bytesAfterDelete = reportedBytes();

      expect(rowsAfterDelete, 10);
      // SQLite keeps freed pages in the freelist; reported size does not drop on DELETE.
      expect(pagesAfterDelete, pagesBefore);
      expect(bytesAfterDelete, bytesBefore);

      // Compaction: VACUUM rebuilds the file and shrinks reported size.
      db.execute('VACUUM');
      final rowsAfterVacuum = rowCount();
      final pagesAfterVacuum = pageCount();
      final bytesAfterVacuum = reportedBytes();

      expect(rowsAfterVacuum, 10);
      expect(pagesAfterVacuum, lessThan(pagesBefore));
      expect(bytesAfterVacuum, lessThan(bytesBefore));

      final pageSizeBytes = pageSize();
      // ignore: avoid_print
      print(
        'SQLite archive size measurement (bytes): before=$bytesBefore '
        'afterDelete=$bytesAfterDelete afterVacuum=$bytesAfterVacuum '
        '(page_count x page_size: $pagesBefore x $pageSizeBytes = '
        '${pagesBefore * pageSizeBytes} -> $pagesAfterDelete x $pageSizeBytes = '
        '${pagesAfterDelete * pageSizeBytes} -> $pagesAfterVacuum x $pageSizeBytes = '
        '${pagesAfterVacuum * pageSizeBytes})',
      );
    } finally {
      db.close();
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    }
  });
}
