import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:fluentta_ai/core/crash/crash_reporter.dart';
import 'package:fluentta_ai/core/storage/local_storage.dart';
import 'package:fluentta_ai/data/models/user_model.dart';

class UserRepository {
  UserRepository(this._localStorage);

  final LocalStorage _localStorage;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  static const String _usersCollection = 'users';

  CollectionReference<Map<String, dynamic>> get _usersRef =>
      _firestore.collection(_usersCollection);

  DocumentReference<Map<String, dynamic>> _userDoc(String uid) =>
      _usersRef.doc(uid);

  Future<void> _ensureAuthTokenReady(User user) async {
    await user.getIdToken(true);
  }

  Future<void> syncUserFromAuth({
    required User user,
    required String authProvider,
    String? fullName,
  }) async {
    await _ensureAuthTokenReady(user);

    final docRef = _userDoc(user.uid);
    final snapshot = await docRef.get();
    final isNew = !snapshot.exists;

    // Pull remote setup before pushing empty local state (e.g. after reinstall).
    if (!isNew) {
      await syncSetupFromFirestore(user.uid);
      await syncLivesFromFirestore(user.uid);
      await syncLearningStatsFromFirestore(user.uid);
      await syncDailyGoalFromFirestore(user.uid);
    }

    final localLanguage = _localStorage.selectedLanguage ?? 'en';
    final localOnboardingComplete = _localStorage.isOnboardingComplete;

    final resolvedFullName = fullName?.trim().isNotEmpty == true
        ? fullName!.trim()
        : (user.displayName ?? '');

    final userModel = UserModel(
      uid: user.uid,
      email: user.email ?? '',
      displayName: user.displayName ?? resolvedFullName,
      fullName: resolvedFullName,
      selectedLanguage: localLanguage,
      onboardingComplete: localOnboardingComplete,
      authProvider: authProvider,
      photoUrl: user.photoURL,
      englishGoal: _localStorage.englishGoal,
      englishLevel: _localStorage.englishLevel,
      dailyGoalMinutes: _localStorage.dailyGoalMinutes,
      setupComplete: _localStorage.hasCompletedSetup,
    );

    try {
      await docRef.set(
        userModel.toFirestore(isNew: isNew),
        SetOptions(merge: true),
      );

      await syncLocalPreferencesToFirestore(user.uid);

      if (isNew) {
        await updateLives(uid: user.uid, lives: _localStorage.lives);
      }

      final saved = await docRef.get();
      if (!saved.exists) {
        throw FirebaseException(
          plugin: 'cloud_firestore',
          code: 'data-loss',
          message: 'User profile could not be verified after save.',
        );
      }

      if (kDebugMode) {
        debugPrint('Firestore: user saved → users/${user.uid}');
        debugPrint('Firestore data: ${saved.data()}');
      }
    } on FirebaseException catch (e, stack) {
      CrashReporter.reportHandled(e, stack, 'Firestore save');
      if (kDebugMode) {
        debugPrint('Firestore save failed: ${e.code} → ${e.message}');
      }
      rethrow;
    }
  }

  Future<void> createUserProfile({
    required User user,
    required String fullName,
    required String authProvider,
  }) async {
    await syncUserFromAuth(
      user: user,
      authProvider: authProvider,
      fullName: fullName,
    );
  }

  Future<void> updateLanguage({
    required String uid,
    required String languageCode,
  }) async {
    await _userDoc(uid).set(
      {
        'selectedLanguage': languageCode,
        'updatedAt': FieldValue.serverTimestamp(),
      },
      SetOptions(merge: true),
    );
  }

  Future<void> updateOnboarding({
    required String uid,
    required bool isComplete,
  }) async {
    await _userDoc(uid).set(
      {
        'onboardingComplete': isComplete,
        'updatedAt': FieldValue.serverTimestamp(),
      },
      SetOptions(merge: true),
    );
  }

