import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'group_chat_screen.dart';

class GroupDetailsScreen extends StatefulWidget {
  final Map<String, dynamic> group;

  const GroupDetailsScreen({
    super.key,
    required this.group,
  });

  @override
  State<GroupDetailsScreen> createState() => _GroupDetailsScreenState();
}

class _GroupDetailsScreenState extends State<GroupDetailsScreen>
    with TickerProviderStateMixin {
  final SupabaseClient _supabase = Supabase.instance.client;

  List<Map<String, dynamic>> _members = [];
  bool _isLoading = true;
  bool _isJoining = false;
  bool _hasJoined = false;

  dynamic get _groupId => widget.group['id'];

  // Palette
  static const Color _primary = Color(0xFF5B4BDB);
  static const Color _primaryDark = Color(0xFF3D2FB0);
  static const Color _accent = Color(0xFFFF6B9D);
  static const Color _softBg = Color(0xFFF7F5FF);

  // Animations
  late final AnimationController _headerController;
  late final AnimationController _bodyController;
  late final Animation<double> _headerFade;
  late final Animation<Offset> _headerSlide;
  late final Animation<double> _bodyFade;
  late final Animation<Offset> _bodySlide;

  @override
  void initState() {
    super.initState();

    _headerController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    );
    _headerFade = CurvedAnimation(
      parent: _headerController,
      curve: Curves.easeOut,
    );
    _headerSlide = Tween<Offset>(
      begin: const Offset(0, -0.15),
      end: Offset.zero,
    ).animate(
      CurvedAnimation(parent: _headerController, curve: Curves.easeOutCubic),
    );

    _bodyController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    );
    _bodyFade = CurvedAnimation(
      parent: _bodyController,
      curve: Curves.easeOut,
    );
    _bodySlide = Tween<Offset>(
      begin: const Offset(0, 0.08),
      end: Offset.zero,
    ).animate(
      CurvedAnimation(parent: _bodyController, curve: Curves.easeOutCubic),
    );

    _headerController.forward();
    Future.delayed(const Duration(milliseconds: 200), () {
      if (mounted) _bodyController.forward();
    });

    _loadGroupDetails();
  }

  @override
  void dispose() {
    _headerController.dispose();
    _bodyController.dispose();
    super.dispose();
  }

  Future<void> _loadGroupDetails() async {
    if (!mounted) return;
    setState(() => _isLoading = true);

    try {
      final user = _supabase.auth.currentUser;
      final membershipResponse = await _supabase
          .from('group_members')
          .select('user_id, joined_at')
          .eq('group_id', _groupId);

      final memberships =
          List<Map<String, dynamic>>.from(membershipResponse);
      final userIds = memberships
          .map((row) => row['user_id'])
          .where((id) => id != null)
          .map((id) => id.toString())
          .toSet()
          .toList();

      final Map<String, Map<String, dynamic>> profilesById = {};
      if (userIds.isNotEmpty) {
       final profileResponse = await _supabase
    .from('profiles')
    .select('id, full_name, email, role')
    .inFilter('id', userIds);

        for (final profile
            in List<Map<String, dynamic>>.from(profileResponse)) {
          final id = profile['id']?.toString();
          if (id != null) profilesById[id] = profile;
        }
      }

      final members = memberships.map((membership) {
        final memberId = membership['user_id']?.toString() ?? '';
        return <String, dynamic>{
          ...membership,
          'profiles': profilesById[memberId],
        };
      }).toList();

      final hasJoined = user != null &&
          memberships.any(
            (row) => row['user_id']?.toString() == user.id,
          );

      if (!mounted) return;
      setState(() {
        _members = members;
        _hasJoined = hasJoined;
        _isLoading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      _showMessage('Could not load group members: $error');
    }
  }

  Future<void> _joinGroup() async {
    final user = _supabase.auth.currentUser;
    if (user == null) {
      _showMessage('Please log in before joining this group.');
      return;
    }
    if (_hasJoined || _isJoining) return;

    HapticFeedback.lightImpact();
    setState(() => _isJoining = true);
    try {
      final existing = await _supabase
          .from('group_members')
          .select('group_id')
          .eq('group_id', _groupId)
          .eq('user_id', user.id)
          .maybeSingle();

      if (existing == null) {
        await _supabase.from('group_members').insert({
          'group_id': _groupId,
          'user_id': user.id,
        });
      }

      if (!mounted) return;
      setState(() {
        _hasJoined = true;
        _isJoining = false;
      });
      _showMessage(
        existing == null
            ? 'You joined the group successfully!'
            : 'You have already joined this group.',
      );
      await _loadGroupDetails();
    } catch (error) {
      if (!mounted) return;
      setState(() => _isJoining = false);
      _showMessage('Could not join group: $error');
    }
  }

  void _openChat() {
    if (!_hasJoined) {
      _showMessage('Join this group before opening its chat.');
      return;
    }
    HapticFeedback.selectionClick();
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => GroupChatScreen(group: widget.group),
      ),
    );
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Row(
            children: [
              const Icon(Icons.info_outline, color: Colors.white, size: 20),
              const SizedBox(width: 10),
              Expanded(child: Text(message)),
            ],
          ),
          behavior: SnackBarBehavior.floating,
          backgroundColor: _primaryDark,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          margin: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        ),
      );
  }

  // ---------------------------------------------------------------
  // Member card
  // ---------------------------------------------------------------
 
