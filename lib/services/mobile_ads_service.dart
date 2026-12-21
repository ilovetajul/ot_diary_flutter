import 'package:flutter/foundation.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

/// Test-only ads. Production inventory is deliberately not configured.
class MobileAdsService {
  MobileAdsService._();
  static const _testId = 'ca-app-pub-3940256099942544/1033173712';
  static bool _started = false, _ready = false, _loading = false, _eligible = false;
  static int _saves = 0;
  static InterstitialAd? _ad;

  static Future<void> initialize() async {
    if (_started) return;
    _started = true;
    try {
      // Restrict test inventory to general-audience content and avoid behavioral personalization.
      await MobileAds.instance.updateRequestConfiguration(
        RequestConfiguration(maxAdContentRating: MaxAdContentRating.g),
      );
      await MobileAds.instance.initialize().timeout(const Duration(seconds: 8));
      _ready = true;
      _load();
    } catch (e, st) {
      debugPrint('Ads unavailable; continuing without ads: $e');
      debugPrintStack(stackTrace: st);
    }
  }

  static void recordSuccessfulOtSave() {
    if (_ready && ++_saves >= 8) _eligible = true;
  }

  /// Called only on month navigation, never during OT typing or saving.
  static void onNaturalTransition() {
    if (!_ready) return;
    final ad = _ad;
    if (!_eligible || ad == null) { if (ad == null) _load(); return; }
    _ad = null; _eligible = false; _saves = 0;
    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdDismissedFullScreenContent: (value) { value.dispose(); _load(); },
      onAdFailedToShowFullScreenContent: (value, error) { value.dispose(); _load(); },
    );
    try { ad.show(); } catch (e) { debugPrint('Interstitial skipped: $e'); ad.dispose(); _load(); }
  }

  static void _load() {
    if (!_ready || _loading || _ad != null) return;
    _loading = true;
    try {
      InterstitialAd.load(
        adUnitId: _testId, request: const AdRequest(nonPersonalizedAds: true),
        adLoadCallback: InterstitialAdLoadCallback(
          onAdLoaded: (ad) { _loading = false; _ad = ad; },
          onAdFailedToLoad: (error) { _loading = false; debugPrint('Interstitial unavailable: $error'); },
        ),
      );
    } catch (e) { _loading = false; debugPrint('Interstitial request skipped: $e'); }
  }
}
