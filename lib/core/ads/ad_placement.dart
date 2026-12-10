/// Remote-controlled ad slots. Add new values here when wiring more screens.
enum AdPlacement {
  onboardingNative('onboarding_native'),
  languageNative('language_native'),
  appOpenStartup('app_open_startup'),
  exitInterstitial('exit_interstitial'),
  homeBanner('home_banner'),
  learnBanner('learn_banner'),
  setupBanner('setup_banner'),
  roleplayBanner('roleplay_banner'),
  roleplayDetailBanner('roleplay_detail_banner'),
  lessonNative('lesson_native'),
  lessonInterstitial('lesson_interstitial'),
  rewardedXpBoost('rewarded_xp_boost'),
  rewardedHeartRefill('rewarded_heart_refill');

  const AdPlacement(this.firestoreKey);

  final String firestoreKey;

  bool get isBanner =>
      this == AdPlacement.homeBanner ||
      this == AdPlacement.learnBanner ||
      this == AdPlacement.setupBanner ||
      this == AdPlacement.roleplayBanner ||
      this == AdPlacement.roleplayDetailBanner;

  bool get isNative =>
      this == AdPlacement.onboardingNative ||
      this == AdPlacement.languageNative ||
      this == AdPlacement.lessonNative;

  bool get isAppOpen => this == AdPlacement.appOpenStartup;

  bool get isInterstitial =>
      this == AdPlacement.lessonInterstitial ||
      this == AdPlacement.exitInterstitial;

  bool get isRewarded =>
      this == AdPlacement.rewardedXpBoost ||
      this == AdPlacement.rewardedHeartRefill;
}