Widget _buildMemberCard(Map<String, dynamic> member, int index) {
  final rawProfile = member['profiles'];
  final Map<String, dynamic>? profile =
      rawProfile is Map ? Map<String, dynamic>.from(rawProfile) : null;

  final fullName = profile?['full_name']?.toString().trim() ?? '';
  final email = profile?['email']?.toString().trim() ?? '';
  final emailName = email.contains('@') ? email.split('@').first : '';

  // Get the user's role
  final role = profile?['role']?.toString().trim().toLowerCase() ?? 'student';
  final isTeacher = role == 'teacher';
  final roleLabel = isTeacher ? 'Teacher' : 'Student';

  final name = fullName.isNotEmpty
      ? fullName
      : (emailName.isNotEmpty ? emailName : 'Student');

  final isMe = member['user_id']?.toString() ==
      _supabase.auth.currentUser?.id;

  final gradientColors = isMe
      ? [_primary, _primaryDark]
      : [
          _primary.withOpacity(0.85),
          _accent.withOpacity(0.65),
        ];

  return _AnimatedEntry(
    delay: Duration(milliseconds: (index * 60).clamp(0, 400)),
    child: Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: isMe
              ? _primary.withOpacity(0.35)
              : Colors.black.withOpacity(0.04),
          width: isMe ? 1.4 : 1,
        ),
        boxShadow: [
          BoxShadow(
            color: _primary.withOpacity(0.06),
            blurRadius: 16,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: gradientColors,
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: _primary.withOpacity(0.25),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            alignment: Alignment.center,
            child: Text(
              name.isNotEmpty ? name[0].toUpperCase() : 'S',
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
                fontSize: 18,
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        name,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 15,
                        ),
                      ),
                    ),
                    if (isMe) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: _primary.withOpacity(0.12),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: const Text(
                          'You',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            color: _primary,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  email.isNotEmpty ? email : 'Group member',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: Colors.grey.shade600,
                  ),
                ),

                // Student / Teacher role badge
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: isTeacher
                        ? Colors.orange.withOpacity(0.12)
                        : Colors.blue.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        isTeacher
                            ? Icons.school_rounded
                            : Icons.person_rounded,
                        size: 12,
                        color: isTeacher
                            ? Colors.orange.shade800
                            : Colors.blue.shade800,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        roleLabel,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: isTeacher
                              ? Colors.orange.shade800
                              : Colors.blue.shade800,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Icon(
            isTeacher
                ? Icons.school_rounded
                : Icons.person_outline_rounded,
            color: _primary.withOpacity(0.5),
          ),
        ],
      ),
    ),
  );
}


  // ---------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------
  @override
  Widget build(BuildContext context) {
    final groupName = widget.group['name']?.toString() ?? 'Study Group';
    final description = widget.group['description']?.toString().trim() ?? '';

    return Scaffold(
      backgroundColor: _softBg,
      body: SafeArea(
        child: RefreshIndicator(
          color: _primary,
          onRefresh: _loadGroupDetails,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(
              parent: BouncingScrollPhysics(),
            ),
            slivers: [
              // ------------------ Collapsible gradient app bar ------------------
              SliverAppBar(
                pinned: true,
                expandedHeight: 330,
                backgroundColor: _primary,
                foregroundColor: Colors.white,
                elevation: 0,
                leading: IconButton(
                  icon: const Icon(Icons.arrow_back_ios_new_rounded),
                  onPressed: () => Navigator.pop(context),
                ),
                actions: [
                  IconButton(
                    onPressed: _isLoading ? null : _loadGroupDetails,
                    tooltip: 'Refresh',
                    icon: const Icon(Icons.refresh_rounded),
                  ),
                ],
                flexibleSpace: FlexibleSpaceBar(
                  background: FadeTransition(
                    opacity: _headerFade,
                    child: SlideTransition(
                      position: _headerSlide,
                      child: Container(
                        decoration: const BoxDecoration(
                          gradient: LinearGradient(
                            colors: [_primary, _primaryDark, _accent],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                        ),
                        child: SafeArea(
                          bottom: false,
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(20, 56, 20, 24),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                // Pulsing avatar
                                TweenAnimationBuilder<double>(
                                  tween: Tween(begin: 0.7, end: 1),
                                  duration: const Duration(milliseconds: 900),
                                  curve: Curves.elasticOut,
                                  builder: (context, value, child) =>
                                      Transform.scale(
                                    scale: value,
                                    child: child,
                                  ),
                                  child: Container(
                                    width: 92,
                                    height: 92,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: Colors.white.withOpacity(0.18),
                                      border: Border.all(
                                        color: Colors.white.withOpacity(0.4),
                                        width: 2,
                                      ),
                                      boxShadow: [
                                        BoxShadow(
                                          color: Colors.black.withOpacity(0.15),
                                          blurRadius: 24,
                                          offset: const Offset(0, 10),
                                        ),
                                      ],
                                    ),
                                    child: const Icon(
                                      Icons.groups_rounded,
                                      size: 48,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 16),
                                Text(
                                  groupName,
                                  textAlign: TextAlign.center,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 23,
                                    fontWeight: FontWeight.bold,
                                    height: 1.2,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  description.isEmpty
                                      ? 'No description available.'
                                      : description,
                                  textAlign: TextAlign.center,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: Colors.white.withOpacity(0.85),
                                    fontSize: 13.5,
                                    height: 1.4,
                                  ),
                                ),
                                const SizedBox(height: 14),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 7,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withOpacity(0.2),
                                    borderRadius: BorderRadius.circular(30),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(
                                        Icons.people_alt_rounded,
                                        color: Colors.white,
                                        size: 16,
                                      ),
                                      const SizedBox(width: 7),
                                      Text(
                                        '${_members.length} '
                                        '${_members.length == 1 ? 'Member' : 'Members'}',
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontWeight: FontWeight.w600,
                                          fontSize: 13,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),

              // ------------------ Action buttons ------------------
              SliverToBoxAdapter(
                child: FadeTransition(
                  opacity: _bodyFade,
                  child: SlideTransition(
                    position: _bodySlide,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 18, 16, 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: _GradientButton(
                              onPressed:
                                  (_isJoining || _hasJoined) ? null : _joinGroup,
                              label: _isJoining
                                  ? 'Joining...'
                                  : _hasJoined
                                      ? 'Joined'
                                      : 'Join Group',
                              icon: _hasJoined
                                  ? Icons.check_circle_rounded
                                  : Icons.group_add_rounded,
                              isLoading: _isJoining,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: _OutlineActionButton(
                              onPressed: _hasJoined ? _openChat : null,
                              label: 'Open Chat',
                              icon: Icons.chat_bubble_outline_rounded,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),

              // ------------------ Members header ------------------
              SliverToBoxAdapter(
                child: FadeTransition(
                  opacity: _bodyFade,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 24, 20, 10),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(7),
                          decoration: BoxDecoration(
                            color: _primary.withOpacity(0.12),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(
                            Icons.people_outline_rounded,
                            color: _primary,
                            size: 18,
                          ),
                        ),
                        const SizedBox(width: 10),
                        const Text(
                          'Group Members',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const Spacer(),
                        if (!_isLoading)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: _primary.withOpacity(0.1),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              '${_members.length}',
                              style: const TextStyle(
                                color: _primary,
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),

              // ------------------ Members list / states ------------------
              if (_isLoading)
                const SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_members.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: _buildEmptyMembers(),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                  sliver: SliverList(
                    delegate: SliverChildBuilderDelegate(
                      (context, index) => _buildMemberCard(
                        _members[index],
                        index,
                      ),
                      childCount: _members.length,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyMembers() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0.6, end: 1),
              duration: const Duration(milliseconds: 800),
              curve: Curves.elasticOut,
              builder: (context, value, child) =>
                  Transform.scale(scale: value, child: child),
              child: Container(
                width: 100,
                height: 100,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    colors: [
                      _primary.withOpacity(0.15),
                      _accent.withOpacity(0.15),
                    ],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                ),
                child: const Icon(
                  Icons.person_search_rounded,
                  size: 46,
                  color: _primary,
                ),
              ),
            ),
            const SizedBox(height: 20),
            const Text(
              'No members yet',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Join this group to become its first member.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.grey.shade600, height: 1.4),
            ),
          ],
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------
// Gradient Button
// -----------------------------------------------------------------
class _GradientButton extends StatelessWidget {
  const _GradientButton({
    required this.onPressed,
    required this.label,
    this.icon,
    this.isLoading = false,
  });

  final VoidCallback? onPressed;
  final String label;
  final IconData? icon;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    final disabled = onPressed == null;

    return AnimatedOpacity(
      duration: const Duration(milliseconds: 200),
      opacity: disabled ? 0.55 : 1,
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        child: Ink(
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF5B4BDB), Color(0xFF3D2FB0)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(16),
            boxShadow: disabled
                ? null
                : [
                    BoxShadow(
                      color: const Color(0xFF5B4BDB).withOpacity(0.35),
                      blurRadius: 16,
                      offset: const Offset(0, 8),
                    ),
                  ],
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: onPressed,
            child: Padding(
              padding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (isLoading)
                    const SizedBox(
                      width: 17,
                      height: 17,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        valueColor:
                            AlwaysStoppedAnimation<Color>(Colors.white),
                      ),
                    )
                  else if (icon != null)
                    Icon(icon, color: Colors.white, size: 19),
                  if (isLoading || icon != null) const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      label,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                        fontSize: 14,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------
// Outline Action Button
// -----------------------------------------------------------------
class _OutlineActionButton extends StatelessWidget {
  const _OutlineActionButton({
    required this.onPressed,
    required this.label,
    this.icon,
  });

  final VoidCallback? onPressed;
  final String label;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final disabled = onPressed == null;
    const primary = Color(0xFF5B4BDB);

    return AnimatedOpacity(
      duration: const Duration(milliseconds: 200),
      opacity: disabled ? 0.5 : 1,
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onPressed,
          child: Container(
            padding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 15,
            ),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: primary.withOpacity(0.4),
                width: 1.5,
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (icon != null)
                  Icon(icon, color: primary, size: 19),
                if (icon != null) const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    label,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: primary,
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------
// Animated Entry (fade + slide up)
// -----------------------------------------------------------------
class _AnimatedEntry extends StatefulWidget {
  const _AnimatedEntry({
    required this.child,
    this.delay = Duration.zero,
  });

  final Widget child;
  final Duration delay;

  @override
  State<_AnimatedEntry> createState() => _AnimatedEntryState();
}

class _AnimatedEntryState extends State<_AnimatedEntry>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _fade;
  late final Animation<Offset> _slide;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 420),
    );
    _fade = CurvedAnimation(parent: _controller, curve: Curves.easeOut);
    _slide = Tween<Offset>(
      begin: const Offset(0, 0.12),
      end: Offset.zero,
    ).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic),
    );

    Future.delayed(widget.delay, () {
      if (mounted) _controller.forward();
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _fade,
      child: SlideTransition(position: _slide, child: widget.child),
    );
  }
}