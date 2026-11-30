import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;

QueryExecutor? createMemoryQueryExecutor() {
  return NativeDatabase.memory();
}

QueryExecutor? createPersistentQueryExecutor({
  String dbFileName = 'wayfinder_offline.sqlite',
  String? directoryPath,
}) {
  final dir = directoryPath ?? Directory.systemTemp.path;
  final file = File(p.join(dir, dbFileName));
  return NativeDatabase(file);
}
