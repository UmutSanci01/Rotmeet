// ignore_for_file: avoid_print

import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

/// Reusable chat panel widget for 1-to-1 messaging
class ChatPanel extends StatefulWidget {
  final String routeId;
  final String otherUserId;
  final String otherUserName;
  final String currentUserRole; // 'driver' or 'user'

  final String? currentUserName; // Optional: to show who current user is

  const ChatPanel({
    required this.routeId,
    required this.otherUserId,
    required this.otherUserName,
    required this.currentUserRole,
    this.currentUserName,
    super.key,
  });

  @override
  State<ChatPanel> createState() => _ChatPanelState();
}

class _ChatPanelState extends State<ChatPanel> {
  final TextEditingController _messageController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  @override
  void dispose() {
    _messageController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _sendMessage() async {
    final text = _messageController.text.trim();
    if (text.isEmpty) return;

    final currentUserId = FirebaseAuth.instance.currentUser?.uid;
    if (currentUserId == null) {
      print('[ChatPanel] ❌ currentUserId null!');
      return;
    }

    print('[ChatPanel] 📤 Mesaj gönderiliyor...');
    print('[ChatPanel] RouteId: ${widget.routeId}');
    print('[ChatPanel] From: $currentUserId');
    print('[ChatPanel] To: ${widget.otherUserId}');
    print('[ChatPanel] Text: $text');

    try {
      final docRef = await FirebaseFirestore.instance
          .collection('messages')
          .add({
            'routeId': widget.routeId,
            'fromUserId': currentUserId,
            'toUserId': widget.otherUserId,
            'text': text,
            'timestamp': FieldValue.serverTimestamp(),
            'senderRole': widget.currentUserRole,
          });

      print('[ChatPanel] ✅ Mesaj başarıyla gönderildi! Doc ID: ${docRef.id}');

      _messageController.clear();
      // Force scroll to bottom (position 0 in reverse list)
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          0,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    } catch (e) {
      print('[ChatPanel] ❌ Mesaj gönderme hatası: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Mesaj gönderilemedi: $e')));
    }
  }

  late Stream<List<Map<String, dynamic>>> _messagesStream;

  @override
  void initState() {
    super.initState();
    _messagesStream = _getMessagesStream();
  }

  @override
  void didUpdateWidget(ChatPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.routeId != oldWidget.routeId || 
        widget.otherUserId != oldWidget.otherUserId) {
      _messagesStream = _getMessagesStream();
    }
  }

  Stream<List<Map<String, dynamic>>> _getMessagesStream() {
    final currentUserId = FirebaseAuth.instance.currentUser?.uid;
    if (currentUserId == null) {
      return Stream.value([]);
    }

    // Query 1: Messages sent by current user to other user
    final sentMessages = FirebaseFirestore.instance
        .collection('messages')
        .where('fromUserId', isEqualTo: currentUserId)
        .where('toUserId', isEqualTo: widget.otherUserId)
        .where('routeId', isEqualTo: widget.routeId)
        .snapshots();

    // Query 2: Messages received by current user from other user
    final receivedMessages = FirebaseFirestore.instance
        .collection('messages')
        .where('fromUserId', isEqualTo: widget.otherUserId)
        .where('toUserId', isEqualTo: currentUserId)
        .where('routeId', isEqualTo: widget.routeId)
        .snapshots();

    // Combine the two streams
    return sentMessages.asyncMap((sentSnapshot) async {
      final receivedSnapshot = await receivedMessages.first;
      final allMessages = <Map<String, dynamic>>[];

      // Add sent messages
      for (var doc in sentSnapshot.docs) {
        allMessages.add(doc.data());
      }

      // Add received messages
      for (var doc in receivedSnapshot.docs) {
        allMessages.add(doc.data());
      }

      // Sort by timestamp (newest first)
      allMessages.sort((a, b) {
        final aTime = (a['timestamp'] as Timestamp?)?.toDate();
        final bTime = (b['timestamp'] as Timestamp?)?.toDate();

        if (aTime == null && bTime == null) return 0;
        if (aTime == null) return 1;
        if (bTime == null) return -1;

        return bTime.compareTo(aTime);
      });

      return allMessages;
    });
  }

  @override
  Widget build(BuildContext context) {
    final currentUserId = FirebaseAuth.instance.currentUser?.uid;

    return Container(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: Colors.grey[300]!)),
        color: Colors.white,
      ),
      child: Column(
        children: [
          // Chat header with conversation info and action buttons
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: Colors.blue.shade50,
              border: Border(bottom: BorderSide(color: Colors.grey[200]!)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Header row with names and action buttons
                Row(
                  children: [
                    // Conversation participants info
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Current user
                          if (widget.currentUserName != null)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 4),
                              child: Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Colors.green.shade200,
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: Text(
                                      widget.currentUserRole == 'driver'
                                          ? 'Şoför'
                                          : 'Yolcu',
                                      style: TextStyle(
                                        fontSize: 9,
                                        fontWeight: FontWeight.bold,
                                        color: Colors.green.shade900,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      widget.currentUserName ?? '',
                                      style: const TextStyle(
                                        fontSize: 11,
                                        color: Colors.grey,
                                        fontWeight: FontWeight.w500,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          // Other user
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.orange.shade200,
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  widget.currentUserRole == 'driver'
                                      ? 'Yolcu'
                                      : 'Şoför',
                                  style: TextStyle(
                                    fontSize: 9,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.orange.shade900,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  widget.otherUserName,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.blue,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    // Action buttons
                    IconButton(
                      icon: const Icon(Icons.phone, color: Colors.green),
                      iconSize: 18,
                      onPressed: () {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Arama özelliği yakında...'),
                            duration: Duration(seconds: 2),
                          ),
                        );
                      },
                      tooltip: 'Ara',
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 32,
                        minHeight: 32,
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.videocam, color: Colors.blue),
                      iconSize: 18,
                      onPressed: () {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Video arama özelliği yakında...'),
                            duration: Duration(seconds: 2),
                          ),
                        );
                      },
                      tooltip: 'Video Ara',
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 32,
                        minHeight: 32,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          // Messages list
          Expanded(
            child: StreamBuilder<List<Map<String, dynamic>>>(
              stream: _messagesStream,
              builder: (context, snapshot) {
                print(
                  '[ChatPanel] 📨 Stream state: ${snapshot.connectionState}',
                );
                print('[ChatPanel] Has data: ${snapshot.hasData}');
                print('[ChatPanel] Data count: ${snapshot.data?.length ?? 0}');

                if (snapshot.hasError) {
                  print('[ChatPanel] ❌ Stream error: ${snapshot.error}');
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(16.0),
                      child: Text(
                        'Mesajlar yüklenemedi\n${snapshot.error}',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.red[500], fontSize: 12),
                      ),
                    ),
                  );
                }

                if (!snapshot.hasData || snapshot.data!.isEmpty) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(16.0),
                      child: Text(
                        'Henüz mesaj yok\nMesajlaşmaya başlayın',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.grey[500], fontSize: 12),
                      ),
                    ),
                  );
                }

                final messages = snapshot.data ?? [];
                print(
                  '[ChatPanel] 💬 Toplam ${messages.length} mesaj gösteriliyor',
                );

                // Schedule scroll to bottom after build
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (_scrollController.hasClients) {
                    // Only jump if we are close to the bottom (newest messages)
                    // With reverse: true, offset 0 is the bottom.
                    if (_scrollController.offset < 100) {
                      _scrollController.animateTo(
                        0,
                        duration: const Duration(milliseconds: 300),
                        curve: Curves.easeOut,
                      );
                    }
                  }
                });

                return ListView.builder(
                  controller: _scrollController,
                  reverse: true,
                  itemCount: messages.length,
                  itemBuilder: (context, index) {
                    final msg = messages[index];
                    final isCurrentUser = msg['fromUserId'] == currentUserId;
                    final senderName = isCurrentUser
                        ? (widget.currentUserName ?? 'Siz')
                        : widget.otherUserName;
                    final timestamp = (msg['timestamp'] as Timestamp?)
                        ?.toDate();
                    final timeStr = timestamp != null
                        ? '${timestamp.hour}:${timestamp.minute.toString().padLeft(2, '0')}'
                        : '';

                    return Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8.0,
                        vertical: 6.0,
                      ),
                      child: Column(
                        crossAxisAlignment: isCurrentUser
                            ? CrossAxisAlignment.end
                            : CrossAxisAlignment.start,
                        children: [
                          // Sender name indicator
                          Padding(
                            padding: EdgeInsets.only(
                              left: isCurrentUser ? 0 : 12,
                              right: isCurrentUser ? 12 : 0,
                              bottom: 2,
                            ),
                            child: Text(
                              senderName,
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                                color: isCurrentUser
                                    ? Colors.blue.shade700
                                    : Colors.orange.shade700,
                              ),
                            ),
                          ),
                          // Message bubble
                          Row(
                            mainAxisAlignment: isCurrentUser
                                ? MainAxisAlignment.end
                                : MainAxisAlignment.start,
                            children: [
                              if (!isCurrentUser) const SizedBox(width: 8),
                              Flexible(
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    color: isCurrentUser
                                        ? Colors.blue.shade400
                                        : Colors.grey[300],
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        msg['text'] ?? '',
                                        style: TextStyle(
                                          color: isCurrentUser
                                              ? Colors.white
                                              : Colors.black,
                                          fontSize: 13,
                                        ),
                                      ),
                                      if (timeStr.isNotEmpty)
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            top: 4,
                                          ),
                                          child: Text(
                                            timeStr,
                                            style: TextStyle(
                                              color: isCurrentUser
                                                  ? Colors.white70
                                                  : Colors.grey[600],
                                              fontSize: 10,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                              if (isCurrentUser) const SizedBox(width: 8),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                );
              },
            ),
          ),

          // Input field
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: Colors.grey[200]!)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _messageController,
                    decoration: InputDecoration(
                      hintText: 'Mesaj yazın...',
                      hintStyle: TextStyle(
                        color: Colors.grey[400],
                        fontSize: 12,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(20),
                        borderSide: BorderSide(color: Colors.grey[300]!),
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                      isDense: true,
                    ),
                    maxLines: null,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _sendMessage(),
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
                const SizedBox(width: 8),
                FloatingActionButton.small(
                  onPressed: _sendMessage,
                  backgroundColor: Colors.blue,
                  child: const Icon(Icons.send, size: 18),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
