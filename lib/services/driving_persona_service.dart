import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../screens/driving_mode_screen.dart';
import 'driving_score_service.dart';

enum DrivingPersonaType {
  ecoCruiser,
  cityCommuter,
  aggressiveAccelerator,
  highwayMaster,
  cautiousGuardian,
  dynamicPilot,
  calibrating,
}

class DrivingPersona {
  final DrivingPersonaType type;
  final String name;
  final String title;
  final String tagline;
  final String description;
  final String aiRecommendation;
  final Color primaryColor;
  final Color secondaryColor;
  final IconData icon;
  final String ecoTier;

  const DrivingPersona({
    required this.type,
    required this.name,
    required this.title,
    required this.tagline,
    required this.description,
    required this.aiRecommendation,
    required this.primaryColor,
    required this.secondaryColor,
    required this.icon,
    required this.ecoTier,
  });
}

class SafetyBadge {
  final String id;
  final String title;
  final String subtitle;
  final String criteria;
  final IconData icon;
  final Color color;
  final bool isUnlocked;
  final double progress; // 0.0 to 1.0
  final String progressLabel;

  const SafetyBadge({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.criteria,
    required this.icon,
    required this.color,
    required this.isUnlocked,
    required this.progress,
    required this.progressLabel,
  });
}

class EcoSafetyReport {
  final DrivingPersona persona;
  final int overallEcoScore; // 0 - 100
  final int accelerationScore;
  final int brakingScore;
  final int corneringScore;
  final int speedScore;
  final double totalDistanceKm;
  final int tripsAnalyzed;
  final double fuelSavedLiters;
  final double co2SavedKg;
  final double treesPlantedEquivalent;
  final int currentStreak;
  final int bestStreak;
  final String driverRank;
  final int currentXp;
  final int nextRankXp;
  final double rankProgress; // 0.0 - 1.0
  final List<SafetyBadge> allBadges;

  const EcoSafetyReport({
    required this.persona,
    required this.overallEcoScore,
    required this.accelerationScore,
    required this.brakingScore,
    required this.corneringScore,
    required this.speedScore,
    required this.totalDistanceKm,
    required this.tripsAnalyzed,
    required this.fuelSavedLiters,
    required this.co2SavedKg,
    required this.treesPlantedEquivalent,
    required this.currentStreak,
    required this.bestStreak,
    required this.driverRank,
    required this.currentXp,
    required this.nextRankXp,
    required this.rankProgress,
    required this.allBadges,
  });

  int get unlockedBadgeCount => allBadges.where((b) => b.isUnlocked).length;
}

class DrivingPersonaService {
  static const String _keyBestStreak = 'driveiq_best_smooth_streak';

  // --- PREDEFINED PERSONA CATALOG ---
  static const DrivingPersona ecoCruiserPersona = DrivingPersona(
    type: DrivingPersonaType.ecoCruiser,
    name: 'Eco Cruiser',
    title: 'Eco Cruiser',
    tagline: 'Master of Momentum & Clean Mobility',
    description:
        'Silky smooth throttle control with anticipatory braking. Conserves vehicle inertia and cuts exhaust emissions by up to 24%.',
    aiRecommendation:
        'Outstanding throttle discipline! Coast earlier before red lights to boost regenerative balance to 98%.',
    primaryColor: Color(0xFF00E676),
    secondaryColor: Color(0xFF00B0FF),
    icon: Icons.eco_rounded,
    ecoTier: 'Tier S • Eco Master',
  );

  static const DrivingPersona cityCommuterPersona = DrivingPersona(
    type: DrivingPersonaType.cityCommuter,
    name: 'City Commuter',
    title: 'City Commuter',
    tagline: 'Patient Navigator of Urban Gridlock',
    description:
        'Handles frequent stop-and-go corridors with high patience and steady lane composure despite dense city friction.',
    aiRecommendation:
        'Anticipate traffic flow 2-3 cars ahead to avoid abrupt stop-cycles and trim your idling fuel burn.',
    primaryColor: Color(0xFFFFB300),
    secondaryColor: Color(0xFFFF7043),
    icon: Icons.location_city_rounded,
    ecoTier: 'Tier A • Urban Pro',
  );

