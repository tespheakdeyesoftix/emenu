/// Serializes complete writes to one physical printer, including writes made
/// through different logical printer assignments.
class PrinterQueue {
  final _tails = <String, Future<void>>{};

  Future<void> run(String destination, Future<void> Function() write) {
    final previous = _tails[destination] ?? Future<void>.value();
    final result = previous.then((_) => write());
    final tail = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    _tails[destination] = tail;
    return result.whenComplete(() {
      if (identical(_tails[destination], tail)) _tails.remove(destination);
    });
  }
}
