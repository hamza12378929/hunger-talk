import 'package:flutter/foundation.dart';
import 'dart:convert';

class ParsedRecipe {
  String? name;
  String? description;
  List<Map<String, dynamic>> ingredients = [];
  List<Map<String, dynamic>> steps = [];
  int? prepTime;
  int? cookingTime;
  String? difficulty;
  int? servings;
}

class RecipeParserService {
  /// Parse la réponse de l'IA pour extraire les informations de recette
  ParsedRecipe parseRecipeFromText(String text) {
    final parsed = ParsedRecipe();
    
    if (text.trim().isEmpty) return parsed;
    
    // PRIORITÉ 1: Chercher un bloc JSON structuré entre les balises <RECIPE_JSON>
    final jsonMatch = RegExp(r'<RECIPE_JSON>([\s\S]*?)</RECIPE_JSON>', caseSensitive: false).firstMatch(text);
    if (jsonMatch != null) {
      final jsonString = jsonMatch.group(1)?.trim();
      if (jsonString != null && jsonString.isNotEmpty) {
        try {
          debugPrint('🔍 [PARSER] Format JSON détecté, parsing du JSON...');
          final jsonData = json.decode(jsonString) as Map<String, dynamic>;
          
          parsed.name = jsonData['name']?.toString();
          parsed.description = jsonData['description']?.toString();
          parsed.prepTime = jsonData['preparation_time'] as int?;
          parsed.cookingTime = jsonData['cooking_time'] as int?;
          parsed.difficulty = jsonData['difficulty']?.toString();
          parsed.servings = jsonData['servings'] as int?;
          
          // Parser les ingrédients
          if (jsonData['ingredients'] is List) {
            final ingredientsList = jsonData['ingredients'] as List;
            parsed.ingredients = ingredientsList.map((ing) {
              return {
                'ingredient_name': ing['ingredient_name']?.toString() ?? '',
                'quantity': (ing['quantity'] is num) ? (ing['quantity'] as num).toDouble() : 0.0,
                'unit': ing['unit']?.toString() ?? 'g',
                'optional': ing['optional'] as bool? ?? false,
                'order_index': parsed.ingredients.length,
              };
            }).toList();
          }
          
          // Parser les étapes
          if (jsonData['steps'] is List) {
            final stepsList = jsonData['steps'] as List;
            parsed.steps = stepsList.map((step) {
              return {
                'step_number': step['step_number'] as int? ?? (parsed.steps.length + 1),
                'instruction': step['instruction']?.toString() ?? '',
                'image_url': null,
              };
            }).toList();
          }
          
          debugPrint('✅ [PARSER] Parsing JSON réussi - Nom: ${parsed.name ?? "AUCUN"}, Ingrédients: ${parsed.ingredients.length}, Étapes: ${parsed.steps.length}');
          return parsed;
        } catch (e) {
          debugPrint('⚠️ [PARSER] Erreur lors du parsing JSON: $e, passage au parsing texte libre');
          // Si le JSON échoue, continuer avec le parsing de texte libre
        }
      }
    }
    
    // PRIORITÉ 2: Parsing de texte libre (méthode originale)
    debugPrint('🔍 [PARSER] Aucun JSON détecté, utilisation du parsing texte libre...');
    
    // Normaliser le texte
    final normalized = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final lines = normalized.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty).toList();
    
    if (lines.isEmpty) return parsed;
    
    debugPrint('🔍 [PARSER] Début du parsing (${lines.length} lignes)');
    debugPrint('📄 [PARSER] Texte à parser (premiers 500 caractères): ${text.substring(0, text.length > 500 ? 500 : text.length)}...');
    
    // 1. Extraire le nom de la recette (priorité absolue)
    parsed.name = _extractName(lines, text);
    debugPrint('📝 [PARSER] Nom extrait: "${parsed.name ?? "AUCUN"}"');
    
    // 2. Trouver les indices des sections principales
    final sections = _findSections(lines);
    debugPrint('📑 [PARSER] Sections trouvées: ${sections.keys.join(", ")}');
    
