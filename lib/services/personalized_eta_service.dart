import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:latlong2/latlong.dart';

import '../models/personalized_eta_state.dart';
import '../models/route_model.dart';
import '../utils/rta_calculator.dart';

class PersonalizedEtaService {
  PersonalizedEtaService({
    FirebaseFirestore? firestore,
    RTACalculator? rtaCalculator,
    this.arrivalRadiusKm = 0.1,
  }) : _firestore = firestore ?? FirebaseFirestore.instance,
       _rta = rtaCalculator ?? RTACalculator();

  final FirebaseFirestore _firestore;
  final RTACalculator _rta;
  final double arrivalRadiusKm;

  final _controller = StreamController<PersonalizedEtaState>.broadcast();
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _routeSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _liveSub;

  String? _routeId;
  String? _userId;
  AppRoute? _route;
  bool _reachedMyStop = false;

  Stream<PersonalizedEtaState> watch({
    required String routeId,
    required String userId,
  }) {
    stop();

    _routeId = routeId;
    _userId = userId;
    _reachedMyStop = false;
    _rta.clearPositionHistory();

    _controller.add(
      PersonalizedEtaState.waiting('Rota verisi hazırlanıyor...'),
    );

    _routeSub = _firestore.collection('routes').doc(routeId).snapshots().listen(
      (doc) {
        if (!doc.exists) {
          _controller.add(PersonalizedEtaState.waiting('Rota bulunamadı'));
          return;
        }
        _route = AppRoute.fromDoc(doc);
      },
    );

    _liveSub = _firestore
        .collection('live_locations')
        .where('routeId', isEqualTo: routeId)
        .limit(1)
        .snapshots()
        .listen(_onLiveLocation);

    return _controller.stream;
  }

  Future<void> _onLiveLocation(QuerySnapshot<Map<String, dynamic>> snap) async {
    final route = _route;
    final routeId = _routeId;
    final userId = _userId;

    if (route == null || routeId == null || userId == null) return;
    if (snap.docs.isEmpty) {
      _controller.add(
        PersonalizedEtaState.waiting('Sürücü konumu bekleniyor...'),
      );
      return;
    }

    final data = snap.docs.first.data();
    final pos = data['position'];
    if (pos is! GeoPoint) {
      _controller.add(PersonalizedEtaState.waiting('Geçersiz canlı konum'));
      return;
    }

    final driverPos = LatLng(pos.latitude, pos.longitude);

    RouteStop? myStop;
    for (final stop in route.stops) {
      if (stop.id == userId) {
        myStop = stop;
        break;
      }
    }

    if (myStop == null) {
      _controller.add(
        PersonalizedEtaState.waiting('Bu rotada size ait durak yok'),
      );
      return;
    }

    final factory = route.factoryStop ?? myStop;

    final distToMyStop = RTACalculator.haversineDistance(
      driverPos,
      myStop.position,
    );
    if (!_reachedMyStop && distToMyStop <= arrivalRadiusKm) {
      _reachedMyStop = true;
      await _notifyArrivalOnce(routeId: routeId, userId: userId);
    }

    final target = _reachedMyStop ? factory.position : myStop.position;
    final points = route.points.isNotEmpty ? route.points : [driverPos, target];

    final fullEta = _rta.calculateFullETA(
      driverPos,
      DateTime.now(),
      points,
      target,
    );

    final eta = (fullEta['eta'] as Map<String, dynamic>? ?? {});
    final totalSeconds = (eta['totalSeconds'] as int? ?? 0);
    final remainingDistance =
        (fullEta['remainingDistance'] as num?)?.toDouble() ??
        RTACalculator.haversineDistance(driverPos, target);

    final minutes = totalSeconds / 60.0;
    final phase = _reachedMyStop ? EtaPhase.toFactory : EtaPhase.toMyStop;
    final prefix = _reachedMyStop ? 'Araç → Fabrika' : 'Araç → Durağınız';

    _controller.add(
      PersonalizedEtaState(
        phase: phase,
        distanceKm: remainingDistance,
        etaMinutes: minutes,
        reachedMyStop: _reachedMyStop,
        text:
            '$prefix: ${minutes.toStringAsFixed(0)} dk · ${remainingDistance.toStringAsFixed(2)} km',
      ),
    );
  }

  Future<void> _notifyArrivalOnce({
    required String routeId,
    required String userId,
  }) async {
    final arrivalDoc = _firestore
        .collection('route_arrival_events')
        .doc('${routeId}_$userId');

    await _firestore.runTransaction((trx) async {
      final snap = await trx.get(arrivalDoc);
      if (snap.exists) return;

      trx.set(arrivalDoc, {
        'routeId': routeId,
        'userId': userId,
        'type': 'my_stop_arrived',
        'createdAt': FieldValue.serverTimestamp(),
      });

      final notifRef = _firestore.collection('notifications').doc();
      trx.set(notifRef, {
        'userId': userId,
        'routeId': routeId,
        'type': 'my_stop_arrived',
        'title': 'Servis Bilgisi',
        'message': 'Servis durağınıza ulaştı',
        'read': false,
        'createdAt': FieldValue.serverTimestamp(),
      });
    });
  }

  void stop() {
    _routeSub?.cancel();
    _liveSub?.cancel();
    _routeSub = null;
    _liveSub = null;
  }

  void dispose() {
    stop();
    _controller.close();
  }
}
