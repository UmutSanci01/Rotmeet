
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

/// Manages the organization context for the currently logged-in Admin.
/// Singleton to ensure easy access across the app.
class OrganizationService {
  static final OrganizationService _instance = OrganizationService._internal();

  factory OrganizationService() {
    return _instance;
  }

  OrganizationService._internal();

  String? _currentOrganizationId;
  String get currentOrganizationId => _currentOrganizationId ?? 'org_default_001';

  // For migration: if the field is missing, assume this default ID.
  static const String defaultOrganizationId = 'org_default_001';

  /// Loads the organization ID for the current user.
  /// Should be called immediately after login or app start.
  Future<void> loadContext() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      _currentOrganizationId = null;
      return;
    }

    try {
      final doc = await FirebaseFirestore.instance.collection('users').doc(user.uid).get();
      if (doc.exists) {
        final data = doc.data();
        _currentOrganizationId = data?['organization_id'] as String?;
        
        // BACKFILL LOGIC (Runtime):
        // If the admin has no organization_id, we treat them as part of the Default Org.
        // We do NOT write to DB here to avoid permissions issues or unexpected writes,
        // we just handle it solely in memory.
        if (_currentOrganizationId == null || _currentOrganizationId!.isEmpty) {
          debugPrint('[OrganizationService] No organization_id found for user. Using default.');
          _currentOrganizationId = defaultOrganizationId;
        }
      }
    } catch (e) {
      debugPrint('[OrganizationService] Error loading context: $e');
      // Fallback
      _currentOrganizationId = defaultOrganizationId;
    }
    
    debugPrint('[OrganizationService] Context loaded. Org ID: $_currentOrganizationId');
  }

  /// Clears the context (e.g. on logout)
  void clear() {
    _currentOrganizationId = null;
  }
}
