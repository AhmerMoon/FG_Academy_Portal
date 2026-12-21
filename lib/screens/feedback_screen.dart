import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../app_theme.dart';
import '../services/auth_service.dart';

class FeedbackScreen extends StatefulWidget {
  final bool isAdmin;

  const FeedbackScreen({super.key, required this.isAdmin});

  @override
  State<FeedbackScreen> createState() => _FeedbackScreenState();
}

class _FeedbackScreenState extends State<FeedbackScreen> {
  final _message = TextEditingController();
  String _category = 'Suggestion';
  bool _busy = false;
  bool _loading = false;
  String? _error;
  List<Map<String, dynamic>> _items = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _message.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = await Supabase.instance.client
          .from('app_feedback')
          .select('id, author_name, category, message, status, created_at')
          .order('created_at', ascending: false);
      if (mounted) {
        setState(() => _items = List<Map<String, dynamic>>.from(rows));
      }
    } catch (error) {
      if (mounted) {
        setState(() => _error = 'Feedback could not be loaded. $error');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _submit() async {
    final text = _message.text.trim();
    if (text.isEmpty) {
      _notice('Please write your feedback.');
      return;
    }
    setState(() => _busy = true);
    try {
      final user = await AuthService().loadCurrentUser();
      if (user == null) throw Exception('Please sign in again.');
      await Supabase.instance.client.from('app_feedback').insert({
        'user_id': user.userId,
        'author_name': user.fullName,
        'category': _category,
        'message': text,
      });
      _message.clear();
      _notice('Feedback sent. Thank you!');
      await _load();
    } catch (error) {
      _notice('Could not send feedback. $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggleDone(Map<String, dynamic> item) async {
    final next = item['status'] == 'done' ? 'new' : 'done';
    try {
      await Supabase.instance.client
          .from('app_feedback')
          .update({'status': next})
          .eq('id', item['id']);
      await _load();
    } catch (error) {
      _notice('Could not update feedback. $error');
    }
  }

  void _notice(String value) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));
  }

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    onRefresh: _load,
    child: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (!widget.isAdmin) ...[
          Text('Share feedback', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 4),
          const Text('Report a problem or suggest an improvement.'),
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            initialValue: _category,
            decoration: const InputDecoration(
              labelText: 'Type',
              border: OutlineInputBorder(),
            ),
            items: const [
              DropdownMenuItem(value: 'Suggestion', child: Text('Suggestion')),
              DropdownMenuItem(value: 'Problem', child: Text('Problem')),
            ],
            onChanged: (value) {
              if (value != null) setState(() => _category = value);
            },
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _message,
            maxLines: 4,
            maxLength: 1000,
            decoration: const InputDecoration(
              labelText: 'Your feedback',
              hintText: 'Tell us what happened or what would help.',
              border: OutlineInputBorder(),
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.icon(
              onPressed: _busy ? null : _submit,
              icon: const Icon(Icons.send_outlined),
              label: const Text('Send feedback'),
            ),
          ),
          const SizedBox(height: 24),
          Text('My feedback', style: Theme.of(context).textTheme.titleMedium),
        ] else ...[
          Text(
            'Teacher feedback',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 8),
        ],
        if (_loading)
          const Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: CircularProgressIndicator(),
            ),
          ),
        if (_error != null)
          ListTile(
            title: Text(_error!),
            trailing: IconButton(
              onPressed: _load,
              icon: const Icon(Icons.refresh),
            ),
          ),
        if (!_loading && _error == null && _items.isEmpty)
          const ListTile(title: Text('No feedback yet.')),
        for (final item in _items)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Chip(
                        label: Text(item['category']?.toString() ?? 'Feedback'),
                      ),
                      if (widget.isAdmin)
                        Text(item['author_name']?.toString() ?? ''),
                      Chip(
                        label: Text(item['status'] == 'done' ? 'Done' : 'New'),
                        backgroundColor: item['status'] == 'done'
                            ? AppTheme.success.withValues(alpha: 0.12)
                            : null,
                      ),
                    ],
                  ),
                  Text(item['message']?.toString() ?? ''),
                  const SizedBox(height: 6),
                  Text(
                    DateFormat('dd MMM yyyy, hh:mm a').format(
                      DateTime.tryParse(
                            item['created_at']?.toString() ?? '',
                          )?.toLocal() ??
                          DateTime.now(),
                    ),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  if (widget.isAdmin)
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: () => _toggleDone(item),
                        child: Text(
                          item['status'] == 'done' ? 'Mark new' : 'Mark done',
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
      ],
    ),
  );
}
