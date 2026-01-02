import 'package:flutter/material.dart';

class RouteListItem extends StatelessWidget {
  final String name;
  final int stopsCount;
  final bool isActive;
  final bool isSelected;
  final Function(bool expanded) onExpansionChanged;
  final Widget child;

  const RouteListItem({
    super.key,
    required this.name,
    required this.stopsCount,
    required this.isActive,
    required this.isSelected,
    required this.onExpansionChanged,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: isSelected ? 4 : 1,
      margin: const EdgeInsets.symmetric(vertical: 4.0),
      shape: isActive
          ? RoundedRectangleBorder(
              side: const BorderSide(color: Colors.green, width: 2),
              borderRadius: BorderRadius.circular(12),
            )
          : null,
      color: isSelected
          ? Colors.blue.shade50
          : (isActive ? Colors.green.shade50 : Colors.white),
      child: ExpansionTile(
        leading: Icon(
          Icons.route,
          color: isActive ? Colors.green : Colors.blue.shade600,
          size: 18,
        ),
        title: Row(
          children: [
            Expanded(
              child: Text(
                name,
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                  color: isActive ? Colors.green.shade900 : Colors.black,
                ),
              ),
            ),
            if (isActive)
              Container(
                margin: const EdgeInsets.only(left: 8),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: Colors.green,
                  borderRadius: BorderRadius.circular(4),
                ),
                child: const Text('AKTİF',
                    style: TextStyle(
                        color: Colors.white,
                        fontSize: 9,
                        fontWeight: FontWeight.bold)),
              ),
          ],
        ),
        subtitle: Text(
          isActive ? 'Sürücü yolda · $stopsCount durak' : '$stopsCount durak',
          style: TextStyle(
              fontSize: 10,
              color: isActive ? Colors.green.shade700 : Colors.grey[600]),
        ),
        onExpansionChanged: onExpansionChanged,
        children: [
          if (isSelected)
            Padding(
              padding: const EdgeInsets.all(12.0),
              child: child,
            )
          else
            Padding(
              padding: const EdgeInsets.all(12.0),
              child: Text(
                'Detayları görmek için genişletiniz',
                style: TextStyle(color: Colors.grey[600], fontSize: 12),
              ),
            ),
        ],
      ),
    );
  }
}
