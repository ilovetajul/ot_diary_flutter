import 'package:material_ui/material_ui.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

/// Adaptive Google test banner shown below the Home calendar shortcut.
class CalendarBannerAd extends StatefulWidget {
  const CalendarBannerAd({super.key});
  @override
  State<CalendarBannerAd> createState() => _CalendarBannerAdState();
}
class _CalendarBannerAdState extends State<CalendarBannerAd> {
  static const _testId = 'ca-app-pub-3940256099942544/6300978111';
  BannerAd? _ad;
  bool _loaded = false, _failed = false, _loading = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_ad == null && !_failed && !_loading) _load();
  }

  Future<void> _load() async {
    if (_loading || _failed || !mounted) return;
    _loading = true;
    try {
      final width = MediaQuery.sizeOf(context).width.truncate();
      // google_mobile_ads 9.3.0 still exposes this API; suppress its deprecation
      // until the plugin's newer adaptive-size API is validated on Android builds.
      // ignore: deprecated_member_use
      final size = await AdSize.getCurrentOrientationAnchoredAdaptiveBannerAdSize(width);
      if (!mounted || size == null) {
        _loading = false;
        if (mounted) setState(() => _failed = true);
        return;
      }
      final ad = BannerAd(
        adUnitId: _testId, request: const AdRequest(nonPersonalizedAds: true), size: size,
        listener: BannerAdListener(
          onAdLoaded: (value) {
            _loading = false;
            if (!mounted) { value.dispose(); return; }
            setState(() => _loaded = true);
          },
          onAdFailedToLoad: (value, error) {
            value.dispose();
            _loading = false;
            if (mounted) setState(() { _ad = null; _failed = true; _loaded = false; });
          },
        ),
      );
      _ad = ad;
      await ad.load();
    } catch (_) {
      _loading = false;
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  void dispose() { _ad?.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final ad = _ad;
    if (!_loaded || ad == null || _failed) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Center(child: SizedBox(
        width: ad.size.width.toDouble(), height: ad.size.height.toDouble(),
        child: AdWidget(ad: ad),
      )),
    );
  }
}
