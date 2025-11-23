import 'package:flutter/material.dart';

/// Ortak harita bileşeni. Şimdilik sadece placeholder.
/// İleride GoogleMap veya başka bir harita ile değiştirilecek.
class SharedMap extends StatelessWidget {
  final bool editable;
  final List<dynamic>? initialRoute;
  final void Function(List<dynamic> points)? onRouteSaved;

  const SharedMap({
    Key? key,
    this.editable = false,
    this.initialRoute,
    this.onRouteSaved,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 300,
      margin: const EdgeInsets.symmetric(vertical: 16),
      decoration: BoxDecoration(
        color: Colors.grey[300],
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.grey[400]!, width: 1),
      ),
      child: Center(
        child: Text(
          editable ? 'Harita (Düzenlenebilir Placeholder)' : 'Harita (Görüntüleme Placeholder)',
          style: const TextStyle(fontSize: 18, color: Colors.black54),
        ),
      ),
    );
  }
}
