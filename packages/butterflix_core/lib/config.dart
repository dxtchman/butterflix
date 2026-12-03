/// Settings the host (Flutter app or Hub) gives the shared core at startup.
class CoreConfig {
  CoreConfig._();

  /// Running in a web browser: browsers follow redirects themselves and
  /// can't attach auth headers to media requests.
  static bool browser = false;

  /// Where diagnostics go (debugPrint in the app, the log in the Hub).
  // ignore: avoid_print
  static void Function(String message) log = print;
}