  static const DrivingPersona aggressiveAcceleratorPersona = DrivingPersona(
    type: DrivingPersonaType.aggressiveAccelerator,
    name: 'Aggressive Accelerator',
    title: 'Aggressive Accelerator',
    tagline: 'High-Throttle Sprinter',
    description:
        'Frequent sharp throttle surges and late braking maneuvers. High dynamic power, but consumes ~20% more fuel and accelerates brake wear.',
    aiRecommendation:
        'Ease your take-off rate under 2.5 m/s² and increase your forward cushion to instantly recover 1.5+ liters per 100km.',
    primaryColor: Color(0xFFFF5252),
    secondaryColor: Color(0xFFFF1744),
    icon: Icons.bolt_rounded,
    ecoTier: 'Tier C • High Consumption',
  );

  static const DrivingPersona highwayMasterPersona = DrivingPersona(
    type: DrivingPersonaType.highwayMaster,
    name: 'Zen Highway Master',
    title: 'Zen Highway Master',
    tagline: 'Long-Range Aerodynamic Flow',
    description:
        'Maintains optimal cruising velocity, steady aerodynamic efficiency, and flawless lane buffer spacing across highways.',
    aiRecommendation:
        'Use gradual lane changes and smooth slipstream pacing to preserve your pristine speed compliance.',
    primaryColor: Color(0xFF00E5FF),
    secondaryColor: Color(0xFF7C4DFF),
    icon: Icons.alt_route_rounded,
    ecoTier: 'Tier S • Aero Pro',
  );

  static const DrivingPersona cautiousGuardianPersona = DrivingPersona(
    type: DrivingPersonaType.cautiousGuardian,
    name: 'Cautious Guardian',
    title: 'Cautious Guardian',
    tagline: 'Maximum Vigilance & Zero Risk',
    description:
        'Zero sudden maneuvers, gentle turns, and strict adherence to speed limits. Prioritizes passenger peace of mind above all.',
    aiRecommendation:
        'Your defensive driving is stellar! Continue your steady spacing and anticipatory braking.',
    primaryColor: Color(0xFF7C4DFF),
    secondaryColor: Color(0xFF00E5FF),
    icon: Icons.shield_rounded,
    ecoTier: 'Tier A+ • Guardian Shield',
  );

  static const DrivingPersona dynamicPilotPersona = DrivingPersona(
    type: DrivingPersonaType.dynamicPilot,
    name: 'Dynamic Pilot',
    title: 'Dynamic Pilot',
    tagline: 'Agile Precision & Responsive Dynamics',
    description:
        'Spirited cornering and active handling while keeping emergency braking within safe vehicle thresholds.',
    aiRecommendation:
        'Ease entry speeds into tight bends to reduce lateral G-forces and prolong tire tread lifespan.',
    primaryColor: Color(0xFFE040FB),
    secondaryColor: Color(0xFF00E5FF),
    icon: Icons.sports_score_rounded,
    ecoTier: 'Tier B • Spirited Pilot',
  );

  static const DrivingPersona calibratingPersona = DrivingPersona(
    type: DrivingPersonaType.calibrating,
    name: 'Calibrating...',
    title: 'Novice Navigator',
    tagline: 'AI Telemetry Engine Calibrating',
    description:
        'Complete your first trips in Driving Mode. The AI will monitor your throttle, braking, and turn dynamics to construct your profile.',
    aiRecommendation:
        'Take a short drive in Drive Mode! Gentle acceleration and anticipatory braking will unlock the Eco Cruiser persona.',
    primaryColor: Color(0xFF64B5F6),
    secondaryColor: Color(0xFF00E5FF),
    icon: Icons.psychology_alt_rounded,
    ecoTier: 'Calibrating',
  );

