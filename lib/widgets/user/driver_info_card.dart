import 'package:flutter/material.dart';

class DriverInfoCard extends StatelessWidget {
  final String? driverName;
  final String? driverId;
  final VoidCallback onChatPressed;

  const DriverInfoCard({
    super.key,
    required this.driverName,
    required this.driverId,
    required this.onChatPressed,
  });

  @override
  Widget build(BuildContext context) {
    if (driverName == null) return const SizedBox.shrink();

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.green.shade50,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.green.shade200),
      ),
      child: Row(
        children: [
          const Icon(Icons.local_shipping, color: Colors.green, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Sürücü',
                  style: TextStyle(fontSize: 10, color: Colors.grey),
                ),
                Text(
                  driverName!,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: Colors.green,
                  ),
                ),
              ],
            ),
          ),
          if (driverId != null)
            IconButton(
              icon: const Icon(Icons.chat, color: Colors.green),
              onPressed: onChatPressed,
              tooltip: 'Mesaj Gönder',
            ),
        ],
      ),
    );
  }
}
