import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class AIService {
  static const apiKey = "YOUR_API_KEY";

  static Future<Map<String, String>> getTrainingData() async {
    final prefs = await SharedPreferences.getInstance();
    String? jsonData = prefs.getString("training_data");

    if (jsonData != null) {
      return Map<String, String>.from(jsonDecode(jsonData));
    }
    return {};
  }

  static Future<String> getReply(String message) async {
    final trainingData = await getTrainingData();
    String input = message.toLowerCase().trim();

    // 🔥 1. Check trained data
    if (trainingData.containsKey(input)) {
      return trainingData[input]!;
    }

    // 🔥 2. Fallback OpenAI
    try {
      final response = await http.post(
        Uri.parse("https://api.openai.com/v1/chat/completions"),
        headers: {
          "Authorization": "Bearer $apiKey",
          "Content-Type": "application/json"
        },
        body: jsonEncode({
          "model": "gpt-4o-mini",
          "messages": [
            {
              "role": "system",
              "content":
                  "Reply like a casual Indian student in Hinglish tone."
            },
            {"role": "user", "content": message}
          ]
        }),
      );

      final data = jsonDecode(response.body);

      return data["choices"][0]["message"]["content"];
    } catch (e) {
      return "Network error. Try again.";
    }
  }
}