  /// Helper to calculate CO₂ and fuel savings for a single trip
  static Map<String, double> calculateSavingsForTrip({
    required double distanceKm,
    required int overallScore,
  }) {
    if (distanceKm <= 0.05) {
      return {'fuelSavedLiters': 0.0, 'co2SavedKg': 0.0};
    }

    // Standard gasoline vehicle consumes ~7.5 L / 100km (0.075 L/km).
    // Aggressive driving increases consumption by up to 25%.
    // An eco driver with score >= 75 saves between 5% and 22% fuel compared to baseline.
    double efficiencyFactor = 0.0;
    if (overallScore >= 70) {
      efficiencyFactor = ((overallScore - 70) / 30.0).clamp(0.0, 1.0) * 0.22;
    }

    // Liters saved = distanceKm * 0.075 * efficiencyFactor
    double litersSaved = distanceKm * 0.075 * efficiencyFactor;
    // 1 liter gasoline = 2.31 kg CO2 emitted
    double co2Saved = litersSaved * 2.31;

    return {
      'fuelSavedLiters': double.parse(litersSaved.toStringAsFixed(3)),
      'co2SavedKg': double.parse(co2Saved.toStringAsFixed(3)),
    };
  }

  /// Evaluates telemetry across multiple trips and constructs the EcoSafetyReport
  static Future<EcoSafetyReport> analyzeTelemetry(
    List<TripLog> trips, {
    DrivingMetrics? latestTripMetrics,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    int storedBestStreak = prefs.getInt(_keyBestStreak) ?? 0;

    if (trips.isEmpty && latestTripMetrics == null) {
      return _buildEmptyReport(storedBestStreak);
    }

    // Aggregate statistics across trips
    double totalDistanceKm = 0.0;
    double totalFuelSaved = 0.0;
    double totalCo2Saved = 0.0;

    int sumOverallScore = 0;
    int sumAccelScore = 0;
    int sumBrakeScore = 0;
    int sumTurnScore = 0;
    int sumSpeedScore = 0;

    int totalHardAccels = 0;
    int totalHarshBrakes = 0;
    int totalSharpTurns = 0;
    int totalOverspeedSec = 0;

    int tripsCount = 0;
    int currentStreak = 0;
    bool streakActive = true;

    // Process from newest to oldest for streak calculation
    for (int i = 0; i < trips.length; i++) {
      final trip = trips[i];
      double dist = _parseDistance(trip.distance);
      totalDistanceKm += dist;

      // Extract or derive score metrics
      int overall = trip.overallScore ?? _estimateScoreFromSpeed(trip.avgSpeed);
      int accel = trip.accelerationScore ?? overall;
      int brake = trip.brakingScore ?? overall;
      int turn = trip.corneringScore ?? overall;
      int speed = trip.speedScore ?? overall;

      sumOverallScore += overall;
      sumAccelScore += accel;
      sumBrakeScore += brake;
      sumTurnScore += turn;
      sumSpeedScore += speed;

      totalHardAccels += trip.hardAccelerationCount ?? (overall < 70 ? 2 : 0);
      totalHarshBrakes += trip.harshBrakingCount ?? (overall < 70 ? 2 : 0);
      totalSharpTurns += trip.sharpTurnCount ?? 0;
      totalOverspeedSec += trip.overspeedSeconds ?? 0;

      // Fuel & CO2 savings
      if (trip.fuelSavedLiters != null && trip.co2SavedKg != null) {
        totalFuelSaved += trip.fuelSavedLiters!;
        totalCo2Saved += trip.co2SavedKg!;
      } else {
        final savings = calculateSavingsForTrip(
          distanceKm: dist,
          overallScore: overall,
        );
        totalFuelSaved += savings['fuelSavedLiters']!;
        totalCo2Saved += savings['co2SavedKg']!;
      }

      // Smooth streak check: score >= 80 considered a smooth trip
      if (streakActive) {
        if (overall >= 80) {
          currentStreak++;
        } else {
          streakActive = false;
        }
      }

      tripsCount++;
    }

    // Include latest trip metrics if provided and not yet in trips list
    if (latestTripMetrics != null) {
      sumOverallScore += latestTripMetrics.overallScore;
      sumAccelScore += latestTripMetrics.accelerationScore;
      sumBrakeScore += latestTripMetrics.brakingScore;
      sumTurnScore += latestTripMetrics.corneringScore;
      sumSpeedScore += latestTripMetrics.speedScore;
      totalHardAccels += latestTripMetrics.hardAccelerationCount;
      totalHarshBrakes += latestTripMetrics.harshBrakingCount;
      totalSharpTurns += latestTripMetrics.sharpTurnCount;
      totalOverspeedSec += latestTripMetrics.overspeedSeconds;
      tripsCount++;
    }

    int avgOverall = (sumOverallScore / (tripsCount > 0 ? tripsCount : 1)).round().clamp(0, 100);
    int avgAccel = (sumAccelScore / (tripsCount > 0 ? tripsCount : 1)).round().clamp(0, 100);
    int avgBrake = (sumBrakeScore / (tripsCount > 0 ? tripsCount : 1)).round().clamp(0, 100);
    int avgTurn = (sumTurnScore / (tripsCount > 0 ? tripsCount : 1)).round().clamp(0, 100);
    int avgSpeed = (sumSpeedScore / (tripsCount > 0 ? tripsCount : 1)).round().clamp(0, 100);

    // Update best streak in storage if exceeded
    if (currentStreak > storedBestStreak) {
      storedBestStreak = currentStreak;
      await prefs.setInt(_keyBestStreak, storedBestStreak);
    }

    // Trees planted equivalent: 1 mature tree absorbs ~21.8 kg CO2/year (~0.06 kg/day)
    // For gamification visual reference: 1 tree equivalent per ~2.0 kg saved
    double treesPlanted = totalCo2Saved / 2.0;

    // AI Classification logic
    final persona = _classifyPersona(
      avgOverall: avgOverall,
      avgAccel: avgAccel,
      avgBrake: avgBrake,
      avgTurn: avgTurn,
      avgSpeedScore: avgSpeed,
      totalHardAccels: totalHardAccels,
      totalHarshBrakes: totalHarshBrakes,
      totalOverspeedSec: totalOverspeedSec,
      totalDistanceKm: totalDistanceKm,
      tripsCount: tripsCount,
    );

    // Gamification Driver Rank and XP
    // XP = (avgOverall * tripsCount * 10) + (totalDistanceKm * 8) + (currentStreak * 50)
    int xp = ((avgOverall * tripsCount * 12) + (totalDistanceKm * 8) + (currentStreak * 60)).round();
    final rankData = _calculateDriverRank(xp);

    // Badges evaluation
    final badges = _evaluateBadges(
      trips: trips,
      tripsCount: tripsCount,
      avgOverall: avgOverall,
      avgAccel: avgAccel,
      avgBrake: avgBrake,
      avgTurn: avgTurn,
      avgSpeed: avgSpeed,
      totalDistanceKm: totalDistanceKm,
      totalCo2Saved: totalCo2Saved,
      currentStreak: currentStreak,
      totalHarshBrakes: totalHarshBrakes,
      totalSharpTurns: totalSharpTurns,
      xp: xp,
    );

    return EcoSafetyReport(
      persona: persona,
      overallEcoScore: avgOverall,
      accelerationScore: avgAccel,
      brakingScore: avgBrake,
      corneringScore: avgTurn,
      speedScore: avgSpeed,
      totalDistanceKm: double.parse(totalDistanceKm.toStringAsFixed(1)),
      tripsAnalyzed: tripsCount,
      fuelSavedLiters: double.parse(totalFuelSaved.toStringAsFixed(2)),
      co2SavedKg: double.parse(totalCo2Saved.toStringAsFixed(2)),
      treesPlantedEquivalent: double.parse(treesPlanted.toStringAsFixed(1)),
      currentStreak: currentStreak,
      bestStreak: storedBestStreak,
      driverRank: rankData['rank'] as String,
      currentXp: xp,
      nextRankXp: rankData['nextTierXp'] as int,
      rankProgress: rankData['progress'] as double,
      allBadges: badges,
    );
  }

  /// AI Persona Classification Algorithm based on multi-trip telemetry
  static DrivingPersona _classifyPersona({
    required int avgOverall,
    required int avgAccel,
    required int avgBrake,
    required int avgTurn,
    required int avgSpeedScore,
    required int totalHardAccels,
    required int totalHarshBrakes,
    required int totalOverspeedSec,
    required double totalDistanceKm,
    required int tripsCount,
  }) {
    if (tripsCount == 0) {
      return calibratingPersona;
    }

    double accelsPerTrip = totalHardAccels / tripsCount;
    double brakesPerTrip = totalHarshBrakes / tripsCount;

    // 1. Aggressive Accelerator: Frequent harsh acceleration or low accel score or sustained overspeeding
    if (avgAccel < 70 || accelsPerTrip >= 1.5 || (totalOverspeedSec > 45 && avgSpeedScore < 75)) {
      return aggressiveAcceleratorPersona;
    }

    // 2. Eco Cruiser: Pristine acceleration & braking, high overall score
    if (avgOverall >= 85 && avgAccel >= 85 && avgBrake >= 82) {
      return ecoCruiserPersona;
    }

    // 3. Zen Highway Master: High distance, high speed score and smooth braking
    if (totalDistanceKm > 20 && avgSpeedScore >= 88 && avgBrake >= 85 && avgOverall >= 80) {
      return highwayMasterPersona;
    }

    // 4. City Commuter: Moderate braking events from urban stop-and-go, but high speed discipline
    if (brakesPerTrip >= 1.0 && avgSpeedScore >= 80 && avgAccel >= 75) {
      return cityCommuterPersona;
    }

    // 5. Dynamic Pilot: High cornering activity or lower cornering score
    if (avgTurn < 75 && avgBrake >= 78) {
      return dynamicPilotPersona;
    }

    // 6. Cautious Guardian: High safety, low speed variations
    if (avgOverall >= 78) {
      return cautiousGuardianPersona;
    }

    return cityCommuterPersona;
  }

  /// Driver Level and Tier progression
  static Map<String, dynamic> _calculateDriverRank(int xp) {
    if (xp >= 2500) {
      return {
        'rank': 'Diamond Eco-Legend',
        'nextTierXp': 5000,
        'progress': ((xp - 2500) / 2500).clamp(0.0, 1.0),
      };
    } else if (xp >= 1200) {
      return {
        'rank': 'Platinum Guardian',
        'nextTierXp': 2500,
        'progress': ((xp - 1200) / 1300).clamp(0.0, 1.0),
      };
    } else if (xp >= 600) {
      return {
        'rank': 'Gold Pilot',
        'nextTierXp': 1200,
        'progress': ((xp - 600) / 600).clamp(0.0, 1.0),
      };
    } else if (xp >= 200) {
      return {
        'rank': 'Silver Voyager',
        'nextTierXp': 600,
        'progress': ((xp - 200) / 400).clamp(0.0, 1.0),
      };
    } else {
      return {
        'rank': 'Bronze Scout',
        'nextTierXp': 200,
        'progress': (xp / 200).clamp(0.0, 1.0),
      };
    }
  }

  /// Evaluates unlockable visual safety badges
  static List<SafetyBadge> _evaluateBadges({
    required List<TripLog> trips,
    required int tripsCount,
    required int avgOverall,
    required int avgAccel,
    required int avgBrake,
    required int avgTurn,
    required int avgSpeed,
    required double totalDistanceKm,
    required double totalCo2Saved,
    required int currentStreak,
    required int totalHarshBrakes,
    required int totalSharpTurns,
    required int xp,
  }) {
    // 1. Eco Cruiser Badge
    bool ecoUnlocked = avgAccel >= 88 && tripsCount >= 1;
    double ecoProg = (avgAccel / 88.0).clamp(0.0, 1.0);

    // 2. Feather Foot (0 harsh brakes on any trip)
    bool hasZeroBrakeTrip = trips.any((t) => (t.harshBrakingCount ?? 0) == 0);
    bool featherUnlocked = tripsCount > 0 && (totalHarshBrakes == 0 || hasZeroBrakeTrip);
    double featherProg = featherUnlocked ? 1.0 : (1.0 - (totalHarshBrakes / (tripsCount * 2.0))).clamp(0.0, 1.0);

    // 3. Safety Guardian (3+ streak)
    bool streakUnlocked = currentStreak >= 3;
    double streakProg = (currentStreak / 3.0).clamp(0.0, 1.0);

    // 4. G-Force Zen (No sharp turns or high turn score)
    bool zenUnlocked = avgTurn >= 88 && tripsCount >= 1;
    double zenProg = (avgTurn / 88.0).clamp(0.0, 1.0);

    // 5. Carbon Hero (Saved >= 1.0 kg CO2)
    bool carbonUnlocked = totalCo2Saved >= 1.0;
    double carbonProg = (totalCo2Saved / 1.0).clamp(0.0, 1.0);

    // 6. Speed Sensei (Speed score >= 90)
    bool speedUnlocked = avgSpeed >= 90 && tripsCount >= 1;
    double speedProg = (avgSpeed / 90.0).clamp(0.0, 1.0);

    // 7. Road Voyager (Total distance >= 15 km)
    bool distanceUnlocked = totalDistanceKm >= 15.0;
    double distanceProg = (totalDistanceKm / 15.0).clamp(0.0, 1.0);

    // 8. Diamond Chauffeur (XP >= 1200)
    bool legendUnlocked = xp >= 1200;
    double legendProg = (xp / 1200.0).clamp(0.0, 1.0);

    return [
      SafetyBadge(
        id: 'eco_cruiser',
        title: 'Eco Cruiser',
        subtitle: 'Silky Throttle Control',
        criteria: 'Achieve ≥ 88% Acceleration Score across trips',
        icon: Icons.eco_rounded,
        color: const Color(0xFF00E676),
        isUnlocked: ecoUnlocked,
        progress: ecoProg,
        progressLabel: '${avgAccel.clamp(0, 100)} / 88%',
      ),
      SafetyBadge(
        id: 'feather_brake',
        title: 'Feather Foot',
        subtitle: 'Zero Harsh Braking',
        criteria: 'Complete a trip with zero harsh braking maneuvers',
        icon: Icons.flight_takeoff_rounded,
        color: const Color(0xFF00E5FF),
        isUnlocked: featherUnlocked,
        progress: featherProg,
        progressLabel: featherUnlocked ? 'Achieved' : 'Need 0 harsh brakes',
      ),
      SafetyBadge(
        id: 'smooth_streak',
        title: 'Smooth Streak',
        subtitle: '3+ Safe Trips in a Row',
        criteria: 'Maintain a 3-trip streak with Safety Score ≥ 80',
        icon: Icons.local_fire_department_rounded,
        color: const Color(0xFFFF9100),
        isUnlocked: streakUnlocked,
        progress: streakProg,
        progressLabel: '$currentStreak / 3 Streak',
      ),
      SafetyBadge(
        id: 'zen_cornering',
        title: 'G-Force Zen',
        subtitle: 'Flawless Lateral Balance',
        criteria: 'Maintain ≥ 88% Cornering Score with steady turns',
        icon: Icons.turn_sharp_right_rounded,
        color: const Color(0xFFE040FB),
        isUnlocked: zenUnlocked,
        progress: zenProg,
        progressLabel: '${avgTurn.clamp(0, 100)} / 88%',
      ),
      SafetyBadge(
        id: 'carbon_hero',
        title: 'Carbon Hero',
        subtitle: 'Planet Protection',
        criteria: 'Prevent at least 1.0 kg of vehicle CO₂ emissions',
        icon: Icons.forest_rounded,
        color: const Color(0xFF69F0AE),
        isUnlocked: carbonUnlocked,
        progress: carbonProg,
        progressLabel: '${totalCo2Saved.toStringAsFixed(1)} / 1.0 kg',
      ),
      SafetyBadge(
        id: 'speed_sensei',
        title: 'Speed Sensei',
        subtitle: 'Precision Velocity',
        criteria: 'Achieve ≥ 90% Speed Limit compliance',
        icon: Icons.speed_rounded,
        color: const Color(0xFFFFD54F),
        isUnlocked: speedUnlocked,
        progress: speedProg,
        progressLabel: '${avgSpeed.clamp(0, 100)} / 90%',
      ),
      SafetyBadge(
        id: 'road_voyager',
        title: 'Road Voyager',
        subtitle: 'Seasoned Pilot',
        criteria: 'Log at least 15 km of safe telemetry trips',
        icon: Icons.route_rounded,
        color: const Color(0xFF40C4FF),
        isUnlocked: distanceUnlocked,
        progress: distanceProg,
        progressLabel: '${totalDistanceKm.toStringAsFixed(1)} / 15.0 km',
      ),
      SafetyBadge(
        id: 'legendary_driver',
        title: 'Legendary Pilot',
        subtitle: 'Platinum Driver Status',
        criteria: 'Earn 1,200 Driver Experience Points (XP)',
        icon: Icons.military_tech_rounded,
        color: const Color(0xFFFFAB40),
        isUnlocked: legendUnlocked,
        progress: legendProg,
        progressLabel: '$xp / 1,200 XP',
      ),
    ];
  }

  static EcoSafetyReport _buildEmptyReport(int bestStreak) {
    return EcoSafetyReport(
      persona: calibratingPersona,
      overallEcoScore: 0,
      accelerationScore: 0,
      brakingScore: 0,
      corneringScore: 0,
      speedScore: 0,
      totalDistanceKm: 0.0,
      tripsAnalyzed: 0,
      fuelSavedLiters: 0.0,
      co2SavedKg: 0.0,
      treesPlantedEquivalent: 0.0,
      currentStreak: 0,
      bestStreak: bestStreak,
      driverRank: 'Bronze Scout',
      currentXp: 0,
      nextRankXp: 200,
      rankProgress: 0.0,
      allBadges: _evaluateBadges(
        trips: [],
        tripsCount: 0,
        avgOverall: 0,
        avgAccel: 0,
        avgBrake: 0,
        avgTurn: 0,
        avgSpeed: 0,
        totalDistanceKm: 0,
        totalCo2Saved: 0,
        currentStreak: 0,
        totalHarshBrakes: 0,
        totalSharpTurns: 0,
        xp: 0,
      ),
    );
  }

  /// Preset Demo Reports for instant UI preview and interactive testing
  static EcoSafetyReport getDemoReport(DrivingPersonaType type) {
    switch (type) {
      case DrivingPersonaType.ecoCruiser:
        return EcoSafetyReport(
          persona: ecoCruiserPersona,
          overallEcoScore: 94,
          accelerationScore: 96,
          brakingScore: 92,
          corneringScore: 95,
          speedScore: 93,
          totalDistanceKm: 48.6,
          tripsAnalyzed: 8,
          fuelSavedLiters: 3.85,
          co2SavedKg: 8.90,
          treesPlantedEquivalent: 4.4,
          currentStreak: 6,
          bestStreak: 8,
          driverRank: 'Platinum Guardian',
          currentXp: 1840,
          nextRankXp: 2500,
          rankProgress: 0.74,
          allBadges: _evaluateBadges(
            trips: [
              TripLog(
                id: '1',
                date: 'Demo',
                duration: '15m',
                distance: '10.0 km',
                avgSpeed: '40 km/h',
                overallScore: 95,
                accelerationScore: 96,
                brakingScore: 92,
                corneringScore: 95,
                speedScore: 95,
                harshBrakingCount: 0,
                hardAccelerationCount: 0,
                sharpTurnCount: 0,
              )
            ],
            tripsCount: 8,
            avgOverall: 94,
            avgAccel: 96,
            avgBrake: 92,
            avgTurn: 95,
            avgSpeed: 93,
            totalDistanceKm: 48.6,
            totalCo2Saved: 8.90,
            currentStreak: 6,
            totalHarshBrakes: 0,
            totalSharpTurns: 1,
            xp: 1840,
          ),
        );

      case DrivingPersonaType.cityCommuter:
        return EcoSafetyReport(
          persona: cityCommuterPersona,
          overallEcoScore: 79,
          accelerationScore: 82,
          brakingScore: 74,
          corneringScore: 80,
          speedScore: 86,
          totalDistanceKm: 32.4,
          tripsAnalyzed: 6,
          fuelSavedLiters: 1.42,
          co2SavedKg: 3.28,
          treesPlantedEquivalent: 1.6,
          currentStreak: 2,
          bestStreak: 4,
          driverRank: 'Gold Pilot',
          currentXp: 920,
          nextRankXp: 1200,
          rankProgress: 0.53,
          allBadges: _evaluateBadges(
            trips: [],
            tripsCount: 6,
            avgOverall: 79,
            avgAccel: 82,
            avgBrake: 74,
            avgTurn: 80,
            avgSpeed: 86,
            totalDistanceKm: 32.4,
            totalCo2Saved: 3.28,
            currentStreak: 2,
            totalHarshBrakes: 4,
            totalSharpTurns: 3,
            xp: 920,
          ),
        );

      case DrivingPersonaType.aggressiveAccelerator:
        return EcoSafetyReport(
          persona: aggressiveAcceleratorPersona,
          overallEcoScore: 64,
          accelerationScore: 54,
          brakingScore: 62,
          corneringScore: 71,
          speedScore: 68,
          totalDistanceKm: 21.0,
          tripsAnalyzed: 4,
          fuelSavedLiters: 0.15,
          co2SavedKg: 0.35,
          treesPlantedEquivalent: 0.2,
          currentStreak: 0,
          bestStreak: 1,
          driverRank: 'Bronze Scout',
          currentXp: 195,
          nextRankXp: 200,
          rankProgress: 0.97,
          allBadges: _evaluateBadges(
            trips: [],
            tripsCount: 4,
            avgOverall: 64,
            avgAccel: 54,
            avgBrake: 62,
            avgTurn: 71,
            avgSpeed: 68,
            totalDistanceKm: 21.0,
            totalCo2Saved: 0.35,
            currentStreak: 0,
            totalHarshBrakes: 6,
            totalSharpTurns: 5,
            xp: 195,
          ),
        );

      case DrivingPersonaType.highwayMaster:
        return EcoSafetyReport(
          persona: highwayMasterPersona,
          overallEcoScore: 91,
          accelerationScore: 92,
          brakingScore: 90,
          corneringScore: 94,
          speedScore: 95,
          totalDistanceKm: 76.5,
          tripsAnalyzed: 5,
          fuelSavedLiters: 4.10,
          co2SavedKg: 9.47,
          treesPlantedEquivalent: 4.7,
          currentStreak: 5,
          bestStreak: 5,
          driverRank: 'Diamond Eco-Legend',
          currentXp: 2780,
          nextRankXp: 5000,
          rankProgress: 0.11,
          allBadges: _evaluateBadges(
            trips: [],
            tripsCount: 5,
            avgOverall: 91,
            avgAccel: 92,
            avgBrake: 90,
            avgTurn: 94,
            avgSpeed: 95,
            totalDistanceKm: 76.5,
            totalCo2Saved: 9.47,
            currentStreak: 5,
            totalHarshBrakes: 1,
            totalSharpTurns: 0,
            xp: 2780,
          ),
        );

      default:
        return _buildEmptyReport(0);
    }
  }

  static double _parseDistance(String distanceStr) {
    try {
      final cleaned = distanceStr.replaceAll('km', '').trim();
      return double.tryParse(cleaned) ?? 0.0;
    } catch (_) {
      return 0.0;
    }
  }

  static int _estimateScoreFromSpeed(String speedStr) {
    try {
      final cleaned = speedStr.replaceAll('km/h', '').trim();
      final speed = double.tryParse(cleaned) ?? 40.0;
      if (speed > 80) return 70;
      if (speed < 20) return 78;
      return 85;
    } catch (_) {
      return 80;
    }
  }
}
