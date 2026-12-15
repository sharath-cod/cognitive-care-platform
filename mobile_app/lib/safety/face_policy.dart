import 'dart:math';

/// Decision rules for face recognition. NO model is bundled yet: a FaceNet embedding model
/// (e.g. TensorFlow Lite) must be added, and the thresholds below are PLACEHOLDERS that have
/// NOT been validated on real data. They must be calibrated, ideally with clinicians and
/// families, before any real use. The rules are deliberately cautious: an unknown face is never
/// presented as a family member, and unsure matches are handed to a caregiver.

/// Turns a face photo into an embedding vector. Returns null if no face is found.
abstract class FaceEmbeddingPort {
  Future<List<double>?> embedFace(String imagePath);
}

double cosineSimilarity(List<double> a, List<double> b) {
  if (a.length != b.length || a.isEmpty) {
    throw ArgumentError('Embeddings must have the same non-zero length');
  }
  double dot = 0, na = 0, nb = 0;
  for (int i = 0; i < a.length; i++) {
    dot += a[i] * b[i];
    na += a[i] * a[i];
    nb += b[i] * b[i];
  }
  if (na == 0 || nb == 0) return 0;
  return dot / (sqrt(na) * sqrt(nb));
}

class FaceCandidate {
  const FaceCandidate(this.memberId, this.similarity);
  final String memberId;
  final double similarity;
}

enum FaceDecisionKind { consentRequired, noEnrolledFaces, known, needsCaregiverVerification, unknown }

class FaceDecision {
  const FaceDecision(this.kind, this.message, {this.memberId, this.score});
  final FaceDecisionKind kind;

  /// Only set for `known` (confident) and `needsCaregiverVerification` (a POSSIBLE match that the
  /// UI must show as unconfirmed).
  final String? memberId;

  /// Similarity score 0..1 (cosine). It is NOT a probability of being correct.
  final double? score;
  final String message;
}

class FaceMatchPolicy {
  const FaceMatchPolicy({this.acceptThreshold = 0.80, this.reviewThreshold = 0.60, this.minMargin = 0.05});

  final double acceptThreshold;
  final double reviewThreshold;

  /// The best match must beat the runner-up by this much, otherwise a caregiver must confirm.
  final double minMargin;

  FaceDecision decide(List<FaceCandidate> candidates, {required bool consentGranted}) {
    if (!consentGranted) {
      return const FaceDecision(FaceDecisionKind.consentRequired,
          'Face recognition is switched off. It needs the patient\'s consent.');
    }
    if (candidates.isEmpty) {
      return const FaceDecision(FaceDecisionKind.noEnrolledFaces, 'No faces have been added yet.');
    }
    final List<FaceCandidate> sorted = List<FaceCandidate>.of(candidates)
      ..sort((FaceCandidate a, FaceCandidate b) => b.similarity.compareTo(a.similarity));
    final FaceCandidate best = sorted.first;
    final double? second = sorted.length > 1 ? sorted[1].similarity : null;
    final bool clearWinner = second == null || best.similarity - second >= minMargin;

    if (best.similarity >= acceptThreshold && clearWinner) {
      return FaceDecision(FaceDecisionKind.known, 'Recognised.', memberId: best.memberId, score: best.similarity);
    }
    if (best.similarity >= reviewThreshold) {
      return FaceDecision(
        FaceDecisionKind.needsCaregiverVerification,
        'Not sure. A caregiver should check who this is.',
        memberId: best.memberId,
        score: best.similarity,
      );
    }
    return FaceDecision(FaceDecisionKind.unknown, 'I do not recognise this person.', score: best.similarity);
  }
}

/// Face enrolment is only allowed with the patient's current face_recognition consent.
String? enrollmentBlocker({required bool consentGranted, required bool hasPhoto}) {
  if (!consentGranted) return 'The patient has not agreed to face recognition.';
  if (!hasPhoto) return 'A clear photo of the face is needed.';
  return null;
}
