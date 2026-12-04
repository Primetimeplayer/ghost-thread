import '../services/coarse_place.dart';

class ContextTemplate {
  const ContextTemplate({
    required this.id,
    required this.name,
    required this.signals,
  });
  final String id;
  final String name;
  final Map<String, dynamic> signals;

  Map<String, dynamic> toMap() => {
    'id': id,
    'name': name,
    'signals': CoarsePlace.sanitize(signals),
  };

  factory ContextTemplate.fromMap(Map<String, dynamic> map) => ContextTemplate(
    id: map['id'] as String,
    name: map['name'] as String,
    signals: CoarsePlace.sanitize(
      Map<String, dynamic>.from(map['signals'] as Map),
    ),
  );
}
