import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';

QueryExecutor? createMemoryQueryExecutor() {
  return NativeDatabase.memory();
}

QueryExecutor? createPersistentQueryExecutor({
  String dbFileName = 'wayfinder_offline.sqlite',
  String? directoryPath,
}) {
  final dir = directoryPath ?? Directory.systemTemp.path;
  final separator = Platform.pathSeparator;
  final filePath =
      dir.endsWith(separator) ? '$dir$dbFileName' : '$dir$separator$dbFileName';
  final file = File(filePath);
  return NativeDatabase(file);
}
