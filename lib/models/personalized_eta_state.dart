enum EtaPhase { toMyStop, toFactory, waiting }

class PersonalizedEtaState {
  final EtaPhase phase;
  final double distanceKm;
  final double etaMinutes;
  final String text;
  final bool reachedMyStop;

  const PersonalizedEtaState({
    required this.phase,
    required this.distanceKm,
    required this.etaMinutes,
    required this.text,
    required this.reachedMyStop,
  });

  factory PersonalizedEtaState.waiting([String msg = 'Araç bekleniyor...']) {
    return PersonalizedEtaState(
      phase: EtaPhase.waiting,
      distanceKm: 0,
      etaMinutes: 0,
      text: msg,
      reachedMyStop: false,
    );
  }
}