    // 3. Extraire la description (avant les ingrédients)
    parsed.description = _extractDescription(lines, sections, parsed.name);
    debugPrint('📄 [PARSER] Description extraite: ${parsed.description?.length ?? 0} caractères');
    
    // 4. Extraire les ingrédients (section dédiée)
    parsed.ingredients = _extractIngredients(lines, sections);
    debugPrint('🥘 [PARSER] Ingrédients extraits: ${parsed.ingredients.length}');
    if (parsed.ingredients.isNotEmpty) {
      debugPrint('   Exemple: ${parsed.ingredients[0]}');
    }
    
    // 5. Extraire les étapes (section dédiée)
    parsed.steps = _extractSteps(lines, sections);
    debugPrint('👨‍🍳 [PARSER] Étapes extraites: ${parsed.steps.length}');
    if (parsed.steps.isNotEmpty) {
      debugPrint('   Exemple: ${parsed.steps[0]}');
    }
    
    // 6. Extraire les temps (préparation et cuisson)
    final times = _extractTimes(text);
    parsed.prepTime = times['prep'];
    parsed.cookingTime = times['cook'];
    debugPrint('⏱️ [PARSER] Temps - Préparation: ${parsed.prepTime ?? "AUCUN"}min, Cuisson: ${parsed.cookingTime ?? "AUCUN"}min');
    
    // 7. Extraire la difficulté
    parsed.difficulty = _extractDifficulty(text);
    debugPrint('📊 [PARSER] Difficulté: ${parsed.difficulty ?? "AUCUNE"}');
    
    // 8. Extraire le nombre de portions
    parsed.servings = _extractServings(text);
    debugPrint('👥 [PARSER] Portions: ${parsed.servings ?? "AUCUNE"}');
    
    // Résumé final
    debugPrint('✅ [PARSER] Parsing terminé - Nom: ${parsed.name != null ? "✓" : "✗"}, Ingrédients: ${parsed.ingredients.length}, Étapes: ${parsed.steps.length}');
    
