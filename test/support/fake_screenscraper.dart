import 'package:rarm/services/scraper/artwork_site.dart';
import 'package:rarm/services/scraper/screenscraper.dart';

/// A site that answers a sign-in with [refusal], or takes it.
class FakeScreenScraper extends ScreenScraper {
  FakeScreenScraper({String? user, this.left = 19950, super.devId = 'dev'})
      : _name = user,
        super(devPassword: 'pw');
  String? _name;
  int? left;
  LookupStop? refusal;
  bool refused = false;
  int checks = 0;

  @override
  String? get username => _name;
  @override
  bool get signInRefused => refused;
  @override
  bool get ready => available && _name != null && !refused;
  @override
  int? get lookupsLeft => left;
  @override
  Future<void> load() async {}
  @override
  Future<void> checkLimit() async => checks++;
  @override
  Future<LookupStop?> signIn(String name, String password) async {
    if (refusal == null) {
      _name = name;
      refused = false;
      notifyListeners();
    }
    return refusal;
  }

  @override
  Future<void> signOut() async {
    _name = null;
    notifyListeners();
  }
}
