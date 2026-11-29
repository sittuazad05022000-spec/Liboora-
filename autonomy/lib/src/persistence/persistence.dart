abstract class Persistence {
  Future<void> initialize();
  Future<String?> read();
  Future<void> write(String data);
  Future<void> close();
}
