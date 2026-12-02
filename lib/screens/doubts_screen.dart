import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class DoubtsScreen extends StatefulWidget {
  const DoubtsScreen({super.key});

  @override
  State<DoubtsScreen> createState() => _DoubtsScreenState();
}

class _DoubtsScreenState extends State<DoubtsScreen>
    with TickerProviderStateMixin {
  final SupabaseClient supabase = Supabase.instance.client;

  final TextEditingController titleController = TextEditingController();
  final TextEditingController descriptionController = TextEditingController();
  final TextEditingController answerController = TextEditingController();

  final List<String> subjects = const [
    'Computer Science',
    'Mathematics',
    'Physics',
    'Chemistry',
    'Other',
  ];

  String selectedSubject = 'Computer Science';
  List<Map<String, dynamic>> doubts = [];
  final Map<String, List<Map<String, dynamic>>> answersByDoubt = {};

  bool isLoading = false;
  bool isPosting = false;
  bool isLoadingAnswers = false;
  String? loadError;
  RealtimeChannel? answersChannel;

  // Animations
  late final AnimationController _headerController;
  late final AnimationController _fabController;
  late final Animation<double> _headerFade;
  late final Animation<Offset> _headerSlide;
  late final Animation<double> _fabScale;

  // Track which cards have been revealed for staggered animation
  final Set<String> _revealedCardIds = {};

  // Palette
  static const Color _primary = Color(0xFF6554E8);
  static const Color _primaryDark = Color(0xFF4A3AC7);
  static const Color _accent = Color(0xFFFF6B9D);
  static const Color _softBg = Color(0xFFF6F4FF);

  @override
  void initState() {
    super.initState();

    _headerController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 650),
    );
    _headerFade = CurvedAnimation(
      parent: _headerController,
      curve: Curves.easeOut,
    );
    _headerSlide = Tween<Offset>(
      begin: const Offset(0, -0.25),
      end: Offset.zero,
    ).animate(
      CurvedAnimation(parent: _headerController, curve: Curves.easeOutCubic),
    );

    _fabController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    _fabScale = CurvedAnimation(
      parent: _fabController,
      curve: Curves.elasticOut,
    );

    _headerController.forward();
    Future.delayed(const Duration(milliseconds: 350), () {
      if (mounted) _fabController.forward();
    });

    fetchDoubts();
    _subscribeToAnswerChanges();
  }

  @override
  void dispose() {
    titleController.dispose();
    descriptionController.dispose();
    answerController.dispose();

    _headerController.dispose();
    _fabController.dispose();

    final channel = answersChannel;
    if (channel != null) {
      unawaited(supabase.removeChannel(channel));
    }
    super.dispose();
  }

  // ---------------------------------------------------------------
  // Helpers
  // ---------------------------------------------------------------
  void showMessage(String message) {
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
          margin: const EdgeInsets.fromLTRB(16, 8, 16, 90),
          duration: const Duration(seconds: 3),
        ),
      );
  }

  void _subscribeToAnswerChanges() {
    answersChannel = supabase
        .channel('doubt-answers-${supabase.auth.currentUser?.id ?? 'guest'}')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'doubt_answers',
          callback: (payload) {
            if (!mounted) return;
            _refreshAnswers();
          },
        )
        .subscribe();
  }

  Future<void> _refreshAnswers() async {
    if (doubts.isEmpty || isLoadingAnswers) return;
    await fetchAnswersForDoubts();
  }

  // ---------------------------------------------------------------
  // Data
  // ---------------------------------------------------------------
  Future<void> fetchDoubts() async {
    if (isLoading) return;

    setState(() {
      isLoading = true;
      loadError = null;
    });

    try {
      final response = await supabase
          .from('doubts')
          .select('id, user_id, title, description, subject, created_at')
          .order('created_at', ascending: false);

      if (!mounted) return;

      final fetched = List<Map<String, dynamic>>.from(response);
      setState(() {
        doubts = fetched;
        loadError = null;
      });

      await fetchAnswersForDoubts();
      debugPrint('Doubts fetched successfully: ${fetched.length}');
    } on PostgrestException catch (error, stackTrace) {
      debugPrint('Fetch doubts database error: ${error.message}');
      debugPrintStack(stackTrace: stackTrace);
      if (!mounted) return;
      setState(() => loadError = error.message);
      showMessage('Could not load doubts: ${error.message}');
    } catch (error, stackTrace) {
      debugPrint('Fetch doubts error: $error');
      debugPrintStack(stackTrace: stackTrace);
      if (!mounted) return;
      setState(() => loadError = 'Could not connect to Supabase.');
      showMessage('Could not connect to Supabase. Please try again.');
    } finally {
      if (mounted) setState(() => isLoading = false);
    }
  }

  Future<void> fetchAnswersForDoubts() async {
    if (doubts.isEmpty) {
      if (mounted) setState(() => answersByDoubt.clear());
      return;
    }

    if (isLoadingAnswers) return;
    setState(() => isLoadingAnswers = true);

    try {
      final ids = doubts
          .map((doubt) => doubt['id'])
          .where((id) => id != null)
          .toList();

      if (ids.isEmpty) return;

      final response = await supabase
          .from('doubt_answers')
          .select('id, doubt_id, user_id, answer, created_at')
          .inFilter('doubt_id', ids)
          .order('created_at', ascending: true);

      if (!mounted) return;

      final grouped = <String, List<Map<String, dynamic>>>{};
      for (final row in List<Map<String, dynamic>>.from(response)) {
        final doubtId = row['doubt_id']?.toString();
        if (doubtId == null) continue;
        grouped.putIfAbsent(doubtId, () => []).add(row);
      }

      setState(() {
        answersByDoubt
          ..clear()
          ..addAll(grouped);
      });
    } on PostgrestException catch (error, stackTrace) {
      debugPrint('Fetch answers database error: ${error.message}');
      debugPrintStack(stackTrace: stackTrace);
      if (mounted) showMessage('Could not load answers: ${error.message}');
    } catch (error, stackTrace) {
      debugPrint('Fetch answers error: $error');
      debugPrintStack(stackTrace: stackTrace);
      if (mounted) showMessage('Could not load answers. Please try again.');
    } finally {
      if (mounted) setState(() => isLoadingAnswers = false);
    }
  }

  // ---------------------------------------------------------------
  // Post Doubt Dialog
  // ---------------------------------------------------------------
  Future<void> showPostDoubtDialog() async {
    if (supabase.auth.currentUser == null) {
      showMessage('Please log in before posting a doubt.');
      return;
    }
    if (isPosting) return;

    titleController.clear();
    descriptionController.clear();
    String dialogSubject = subjects.first;
    bool dialogIsPosting = false;

    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: false,
      barrierColor: Colors.black54,
      transitionDuration: const Duration(milliseconds: 320),
      pageBuilder: (context, anim1, anim2) => const SizedBox.shrink(),
      transitionBuilder: (context, anim1, anim2, child) {
        final curved =
            CurvedAnimation(parent: anim1, curve: Curves.easeOutBack);
        return ScaleTransition(
          scale: Tween<double>(begin: 0.85, end: 1.0).animate(curved),
          child: FadeTransition(
            opacity: anim1,
            child: StatefulBuilder(
              builder: (context, setDialogState) {
                return _buildPostDoubtDialog(
                  dialogContext: context,
                  dialogSubject: dialogSubject,
                  dialogIsPosting: dialogIsPosting,
                  onSubjectChanged: (v) =>
                      setDialogState(() => dialogSubject = v),
                  onPostingChanged: (v) =>
                      setDialogState(() => dialogIsPosting = v),
                );
              },
            ),
          ),
        );
      },
    );
    if (mounted && isPosting) setState(() => isPosting = false);
  }

  Widget _buildPostDoubtDialog({
    required BuildContext dialogContext,
    required String dialogSubject,
    required bool dialogIsPosting,
    required ValueChanged<String> onSubjectChanged,
    required ValueChanged<bool> onPostingChanged,
  }) {
    return Center(
      child: Material(
        color: Colors.transparent,
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 20),
          constraints: const BoxConstraints(maxWidth: 460),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(28),
            boxShadow: [
              BoxShadow(
                color: _primary.withOpacity(0.25),
                blurRadius: 40,
                offset: const Offset(0, 20),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Gradient header
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(24, 22, 24, 22),
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      colors: [_primary, _primaryDark],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.2),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: const Icon(
                          Icons.lightbulb_outline_rounded,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(width: 14),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Ask an Academic Doubt',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            SizedBox(height: 2),
                            Text(
                              'Get help from fellow students',
                              style: TextStyle(
                                color: Colors.white70,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed: dialogIsPosting
                            ? null
                            : () => Navigator.of(dialogContext).pop(),
                        icon: const Icon(Icons.close, color: Colors.white),
                      ),
                    ],
                  ),
                ),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(24, 22, 24, 8),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        TextField(
                          controller: titleController,
                          enabled: !dialogIsPosting,
                          textCapitalization: TextCapitalization.sentences,
                          textInputAction: TextInputAction.next,
                          maxLength: 120,
                          decoration: _inputDecoration(
                            label: 'Question Title',
                            hint: 'e.g. What is inheritance?',
                            icon: Icons.title_rounded,
                          ),
                        ),
                        const SizedBox(height: 6),
                        TextField(
                          controller: descriptionController,
                          enabled: !dialogIsPosting,
                          textCapitalization: TextCapitalization.sentences,
                          minLines: 3,
                          maxLines: 6,
                          maxLength: 2000,
                          decoration: _inputDecoration(
                            label: 'Describe your doubt',
                            hint: 'Explain your question...',
                            icon: Icons.description_outlined,
                            alignLabel: true,
                          ),
                        ),
                        const SizedBox(height: 6),
                        DropdownButtonFormField<String>(
                          value: dialogSubject,
                          isExpanded: true,
                          decoration: _inputDecoration(
                            label: 'Subject',
                            icon: Icons.menu_book_outlined,
                          ),
                          items: subjects
                              .map((s) => DropdownMenuItem(
                                    value: s,
                                    child: Text(s),
                                  ))
                              .toList(),
                          onChanged: dialogIsPosting
                              ? null
                              : (v) {
                                  if (v != null) onSubjectChanged(v);
                                },
                        ),
                        const SizedBox(height: 12),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 22),
                  child: Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: dialogIsPosting
                              ? null
                              : () => Navigator.of(dialogContext).pop(),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          child: const Text('Cancel'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        flex: 2,
                        child: _GradientButton(
                          onPressed: dialogIsPosting
                              ? null
                              : () async {
                                  final title = titleController.text.trim();
                                  final description =
                                      descriptionController.text.trim();

                                  if (title.isEmpty) {
                                    showMessage('Please enter a question title.');
                                    return;
                                  }
                                  if (description.isEmpty) {
                                    showMessage('Please describe your doubt.');
                                    return;
                                  }

                                  onPostingChanged(true);
                                  if (mounted) setState(() => isPosting = true);

                                  try {
                                    final user =
                                        supabase.auth.currentUser;
                                    if (user == null) {
                                      showMessage(
                                        'Your session has expired. Please log in again.',
                                      );
                                      return;
                                    }

                                    final inserted = await supabase
                                        .from('doubts')
                                        .insert({
                                          'user_id': user.id,
                                          'title': title,
                                          'description': description,
                                          'subject': dialogSubject,
                                        })
                                        .select(
                                          'id, user_id, title, description, subject, created_at',
                                        )
                                        .single();

                                    if (!mounted) return;
                                    setState(() {
                                      doubts.insert(
                                        0,
                                        Map<String, dynamic>.from(inserted),
                                      );
                                    });

                                    if (dialogContext.mounted) {
                                      Navigator.of(dialogContext).pop();
                                    }
                                    showMessage(
                                        'Your doubt was posted successfully!');
                                  } on PostgrestException catch (error) {
                                    debugPrint(
                                        'Post doubt error: ${error.message}');
                                    onPostingChanged(false);
                                    showMessage(
                                        'Could not post doubt: ${error.message}');
                                  } catch (error) {
                                    debugPrint('Post doubt error: $error');
                                    onPostingChanged(false);
                                    showMessage(
                                        'Could not post doubt. Please try again.');
                                  } finally {
                                    if (mounted) {
                                      setState(() => isPosting = false);
                                    }
                                  }
                                },
                          isLoading: dialogIsPosting,
                          label: dialogIsPosting ? 'Posting...' : 'Post Doubt',
                          icon: Icons.send_rounded,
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
    );
  }

  InputDecoration _inputDecoration({
    required String label,
    String? hint,
    required IconData icon,
    bool alignLabel = false,
  }) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      alignLabelWithHint: alignLabel,
      prefixIcon: Icon(icon, color: _primary),
      filled: true,
      fillColor: _softBg,
      counterStyle: const TextStyle(fontSize: 10),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Color(0xFFE3DEFF)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: _primary, width: 1.6),
      ),
      disabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Color(0xFFEDEAFF)),
      ),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
      ),
    );
  }

  // ---------------------------------------------------------------
  // Answer Dialog
  // ---------------------------------------------------------------
  Future<void> showAnswerDialog(
    Map<String, dynamic> doubt, {
    Map<String, dynamic>? existingAnswer,
  }) async {
    final user = supabase.auth.currentUser;
    if (user == null) {
      showMessage('Please log in before answering.');
      return;
    }

    final doubtId = doubt['id']?.toString();
    if (doubtId == null) {
      showMessage('This doubt has an invalid ID.');
      return;
    }

    final isEditing = existingAnswer != null;
    answerController.text = isEditing
        ? (existingAnswer['answer']?.toString() ?? '')
        : '';

    bool saving = false;

    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Dismiss',
      barrierColor: Colors.black54,
      transitionDuration: const Duration(milliseconds: 300),
      pageBuilder: (context, a1, a2) => const SizedBox.shrink(),
      transitionBuilder: (context, a1, a2, child) {
        return ScaleTransition(
          scale: Tween<double>(begin: 0.88, end: 1.0).animate(
            CurvedAnimation(parent: a1, curve: Curves.easeOutBack),
          ),
          child: FadeTransition(
            opacity: a1,
            child: StatefulBuilder(
              builder: (context, setDialogState) {
                return Center(
                  child: Material(
                    color: Colors.transparent,
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 20),
                      constraints: const BoxConstraints(maxWidth: 460),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(26),
                        boxShadow: [
                          BoxShadow(
                            color: _primary.withOpacity(0.22),
                            blurRadius: 36,
                            offset: const Offset(0, 16),
                          ),
                        ],
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(26),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.fromLTRB(22, 18, 18, 18),
                              decoration: const BoxDecoration(
                                gradient: LinearGradient(
                                  colors: [_primary, _primaryDark],
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                ),
                              ),
                              child: Row(
                                children: [
                                  const Icon(Icons.edit_note_rounded,
                                      color: Colors.white),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      isEditing
                                          ? 'Edit Answer'
                                          : 'Write an Answer',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 17,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                  IconButton(
                                    onPressed: saving
                                        ? null
                                        : () => Navigator.of(context).pop(),
                                    icon: const Icon(Icons.close,
                                        color: Colors.white),
                                  ),
                                ],
                              ),
                            ),
                            Padding(
                              padding:
                                  const EdgeInsets.fromLTRB(22, 18, 22, 8),
                              child: TextField(
                                controller: answerController,
                                autofocus: true,
                                enabled: !saving,
                                textCapitalization:
                                    TextCapitalization.sentences,
                                minLines: 4,
                                maxLines: 8,
                                maxLength: 3000,
                                decoration: _inputDecoration(
                                  label: 'Your answer',
                                  hint: 'Share your explanation...',
                                  icon: Icons.chat_bubble_outline_rounded,
                                  alignLabel: true,
                                ),
                              ),
                            ),
                            Padding(
                              padding:
                                  const EdgeInsets.fromLTRB(22, 0, 22, 20),
                              child: SizedBox(
                                width: double.infinity,
                                child: _GradientButton(
                                  onPressed: saving
                                      ? null
                                      : () async {
                                          final text =
                                              answerController.text.trim();
                                          if (text.isEmpty) {
                                            showMessage(
                                                'Please write an answer.');
                                            return;
                                          }
                                          setDialogState(() => saving = true);
                                          try {
                                            if (isEditing) {
                                              await supabase
                                                  .from('doubt_answers')
                                                  .update({'answer': text})
                                                  .eq('id',
                                                      existingAnswer['id'])
                                                  .eq('user_id', user.id);
                                            } else {
                                              await supabase
                                                  .from('doubt_answers')
                                                  .insert({
                                                'doubt_id': doubtId,
                                                'user_id': user.id,
                                                'answer': text,
                                              });
                                            }
                                            if (!mounted) return;
                                            Navigator.of(context).pop();
                                            showMessage(isEditing
                                                ? 'Answer updated successfully.'
                                                : 'Your answer was posted successfully.');
                                            await fetchAnswersForDoubts();
                                          } catch (error) {
                                            debugPrint(
                                                'Save answer error: $error');
                                            if (context.mounted) {
                                              setDialogState(
                                                  () => saving = false);
                                            }
                                            showMessage(
                                                'Could not save answer. Try again.');
                                          }
                                        },
                                  isLoading: saving,
                                  label: saving
                                      ? 'Saving...'
                                      : 'Submit Answer',
                                  icon: Icons.send_rounded,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }

  Future<void> deleteAnswer(Map<String, dynamic> answer) async {
    final user = supabase.auth.currentUser;
    if (user == null || answer['user_id']?.toString() != user.id) {
      showMessage('You can delete only your own answers.');
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
        ),
        title: const Text('Delete answer?'),
        content: const Text('This answer will be permanently deleted.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    try {
      await supabase
          .from('doubt_answers')
          .delete()
          .eq('id', answer['id'])
          .eq('user_id', user.id);

      if (!mounted) return;
      showMessage('Answer deleted.');
      await fetchAnswersForDoubts();
    } on PostgrestException catch (error) {
      showMessage('Could not delete answer: ${error.message}');
    } catch (error) {
      debugPrint('Delete answer error: $error');
      showMessage('Could not delete answer. Please try again.');
    }
  }

  // ---------------------------------------------------------------
  // Formatting helpers
  // ---------------------------------------------------------------
  String formatDate(dynamic value) {
    if (value == null) return '';
    try {
      final date = DateTime.parse(value.toString()).toLocal();
      final day = date.day.toString().padLeft(2, '0');
      final month = date.month.toString().padLeft(2, '0');
      return '$day/$month/${date.year}';
    } catch (_) {
      return '';
    }
  }

  String studentLabel(String? userId) {
    final currentUserId = supabase.auth.currentUser?.id;
    if (userId == null || userId.isEmpty) return 'Student';
    if (userId == currentUserId) return 'You';
    final shortId = userId.length > 6 ? userId.substring(0, 6) : userId;
    return 'Student $shortId';
  }

  Color _subjectColor(String subject) {
    switch (subject) {
      case 'Computer Science':
        return const Color(0xFF6554E8);
      case 'Mathematics':
        return const Color(0xFF1BA39C);
      case 'Physics':
        return const Color(0xFF3E7BFA);
      case 'Chemistry':
        return const Color(0xFFE5701B);
      default:
        return const Color(0xFF8A8A9E);
    }
  }

  // ---------------------------------------------------------------
  // Build: Answers section
  // ---------------------------------------------------------------
  Widget buildAnswersSection(Map<String, dynamic> doubt) {
    final doubtId = doubt['id']?.toString() ?? '';
    final answers = answersByDoubt[doubtId] ?? [];
    final currentUserId = supabase.auth.currentUser?.id;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 4),
        Row(
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: _primary.withOpacity(0.1),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(Icons.forum_outlined,
                  size: 16, color: _primary),
            ),
            const SizedBox(width: 8),
            Text(
              '${answers.length} ${answers.length == 1 ? 'Answer' : 'Answers'}',
              style: const TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 13.5,
              ),
            ),
            const Spacer(),
            TextButton.icon(
              onPressed: () => showAnswerDialog(doubt),
              style: TextButton.styleFrom(
                foregroundColor: _primary,
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              icon: const Icon(Icons.edit_outlined, size: 15),
              label: const Text('Answer', style: TextStyle(fontSize: 13)),
            ),
          ],
        ),
        if (answers.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 4),
            child: Row(
              children: [
                Icon(Icons.auto_awesome,
                    size: 14, color: Colors.grey.shade500),
                const SizedBox(width: 6),
                Text(
                  'No answers yet. Be the first to help!',
                  style: TextStyle(
                    color: Colors.grey.shade600,
                    fontSize: 12.5,
                    fontStyle: FontStyle.italic,
                  ),
                ),
              ],
            ),
          )
        else
          ...answers.asMap().entries.map((entry) {
            final index = entry.key;
            final answer = entry.value;
            final answerUserId = answer['user_id']?.toString();
            final isOwnAnswer = answerUserId == currentUserId;
            final answerDate = formatDate(answer['created_at']);

            return TweenAnimationBuilder<double>(
              key: ValueKey('answer-${answer['id']}'),
              duration: Duration(milliseconds: 350 + (index * 80)),
              tween: Tween(begin: 0, end: 1),
              curve: Curves.easeOutCubic,
              builder: (context, value, child) {
                return Transform.translate(
                  offset: Offset(0, (1 - value) * 12),
                  child: Opacity(opacity: value, child: child),
                );
              },
              child: Container(
                width: double.infinity,
                margin: const EdgeInsets.only(top: 8),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: isOwnAnswer
                        ? [const Color(0xFFF0EDFF), const Color(0xFFFAF8FF)]
                        : [const Color(0xFFF7F6FF), Colors.white],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: isOwnAnswer
                        ? _primary.withOpacity(0.25)
                        : const Color(0xFFE8E4FF),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        CircleAvatar(
                          radius: 14,
                          backgroundColor: isOwnAnswer
                              ? _primary.withOpacity(0.15)
                              : const Color(0xFFEAE7FF),
                          child: Icon(
                            isOwnAnswer
                                ? Icons.person_rounded
                                : Icons.person_outline,
                            size: 16,
                            color: isOwnAnswer
                                ? _primary
                                : const Color(0xFF5141C9),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            studentLabel(answerUserId),
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 13,
                              color: isOwnAnswer
                                  ? _primaryDark
                                  : Colors.black87,
                            ),
                          ),
                        ),
                        if (answerDate.isNotEmpty)
                          Text(
                            answerDate,
                            style: TextStyle(
                              fontSize: 11,
                              color: Colors.grey.shade500,
                            ),
                          ),
                        if (isOwnAnswer)
                          PopupMenuButton<String>(
                            padding: EdgeInsets.zero,
                            iconSize: 18,
                            onSelected: (value) {
                              if (value == 'edit') {
                                showAnswerDialog(doubt,
                                    existingAnswer: answer);
                              } else if (value == 'delete') {
                                deleteAnswer(answer);
                              }
                            },
                            itemBuilder: (context) => const [
                              PopupMenuItem(
                                value: 'edit',
                                child: Row(
                                  children: [
                                    Icon(Icons.edit_outlined, size: 18),
                                    SizedBox(width: 8),
                                    Text('Edit'),
                                  ],
                                ),
                              ),
                              PopupMenuItem(
                                value: 'delete',
                                child: Row(
                                  children: [
                                    Icon(Icons.delete_outline,
                                        size: 18, color: Colors.redAccent),
                                    SizedBox(width: 8),
                                    Text('Delete',
                                        style:
                                            TextStyle(color: Colors.redAccent)),
                                  ],
                                ),
                              ),
                            ],
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      answer['answer']?.toString() ?? '',
                      style: const TextStyle(fontSize: 13.5, height: 1.4),
                    ),
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }

  // ---------------------------------------------------------------
  // Build: Empty & Error
  // ---------------------------------------------------------------
  Widget buildEmptyState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TweenAnimationBuilder<double>(
              duration: const Duration(milliseconds: 800),
              tween: Tween(begin: 0.6, end: 1),
              curve: Curves.elasticOut,
              builder: (context, value, child) => Transform.scale(
                scale: value,
                child: child,
              ),
              child: Container(
                width: 110,
                height: 110,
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
                  Icons.help_outline_rounded,
                  size: 52,
                  color: _primary,
                ),
              ),
            ),
            const SizedBox(height: 22),
            Text(
              'No doubts yet',
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: _primaryDark,
                  ),
            ),
            const SizedBox(height: 8),
            Text(
              'Be the first student to ask a question\nand start the conversation!',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.grey.shade600, height: 1.4),
            ),
            const SizedBox(height: 22),
            _GradientButton(
              onPressed: showPostDoubtDialog,
              label: 'Ask Your First Doubt',
              icon: Icons.add_rounded,
            ),
          ],
        ),
      ),
    );
  }

  Widget buildErrorState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.red.withOpacity(0.08),
              ),
              child: const Icon(
                Icons.cloud_off_rounded,
                size: 52,
                color: Color(0xFFE05454),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Unable to load doubts',
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
            ),
            const SizedBox(height: 8),
            Text(
              loadError ?? 'Check your internet connection and try again.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.grey.shade600),
            ),
            const SizedBox(height: 18),
            _GradientButton(
              onPressed: fetchDoubts,
              label: 'Try Again',
              icon: Icons.refresh_rounded,
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------
  // Build: Doubt card (with hover/press elevation & entry animation)
  // ---------------------------------------------------------------
  Widget buildDoubtCard(Map<String, dynamic> doubt, int index) {
    final title = doubt['title']?.toString() ?? 'Untitled doubt';
    final description = doubt['description']?.toString() ?? '';
    final subject = doubt['subject']?.toString() ?? 'Other';
    final date = formatDate(doubt['created_at']);
    final doubtId = doubt['id']?.toString() ?? '';
    final subjectColor = _subjectColor(subject);

    return _AnimatedEntry(
      key: ValueKey('doubt-card-$doubtId'),
      delay: Duration(milliseconds: (index * 60).clamp(0, 480)),
      child: Card(
        margin: const EdgeInsets.only(bottom: 14),
        elevation: 0,
        color: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: Colors.black.withOpacity(0.05)),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: () {},
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              boxShadow: [
                BoxShadow(
                  color: _primary.withOpacity(0.05),
                  blurRadius: 20,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            subjectColor.withOpacity(0.18),
                            subjectColor.withOpacity(                            0.08),
                          ],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        Icons.help_center_rounded,
                        size: 20,
                        color: subjectColor,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 9,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: subjectColor.withOpacity(0.12),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    subject,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: subjectColor,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              if (date.isNotEmpty)
                                Text(
                                  date,
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: Colors.grey.shade500,
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            title,
                            style: const TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.bold,
                              height: 1.25,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (description.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(
                    description,
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      height: 1.45,
                      color: Colors.grey.shade700,
                    ),
                  ),
                ],
                const SizedBox(height: 6),
                const Divider(height: 20, thickness: 0.6),
                buildAnswersSection(doubt),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------
  // Build: Root
  // ---------------------------------------------------------------
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _softBg,
      body: SafeArea(
        child: Column(
          children: [
            // Animated header
            FadeTransition(
              opacity: _headerFade,
              child: SlideTransition(
                position: _headerSlide,
                child: Container(
                  width: double.infinity,
                  margin: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [_primary, _primaryDark],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(24),
                    boxShadow: [
                      BoxShadow(
                        color: _primary.withOpacity(0.3),
                        blurRadius: 24,
                        offset: const Offset(0, 12),
                      ),
                    ],
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.18),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: const Icon(
                          Icons.forum_rounded,
                          color: Colors.white,
                          size: 26,
                        ),
                      ),
                      const SizedBox(width: 14),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Doubts & Answers',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 19,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            SizedBox(height: 3),
                            Text(
                              'Ask questions, help your peers',
                              style: TextStyle(
                                color: Colors.white70,
                                fontSize: 12.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed: fetchDoubts,
                        tooltip: 'Refresh',
                        icon: const Icon(Icons.refresh_rounded,
                            color: Colors.white),
                      ),
                    ],
                  ),
                ),
              ),
            ),

            // Body
            Expanded(
              child: isLoading && doubts.isEmpty
                  ? const Center(child: CircularProgressIndicator())
                  : loadError != null && doubts.isEmpty
                      ? buildErrorState()
                      : doubts.isEmpty
                          ? buildEmptyState()
                          : RefreshIndicator(
                              color: _primary,
                              onRefresh: fetchDoubts,
                              child: ListView.builder(
                                padding: const EdgeInsets.fromLTRB(
                                    16, 8, 16, 120),
                                physics:
                                    const AlwaysScrollableScrollPhysics(),
                                itemCount: doubts.length,
                                itemBuilder: (context, index) =>
                                    buildDoubtCard(doubts[index], index),
                              ),
                            ),
            ),
          ],
        ),
      ),
      floatingActionButton: ScaleTransition(
        scale: _fabScale,
        child: FloatingActionButton.extended(
          onPressed: showPostDoubtDialog,
          backgroundColor: _primary,
          foregroundColor: Colors.white,
          elevation: 6,
          icon: const Icon(Icons.add_rounded),
          label: const Text(
            'Ask Doubt',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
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
      opacity: disabled ? 0.6 : 1,
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        child: Ink(
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF6554E8), Color(0xFF4A3AC7)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(14),
            boxShadow: disabled
                ? null
                : [
                    BoxShadow(
                      color: const Color(0xFF6554E8).withOpacity(0.35),
                      blurRadius: 16,
                      offset: const Offset(0, 8),
                    ),
                  ],
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: onPressed,
            child: Padding(
              padding:
                  const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (isLoading)
                    const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        valueColor:
                            AlwaysStoppedAnimation<Color>(Colors.white),
                      ),
                    )
                  else if (icon != null)
                    Icon(icon, color: Colors.white, size: 19),
                  if (isLoading || icon != null) const SizedBox(width: 9),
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
// Animated Entry (fade + slide up)
// -----------------------------------------------------------------
class _AnimatedEntry extends StatefulWidget {
  const _AnimatedEntry({
    super.key,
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