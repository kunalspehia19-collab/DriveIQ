import 'package:shared_preferences/shared_preferences.dart';

class FuelExpenseService {
  // Save user's vehicle efficiency (e.g., 15.0 km/L) and fuel price (e.g., 96.50 ₹/L)
  static Future<void> saveVehiclePreferences({
    required double kmPerLiter,
    required double pricePerUnit,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble('user_km_per_liter', kmPerLiter);
    await prefs.setDouble('user_fuel_price', pricePerUnit);
  }

  // Retrieve saved preferences (with fallback defaults)
  static Future<Map<String, double>> getVehiclePreferences() async {
    final prefs = await SharedPreferences.getInstance();
    return {
      'kmPerLiter': prefs.getDouble('user_km_per_liter') ?? 15.0, // Default 15 km/L
      'pricePerUnit': prefs.getDouble('user_fuel_price') ?? 96.50, // Default local fuel price
    };
  }

  /// Calculates total fuel consumed and monetary cost for a given distance in kilometers
  static Future<Map<String, dynamic>> calculateTripCost(double distanceKm) async {
    final prefs = await getVehiclePreferences();
    double kmPerLiter = prefs['kmPerLiter']!;
    double pricePerUnit = prefs['pricePerUnit']!;

    if (kmPerLiter <= 0) kmPerLiter = 15.0;

    // Formula: Fuel Consumed (Liters) = Distance (km) / Efficiency (km/L)
    double litersConsumed = distanceKm / kmPerLiter;

    // Formula: Total Cost = Fuel Consumed (Liters) * Price per Liter
    double totalCost = litersConsumed * pricePerUnit;

    return {
      'litersConsumed': double.parse(litersConsumed.toStringAsFixed(2)),
      'totalCost': double.parse(totalCost.toStringAsFixed(2)),
      'currencySymbol': '₹', // Change to your local currency symbol if needed
    };
  }
}