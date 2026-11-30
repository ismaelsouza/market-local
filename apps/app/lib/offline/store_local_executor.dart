import 'package:drift/drift.dart';

import 'store_local_executor_stub.dart'
    if (dart.library.io) 'store_local_executor_io.dart'
    as impl;

QueryExecutor? createMemoryQueryExecutor() => impl.createMemoryQueryExecutor();

QueryExecutor? createPersistentQueryExecutor({
  String dbFileName = 'wayfinder_offline.sqlite',
  String? directoryPath,
}) =>
    impl.createPersistentQueryExecutor(
      dbFileName: dbFileName,
      directoryPath: directoryPath,
    );