  Future<void> updateLastLogin(String uid) async {
    await _userDoc(uid).set(
      {
        'lastLoginAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      },
      SetOptions(merge: true),
    );
  }

  Future<void> saveFcmToken({
    required String uid,
    required String token,
  }) async {
    await _userDoc(uid).set(
      {
        'fcmToken': token,
        'fcmTokenUpdatedAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      },
      SetOptions(merge: true),
    );
  }

  Future<UserModel?> getUser(String uid) async {
    final snapshot = await _userDoc(uid).get();
    if (!snapshot.exists) return null;
    return UserModel.fromFirestore(snapshot);
  }

  Stream<UserModel?> watchUser(String uid) {
    return _userDoc(uid).snapshots().map((snapshot) {
      if (!snapshot.exists) return null;
      return UserModel.fromFirestore(snapshot);
    });
  }

  Future<void> syncLocalPreferencesToFirestore(String uid) async {
    final payload = <String, dynamic>{
      'selectedLanguage': _localStorage.selectedLanguage ?? 'en',
      'onboardingComplete': _localStorage.isOnboardingComplete,
      'updatedAt': FieldValue.serverTimestamp(),
    };

    if (_localStorage.englishGoal != null) {
      payload['englishGoal'] = _localStorage.englishGoal;
    }
    if (_localStorage.englishLevel != null) {
      payload['englishLevel'] = _localStorage.englishLevel;
    }
    if (_localStorage.dailyGoalMinutes != null) {
      payload['dailyGoalMinutes'] = _localStorage.dailyGoalMinutes;
    }
    if (_localStorage.hasCompletedSetup) {
      payload['setupComplete'] = true;
    }

    await _userDoc(uid).set(payload, SetOptions(merge: true));
  }

  Future<void> syncLearningStatsFromLocal(String uid) async {
    await updateLearningStats(
      uid: uid,
      xpEarned: _localStorage.xpEarned,
      lessonsCompletedCount: _localStorage.lessonsCompletedCount,
      wordsLearnedCount: _localStorage.wordsLearnedCount,
      correctionsCount: _localStorage.correctionsCount,
    );
  }

  Future<void> syncLivesFromFirestore(String uid) async {
    final state = await fetchHeartState(uid);
    if (state == null) return;
    await _localStorage.saveLives(state.lives);
    if (state.lastHeartResetDate != null &&
        state.lastHeartResetDate!.isNotEmpty) {
      await _localStorage.setLastHeartResetDate(state.lastHeartResetDate!);
    }
  }

  Future<void> syncLearningStatsFromFirestore(String uid) async {
    final stats = await fetchLearningStats(uid);
    if (stats == null) return;

    await _localStorage.saveStats(
      xpEarned: stats['xpEarned'],
      lessonsCompletedCount: stats['lessonsCompletedCount'],
      wordsLearnedCount: stats['wordsLearnedCount'],
      correctionsCount: stats['correctionsCount'],
    );
  }

  Future<void> saveSetupPreferences({
    required String uid,
    required String englishGoal,
    required String englishLevel,
    required int dailyGoalMinutes,
  }) async {
    await _localStorage.saveSetupPreferences(
      englishGoal: englishGoal,
      englishLevel: englishLevel,
      dailyGoalMinutes: dailyGoalMinutes,
    );

    await _userDoc(uid).set(
      {
        'englishGoal': englishGoal,
        'englishLevel': englishLevel,
        'dailyGoalMinutes': dailyGoalMinutes,
        if (_localStorage.hasCompletedSetup) 'setupComplete': true,
        'updatedAt': FieldValue.serverTimestamp(),
      },
      SetOptions(merge: true),
    );
  }

  Future<void> completeSetup({
    required String uid,
    required String englishGoal,
    required String englishLevel,
    required int dailyGoalMinutes,
  }) async {
    await saveSetupPreferences(
      uid: uid,
      englishGoal: englishGoal,
      englishLevel: englishLevel,
      dailyGoalMinutes: dailyGoalMinutes,
    );

    await _localStorage.setSetupComplete();

    await _userDoc(uid).set(
      {
        'setupComplete': true,
        'updatedAt': FieldValue.serverTimestamp(),
      },
      SetOptions(merge: true),
    );
  }

  Future<bool> syncSetupFromFirestore(String uid) async {
    final user = await getUser(uid);
    if (user == null) return false;

    final completedOnServer = user.setupComplete ||
        (user.englishGoal != null &&
            user.englishLevel != null &&
            user.dailyGoalMinutes != null);

    if (user.englishGoal != null &&
        user.englishLevel != null &&
        user.dailyGoalMinutes != null) {
      await _localStorage.saveSetupPreferences(
        englishGoal: user.englishGoal!,
        englishLevel: user.englishLevel!,
        dailyGoalMinutes: user.dailyGoalMinutes!,
      );
    }

    if (completedOnServer) {
      await _localStorage.setSetupComplete();
    }

    return completedOnServer;
  }

  Future<void> updateLives({
    required String uid,
    required int lives,
  }) async {
    await _userDoc(uid).set(
      {
        'lives': lives.clamp(0, 99),
        if (_localStorage.lastHeartResetDate != null)
          'lastHeartResetDate': _localStorage.lastHeartResetDate,
        'updatedAt': FieldValue.serverTimestamp(),
      },
      SetOptions(merge: true),
    );
  }

  Future<int?> fetchLives(String uid) async {
    final state = await fetchHeartState(uid);
    return state?.lives;
  }

  Future<UserHeartState?> fetchHeartState(String uid) async {
    final user = await getUser(uid);
    if (user?.lives == null) return null;
    return UserHeartState(
      lives: user!.lives!,
      lastHeartResetDate: user.lastHeartResetDate,
    );
  }

  Future<void> updateFullName({
    required String uid,
    required String fullName,
  }) async {
    await _userDoc(uid).set(
      {
        'fullName': fullName,
        'displayName': fullName,
        'updatedAt': FieldValue.serverTimestamp(),
      },
      SetOptions(merge: true),
    );
  }

  Future<void> updateLearningStats({
    required String uid,
    required int xpEarned,
    required int lessonsCompletedCount,
    required int wordsLearnedCount,
    required int correctionsCount,
  }) async {
    await _userDoc(uid).set(
      {
        'xpEarned': xpEarned,
        'lessonsCompletedCount': lessonsCompletedCount,
        'wordsLearnedCount': wordsLearnedCount,
        'correctionsCount': correctionsCount,
        if (_localStorage.xpBoostAdDate != null &&
            _localStorage.xpBoostAdDate!.isNotEmpty) ...{
          'xpBoostAdDate': _localStorage.xpBoostAdDate,
          'xpBoostAdCount': _localStorage.xpBoostAdCount,
        },
        if (_localStorage.heartRefillAdDate != null &&
            _localStorage.heartRefillAdDate!.isNotEmpty) ...{
          'heartRefillAdDate': _localStorage.heartRefillAdDate,
          'heartRefillAdCount': _localStorage.heartRefillAdCount,
        },
        'lessonXpGranted': _localStorage.lessonXpGrantedRaw,
        'xpBoostClaimed': _localStorage.xpBoostClaimedRaw,
        'updatedAt': FieldValue.serverTimestamp(),
      },
      SetOptions(merge: true),
    );
  }

  Future<void> restoreXpCapsFromFirestore(String uid) async {
    final snapshot = await _userDoc(uid).get();
    if (!snapshot.exists) return;
    final data = snapshot.data();
    if (data == null) return;

    int? readInt(Object? value) {
      if (value is int) return value;
      if (value is num) return value.toInt();
      return null;
    }

    final remoteDate = data['xpBoostAdDate'] as String?;
    final remoteCount = readInt(data['xpBoostAdCount']);
    await _mergeDailyAdUsage(
      remoteDate: remoteDate,
      remoteCount: remoteCount,
      localDate: _localStorage.xpBoostAdDate,
      localCount: _localStorage.xpBoostAdCount,
      save: _localStorage.saveXpBoostAdUsage,
    );

    final heartDate = data['heartRefillAdDate'] as String?;
    final heartCount = readInt(data['heartRefillAdCount']);
    await _mergeDailyAdUsage(
      remoteDate: heartDate,
      remoteCount: heartCount,
      localDate: _localStorage.heartRefillAdDate,
      localCount: _localStorage.heartRefillAdCount,
      save: _localStorage.saveHeartRefillAdUsage,
    );

    final granted = data['lessonXpGranted'] as String?;
    if (granted != null && granted.isNotEmpty) {
      await _localStorage.restoreLessonXpGranted(granted);
    }
    final claimed = data['xpBoostClaimed'] as String?;
    if (claimed != null && claimed.isNotEmpty) {
      await _localStorage.restoreXpBoostClaimed(claimed);
    }
  }

  Future<void> _mergeDailyAdUsage({
    required String? remoteDate,
    required int? remoteCount,
    required String? localDate,
    required int localCount,
    required Future<void> Function(String isoDate, int count) save,
  }) async {
    final now = DateTime.now();
    final today =
        '${now.year.toString().padLeft(4, '0')}-'
        '${now.month.toString().padLeft(2, '0')}-'
        '${now.day.toString().padLeft(2, '0')}';
    final remoteToday = remoteDate == today ? (remoteCount ?? 0) : 0;
    final localToday = localDate == today ? localCount : 0;
    final best = remoteToday > localToday ? remoteToday : localToday;
    if (best > 0) {
      await save(today, best);
      return;
    }
    if (remoteDate != null &&
        remoteDate.isNotEmpty &&
        remoteCount != null &&
        (localDate == null || localDate.isEmpty)) {
      await save(remoteDate, remoteCount);
    }
  }

  Future<Map<String, int>?> fetchLearningStats(String uid) async {
    final snapshot = await _userDoc(uid).get();
    if (!snapshot.exists) return null;
    final data = snapshot.data();
    if (data == null) return null;

    int? readInt(Object? value) {
      if (value is int) return value;
      if (value is num) return value.toInt();
      return null;
    }

    final stats = <String, int>{};
    final xp = readInt(data['xpEarned']);
    final lessons = readInt(data['lessonsCompletedCount']);
    final words = readInt(data['wordsLearnedCount']);
    final corrections = readInt(data['correctionsCount']);

    if (xp != null) stats['xpEarned'] = xp;
    if (lessons != null) stats['lessonsCompletedCount'] = lessons;
    if (words != null) stats['wordsLearnedCount'] = words;
    if (corrections != null) stats['correctionsCount'] = corrections;

    return stats.isEmpty ? null : stats;
  }

  Future<Map<String, Object?>?> fetchDailyGoal(String uid) async {
    final snapshot = await _userDoc(uid).get();
    if (!snapshot.exists) return null;
    final data = snapshot.data();
    if (data == null) return null;

    int? readInt(Object? value) {
      if (value is int) return value;
      if (value is num) return value.toInt();
      return null;
    }

    final progress = readInt(data['dailyProgressMinutes']);
    final streak = readInt(data['streakDays']);
    final progressDate = data['dailyProgressDate'] as String?;
    final lastActive = data['lastStreakActiveDate'] as String?;

    if (progress == null &&
        streak == null &&
        progressDate == null &&
        lastActive == null) {
      return null;
    }

    return {
      'dailyProgressMinutes': progress,
      'streakDays': streak,
      'dailyProgressDate': progressDate,
      'lastStreakActiveDate': lastActive,
    };
  }

  Future<void> syncDailyGoalFromLocal(String uid) async {
    await _userDoc(uid).set(
      {
        'dailyProgressMinutes': _localStorage.dailyProgressMinutes,
        'dailyProgressDate':
            _localStorage.lastDailyProgressDate ?? _todayIsoDate(),
        'streakDays': _localStorage.streakDays,
        if (_localStorage.lastStreakActiveDate != null)
          'lastStreakActiveDate': _localStorage.lastStreakActiveDate,
        'updatedAt': FieldValue.serverTimestamp(),
      },
      SetOptions(merge: true),
    );
  }

  Future<void> syncDailyGoalFromFirestore(String uid) async {
    final remote = await fetchDailyGoal(uid);
    if (remote == null) return;

    final today = _todayIsoDate();
    final remoteDate = remote['dailyProgressDate'] as String?;
    final remoteProgress = remote['dailyProgressMinutes'] as int?;
    final remoteStreak = remote['streakDays'] as int?;
    final remoteLastActive = remote['lastStreakActiveDate'] as String?;

    var progress = _localStorage.dailyProgressMinutes;
    if (remoteDate == today && remoteProgress != null) {
      if (_localStorage.lastDailyProgressDate != today) {
        progress = remoteProgress;
      } else {
        progress = remoteProgress > progress ? remoteProgress : progress;
      }
    }

    var streak = _localStorage.streakDays;
    if (remoteStreak != null && remoteStreak > streak) {
      streak = remoteStreak;
    }

    String? lastActive = _localStorage.lastStreakActiveDate;
    if (remoteLastActive != null && remoteLastActive.isNotEmpty) {
      if (lastActive == null || lastActive.isEmpty) {
        lastActive = remoteLastActive;
      } else if (remoteLastActive.compareTo(lastActive) >= 0) {
        lastActive = remoteLastActive;
      }
    }

    await _localStorage.saveDailyGoalState(
      dailyProgressMinutes: progress,
      dailyProgressDate: today,
      streakDays: streak,
      lastStreakActiveDate: lastActive,
    );
  }

  String _todayIsoDate() {
    final now = DateTime.now();
    return '${now.year.toString().padLeft(4, '0')}-'
        '${now.month.toString().padLeft(2, '0')}-'
        '${now.day.toString().padLeft(2, '0')}';
  }

  Future<void> deleteUserAccount(String uid) async {
    final progressRef = _userDoc(uid).collection('lessonProgress');
    while (true) {
      final snapshot = await progressRef.limit(450).get();
      if (snapshot.docs.isEmpty) break;

      final batch = _firestore.batch();
      for (final doc in snapshot.docs) {
        batch.delete(doc.reference);
      }
      await batch.commit();
    }

    await _userDoc(uid).delete();
  }
}
