import 'package:supabase_flutter/supabase_flutter.dart';

class CallInvitationService {
  final SupabaseClient _db = Supabase.instance.client;

  /// Returns the currently signed-in user.
  String _requireUserId() {
    final user = _db.auth.currentUser;

    if (user == null) {
      throw Exception('Please sign in before using calls.');
    }

    return user.id;
  }

  /// Creates an outgoing audio or video call invitation.
  Future<Map<String, dynamic>> createInvitation({
    required String receiverId,
    required String roomId,
    required String callType,
  }) async {
    final userId = _requireUserId();

    if (receiverId.trim().isEmpty) {
      throw ArgumentError('Receiver ID cannot be empty.');
    }

    if (receiverId == userId) {
      throw ArgumentError('You cannot call yourself.');
    }

    if (roomId.trim().isEmpty) {
      throw ArgumentError('Room ID cannot be empty.');
    }

    if (callType != 'audio' && callType != 'video') {
      throw ArgumentError('Call type must be audio or video.');
    }

    final result = await _db
        .from('call_invitations')
        .insert({
          'caller_id': userId,
          'receiver_id': receiverId,
          'room_id': roomId,
          'call_type': callType,
          'status': 'ringing',
        })
        .select()
        .single();

    return Map<String, dynamic>.from(result);
  }

  /// Accepts an incoming call.
  /// Only the receiver can accept a ringing invitation.
  Future<void> acceptInvitation(String invitationId) async {
    await updateStatus(
      invitationId: invitationId,
      status: 'accepted',
    );
  }

  /// Declines an incoming call.
  /// Only the receiver can decline a ringing invitation.
  Future<void> declineInvitation(String invitationId) async {
    await updateStatus(
      invitationId: invitationId,
      status: 'declined',
    );
  }

  /// Ends an accepted call or cancels an outgoing ringing call.
  Future<void> endInvitation(String invitationId) async {
    await updateStatus(
      invitationId: invitationId,
      status: 'ended',
    );
  }

  /// Marks a ringing invitation as missed.
  /// Only the receiver can mark a call as missed.
  Future<void> markInvitationMissed(String invitationId) async {
    await updateStatus(
      invitationId: invitationId,
      status: 'missed',
    );
  }

  /// Updates a call invitation after checking the current user,
  /// current status, and permitted status transition.
  Future<void> updateStatus({
    required String invitationId,
    required String status,
  }) async {
    final userId = _requireUserId();

    const allowedStatuses = {
      'accepted',
      'declined',
      'ended',
      'missed',
    };

    if (!allowedStatuses.contains(status)) {
      throw ArgumentError('Invalid call status: $status');
    }

    if (invitationId.trim().isEmpty) {
      throw ArgumentError('Invitation ID cannot be empty.');
    }

    // Fetch the invitation before attempting to update it.
    final invitation = await _db
        .from('call_invitations')
        .select(
          'id, caller_id, receiver_id, status',
        )
        .eq('id', invitationId)
        .maybeSingle();

    if (invitation == null) {
      throw Exception(
        'Call invitation not found or you do not have permission to view it.',
      );
    }

    final callerId = invitation['caller_id'].toString();
    final receiverId = invitation['receiver_id'].toString();
    final currentStatus = invitation['status'].toString();

    final isCaller = userId == callerId;
    final isReceiver = userId == receiverId;

    if (!isCaller && !isReceiver) {
      throw Exception('You are not a participant in this call.');
    }

    // Do not allow changes after the invitation has finished.
    const terminalStatuses = {
      'declined',
      'ended',
      'missed',
    };

    if (terminalStatuses.contains(currentStatus)) {
      throw Exception('This call invitation has already finished.');
    }

    // Accepting and declining are receiver-only actions.
    if (status == 'accepted' || status == 'declined') {
      if (!isReceiver) {
        throw Exception(
          'Only the person receiving the call can accept or decline it.',
        );
      }

      if (currentStatus != 'ringing') {
        throw Exception('This call is no longer ringing.');
      }
    }

    // Only the receiver can mark an unanswered call as missed.
    if (status == 'missed') {
      if (!isReceiver) {
        throw Exception(
          'Only the receiver can mark a call as missed.',
        );
      }

      if (currentStatus != 'ringing') {
        throw Exception('Only a ringing call can be marked as missed.');
      }
    }

    // The caller can cancel a ringing call.
    // Either participant can end an accepted call.
    if (status == 'ended') {
      final canEndRingingCall =
          isCaller && currentStatus == 'ringing';

      final canEndAcceptedCall =
          currentStatus == 'accepted' && (isCaller || isReceiver);

      if (!canEndRingingCall && !canEndAcceptedCall) {
        throw Exception('You cannot end this call in its current state.');
      }
    }

    final updates = <String, dynamic>{
      'status': status,
    };

    if (status == 'accepted') {
      updates['answered_at'] =
          DateTime.now().toUtc().toIso8601String();
    }

    if (status == 'ended' || status == 'missed') {
      updates['ended_at'] =
          DateTime.now().toUtc().toIso8601String();
    }

    // Include the previous status to reduce the chance of
    // overwriting a simultaneous update from the other participant.
    final updatedRows = await _db
        .from('call_invitations')
        .update(updates)
        .eq('id', invitationId)
        .eq('status', currentStatus)
        .select('id');

    if (updatedRows.isEmpty) {
      throw Exception(
        'The call status changed before your update completed. '
        'Refresh the call and try again.',
      );
    }
  }

  /// Listens for new incoming call invitations.
  ///
  /// The callback is triggered when a new invitation is inserted
  /// for the currently signed-in user and its status is "ringing".
  RealtimeChannel listenForIncomingCalls({
    required void Function(
      Map<String, dynamic> invitation,
    ) onIncomingCall,
  }) {
    final userId = _requireUserId();

    return _db
        .channel('incoming-calls-$userId')
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'call_invitations',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'receiver_id',
            value: userId,
          ),
          callback: (payload) {
            final invitation =
                Map<String, dynamic>.from(payload.newRecord);

            if (invitation['status'] == 'ringing') {
              onIncomingCall(invitation);
            }
          },
        )
        .subscribe();
  }

  /// Stops listening for incoming calls.
  Future<void> stopListening(RealtimeChannel channel) async {
    await _db.removeChannel(channel);
  }

  /// Fetches an invitation by its ID.
  /// Returns null if it is unavailable or not visible to this user.
  Future<Map<String, dynamic>?> getInvitation(
    String invitationId,
  ) async {
    _requireUserId();

    final result = await _db
        .from('call_invitations')
        .select()
        .eq('id', invitationId)
        .maybeSingle();

    if (result == null) {
      return null;
    }

    return Map<String, dynamic>.from(result);
  }
}
