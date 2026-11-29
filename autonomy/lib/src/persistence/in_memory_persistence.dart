import 'persistence.dart';

class InMemoryPersistence implements Persistence {
  String? _data;

  @override
  Future<void> initialize() async {}

  @override
  Future<String?> read() async {
    return _data;
  }

  @override
  Future<void> write(String data) async {
    _data = data;
  }

  @override
  Future<void> close() async {
    _data = null;
  }
}