    return parsed;
  }
  
  /// Trouve les indices des sections principales (Ingrédients, Étapes, etc.)
  Map<String, int> _findSections(List<String> lines) {
    final sections = <String, int>{};
    
    for (int i = 0; i < lines.length; i++) {
      final line = lines[i].toLowerCase();
      
      // Détecter section Ingrédients (plusieurs variantes)
      if ((line.contains('ingrédient') || line.contains('ingredient')) && 
          !sections.containsKey('ingredients')) {
        sections['ingredients'] = i;
      }
      
      // Détecter section Étapes/Préparation (plusieurs variantes)
      if ((line.contains('étape') || line.contains('step') || 
           line.contains('préparation') || line.contains('preparation') ||
           line.contains('instruction') || line.contains('mode') ||
           line.contains('réalisation') || line.contains('façon')) &&
          !sections.containsKey('steps')) {
        sections['steps'] = i;
      }
    }
    
    return sections;
  }
  
  String? _extractName(List<String> lines, String fullText) {
    // Méthode 1: Chercher dans les 5 premières lignes (priorité)
    for (int i = 0; i < lines.length && i < 5; i++) {
      final line = lines[i];
      final lower = line.toLowerCase();
      
      // Pattern explicite: "Recette: [nom]" ou "Nom: [nom]" ou "Titre: [nom]"
      if (lower.contains('recette:') || lower.contains('nom:') || lower.contains('titre:')) {
        final colonIndex = line.indexOf(':');
        if (colonIndex != -1) {
          final name = line.substring(colonIndex + 1).trim();
          if (name.isNotEmpty && name.length < 100 && !name.toLowerCase().contains('ingrédient')) {
            return name;
          }
        }
      }
      
      // Pattern: Ligne qui ressemble à un titre
      // - Longueur raisonnable (3-80 caractères)
      // - Pas de tiret ou puce au début
      // - Pas de numéro au début
      // - Pas de mots-clés de section
      // - Pas de ponctuation de fin (sauf si c'est un point d'exclamation)
      if (line.length >= 3 && 
          line.length <= 80 &&
          !line.startsWith('-') &&
          !line.startsWith('•') &&
          !line.startsWith('*') &&
          !RegExp(r'^\d+[\.\)]').hasMatch(line) &&
          !lower.contains('ingrédient') &&
          !lower.contains('ingredient') &&
          !lower.contains('étape') &&
          !lower.contains('step') &&
          !lower.contains('préparation') &&
          !lower.contains('preparation') &&
          !lower.contains('temps') &&
          !lower.contains('difficulté') &&
          !lower.contains('difficulty') &&
          !lower.contains('portion') &&
          !lower.contains('serving') &&
          !line.contains(':') &&
          line.split(' ').length <= 10) {
        // Vérifier que ce n'est pas juste une description
        if (!line.endsWith('.') && !line.endsWith(',')) {
          return line;
        } else if (line.endsWith('!') || line.endsWith('?')) {
          // Accepter les points d'exclamation/interrogation
          return line;
        }
      }
    }
    
    // Méthode 2: Chercher dans tout le texte avec regex
    final titlePatterns = [
      RegExp(r'(?:recette|nom|titre)[\s:]+(.+?)(?:\n|$)', caseSensitive: false),
      RegExp(r'^#\s*(.+?)(?:\n|$)', multiLine: true, caseSensitive: false),
      RegExp(r'^\*\*(.+?)\*\*(?:\n|$)', multiLine: true, caseSensitive: false),
    ];
    
    for (final pattern in titlePatterns) {
      final match = pattern.firstMatch(fullText);
      if (match != null) {
        final name = match.group(1)?.trim();
        if (name != null && 
            name.isNotEmpty && 
            name.length < 100 &&
            !name.toLowerCase().contains('ingrédient') &&
            !name.toLowerCase().contains('ingredient') &&
            !name.toLowerCase().contains('étape') &&
            !name.toLowerCase().contains('step')) {
          return name;
        }
      }
    }
    
    return null;
  }
  
  String? _extractDescription(List<String> lines, Map<String, int> sections, String? name) {
    final descriptionLines = <String>[];
    final ingredientsStart = sections['ingredients'] ?? lines.length;
    final stepsStart = sections['steps'] ?? lines.length;
    final endIndex = ingredientsStart < stepsStart ? ingredientsStart : stepsStart;
    
    // Déterminer le point de départ
    int startIndex = 0;
    
    // Ignorer la première ligne si c'est probablement le nom
    if (name != null && lines.isNotEmpty) {
      final firstLine = lines[0].toLowerCase();
      final nameLower = name.toLowerCase();
      if (firstLine.contains(nameLower) || firstLine == nameLower) {
        startIndex = 1;
      }
    } else if (lines.isNotEmpty) {
      // Si pas de nom trouvé, ignorer la première ligne si elle ressemble à un titre
      final firstLine = lines[0];
      if (firstLine.length < 80 && 
          !firstLine.contains('.') && 
          !firstLine.contains(',') &&
          !firstLine.contains(':')) {
        startIndex = 1;
      }
    }
    
    // Collecter les lignes de description
    for (int i = startIndex; i < endIndex && i < lines.length; i++) {
      final line = lines[i];
      final lower = line.toLowerCase();
      
      // Ignorer les lignes qui sont clairement des titres de section
      if (lower.contains('ingrédient') || 
          lower.contains('ingredient') ||
          lower.contains('étape') || 
          lower.contains('step') || 
          lower.contains('préparation') ||
          lower.contains('preparation') ||
          lower.contains('instruction') ||
          lower.contains('temps') ||
          lower.contains('time') ||
          lower.contains('difficulté') ||
          lower.contains('difficulty') ||
          lower.contains('portion') ||
          lower.contains('serving')) {
        break;
      }
      
      // Ignorer les lignes trop courtes qui sont probablement des titres
      if (line.length < 25 && !line.contains('.') && !line.contains(',')) {
        continue;
      }
      
      // Ignorer les lignes qui commencent par des puces ou tirets (probablement des listes)
      if (line.startsWith('-') || line.startsWith('•') || line.startsWith('*')) {
        continue;
      }
      
      descriptionLines.add(line);
    }
    
    if (descriptionLines.isEmpty) return null;
    
    final description = descriptionLines.join('\n').trim();
    // Retourner seulement si c'est assez long pour être une vraie description
    return description.length > 20 ? description : null;
  }
  
  List<Map<String, dynamic>> _extractIngredients(List<String> lines, Map<String, int> sections) {
    final ingredients = <Map<String, dynamic>>[];
    final ingredientsStart = sections['ingredients'] ?? -1;
    final stepsStart = sections['steps'] ?? lines.length;
    
    if (ingredientsStart == -1) {
      // Pas de section ingrédients trouvée, chercher dans tout le texte
      debugPrint('⚠️ [PARSER] Pas de section ingrédients trouvée, recherche dans tout le texte');
      return _extractIngredientsFromText(lines.join('\n'));
    }
    
    int ingredientIndex = 0;
    
    // Parcourir les lignes entre la section ingrédients et la section étapes
    for (int i = ingredientsStart + 1; i < stepsStart && i < lines.length; i++) {
      final line = lines[i];
      final lower = line.toLowerCase();
      
      // Arrêter si on trouve une nouvelle section
      if (lower.contains('étape') || lower.contains('step') || 
          lower.contains('préparation') || lower.contains('preparation') ||
          lower.contains('instruction') || lower.contains('mode') ||
          lower.contains('réalisation')) {
        break;
      }
      
      // Ignorer les lignes vides
      if (line.trim().isEmpty) continue;
      
      // Ignorer les lignes qui sont clairement des titres (trop courtes sans chiffres)
      if (line.length < 15 && !line.contains(RegExp(r'\d'))) {
        continue;
      }
      
      final ingredient = _parseIngredientLine(line);
      if (ingredient != null) {
        ingredient['order_index'] = ingredientIndex++;
        ingredients.add(ingredient);
        debugPrint('   ✓ Ingrédient ${ingredientIndex}: ${ingredient['ingredient_name']} - ${ingredient['quantity']} ${ingredient['unit']}');
      }
    }
    
    return ingredients;
  }
  
  /// Extrait les ingrédients depuis le texte complet si pas de section trouvée
  List<Map<String, dynamic>> _extractIngredientsFromText(String text) {
    final ingredients = <Map<String, dynamic>>[];
    
    // Pattern 1: Chercher des patterns d'ingrédients avec quantité et unité
    final ingredientPattern = RegExp(
      r'(\d+(?:[.,]\d+)?)\s*(g|kg|ml|L|cl|dl|tasse|tasses|cuillère|cuillères|cuillère à soupe|cuillères à soupe|cuillère à café|cuillères à café|pièce|pièces|unité|unités|boîte|boîtes|paquet|paquets|bouteille|bouteilles|sachet|sachets)\s+(?:de\s+)?(.+?)(?:\n|$|,|\.|;)',
      caseSensitive: false,
      multiLine: true,
    );
    
    int index = 0;
    for (final match in ingredientPattern.allMatches(text)) {
      final quantity = double.tryParse(match.group(1)?.replaceAll(',', '.') ?? '') ?? 0.0;
      final unit = _normalizeUnit(match.group(2) ?? '');
      final name = match.group(3)?.trim() ?? '';
      
      // Nettoyer le nom (enlever la ponctuation de fin)
      final cleanName = name.replaceAll(RegExp(r'[.,;]$'), '').trim();
      
      if (cleanName.isNotEmpty && cleanName.length < 100) {
        ingredients.add({
          'ingredient_name': cleanName,
          'quantity': quantity,
          'unit': unit,
          'optional': false,
          'order_index': index++,
        });
      }
    }
    
    return ingredients;
  }
  
  Map<String, dynamic>? _parseIngredientLine(String line) {
    line = line.trim();
    if (line.isEmpty) return null;
    
    // Nettoyer les préfixes (tirets, numéros, puces, etc.)
    String cleaned = line.replaceFirst(RegExp(r'^[-•*\d+\.\)]\s*'), '').trim();
    
    // Pattern 1: "200g farine" ou "200 g de farine" ou "2 cuillères à soupe d'huile"
    final pattern1 = RegExp(
      r"^(\d+(?:[.,]\d+)?)\s*(g|kg|ml|L|cl|dl|tasse|tasses|cuillère|cuillères|cuillère à soupe|cuillères à soupe|cuillère à café|cuillères à café|pièce|pièces|unité|unités|boîte|boîtes|paquet|paquets|bouteille|bouteilles|sachet|sachets)\s+(?:de\s+|d'\s+)?(.+)$",
      caseSensitive: false,
    );
    
    final match1 = pattern1.firstMatch(cleaned);
    if (match1 != null) {
      final quantity = double.tryParse(match1.group(1)?.replaceAll(',', '.') ?? '') ?? 0.0;
      final unit = _normalizeUnit(match1.group(2) ?? '');
      final name = (match1.group(3) ?? '').trim();
      
      // Nettoyer le nom (enlever la ponctuation de fin)
      final cleanName = name.replaceAll(RegExp(r'[.,;]$'), '').trim();
      
      if (cleanName.isNotEmpty && cleanName.length < 100) {
        return {
          'ingredient_name': cleanName,
          'quantity': quantity,
          'unit': unit,
          'optional': false,
        };
      }
    }
    
    // Pattern 2: "farine: 200g" ou "farine : 200 g"
    final pattern2 = RegExp(
      r'^(.+?):\s*(\d+(?:[.,]\d+)?)\s*(g|kg|ml|L|cl|dl|tasse|tasses|cuillère|cuillères|cuillère à soupe|cuillères à soupe|cuillère à café|cuillères à café|pièce|pièces|unité|unités|boîte|boîtes|paquet|paquets|bouteille|bouteilles|sachet|sachets)$',
      caseSensitive: false,
    );
    
    final match2 = pattern2.firstMatch(cleaned);
    if (match2 != null) {
      final name = match2.group(1)?.trim() ?? '';
      final quantity = double.tryParse(match2.group(2)?.replaceAll(',', '.') ?? '') ?? 0.0;
      final unit = _normalizeUnit(match2.group(3) ?? '');
      
      if (name.isNotEmpty && name.length < 100) {
        return {
          'ingredient_name': name,
          'quantity': quantity,
          'unit': unit,
          'optional': false,
        };
      }
    }
    
    // Pattern 3: Juste un nom (sans quantité explicite)
    // Vérifier que ce n'est pas une étape
    final actionVerbs = [
      'mélanger', 'ajouter', 'couper', 'cuire', 'faire', 'mettre', 'verser', 
      'chauffer', 'préparer', 'servir', 'découper', 'émincer', 'hacher',
      'mixer', 'battre', 'fouetter', 'remuer', 'sauter', 'griller', 'rôtir'
    ];
    final lower = cleaned.toLowerCase();
    final hasActionVerb = actionVerbs.any((verb) => lower.contains(verb));
    
    // Si la ligne contient un verbe d'action, c'est probablement une étape, pas un ingrédient
    if (hasActionVerb) return null;
    
    // Si la ligne contient des unités mais pas de quantité, c'est probablement une étape
    if (RegExp(r'\b(g|kg|ml|L|tasse|cuillère|pièce|unité)\b', caseSensitive: false).hasMatch(cleaned) &&
        !RegExp(r'\d').hasMatch(cleaned)) {
      return null;
    }
    
    // Sinon, considérer comme un ingrédient sans quantité
    if (cleaned.length >= 2 && cleaned.length < 100) {
      // Nettoyer la ponctuation de fin
      final cleanName = cleaned.replaceAll(RegExp(r'[.,;]$'), '').trim();
      if (cleanName.isNotEmpty) {
        return {
          'ingredient_name': cleanName,
          'quantity': 1.0,
          'unit': 'unité',
          'optional': false,
        };
      }
    }
    
    return null;
  }
  
  String _normalizeUnit(String unit) {
    final normalized = unit.toLowerCase().trim();
    final unitMap = {
      'cuillère': 'cuillère à soupe',
      'cuillères': 'cuillère à soupe',
      'c. à s.': 'cuillère à soupe',
      'cas': 'cuillère à soupe',
      'c. à c.': 'cuillère à café',
      'cac': 'cuillère à café',
      'pièce': 'pièce',
      'pièces': 'pièce',
      'unité': 'unité',
      'unités': 'unité',
      'tasse': 'tasse',
      'tasses': 'tasse',
    };
    
    return unitMap[normalized] ?? normalized;
  }
  
  List<Map<String, dynamic>> _extractSteps(List<String> lines, Map<String, int> sections) {
    final steps = <Map<String, dynamic>>[];
    final stepsStart = sections['steps'] ?? -1;
    
    if (stepsStart == -1) {
      // Pas de section étapes trouvée, chercher dans tout le texte
      debugPrint('⚠️ [PARSER] Pas de section étapes trouvée, recherche dans tout le texte');
      return _extractStepsFromText(lines.join('\n'));
    }
    
    int stepNumber = 1;
    
    // Parcourir les lignes après la section étapes
    for (int i = stepsStart + 1; i < lines.length; i++) {
      final line = lines[i];
      final lower = line.toLowerCase();
      
      // Ignorer les lignes vides
      if (line.trim().isEmpty) continue;
      
      // Ignorer les lignes qui sont clairement des ingrédients (contiennent quantité + unité sans verbe d'action)
      if (RegExp(r'\b(\d+\s*(g|kg|ml|L|tasse|cuillère|pièce|unité))\b', caseSensitive: false).hasMatch(line) &&
          !lower.contains('mélanger') && 
          !lower.contains('ajouter') && 
          !lower.contains('cuire') &&
          !lower.contains('verser') &&
          !lower.contains('chauffer')) {
        continue;
      }
      
      // Patterns: "1. instruction", "1) instruction", "- instruction", "• instruction"
      String cleaned = line.replaceFirst(RegExp(r'^[-•*\d+\.\)]\s*'), '').trim();
      
      // Si la ligne commence par un chiffre suivi d'un point ou parenthèse
      if (RegExp(r'^\d+[\.\)]').hasMatch(line)) {
        cleaned = line.replaceFirst(RegExp(r'^\d+[\.\)]\s*'), '').trim();
      }
      
      // Vérifier que c'est bien une étape (contient un verbe d'action ou est assez longue)
      final actionVerbs = [
        'mélanger', 'ajouter', 'couper', 'cuire', 'faire', 'mettre', 'verser', 
        'chauffer', 'préparer', 'servir', 'découper', 'émincer', 'hacher',
        'mixer', 'battre', 'fouetter', 'remuer', 'sauter', 'griller', 'rôtir',
        'assaisonner', 'salir', 'poivrer', 'garnir', 'décorer', 'présenter'
      ];
      final hasActionVerb = actionVerbs.any((verb) => cleaned.toLowerCase().contains(verb));
      
      if (cleaned.isNotEmpty && cleaned.length > 8) {
        // Accepter si contient un verbe d'action OU si c'est assez long (probablement une instruction)
        if (hasActionVerb || cleaned.length > 20) {
          steps.add({
            'step_number': stepNumber++,
            'instruction': cleaned,
            'image_url': null,
          });
          debugPrint('   ✓ Étape $stepNumber: ${cleaned.substring(0, cleaned.length > 50 ? 50 : cleaned.length)}...');
        }
      }
    }
    
    return steps;
  }
  
  /// Extrait les étapes depuis le texte complet si pas de section trouvée
  List<Map<String, dynamic>> _extractStepsFromText(String text) {
    final steps = <Map<String, dynamic>>[];
    
    // Chercher des patterns d'étapes numérotées
    final stepPattern = RegExp(
      r'(?:^|\n)\s*(\d+)[\.\)]\s*(.+?)(?=\n\s*\d+[\.\)]|\n\s*[-•]|\n\n|$)',
      caseSensitive: false,
      multiLine: true,
      dotAll: true,
    );
    
    int stepNumber = 1;
    for (final match in stepPattern.allMatches(text)) {
      final instruction = match.group(2)?.trim() ?? '';
      if (instruction.isNotEmpty && instruction.length > 8) {
        steps.add({
          'step_number': stepNumber++,
          'instruction': instruction,
          'image_url': null,
        });
      }
    }
    
    // Si pas d'étapes numérotées, chercher des lignes avec tirets ou puces
    if (steps.isEmpty) {
      for (final line in text.split('\n')) {
        final trimmed = line.trim();
        if (trimmed.startsWith('-') || trimmed.startsWith('•') || trimmed.startsWith('*')) {
          final cleaned = trimmed.replaceFirst(RegExp(r'^[-•*]\s*'), '').trim();
          final actionVerbs = [
            'mélanger', 'ajouter', 'couper', 'cuire', 'faire', 'mettre', 
            'verser', 'chauffer', 'préparer', 'servir'
          ];
          final hasActionVerb = actionVerbs.any((verb) => cleaned.toLowerCase().contains(verb));
          
          if (cleaned.isNotEmpty && cleaned.length > 8 && hasActionVerb) {
            steps.add({
              'step_number': stepNumber++,
              'instruction': cleaned,
              'image_url': null,
            });
          }
        }
      }
    }
    
    return steps;
  }
  
  Map<String, int?> _extractTimes(String text) {
    final prepTime = _extractTime(text, ['préparation', 'preparation', 'prep', 'préparer']);
    final cookTime = _extractTime(text, ['cuisson', 'cooking', 'cook', 'cuire']);
    
    return {'prep': prepTime, 'cook': cookTime};
  }
  
  int? _extractTime(String text, List<String> keywords) {
    for (final keyword in keywords) {
      final patterns = [
        RegExp('$keyword[\\s:]+(\\d+)\\s*(?:min|minute|minutes)?', caseSensitive: false),
        RegExp('(\\d+)\\s*(?:min|minute|minutes)\\s+(?:de\\s+)?$keyword', caseSensitive: false),
        RegExp('temps\\s+(?:de\\s+)?$keyword[\\s:]+(\\d+)', caseSensitive: false),
      ];
      
      for (final pattern in patterns) {
        final match = pattern.firstMatch(text);
        if (match != null) {
          final time = int.tryParse(match.group(1) ?? '');
          if (time != null && time > 0 && time < 1000) {
            return time;
          }
        }
      }
    }
    return null;
  }
  
  String? _extractDifficulty(String text) {
    final lower = text.toLowerCase();
    
    // Chercher les patterns de difficulté
    if (RegExp(r'\b(facile|easy|simple)\b').hasMatch(lower)) return 'Facile';
    if (RegExp(r'\b(moyen|medium|intermédiaire|intermediaire|modéré|modere)\b').hasMatch(lower)) return 'Moyen';
    if (RegExp(r'\b(difficile|hard|difficult|complexe|avancé|avance)\b').hasMatch(lower)) return 'Difficile';
    
    return null;
  }
  
  int? _extractServings(String text) {
    final patterns = [
      RegExp(r'(\d+)\s*(?:personne|personnes|portion|portions|serving|servings)', caseSensitive: false),
      RegExp(r'(?:pour|serves?|pour\s+)\s*(\d+)', caseSensitive: false),
      RegExp(r'(\d+)\s*(?:personnes?|portions?)', caseSensitive: false),
    ];
    
    for (final pattern in patterns) {
      final match = pattern.firstMatch(text);
      if (match != null) {
        final servings = int.tryParse(match.group(1) ?? '');
        if (servings != null && servings > 0 && servings < 100) {
          return servings;
        }
      }
    }
    return null;
  }
}
