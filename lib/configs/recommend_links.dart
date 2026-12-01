import 'package:event/event.dart';

import '../basic/methods.dart';

final recommendLinksEvent = Event();
Map<String, String> _recommendLinks = {};
int _requestRevision = 0;

Map<String, String> currentRecommendLinks() => _recommendLinks;

Future<void> initRecommendLinks() async {
  final revision = ++_requestRevision;
  try {
    final links = await methods.configLinks();
    if (revision != _requestRevision) return;
    _recommendLinks = links;
  } catch (_) {
    if (revision != _requestRevision) return;
    _recommendLinks = {};
  }
  recommendLinksEvent.broadcast();
}
